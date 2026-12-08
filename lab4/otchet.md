# Лабораторная работа 4

Оконные функции и аналитика данных

Выполнил: Самир Альхну

База та же, маркетплейс из первых работ. PostgreSQL 18.7, база `marketplace`. Запросы лежат в `queries.sql`. Они только читают данные, повторный запуск ничего не меняет.

Оконная функция считает значение по набору строк, но саму строку не схлопывает. `PARTITION BY` делит набор на группы, `ORDER BY` внутри окна задаёт порядок. Это не тот `ORDER BY`, который сортирует итоговую выдачу.

## Рейтинг внутри категории

Три функции нумеруют смартфоны по убыванию цены. Окно упорядочено только по цене, поэтому одинаковая цена — это ничья. `ROW_NUMBER` всё равно даёт каждой строке свой номер. `RANK` при ничьей ставит одно место и следующее пропускает. `DENSE_RANK` место не пропускает.

```sql
SELECT
    p.title AS name,
    p.price,
    ROW_NUMBER() OVER w AS rn,
    RANK() OVER w AS rnk,
    DENSE_RANK() OVER w AS dense_rnk
FROM products AS p
JOIN categories AS c ON c.id = p.category_id
WHERE c.name = 'Смартфоны'
WINDOW w AS (PARTITION BY p.category_id ORDER BY p.price DESC)
ORDER BY p.price DESC, p.title
LIMIT 8;
```
ROW_NUMBER() — просто порядковый номер: 1, 2, 3, 4, 5. Ничьи игнорируются, каждая строка получает уникальный номер, даже если значения равны.

RANK() — ранг с пропусками: 1, 1, 3, 3, 5. При ничьей обе строки получают одинаковый ранг, а следующий ранг перепрыгивает через пропущенные номера (после двух «первых» идёт сразу «третий»).

DENSE_RANK() — плотный ранг без пропусков: 1, 1, 2, 2, 3. При ничьей одинаковый ранг, но следующий ранг идёт следующим по порядку (никаких дырок).



«Телефон 1056» и «телефон 528» стоят 9950. У обоих `rnk` и `dense_rnk` равны 1, а `rn` — 1 и 2. Следующая цена 9750: `RANK` даёт 3, двойка пропущена, `DENSE_RANK` даёт 2. Уникальная цена 9600 получает 5, 5 и 3.

![рейтинг смартфонов](img/rank.png)

## Три самых дорогих

Номер строки удобно отфильтровать снаружи: оконную функцию нельзя поставить в `WHERE` того же запроса. В `CTE` каждой вложенной категории даётся `ROW_NUMBER` по цене, при равной цене порядок ломает `id`. Снаружи остаются строки с номером не больше 3. Категорий 11, в ответе 33 строки.

```sql
WITH ranked AS (
    SELECT
        c.name AS category,
        p.title AS name,
        p.price,
        ROW_NUMBER() OVER (
            PARTITION BY p.category_id
            ORDER BY p.price DESC, p.id
        ) AS rn
    FROM products AS p
    JOIN categories AS c ON c.id = p.category_id
    WHERE c.parent_id IS NOT NULL
)
SELECT category, name, price, rn
FROM ranked
WHERE rn <= 3
ORDER BY category, rn;
```

В «Женской одежде» два платья по 9850. Оба попали в тройку, третьим стало платье за 9700. Без `id` в порядке окна эти два платья могли бы поменяться местами от запуска к запуску.

![топ-3 в каждой категории](img/top3.png)

## Нарастающий итог
CTE — это временный именованный результат запроса, который существует только внутри одного SQL-запроса.

Сначала день и выручка за день. Потом `sum(...) OVER (ORDER BY day)` прибавляет выручку предыдущих дней к текущей. Рамки окна по умолчанию идут от начала раздела до текущей строки, поэтому итог растёт сверху вниз. Заказов хватает на 51 день, в отчёте первые 12, с 1 сентября 2025.

```sql
WITH daily AS (
    SELECT
        o.created_at::date AS day,
        sum(oi.quantity * oi.unit_price) AS day_revenue
    FROM orders AS o
    JOIN order_items AS oi ON oi.order_id = o.id
    GROUP BY o.created_at::date
)
SELECT
    day,
    day_revenue,
    sum(day_revenue) OVER (ORDER BY day) AS running_total
FROM daily
ORDER BY day
LIMIT 12;
```

1 сентября выручка 110900, она же и накопленная. 2 сентября к ней прибавляется 386450, накопленная становится 497350. К 12 сентября накопленная сумма 4168650.

