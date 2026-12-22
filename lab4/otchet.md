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

## Задание 6. Окно и GROUP BY

Беру задачу из задания 2: три самых дорогих товара в каждой вложенной категории. Решаю её обычной группировкой и оконной функцией. Полный текст обоих запросов в `queries.sql`, на скринах первые 12 строк результата и общее число строк.

Способ 1, группировка. Товар соединяется сам с собой по категории: к каждому товару прикрепляются все товары его категории, которые не дешевле, а при равной цене имеют меньший `id`. `GROUP BY` собирает каждую такую группу, `HAVING count(*) <= 3` оставляет товары, у которых вместе с ними не больше трёх таких. Значит, товар входит в тройку самых дорогих.

```sql
SELECT c.name AS category, p.title AS name, p.price
FROM products AS p
JOIN categories AS c ON c.id = p.category_id
JOIN products AS stronger
    ON stronger.category_id = p.category_id
   AND (stronger.price, -stronger.id) >= (p.price, -p.id)
WHERE c.parent_id IS NOT NULL
GROUP BY c.name, p.id, p.title, p.price
HAVING count(*) <= 3
ORDER BY category, p.price DESC, p.id;
```

![три самых дорогих товара через группировку](img/groupby.png)

Способ 2, оконная функция. `ROW_NUMBER()` нумерует товары внутри категории по убыванию цены, внешний запрос оставляет номер не больше 3.

```sql
WITH ranked AS (
    SELECT c.name AS category, p.title AS name, p.price,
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
WHERE rn <= 3
ORDER BY category, rn;
```

![три самых дорогих товара через окно](img/window.png)

Результат одинаковый: по три товара на категорию, всего 33 строки, 11 категорий. Первые строки совпадают: у аудио наушники 1058, 519 и 1047, у велосипедов велосипед 527, 1055 и 516.

Почему оконная удобнее:

- Место товара считается одной функцией `ROW_NUMBER`, и его видно в выдаче: столбец `rn` сразу говорит «первый», «второй», «третий». В группировке номера нет, она отвечает только «в тройке или нет».
- В группировке для каждой категории получается произведение товаров: каждый товар соединяется с каждым дороже него. Чтобы правило ничьей совпало с `ROW_NUMBER`, пришлось сравнивать пары `(price, -id)`. В окне это одна сортировка `ORDER BY p.price DESC, p.id`.
- Окно не убирает строки: в результат попадают любые столбцы товара. В группировке каждый столбец, который не агрегат, приходится писать в `GROUP BY`.
- Если понадобится топ-5 или топ-10, в окне меняется одно число. В группировке условие тоже одно число, но соединение растёт вместе с таблицей товаров.

Тот же приём `ROW_NUMBER` и фильтр по номеру использован в задании 2.
