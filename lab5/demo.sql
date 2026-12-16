-- Лаба 5. Проверка серверной логики: транзакции, функции и триггеры.
-- Перед запуском выполнить logic.sql.
-- Скрипт меняет данные: оставляет новые заказы и строки журнала цен.
-- Повторный запуск проходит снова, но списывает остатки ещё раз.
-- Числа в комментариях соответствуют базе после lab1/schema.sql и lab2/seed.sql.

-- 0. Что добавил в базу скрипт logic.sql.
SELECT 'таблица' AS kind, 'price_audit' AS name
UNION ALL
SELECT 'функция', proname
FROM pg_proc
WHERE proname IN ('place_order', 'seller_revenue', 'log_price_change', 'refresh_product_rating')
UNION ALL
SELECT 'триггер', tgname
FROM pg_trigger
WHERE NOT tgisinternal
ORDER BY kind, name;

-- 1. Заказ вручную. Заказ, позиция и списание остатка идут в одной транзакции.
SELECT quantity AS stock_before FROM stock WHERE product_id = 10;

BEGIN;
INSERT INTO orders (user_id)
VALUES (51)
RETURNING id AS order_id \gset
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 10, 2, 1150.00);
UPDATE stock SET quantity = quantity - 2 WHERE product_id = 10;
COMMIT;

SELECT o.id, o.user_id, oi.product_id, oi.quantity, oi.unit_price
FROM orders AS o
JOIN order_items AS oi ON oi.order_id = o.id
WHERE o.id = :order_id;
SELECT quantity AS stock_after FROM stock WHERE product_id = 10;

-- 1а. Тот же сценарий с намеренной ошибкой. Велосипедов на складе 28, заказано 40.
-- Списание нарушает check (quantity >= 0). После ошибки транзакция не выполняет
-- команды до ROLLBACK, все её изменения отменены.
SELECT count(*) AS orders_before FROM orders WHERE user_id = 51;
SELECT quantity AS stock_before FROM stock WHERE product_id = 10;

BEGIN;
INSERT INTO orders (user_id)
VALUES (51)
RETURNING id AS order_id \gset
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 10, 40, 1150.00);
UPDATE stock SET quantity = quantity - 40 WHERE product_id = 10;
ROLLBACK;

SELECT count(*) AS orders_after FROM orders WHERE user_id = 51;
SELECT count(*) AS items_left FROM order_items WHERE order_id = :order_id;
SELECT quantity AS stock_after FROM stock WHERE product_id = 10;

-- 1б. Точка сохранения. Откатывается только часть транзакции.
-- Наушников (товар 1) на складе 3, заказано 5: вторая позиция не проходит.
BEGIN;
INSERT INTO orders (user_id)
VALUES (52)
RETURNING id AS order_id \gset
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 11, 1, 1150.00);
UPDATE stock SET quantity = quantity - 1 WHERE product_id = 11;

SAVEPOINT second_item;
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 1, 5, 1000.00);
UPDATE stock SET quantity = quantity - 5 WHERE product_id = 1;
ROLLBACK TO SAVEPOINT second_item;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 12, 1, 1200.00);
UPDATE stock SET quantity = quantity - 1 WHERE product_id = 12;
COMMIT;

SELECT oi.product_id, oi.quantity, oi.unit_price
FROM order_items AS oi
WHERE oi.order_id = :order_id
ORDER BY oi.product_id;

-- 2. Функция place_order. Заказ пользователя 53 из двух позиций.
SELECT product_id, quantity AS stock_before
FROM stock
WHERE product_id IN (2, 3)
ORDER BY product_id;

SELECT place_order(
    53,
    '[{"product_id": 2, "quantity": 4}, {"product_id": 3, "quantity": 5}]'
) AS order_id \gset
SELECT :order_id AS created_order_id;

SELECT o.id, o.user_id, o.status, oi.product_id, oi.quantity, oi.unit_price
FROM orders AS o
JOIN order_items AS oi ON oi.order_id = o.id
WHERE o.id = :order_id
ORDER BY oi.product_id;

SELECT product_id, quantity AS stock_after
FROM stock
WHERE product_id IN (2, 3)
ORDER BY product_id;

-- 2а. Товара не хватает во второй позиции. Первая позиция корректна, но списание
-- по ней тоже откатывается: заказа нет, остаток наушников (товар 1) прежний.
SELECT count(*) AS orders_before FROM orders WHERE user_id = 54;
SELECT quantity AS stock_before FROM stock WHERE product_id = 1;

SELECT place_order(
    54,
    '[{"product_id": 1, "quantity": 2}, {"product_id": 4, "quantity": 100}]'
);

SELECT count(*) AS orders_after FROM orders WHERE user_id = 54;
SELECT quantity AS stock_after FROM stock WHERE product_id = 1;

