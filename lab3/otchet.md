# Лабораторная работа 3

Многотабличные запросы и аналитические представления

Выполнил: Самир Альхну

База та же, маркетплейс из первых двух работ. PostgreSQL 18.7, база `marketplace`. Запросы и представления — в `queries.sql`. Скрипт можно запускать повторно: в начале представления удаляются и создаются заново, остальные команды только читают данные.

## Три таблицы

Товар, категория и продавец лежат в разных таблицах. `JOIN` оставляет строку только когда условие в `ON` истинно: внешний ключ товара равен первичному ключу категории и продавца. У каждого товара оба ключа заполнены, поэтому внутреннее соединение ничего из товаров не теряет.

```sql
SELECT
    p.title AS name,
    c.name AS category,
    s.name AS seller,
    p.price
FROM products AS p
JOIN categories AS c ON c.id = p.category_id
JOIN sellers AS s ON s.id = p.seller_id
ORDER BY p.id
LIMIT 12;
```

«Ноутбук 1» стоит в категории «Ноутбуки» и продаётся в «Магазине 2». Ниже первые 12 товаров.

![товар, категория и продавец](img/join.png)

## Строки без пары

`LEFT JOIN` сохраняет все товары. Если отзыва нет, столбцы отзыва пустые. `WHERE r.id IS NULL` оставляет только такие строки. Внутреннее соединение эти товары просто выкинуло бы, и вопрос «у кого нет отзыва» было бы не задать.

Отзыва нет у 400 товаров из 1200.

```sql
SELECT count(*) AS without_reviews
FROM products AS p
LEFT JOIN reviews AS r ON r.product_id = p.id
WHERE r.id IS NULL;

SELECT
    p.id AS product_id,
    p.title AS name,
    r.id AS review_id
FROM products AS p
LEFT JOIN reviews AS r ON r.product_id = p.id
WHERE r.id IS NULL
ORDER BY p.id
LIMIT 8;
```

![товары без отзывов](img/left.png)

## Группировка

`GROUP BY` собирает строки категории в одну. `count(p.id)` считает товары и пропускает `NULL`, поэтому у корневой категории получается 0: товары лежат во вложенных, а не в корне. `count(*)` здесь посчитал бы саму пустую пару и дал бы 1. `avg` по пустой группе тоже пустой. Средняя цена вложенных категорий около 5000–5150.

```sql
SELECT
    c.name AS category,
    count(p.id) AS products_count,
    round(avg(p.price), 2) AS avg_price
FROM categories AS c
LEFT JOIN products AS p ON p.category_id = c.id
GROUP BY c.id, c.name
ORDER BY c.id;
```

![количество и средняя цена по категориям](img/group.png)

## HAVING

`WHERE` отбрасывает строки до группировки. `HAVING` смотрит уже на результат агрегата. Выручка продавца — сумма `quantity * unit_price` по позициям его товаров. У всех 50 магазинов она лежит примерно от 348 до 385 тысяч. Порог 378000 оставляет пятерых.

```sql
SELECT
    s.name AS seller,
    sum(oi.quantity * oi.unit_price) AS revenue
FROM sellers AS s
JOIN products AS p ON p.seller_id = s.id
JOIN order_items AS oi ON oi.product_id = p.id
GROUP BY s.id, s.name
HAVING sum(oi.quantity * oi.unit_price) > 378000
ORDER BY revenue DESC;
```

![продавцы с выручкой выше 378000](img/having.png)

## Скалярный подзапрос

Подзапрос в скобках возвращает одно число, среднюю цену по всей таблице: 5086.50. Внешний запрос сравнивает с ним цену каждой строки. От средней цены подзапрос не зависит, база считает его один раз.

```sql
SELECT round(avg(price), 2) AS avg_price
FROM products;

SELECT
    p.title AS name,
    p.price
FROM products AS p
WHERE p.price > (SELECT avg(price) FROM products)
ORDER BY p.price, p.id
LIMIT 8;
```

Первые товары дороже средней начинаются с 5100.

![товары дороже средней цены](img/scalar.png)

## Подзапрос в IN

`IN` проверяет, есть ли пользователь среди тех, кто поставил оценку 5. Внутренний запрос не ссылается на внешний и тоже считается один раз. Таких пользователей 70, ниже первые восемь.

```sql
SELECT count(*) AS users_with_five
FROM users AS u
WHERE u.id IN (
    SELECT r.user_id
    FROM reviews AS r
    WHERE r.score = 5
);

SELECT
    u.id AS user_id,
    u.full_name
FROM users AS u
WHERE u.id IN (
    SELECT r.user_id
    FROM reviews AS r
    WHERE r.score = 5
)
ORDER BY u.id
LIMIT 8;
```