![нарастающий итог по дням](img/running.png)

## Доля продавца в категории

`SUM(...) OVER (PARTITION BY category)` повторяет сумму категории на каждой строке продавца. Делить выручку магазина на эту сумму можно в той же строке. `GROUP BY` по категории такую строку продавца не сохранил бы.

В каждой из 11 категорий продают все 50 магазинов. Ниже восемь самых больших долей в «Смартфонах». Сумма категории у всех восьми одна и та же: 1690750.

```sql
WITH seller_cat AS (
    SELECT
        c.name AS category,
        s.name AS seller,
        sum(oi.quantity * oi.unit_price) AS revenue
    FROM order_items AS oi
    JOIN products AS p ON p.id = oi.product_id
    JOIN categories AS c ON c.id = p.category_id
    JOIN sellers AS s ON s.id = p.seller_id
    GROUP BY c.name, s.name
)
SELECT
    category,
    seller,
    revenue,
    sum(revenue) OVER (PARTITION BY category) AS category_revenue,
    round(100 * revenue / sum(revenue) OVER (PARTITION BY category), 2) AS share_pct
FROM seller_cat
WHERE category = 'Смартфоны'
ORDER BY revenue DESC
LIMIT 8;
```

«Магазин 7» продал смартфонов на 68600, это 4,06% выручки категории.

![доля продавца в категории](img/share.png)

## Соседние дни

`LAG` берёт значение предыдущей строки в порядке окна, `LEAD` — следующей. У первого дня предыдущего нет, поэтому `prev_day` и прирост пустые. Прирост — разность выручки дня и `LAG`.

OVER (ORDER BY day) — задаёт порядок
Без ORDER BY понятия «предыдущая/следующая» не существует — функции не знают, что с чем соседствует.

```sql
WITH daily AS (
    SELECT
        o.created_at::date AS day,
        sum(oi.quantity * oi.unit_price) AS day_revenue
    FROM orders AS o
    JOIN order_items AS oi ON oi.order_id = o.id
    GROUP BY o.created_at::date
)
SELECT
    day,
    day_revenue,
    lag(day_revenue) OVER (ORDER BY day) AS prev_day,
    lead(day_revenue) OVER (ORDER BY day) AS next_day,
    day_revenue - lag(day_revenue) OVER (ORDER BY day) AS growth
FROM daily
ORDER BY day
LIMIT 8;
```

2 сентября выручка выросла на 275550 относительно 1 сентября. 4 сентября она упала на 41450: прирост отрицательный. `next_day` у 1 сентября совпадает с `prev_day` у 2 сентября.

![сравнение с соседним днём](img/lag.png)

## Окно и GROUP BY

Одна и та же задача: самый дорогой товар вложенной категории.

Через `GROUP BY` агрегат отдаёт только категорию и максимум цены. Название товара в эту свёртку не входит, его приходится доставать вторым соединением: цена товара равна максимуму. Если максимум у двух товаров, соединение вернёт оба. Таких ничьих несколько, поэтому строк 18, а категорий 11.

```sql
SELECT
    c.name AS category,
    p.title AS name,
    p.price
FROM products AS p
JOIN categories AS c ON c.id = p.category_id
JOIN (
    SELECT category_id, max(price) AS max_price
    FROM products
    GROUP BY category_id
) AS top_price
    ON top_price.category_id = p.category_id
   AND top_price.max_price = p.price
WHERE c.parent_id IS NOT NULL
ORDER BY c.name, p.id;
```

![самый дорогой товар через GROUP BY](img/groupby.png)

Оконный вариант оставляет строку целиком. `ROW_NUMBER` нумерует товары категории, `WHERE rn = 1` берёт один, при равной цене решает меньший `id`. Название уже лежит в строке, второй запрос не нужен. В ответе ровно 11 строк.

```sql
WITH ranked AS (
    SELECT
        c.name AS category,
        p.title AS name,
        p.price,
        ROW_NUMBER() OVER (
            PARTITION BY p.category_id
            ORDER BY p.price DESC, p.id
        ) AS rn
    FROM products AS p
    JOIN categories AS c ON c.id = p.category_id
    WHERE c.parent_id IS NOT NULL
)
SELECT category, name, price
FROM ranked
WHERE rn = 1
ORDER BY category;
```

![самый дорогой товар через окно](img/window.png)

Окно здесь удобнее. Агрегат выбрасывает столбцы, которые не попали в `GROUP BY` или в функцию, и при ничьей размножает строки. Окно считает место и при этом оставляет название, цену и любой другой столбец той же строки.
