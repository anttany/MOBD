-- Лаба 5. Серверная логика базы маркетплейса: журнал цен, функции и триггеры.
-- Скрипт можно запускать повторно: таблица и столбцы создаются, только если их ещё нет,
-- функции и триггеры пересоздаются.
-- Перед первым запуском нужны схема и данные: lab1/schema.sql и lab2/seed.sql.

SET client_min_messages TO WARNING;

-- Журнал изменения цен. Строки добавляет только триггер trg_products_price_audit.
-- Товар с историей цен удалить нельзя: журнал не должен пропадать вместе с карточкой.
CREATE TABLE IF NOT EXISTS price_audit (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id BIGINT NOT NULL REFERENCES products (id) ON UPDATE CASCADE ON DELETE RESTRICT,
    old_price NUMERIC(12, 2) NOT NULL,
    new_price NUMERIC(12, 2) NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    changed_by TEXT NOT NULL DEFAULT current_user
);

-- Средняя оценка и число отзывов. Это копия данных из reviews,
-- её поддерживает триггер trg_reviews_refresh_rating.
ALTER TABLE products ADD COLUMN IF NOT EXISTS rating NUMERIC(3, 2);
ALTER TABLE products ADD COLUMN IF NOT EXISTS reviews_count INTEGER NOT NULL DEFAULT 0;

-- Заполнение по отзывам, которые уже есть в базе.
UPDATE products AS p
SET
    rating = r.avg_score,
    reviews_count = r.cnt
FROM (
    SELECT
        product_id,
        round(avg(score), 2) AS avg_score,
        count(*) AS cnt
    FROM reviews
    GROUP BY product_id
) AS r
WHERE r.product_id = p.id;

-- Оформление заказа одной командой. Позиции приходят массивом JSON:
-- SELECT place_order(53, '[{"product_id": 2, "quantity": 4}]');
-- Функция создаёт заказ и его позиции и списывает остаток. При нехватке товара
-- или ошибке во входных данных возбуждается исключение. Исключение прерывает функцию,
-- СУБД откатывает все её изменения, частичного заказа не остаётся.
CREATE OR REPLACE FUNCTION place_order(p_user_id BIGINT, p_items JSONB)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_id BIGINT;
    v_in_stock INTEGER;
    v_item     RECORD;
BEGIN
    IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR p_items = '[]'::jsonb THEN
        RAISE EXCEPTION 'В заказе должна быть хотя бы одна позиция';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_to_recordset(p_items) AS it (product_id BIGINT, quantity INTEGER)
        WHERE it.product_id IS NULL OR it.quantity IS NULL OR it.quantity <= 0
    ) THEN
        RAISE EXCEPTION 'В каждой позиции нужны товар и положительное количество';
    END IF;

    IF (
        SELECT count(DISTINCT it.product_id)
        FROM jsonb_to_recordset(p_items) AS it (product_id BIGINT, quantity INTEGER)
    ) <> jsonb_array_length(p_items) THEN
        RAISE EXCEPTION 'Товар можно добавить в заказ только один раз';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM users WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'Пользователь % не найден', p_user_id;
    END IF;

    -- Остаток каждого товара блокируется командой FOR UPDATE до конца транзакции.
    -- Параллельный заказ того же товара ждёт снятия блокировки и увидит новый остаток.
    -- Товары обходятся в порядке возрастания id, поэтому два заказа не заблокируют
    -- друг друга. Цена и остаток проверяются после блокировки.
    FOR v_item IN
        SELECT it.product_id, it.quantity
        FROM jsonb_to_recordset(p_items) AS it (product_id BIGINT, quantity INTEGER)
        ORDER BY it.product_id
    LOOP
        IF NOT EXISTS (
            SELECT 1 FROM products WHERE id = v_item.product_id AND is_active
        ) THEN
            RAISE EXCEPTION 'Товар % не найден или снят с продажи', v_item.product_id;
        END IF;

        SELECT quantity INTO v_in_stock
        FROM stock
        WHERE product_id = v_item.product_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Нет складской записи по товару %', v_item.product_id;
        END IF;

        IF v_in_stock < v_item.quantity THEN
            RAISE EXCEPTION 'Недостаточно товара %: в наличии %, заказано %',
                v_item.product_id, v_in_stock, v_item.quantity;
        END IF;
    END LOOP;

    -- Проверки пройдены. В позицию записывается цена товара на момент покупки.
    INSERT INTO orders (user_id)
    VALUES (p_user_id)
    RETURNING id INTO v_order_id;

    INSERT INTO order_items (order_id, product_id, quantity, unit_price)
    SELECT v_order_id, it.product_id, it.quantity, p.price
    FROM jsonb_to_recordset(p_items) AS it (product_id BIGINT, quantity INTEGER)
    JOIN products AS p ON p.id = it.product_id;

    UPDATE stock AS s
    SET quantity = s.quantity - it.quantity
    FROM jsonb_to_recordset(p_items) AS it (product_id BIGINT, quantity INTEGER)
    WHERE s.product_id = it.product_id;

    RETURN v_order_id;