-- 2б. Ошибка функции отменяет и предыдущие изменения той же транзакции.
SELECT quantity AS stock_before FROM stock WHERE product_id = 1;

BEGIN;
UPDATE stock SET quantity = 999 WHERE product_id = 1;
SELECT place_order(54, '[{"product_id": 4, "quantity": 100}]');
COMMIT;

SELECT quantity AS stock_after FROM stock WHERE product_id = 1;

-- 2в. Некорректный вход отклоняется до изменения данных.
-- Пустой список позиций.
SELECT place_order(54, '[]');
-- Количество ноль.
SELECT place_order(54, '[{"product_id": 4, "quantity": 0}]');
-- Товар повторяется: в заказе у него может быть только одна строка.
SELECT place_order(
    54,
    '[{"product_id": 4, "quantity": 1}, {"product_id": 4, "quantity": 2}]'
);
-- Пользователя нет.
SELECT place_order(99999, '[{"product_id": 4, "quantity": 1}]');
-- Товара нет.
SELECT place_order(54, '[{"product_id": 99999, "quantity": 1}]');
-- Товар снят с продажи.
SELECT place_order(54, '[{"product_id": 13, "quantity": 1}]');

-- 3. Функция seller_revenue. Выручка магазина 1 за сентябрь 2025.
SELECT seller_revenue(1, '2025-09-01', '2025-09-30') AS revenue;

-- Тот же расчёт обычным запросом.
SELECT sum(oi.quantity * oi.unit_price) AS revenue
FROM order_items AS oi
JOIN orders AS o ON o.id = oi.order_id
JOIN products AS p ON p.id = oi.product_id
WHERE p.seller_id = 1
  AND o.status <> 'cancelled'
  AND o.created_at >= DATE '2025-09-01'
  AND o.created_at < DATE '2025-09-30' + 1;

-- За период без продаж возвращается ноль, а не пустое значение.
SELECT seller_revenue(1, '2020-01-01', '2020-01-31') AS revenue;

-- Конец периода раньше начала и неизвестный продавец: исключение.
SELECT seller_revenue(1, '2025-09-30', '2025-09-01');
SELECT seller_revenue(99999, '2025-09-01', '2025-09-30');

-- 4. Триггер аудита цены. Журнал price_audit пуст, цена товара 11 равна 1150.
SELECT count(*) AS audit_before FROM price_audit;
SELECT id, title, price FROM products WHERE id = 11;

UPDATE products SET price = 1290.00 WHERE id = 11;
-- Цена не менялась, строки в журнале нет.
UPDATE products SET is_active = FALSE WHERE id = 11;
UPDATE products SET price = price WHERE id = 11;
-- Массовое изменение: по строке на каждый товар.
UPDATE products SET price = price * 1.1 WHERE id IN (12, 13);

SELECT id, product_id, old_price, new_price, changed_by
FROM price_audit
ORDER BY id;

-- 4а. Журнал живёт в той же транзакции, что и изменение цены.
SELECT count(*) AS audit_before FROM price_audit;

BEGIN;
UPDATE products SET price = 1.00 WHERE id = 11;
ROLLBACK;

SELECT count(*) AS audit_after FROM price_audit;
SELECT price FROM products WHERE id = 11;

-- 5. Триггер рейтинга. У товара 2 один отзыв с оценкой 4.
SELECT id, rating, reviews_count
FROM products
WHERE id = 2;

-- Пользователь 51 оставил отзыв с оценкой 2: среднее (4 + 2) / 2 = 3.
INSERT INTO reviews (user_id, product_id, score, comment)
VALUES (51, 2, 2, 'Быстро разряжаются');
SELECT id, rating, reviews_count
FROM products
WHERE id = 2;

-- Оценку исправили на 5: среднее (4 + 5) / 2 = 4.5.
UPDATE reviews SET score = 5 WHERE user_id = 51 AND product_id = 2;
SELECT id, rating, reviews_count
FROM products
WHERE id = 2;

-- Отзыв удалили: осталась одна оценка 4.
DELETE FROM reviews WHERE user_id = 51 AND product_id = 2;
SELECT id, rating, reviews_count
FROM products
WHERE id = 2;

-- 5а. Сверка с отзывами: поле rating совпадает со средним по reviews у всех товаров.
SELECT count(*) AS mismatches
FROM products AS p
LEFT JOIN (
    SELECT product_id, round(avg(score), 2) AS avg_score, count(*) AS cnt
    FROM reviews
    GROUP BY product_id
) AS r ON r.product_id = p.id
WHERE p.rating IS DISTINCT FROM r.avg_score
   OR p.reviews_count <> COALESCE(r.cnt, 0);

-- Карточка товара читает готовые поля. У товара без отзывов rating пустой.
SELECT id, title, rating, reviews_count
FROM products
WHERE id IN (1, 2, 3, 4)
ORDER BY id;
