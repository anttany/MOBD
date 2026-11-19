-- Лаба 2. Выборка и фильтрация по базе маркетплейса.
-- Скрипт только читает данные. Повторный запуск ничего не меняет.
-- Категории электроники: 6 смартфоны, 7 ноутбуки, 8 аудио.

-- Сколько строк получилось после seed.sql.
SELECT 'addresses' AS table_name, count(*) AS rows FROM addresses
UNION ALL SELECT 'cart_items', count(*) FROM cart_items
UNION ALL SELECT 'carts', count(*) FROM carts
UNION ALL SELECT 'categories', count(*) FROM categories
UNION ALL SELECT 'deliveries', count(*) FROM deliveries
UNION ALL SELECT 'order_items', count(*) FROM order_items
UNION ALL SELECT 'orders', count(*) FROM orders
UNION ALL SELECT 'payments', count(*) FROM payments
UNION ALL SELECT 'products', count(*) FROM products
UNION ALL SELECT 'reviews', count(*) FROM reviews
UNION ALL SELECT 'sellers', count(*) FROM sellers
UNION ALL SELECT 'stock', count(*) FROM stock
UNION ALL SELECT 'users', count(*) FROM users
ORDER BY table_name;

-- DISTINCT по выбранным столбцам. id и название у товаров разные,
-- поэтому в выборке продавец, категория и признак показа.
SELECT count(*) AS product_rows
FROM products;

SELECT count(*) AS distinct_rows
FROM (
    SELECT DISTINCT seller_id, category_id, is_active
    FROM products
) AS combinations;

SELECT DISTINCT
    seller_id AS seller,
    category_id AS category,
    is_active AS on_sale
FROM products
ORDER BY seller, category, on_sale
LIMIT 12;

-- Скобки решают, к чему относится AND. Активный товар дешевле 1500
-- или активный товар дороже 8000 из электроники (категории 6, 7, 8).
SELECT count(*) AS matched
FROM products
WHERE is_active = TRUE
  AND (
        price < 1500
        OR (price > 8000 AND category_id IN (6, 7, 8))
      );

SELECT
    id AS product_id,
    title AS name,
    price,
    category_id AS category
FROM products
WHERE is_active = TRUE
  AND (
        price < 1500
        OR (price > 8000 AND category_id IN (6, 7, 8))
      )
ORDER BY price ASC, product_id ASC
LIMIT 8;

-- Правая ветка OR отдельно: дорогая электроника, которая тоже проходит фильтр.
SELECT
    id AS product_id,
    title AS name,
    price,
    category_id AS category
FROM products
WHERE is_active = TRUE
  AND price > 8000
  AND category_id IN (6, 7, 8)
ORDER BY price DESC, name ASC
LIMIT 8;

-- BETWEEN, IN и LIKE. Шаблон без первой буквы, потому что LIKE различает регистр.
SELECT
    id AS product_id,
    title AS name,
    price,
    category_id AS category
FROM products
WHERE price BETWEEN 1000 AND 2500
  AND category_id IN (6, 7, 8)
  AND title LIKE '%елефон%'
ORDER BY price, product_id;

-- Сравнение с NULL не бывает истиной. description = NULL не возвращает строки.
SELECT count(*) AS equal_null
FROM sellers
WHERE description = NULL;

SELECT
    id AS seller_id,
    name AS shop,
    COALESCE(description, 'нет описания') AS descr
FROM sellers
WHERE description IS NULL
ORDER BY seller_id;

-- Два ключа сортировки в разных направлениях.
-- Цена убывает. При одной цене название идёт по возрастанию.
SELECT
    title AS name,
    price,
    category_id AS category
FROM products
WHERE is_active
ORDER BY price DESC, title ASC
LIMIT 12;

-- Страница 1 и страница 2. Второй ключ id держит порядок, если цена совпала.
SELECT
    id AS product_id,
    title AS name,
    price
FROM products
ORDER BY price DESC, id ASC
LIMIT 10 OFFSET 0;

SELECT
    id AS product_id,
    title AS name,
    price
FROM products
ORDER BY price DESC, id ASC
LIMIT 10 OFFSET 10;
