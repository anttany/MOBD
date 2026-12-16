# Лабораторная работа 5

Транзакции, целостность данных и серверная логика

Выполнил: Самир Альхну

База та же, маркетплейс из первых работ. PostgreSQL 18.7, база `marketplace`. Файл `logic.sql` создаёт журнал цен, две функции и два триггера, его можно запускать повторно. Файл `demo.sql` всё это проверяет: транзакции, вызовы функций, срабатывание триггеров. Он меняет данные, числа ниже соответствуют базе после `lab1/schema.sql` и `lab2/seed.sql`.

Что появилось в базе после `logic.sql`:

![объекты в базе](img/objects.png)

## Транзакция с COMMIT

Заказ — это три изменения: запись заказа, позиция и списание остатка. Между `BEGIN` и `COMMIT` они выполняются как одно целое. `\gset` сохраняет номер нового заказа в переменную psql, чтобы не писать его руками.

```sql
BEGIN;
INSERT INTO orders (user_id)
VALUES (51)
RETURNING id AS order_id \gset
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 10, 2, 1150.00);
UPDATE stock SET quantity = quantity - 2 WHERE product_id = 10;
COMMIT;
```

После `COMMIT` заказ 1201 на месте, остаток велосипеда 10 уменьшился с 30 до 28.

![транзакция с COMMIT](img/commit.png)

## Транзакция с ROLLBACK

Тот же сценарий, но заказано 40 велосипедов при остатке 28. Списание нарушает ограничение `check (quantity >= 0)`. После ошибки транзакция переходит в состояние aborted: команды в ней больше не выполняются, остаётся сделать `ROLLBACK`. Заказ и позиция, вставленные до ошибки, исчезли. У пользователя 51 как было 5 заказов, так и осталось, у заказа 1202 позиций нет, остаток прежний.

Номер 1202 при этом пропущен. Последовательность не откатывается вместе с транзакцией, следующий заказ получил номер 1203.

![транзакция с ROLLBACK](img/rollback.png)

## Точка сохранения

`SAVEPOINT` делит транзакцию на части. Вторая позиция (5 наушников при остатке 3) не прошла, и `ROLLBACK TO SAVEPOINT` отменил только её. Сам заказ и первая позиция остались, транзакция зафиксирована.

```sql
SAVEPOINT second_item;
INSERT INTO order_items (order_id, product_id, quantity, unit_price)
VALUES (:order_id, 1, 5, 1000.00);
UPDATE stock SET quantity = quantity - 5 WHERE product_id = 1;
ROLLBACK TO SAVEPOINT second_item;
```

![точка сохранения](img/savepoint.png)

## Функция place_order

`place_order(p_user_id, p_items)` принимает покупателя и позиции массивом JSON, создаёт заказ, его позиции и списывает остатки. Возвращает номер заказа. Полный текст в `logic.sql`, порядок такой:

1. Проверка входа: список не пуст, в каждой позиции указаны товар и положительное количество, товар не повторяется, пользователь существует.
2. Остаток каждого товара читается с `FOR UPDATE`: строка блокируется до конца транзакции. Параллельный заказ того же товара ждёт снятия блокировки и видит уже новый остаток. Товары обходятся по возрастанию `id`, поэтому два заказа не заблокируют друг друга.
3. Товара не хватает или он снят с продажи: `RAISE EXCEPTION` прерывает функцию, СУБД откатывает всё, что она успела сделать.
4. Заказ, позиции и списание выполняются. В позицию записывается цена товара на момент покупки.

```sql
CREATE OR REPLACE FUNCTION place_order(p_user_id BIGINT, p_items JSONB)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_id BIGINT;
    v_in_stock INTEGER;
    v_item     RECORD;
BEGIN
    -- Здесь проверки входа из пункта 1, затем остатки по каждому товару.
    FOR v_item IN
        SELECT it.product_id, it.quantity
        FROM jsonb_to_recordset(p_items) AS it (product_id BIGINT, quantity INTEGER)
        ORDER BY it.product_id
    LOOP
        SELECT quantity INTO v_in_stock
        FROM stock
        WHERE product_id = v_item.product_id
        FOR UPDATE;

        IF v_in_stock < v_item.quantity THEN
            RAISE EXCEPTION 'Недостаточно товара %: в наличии %, заказано %',
                v_item.product_id, v_in_stock, v_item.quantity;
        END IF;
    END LOOP;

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
```

Заказ пользователя 53 из двух позиций: остатки 6 и 9 стали 2 и 4, в позициях цены из карточек товаров.

```sql
SELECT place_order(
    53,
    '[{"product_id": 2, "quantity": 4}, {"product_id": 3, "quantity": 5}]'
);
```

![заказ через place_order](img/order.png)

### Нехватка товара

Во второй позиции запрошено 100 учебников при остатке 12. Первая позиция корректна, но исключение прерывает функцию, и откатывается всё, что она успела сделать. Заказ у пользователя 54 не появился, остаток наушников остался 3.

