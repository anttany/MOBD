-- Лаба 6. Запросы к характеристикам товаров. Только читают данные.

-- -> возвращает значение как jsonb, ->> как текст.
SELECT title, attributes->'memory' AS memory_json, attributes->>'memory' AS memory_text
FROM products
WHERE category_id = 6
ORDER BY id
LIMIT 5;

-- @> проверяет вхождение фрагмента: оба ключа должны совпасть.
SELECT title, price, attributes->>'color' AS color, attributes->>'memory' AS memory
FROM products
WHERE attributes @> '{"memory": 512, "color": "белый"}'
ORDER BY price
LIMIT 5;

-- Скольких товаров касается фильтр.
SELECT count(*) AS total,
       count(*) FILTER (WHERE attributes @> '{"memory": 512}') AS memory_512,
       count(*) FILTER (WHERE attributes @> '{"memory": 512, "color": "белый"}') AS memory_512_white
FROM products;
