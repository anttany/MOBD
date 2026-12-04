-- Лаба 3. Соединения, сводки и представления по базе маркетплейса.
-- Запросы читают данные. Представления в конце создаются заново при каждом запуске.
-- Категории: 6 смартфоны, 7 ноутбуки, 8 аудио.

SET client_min_messages TO WARNING;

DROP VIEW IF EXISTS seller_revenue;
DROP VIEW IF EXISTS category_stats;

-- Товар, его категория и продавец.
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

-- Товары, у которых нет ни одного отзыва. Справа review_id пустой.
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

-- По каждой категории: сколько товаров и средняя цена.
-- count(p.id) не считает пустую пару у корневой категории.
SELECT
    c.name AS category,
    count(p.id) AS products_count,
    round(avg(p.price), 2) AS avg_price
FROM categories AS c
LEFT JOIN products AS p ON p.category_id = c.id
GROUP BY c.id, c.name
ORDER BY c.id;

-- Выручка продавца считается по позициям заказов.
-- HAVING оставляет группы после суммирования. Порог выше основной массы.
SELECT
    s.name AS seller,
    sum(oi.quantity * oi.unit_price) AS revenue
FROM sellers AS s
JOIN products AS p ON p.seller_id = s.id
JOIN order_items AS oi ON oi.product_id = p.id
GROUP BY s.id, s.name
HAVING sum(oi.quantity * oi.unit_price) > 378000
ORDER BY revenue DESC;

-- Скалярный подзапрос: одна средняя цена на всю таблицу.
SELECT round(avg(price), 2) AS avg_price
FROM products;

SELECT
    p.title AS name,
    p.price
FROM products AS p
WHERE p.price > (SELECT avg(price) FROM products)
ORDER BY p.price, p.id
LIMIT 8;

-- Подзапрос в IN. Он не зависит от внешней строки и считается один раз.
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

-- Коррелированный EXISTS: для каждого товара свой поиск отзыва.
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

-- CTE: сначала выручка продавца, потом её доля от общей суммы.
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

-- Рекурсивный обход дерева категорий от корней вниз.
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

SELECT
    category,
    products_count,
    avg_price
FROM category_stats
ORDER BY category_id;

SELECT
    seller,
    revenue
FROM seller_revenue
ORDER BY revenue DESC
LIMIT 8;
