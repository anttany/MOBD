-- Лаба 6. Добавляю 100 000 заказов и по 2 позиции в каждый.
-- Повторный запуск ничего не добавляет.

INSERT INTO orders (user_id, status, created_at)
SELECT
    1 + (g % 50),
    (ARRAY['delivered', 'shipped', 'paid'])[1 + g % 3],
    now() - (g || ' minutes')::interval
FROM generate_series(1, 100000) AS g
WHERE (SELECT count(*) FROM order_items) < 100000;

-- По две позиции на заказ: товары с номерами g и g + 600.
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT o.id, p.id, 1 + (o.id % 3), p.price
FROM orders AS o
CROSS JOIN LATERAL (
    VALUES (1 + (o.id % 600)), (601 + (o.id % 600))
) AS v(pid)
JOIN products AS p ON p.id = v.pid
WHERE NOT EXISTS (
    SELECT 1 FROM order_items AS oi WHERE oi.order_id = o.id
)
  AND (SELECT count(*) FROM order_items) < 300000;

ANALYZE orders;
ANALYZE order_items;

SELECT 'orders' AS table_name, count(*) FROM orders
UNION ALL
SELECT 'order_items', count(*) FROM order_items;
