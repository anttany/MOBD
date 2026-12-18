-- Лаба 6. Характеристики товаров в JSONB.
-- Ключи у разных категорий свои, поэтому столбцами их описывать неудобно.
-- Скрипт можно запускать повторно: столбец и заполнение только для пустых.

ALTER TABLE products ADD COLUMN IF NOT EXISTS attributes JSONB;

-- Смартфоны и ноутбуки: экран, память, цвет.
UPDATE products SET attributes = jsonb_build_object(
    'screen',  (ARRAY[5.5, 6.1, 6.7, 15.6])[1 + id % 4],
    'memory',  (ARRAY[64, 128, 256, 512])[1 + id % 4],
    'color',   (ARRAY['чёрный', 'белый', 'синий'])[1 + id % 3]
)
WHERE attributes IS NULL AND category_id IN (6, 7);

-- Аудио: тип, беспроводное подключение, время работы.
UPDATE products SET attributes = jsonb_build_object(
    'type',      (ARRAY['наушники', 'колонка'])[1 + id % 2],
    'bluetooth', id % 2 = 0,
    'battery_h', 10 + id % 40
)
WHERE attributes IS NULL AND category_id = 8;

-- Книги: страницы, год, переплёт.
UPDATE products SET attributes = jsonb_build_object(
    'pages',   100 + id % 500,
    'year',   2000 + id % 26,
    'binding', (ARRAY['твёрдый', 'мягкий'])[1 + id % 2]
)
WHERE attributes IS NULL AND category_id IN (9, 10);

-- Одежда: размер, материал, цвет.
UPDATE products SET attributes = jsonb_build_object(
    'size',     (ARRAY['S', 'M', 'L', 'XL'])[1 + id % 4],
    'material', (ARRAY['хлопок', 'полиэстер', 'шерсть'])[1 + id % 3],
    'color',    (ARRAY['чёрный', 'белый', 'синий'])[1 + id % 3]
)
WHERE attributes IS NULL AND category_id IN (11, 12);

-- Дом, кухня, мебель: материал, цвет, ширина.
UPDATE products SET attributes = jsonb_build_object(
    'material', (ARRAY['дерево', 'металл', 'пластик'])[1 + id % 3],
    'color',    (ARRAY['чёрный', 'белый', 'синий'])[1 + id % 3],
    'width_cm', 20 + id % 200
)
WHERE attributes IS NULL AND category_id IN (4, 13, 14);

-- Спорт, тренажёры, велосипеды: вес, цвет, нагрузка.
UPDATE products SET attributes = jsonb_build_object(
    'weight_kg', 3 + id % 25,
    'color',     (ARRAY['чёрный', 'белый', 'синий'])[1 + id % 3],
    'load_kg',   100 + id % 100
)
WHERE attributes IS NULL AND category_id IN (5, 15, 16);

ANALYZE products;
