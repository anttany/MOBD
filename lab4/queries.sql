-- Лаба 4. Оконные функции по базе маркетплейса.
-- Скрипт только читает данные, повторный запуск ничего не меняет.

-- Рейтинг внутри категории. Одинаковая цена есть у части смартфонов.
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

-- Три самых дорогих товара в каждой вложенной категории.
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

-- Нарастающий итог выручки по дням. Фрагмент: первые 12 дней.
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

-- Доля продавца в выручке категории. Окно не схлопывает строки.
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

-- Выручка дня рядом с предыдущим и следующим днём.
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

-- Самый дорогой товар категории через GROUP BY.
-- Совпадение цены оставляет несколько строк, название достаётся вторым соединением.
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

-- Та же задача оконной функцией: одна строка на категорию, название уже в ней.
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
