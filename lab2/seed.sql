-- Лаба 2. Тестовые данные для схемы маркетплейса из лабы 1.
-- Повторный запуск очищает таблицы и заполняет их заново.
-- Перед первым запуском нужна схема: psql -d marketplace -f lab1/schema.sql

SET client_min_messages TO WARNING;

TRUNCATE TABLE
    deliveries,
    payments,
    reviews,
    order_items,
    orders,
    cart_items,
    carts,
    stock,
    products,
    categories,
    sellers,
    addresses,
    users
RESTART IDENTITY CASCADE;

INSERT INTO users (full_name, email, phone)
SELECT
    'Пользователь ' || g,
    'user' || g || '@marketplace.test',
    CASE
        WHEN g % 7 = 0 THEN NULL
        ELSE '+79' || lpad(g::text, 9, '0')
    END
FROM generate_series(1, 400) AS g;

INSERT INTO categories (name)
VALUES
    ('Электроника'),
    ('Книги'),
    ('Одежда'),
    ('Дом и сад'),
    ('Спорт');

-- ord фиксирует порядок вставки: id категорий не прыгают между запусками.
INSERT INTO categories (parent_id, name)
SELECT parent.id, child.name
FROM (
    VALUES
        (1, 'Электроника', 'Смартфоны'),
        (2, 'Электроника', 'Ноутбуки'),
        (3, 'Электроника', 'Аудио'),
        (4, 'Книги', 'Художественная литература'),
        (5, 'Книги', 'Учебники'),
        (6, 'Одежда', 'Мужская одежда'),
        (7, 'Одежда', 'Женская одежда'),
        (8, 'Дом и сад', 'Кухня'),
        (9, 'Дом и сад', 'Мебель'),
        (10, 'Спорт', 'Тренажёры'),
        (11, 'Спорт', 'Велосипеды')
) AS child(ord, parent_name, name)
JOIN categories AS parent ON parent.name = child.parent_name
ORDER BY child.ord;

-- Первые 50 пользователей открывают магазин. У каждого четвёртого описание не заполнено.
INSERT INTO sellers (owner_id, name, description)
SELECT
    u.id,
    'Магазин ' || u.id,
    CASE
        WHEN u.id % 4 = 0 THEN NULL
        ELSE 'Товары пользователя ' || u.full_name
    END
FROM users AS u
WHERE u.id <= 50;

-- Название берётся из категории, чтобы «телефон» не оказывался среди велосипедов.
-- Цена с шагом 50: у разных товаров она совпадает, это видно во второй сортировке.
INSERT INTO products (seller_id, category_id, title, price, is_active)
SELECT
    1 + (g % 50),
    leaf.id,
    leaf.word || ' ' || g,
    (1000 + ((g * 17) % 9000) / 50 * 50)::numeric(12, 2),
    g % 13 <> 0
FROM generate_series(1, 1200) AS g
JOIN LATERAL (
    SELECT
        c.id,
        CASE c.name
            WHEN 'Смартфоны' THEN 'телефон'
            WHEN 'Ноутбуки' THEN 'ноутбук'
            WHEN 'Аудио' THEN 'наушники'
            WHEN 'Художественная литература' THEN 'роман'
            WHEN 'Учебники' THEN 'учебник'
            WHEN 'Мужская одежда' THEN 'футболка'
            WHEN 'Женская одежда' THEN 'платье'
            WHEN 'Кухня' THEN 'кастрюля'
            WHEN 'Мебель' THEN 'стул'
            WHEN 'Тренажёры' THEN 'гантели'
            WHEN 'Велосипеды' THEN 'велосипед'
        END AS word
    FROM categories AS c
    WHERE c.parent_id IS NOT NULL
    ORDER BY c.id
    OFFSET (g % 11)
    LIMIT 1
) AS leaf ON TRUE;

INSERT INTO stock (product_id, quantity)
SELECT id, (id * 3) % 40
FROM products;

-- Покупатели — пользователи без собственного магазина. У части адресов квартира не указана.
INSERT INTO addresses (user_id, city, street, building, apartment, is_default)
SELECT
    u.id,
    (ARRAY['Москва', 'Казань', 'Новосибирск', 'Екатеринбург', 'Самара'])[1 + (u.id % 5)],
    'ул. Примерная',
    (1 + (u.id % 120))::text,
    CASE
        WHEN u.id % 5 = 0 THEN NULL
        ELSE (1 + (u.id % 80))::text
    END,
    TRUE
FROM users AS u
WHERE u.id > 50;

INSERT INTO carts (user_id)
SELECT id
FROM users
WHERE id BETWEEN 51 AND 250;

INSERT INTO cart_items (cart_id, product_id, quantity)
SELECT c.id, 1 + ((c.user_id * 3) % 1200), 1
FROM carts AS c;

INSERT INTO cart_items (cart_id, product_id, quantity)
SELECT c.id, 1 + ((c.user_id * 5 + 9) % 1200), 2
FROM carts AS c
WHERE 1 + ((c.user_id * 5 + 9) % 1200) <> 1 + ((c.user_id * 3) % 1200);

INSERT INTO orders (user_id, status, created_at)
SELECT
    51 + ((g - 1) % 350),
    (ARRAY['new', 'paid', 'shipped', 'delivered', 'cancelled'])[1 + (g % 5)],
    TIMESTAMPTZ '2025-09-01 10:00:00+03' + (g * INTERVAL '1 hour')
FROM generate_series(1, 1200) AS g;

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT o.id, p.id, 1 + (o.id % 3), p.price
FROM orders AS o
JOIN products AS p ON p.id = 1 + ((o.id * 7) % 1200);

INSERT INTO order_items (order_id, product_id, quantity, unit_price)
SELECT o.id, p.id, 1, p.price
FROM orders AS o
JOIN products AS p ON p.id = 1 + ((o.id * 13 + 5) % 1200)
WHERE NOT EXISTS (
    SELECT 1
    FROM order_items AS existing
    WHERE existing.order_id = o.id
      AND existing.product_id = p.id
);

INSERT INTO payments (order_id, amount, status, paid_at)
SELECT
    o.id,
    totals.amount,
    CASE
        WHEN o.status = 'cancelled' THEN 'refunded'
        WHEN o.status = 'new' THEN 'pending'
        ELSE 'paid'
    END,
    CASE
        WHEN o.status = 'new' THEN NULL
        ELSE o.created_at
    END
FROM orders AS o
JOIN (
    SELECT order_id, sum(quantity * unit_price) AS amount
    FROM order_items
    GROUP BY order_id
) AS totals ON totals.order_id = o.id;

INSERT INTO reviews (user_id, product_id, score, comment)
SELECT
    51 + ((g - 1) % 350),
    1 + ((g * 17) % 1200),
    (1 + (g % 5))::smallint,
    CASE
        WHEN g % 6 = 0 THEN NULL
        ELSE 'Комментарий ' || g
    END
FROM generate_series(1, 800) AS g
ON CONFLICT (user_id, product_id) DO NOTHING;

INSERT INTO deliveries (order_id, address_id, status, tracking_code)
SELECT
    o.id,
    a.id,
    CASE o.status
        WHEN 'shipped' THEN 'shipped'
        WHEN 'delivered' THEN 'delivered'
        WHEN 'cancelled' THEN 'cancelled'
        ELSE 'pending'
    END,
    CASE
        WHEN o.status IN ('shipped', 'delivered') THEN 'TRK' || lpad(o.id::text, 8, '0')
        ELSE NULL
    END
FROM orders AS o
JOIN addresses AS a ON a.user_id = o.user_id AND a.is_default;
