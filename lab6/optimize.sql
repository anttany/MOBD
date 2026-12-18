-- Лаба 6. Индексы и планы выполнения.
-- Сначала снимаются планы без индексов, затем создаются индексы
-- и планы снимаются повторно. Скрипт можно запускать повторно.

-- Три запроса из лаб 3 и 4, которые часто выполняет площадка.
-- Выручка по товару, история заказов покупателя за месяц, каталог категории.
EXPLAIN ANALYZE
SELECT p.title, sum(oi.quantity * oi.unit_price) AS revenue
FROM order_items AS oi
JOIN products AS p ON p.id = oi.product_id
WHERE oi.product_id = 77
GROUP BY p.title;

EXPLAIN ANALYZE
SELECT id, status, created_at
FROM orders
WHERE user_id = 5 AND created_at >= now() - interval '30 days';

EXPLAIN ANALYZE
SELECT title, price
FROM products
WHERE category_id = 6 AND price < 30000
ORDER BY price;

CREATE INDEX IF NOT EXISTS idx_order_items_product ON order_items (product_id);
CREATE INDEX IF NOT EXISTS idx_orders_user_created ON orders (user_id, created_at);
CREATE INDEX IF NOT EXISTS idx_products_category_price ON products (category_id, price);
ANALYZE;

EXPLAIN ANALYZE
SELECT p.title, sum(oi.quantity * oi.unit_price) AS revenue
FROM order_items AS oi
JOIN products AS p ON p.id = oi.product_id
WHERE oi.product_id = 77
GROUP BY p.title;

EXPLAIN ANALYZE
SELECT id, status, created_at
FROM orders
WHERE user_id = 5 AND created_at >= now() - interval '30 days';

EXPLAIN ANALYZE
SELECT title, price
FROM products
WHERE category_id = 6 AND price < 30000
ORDER BY price;

-- Характеристики товара: B-tree по JSONB не работает, нужен GIN.
EXPLAIN ANALYZE
SELECT title, attributes->>'pages' AS pages
FROM products WHERE attributes @> '{"pages": 270, "year": 2000}';

CREATE INDEX IF NOT EXISTS idx_products_attributes ON products USING GIN (attributes);
ANALYZE products;

EXPLAIN ANALYZE
SELECT title, attributes->>'pages' AS pages
FROM products WHERE attributes @> '{"pages": 270, "year": 2000}';

-- Цена индексов: одна и та же вставка 100 000 позиций в таблицу без индексов
-- и в таблицу с двумя индексами.
CREATE TEMP TABLE insert_plain AS SELECT * FROM order_items WITH NO DATA;
CREATE TEMP TABLE insert_indexed AS SELECT * FROM order_items WITH NO DATA;
CREATE INDEX ON insert_indexed (product_id);
CREATE INDEX ON insert_indexed (order_id, product_id);

\timing on
INSERT INTO insert_plain
SELECT * FROM order_items ORDER BY order_id, product_id LIMIT 100000;
INSERT INTO insert_indexed
SELECT * FROM order_items ORDER BY order_id, product_id LIMIT 100000;
\timing off