![пользователи с оценкой 5](img/inq.png)

## EXISTS

`NOT EXISTS` истинен, если для этого товара внутренний запрос не нашёл ни одной строки. Условие `r.product_id = p.id` берёт `p` из внешнего запроса, поэтому подзапрос коррелированный: логически он выполняется заново для каждого товара. Тот же ответ, что у `LEFT JOIN`: 400 товаров без отзыва.

```sql
SELECT count(*) AS without_reviews
FROM products AS p
WHERE NOT EXISTS (
    SELECT 1
    FROM reviews AS r
    WHERE r.product_id = p.id
);

SELECT
    p.id AS product_id,
    p.title AS name
FROM products AS p
WHERE NOT EXISTS (
    SELECT 1
    FROM reviews AS r
    WHERE r.product_id = p.id
)
ORDER BY p.id
LIMIT 8;
```

![те же товары через EXISTS](img/existsq.png)

## CTE

`WITH` даёт имя промежуточному результату. Сначала `revenue` — выручка каждого продавца. Потом `totals` — сумма этих выручек. Основной запрос делит одно на другое и получает долю в процентах. У лидера, «Магазина 1», 384800 и 2.10% : продавцов 50, доли близки.

```sql
WITH revenue AS (
    SELECT
        p.seller_id,
        sum(oi.quantity * oi.unit_price) AS revenue
    FROM products AS p
    JOIN order_items AS oi ON oi.product_id = p.id
    GROUP BY p.seller_id
),
totals AS (
    SELECT sum(revenue) AS total
    FROM revenue
)
SELECT
    s.name AS seller,
    r.revenue,
    round(100 * r.revenue / t.total, 2) AS share_pct
FROM revenue AS r
JOIN sellers AS s ON s.id = r.seller_id
CROSS JOIN totals AS t
ORDER BY r.revenue DESC
LIMIT 8;
```

![выручка и доля продавца](img/cte.png)

## Дерево категорий

Обычный `JOIN` видит только родителя и ребёнка. Рекурсивный `WITH` ходит дальше. Первая часть берёт корни, у них `parent_id` пустой и глубина 0. Вторая часть присоединяет категории, чей родитель уже есть в `tree`, и увеличивает глубину. `UNION ALL` складывает оба шага, пока новые строки не кончатся.

```sql
WITH RECURSIVE tree AS (
    SELECT
        id,
        name,
        0 AS depth,
        name AS path
    FROM categories
    WHERE parent_id IS NULL
    UNION ALL
    SELECT
        c.id,
        c.name,
        t.depth + 1,
        t.path || ' / ' || c.name
    FROM categories AS c
    JOIN tree AS t ON t.id = c.parent_id
)
SELECT depth, name AS category, path
FROM tree
ORDER BY path;
```

Пять корней и по две или три вложенные категории. Путь «Электроника / Смартфоны» собран по дороге вниз.

![обход дерева категорий](img/tree.png)

## Представления

`CREATE OR REPLACE VIEW` сохраняет запрос под именем. Обычное представление строки не хранит: при `SELECT` из него запрос выполняется заново и видит текущие данные. Здесь два отчёта. `category_stats` — число товаров и средняя цена по категории. `seller_revenue` — выручка магазина, для магазина без продаж `coalesce` ставит 0.

```sql
CREATE OR REPLACE VIEW category_stats AS
SELECT
    c.id AS category_id,
    c.name AS category,
    count(p.id) AS products_count,
    round(avg(p.price), 2) AS avg_price
FROM categories AS c
LEFT JOIN products AS p ON p.category_id = c.id
GROUP BY c.id, c.name;

CREATE OR REPLACE VIEW seller_revenue AS
SELECT
    s.id AS seller_id,
    s.name AS seller,
    coalesce(sum(oi.quantity * oi.unit_price), 0) AS revenue
FROM sellers AS s
LEFT JOIN products AS p ON p.seller_id = s.id
LEFT JOIN order_items AS oi ON oi.product_id = p.id
GROUP BY s.id, s.name;
```

![создание представлений](img/views.png)

Дальше к ним обращаются как к таблицам. Сводка по категориям совпадает с запросом группировки выше. В выручке сверху те же магазины, что и в `HAVING`.

```sql
SELECT category, products_count, avg_price
FROM category_stats
ORDER BY category_id;
```

![обращение к category_stats](img/view_cat.png)

```sql
SELECT seller, revenue
FROM seller_revenue
ORDER BY revenue DESC
LIMIT 8;
```

![обращение к seller_revenue](img/view_rev.png)