![place_order при нехватке товара](img/no_stock.png)

Внутри явной транзакции ошибка функции отменяет и предыдущие изменения этой транзакции: вместо `COMMIT` выполняется `ROLLBACK`, остаток 999 не сохранился.

![ошибка функции в транзакции](img/order_txn.png)

Некорректный вход отклоняется до изменения данных:

![проверки входа place_order](img/checks.png)

## Функция seller_revenue

`seller_revenue(p_seller_id, p_from, p_to)` считает выручку магазина за период: запрос внутри функции записывает сумму в переменную `v_revenue` через `SELECT ... INTO`. Отменённые заказы не считаются. Верхняя граница периода не включается (`created_at < p_to + 1`), поэтому в период попадает весь последний день. `COALESCE` превращает пустую сумму в ноль. Неверный период и неизвестный продавец дают исключение. Функция только читает данные, поэтому помечена `STABLE`.

```sql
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
```

Магазин 1 за сентябрь 2025: 213100.00. Тот же расчёт обычным запросом даёт то же число. За период без продаж возвращается 0.00.

![выручка продавца за период](img/revenue.png)

## Триггер аудита цены

Таблица `price_audit` хранит старую и новую цену, время изменения и пользователя базы, который его сделал. Триггер `AFTER UPDATE OF price` срабатывает после обновления, когда ограничения уже проверены, и только если цена действительно изменилась: условие `WHEN` отсекает обновления, где `price` меняли на то же значение.

```sql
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

CREATE TRIGGER trg_products_price_audit
AFTER UPDATE OF price ON products
FOR EACH ROW
WHEN (OLD.price IS DISTINCT FROM NEW.price)
EXECUTE FUNCTION log_price_change();
```

Цена товара 11 изменена с 1150 на 1290, в журнале появилась строка. Смена `is_active` и обновление `price = price` строк не дали. Массовое обновление товаров 12 и 13 дало по строке на каждый товар.

![журнал изменения цен](img/audit.png)

Журнал живёт в той же транзакции, что и изменение цены: после `ROLLBACK` строки в нём нет, цена вернулась.

![журнал и откат транзакции](img/audit_txn.png)

## Триггер рейтинга

У товара появилось два поля: `rating` (средняя оценка) и `reviews_count`. Это копия данных из `reviews`, её поддерживает триггер на вставку, изменение оценки или товара и удаление отзыва. Функция триггера заново считает среднее по отзывам товара и записывает в карточку. `logic.sql` заполняет поля и по отзывам, которые уже были в базе. Если отзыв перенесли на другой товар, пересчитываются оба товара.

```sql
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
        v_ids := ARRAY[OLD.product_id, NEW.product_id];
    END IF;

    FOR v_product_id IN
        SELECT DISTINCT unnest(v_ids)
    LOOP
        UPDATE products AS p
        SET rating = r.avg_score, reviews_count = r.cnt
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

CREATE TRIGGER trg_reviews_refresh_rating
AFTER INSERT OR UPDATE OF product_id, score OR DELETE ON reviews
FOR EACH ROW
EXECUTE FUNCTION refresh_product_rating();
```

У товара 2 была одна оценка 4. Отзыв с оценкой 2 дал среднее 3.00, исправление на 5 дало 4.50, после удаления отзыва остались 4.00 и одна оценка.

![пересчёт рейтинга](img/rating.png)

Сверка по всем товарам: поле `rating` совпадает со средним по `reviews`, расхождений 0. Карточка читает готовые поля, у товара без отзывов рейтинг пустой.

![сверка рейтинга с отзывами](img/rating_chk.png)

## Логика в базе или в приложении

В базе оставлено то, что обеспечивает целостность данных и должно работать при любом способе обращения к базе.

- `place_order`: заказ, позиции и списание остатка обязаны произойти вместе или не произойти вовсе. Это не зависит от того, кто оформляет заказ: сайт, приложение или скрипт. Проверка остатка с блокировкой возможна только на стороне СУБД.
- Триггер аудита цены: журнал бесполезен, если приложение может его обойти. Триггер срабатывает на любое изменение цены и пишет в журнал в той же транзакции.
- Триггер рейтинга: `rating` и `reviews_count` — копия данных из `reviews`. Если копию обновляет само приложение, при ошибке или пропущенном месте в коде копия разойдётся с отзывами. Триггер пересчитывает её всегда.
- Ограничения целостности из первой работы (ключи, `check`, `unique`) остаются в базе по той же причине.

В приложении остаётся то, что относится к интерфейсу и часто меняется вместе с продуктом: проверка прав, скидки и промокоды, стоимость доставки, уведомления, обращение к платёжному сервису. Эти правила удобнее тестировать и версионировать в коде приложения. Серверный код привязан к PostgreSQL, его сложнее отлаживать, и он нагружает сервер базы.