END;
$$;

-- Выручка продавца за период. Отменённые заказы в выручку не входят.
-- SELECT seller_revenue(1, '2025-09-01', '2025-09-30');
-- STABLE: функция только читает данные и ничего не меняет.
CREATE OR REPLACE FUNCTION seller_revenue(p_seller_id BIGINT, p_from DATE, p_to DATE)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_revenue NUMERIC(12, 2);
BEGIN
    IF p_from IS NULL OR p_to IS NULL OR p_from > p_to THEN
        RAISE EXCEPTION 'Неверный период: с % по %', p_from, p_to;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM sellers WHERE id = p_seller_id) THEN
        RAISE EXCEPTION 'Продавец % не найден', p_seller_id;
    END IF;

    -- Верхняя граница не включается: в период попадает весь последний день,
    -- с 00:00:00 до 23:59:59. Границы сравниваются со столбцом напрямую, без
    -- функции created_at::date, поэтому по created_at можно было бы искать индексом.
    SELECT COALESCE(sum(oi.quantity * oi.unit_price), 0)
    INTO v_revenue
    FROM order_items AS oi
    JOIN orders AS o ON o.id = oi.order_id
    JOIN products AS p ON p.id = oi.product_id
    WHERE p.seller_id = p_seller_id
      AND o.status <> 'cancelled'
      AND o.created_at >= p_from
      AND o.created_at < p_to + 1;

    RETURN v_revenue;
END;
$$;

-- Аудит цены. Триггер AFTER UPDATE заносит в журнал старую и новую цену товара.
CREATE OR REPLACE FUNCTION log_price_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO price_audit (product_id, old_price, new_price)
    VALUES (NEW.id, OLD.price, NEW.price);
    RETURN NULL;
END;
$$;

-- WHEN отсекает обновления, в которых столбец price меняли на то же значение.
DROP TRIGGER IF EXISTS trg_products_price_audit ON products;

CREATE TRIGGER trg_products_price_audit
AFTER UPDATE OF price ON products
FOR EACH ROW
WHEN (OLD.price IS DISTINCT FROM NEW.price)
EXECUTE FUNCTION log_price_change();

-- Пересчёт рейтинга товара по его отзывам. Вызывается после вставки, изменения
-- и удаления отзыва. Триггер AFTER, поэтому новая строка отзыва уже видна запросу.
CREATE OR REPLACE FUNCTION refresh_product_rating()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_ids        BIGINT[];
    v_product_id BIGINT;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_ids := ARRAY[NEW.product_id];
    ELSIF TG_OP = 'DELETE' THEN
        v_ids := ARRAY[OLD.product_id];
    ELSE
        -- Если отзыв перенесли на другой товар, пересчитать нужно оба товара.
        v_ids := ARRAY[OLD.product_id, NEW.product_id];
    END IF;

    FOR v_product_id IN
        SELECT DISTINCT unnest(v_ids)
    LOOP
        UPDATE products AS p
        SET
            rating = r.avg_score,
            reviews_count = r.cnt
        FROM (
            SELECT round(avg(score), 2) AS avg_score, count(*) AS cnt
            FROM reviews
            WHERE product_id = v_product_id
        ) AS r
        WHERE p.id = v_product_id;
    END LOOP;

    RETURN NULL;
END;
$$;

-- UPDATE OF: отзыв меняется и тогда, когда рейтинг пересчитывать не нужно
-- (правка комментария). Триггер срабатывает только при смене товара или оценки.
DROP TRIGGER IF EXISTS trg_reviews_refresh_rating ON reviews;

CREATE TRIGGER trg_reviews_refresh_rating
AFTER INSERT OR UPDATE OF product_id, score OR DELETE ON reviews
FOR EACH ROW
EXECUTE FUNCTION refresh_product_rating();
