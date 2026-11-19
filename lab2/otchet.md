# Лабораторная работа 2

Базовые SQL-запросы и фильтрация данных

Выполнил: Самир Альхну

База та же, что в первой работе: маркетплейс, схема не переписывалась. PostgreSQL 18.7, база `marketplace`. Наполнение лежит в `seed.sql`, запросы в `queries.sql`.

`queries.sql` только читает данные, его можно запускать повторно. `seed.sql` тоже можно запускать повторно: сначала `TRUNCATE ... RESTART IDENTITY`, потом вставка заново. Перед первым запуском нужна схема из первой работы.

Порядок секций в `SELECT` при записи и при выполнении разный. Сначала `FROM`, потом `WHERE`, затем список `SELECT`, после него `ORDER BY` и в конце `LIMIT`. Поэтому псевдоним из `SELECT` можно использовать в `ORDER BY`, а в `WHERE` ещё нельзя: на момент фильтрации список выборки не посчитан.

## Данные

Крупные таблицы набраны через `generate_series`. 400 пользователей, из них первые 50 открывают магазин. Категории — дерево: пять корневых и одиннадцать вложенных, у корня `parent_id` пустой. Товаров 1200, у каждого своя строка в `stock`. Название товара берётся из категории: в «Смартфонах» это «телефон», в «Ноутбуках» — «ноутбук», в «Аудио» — «наушники».

Заказов 1200, их оформляют пользователи без магазина, у каждого из них есть адрес. В позиции заказа цена копируется из карточки товара. Сумма оплаты считается по позициям, а не пишется вручную. Пока заказ в статусе `new`, у оплаты `paid_at` пустой. У каждого четвёртого магазина не заполнено описание, у каждого седьмого пользователя нет телефона, у части адресов нет квартиры.

После `seed.sql`:

![сколько строк в таблицах](img/counts.png)

В `products` и `orders` больше тысячи строк. `order_items` — 2400, потому что у заказа две позиции.

## DISTINCT

У товара уникальные `id` и название, поэтому `DISTINCT` по ним ничего не уберёт. В выборку взяты продавец, категория и признак показа: одна и та же тройка повторяется у многих товаров.

Сначала два счётчика, потом фрагмент уникальных сочетаний. Псевдонимы `seller`, `category`, `on_sale`.

```sql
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
```

1200 строк схлопнулись до 642. У продавца 1 категория 7 встречается и с `on_sale = false`, и с `true` — это разные сочетания, обе строки остаются.

![distinct по продавцу, категории и признаку показа](img/distinct.png)

## Условия со скобками

`AND` связывает сильнее, чем `OR`, поэтому скобки стоят явно. Нужны активные товары, которые либо дешевле 1500, либо дороже 8000 и при этом из электроники. Категории 6, 7 и 8 — смартфоны, ноутбуки и аудио. Без скобок `AND` прилип бы только к последнему сравнению, и дешёвые неактивные товары тоже попали бы в выборку.

Условие проходит 142 строки. Ниже первые 8 по возрастанию цены: это левая ветка `OR`, цена 1000.

```sql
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
```

![фильтр со скобками, дешёвая ветка](img/filtr.png)

Правая ветка отдельно: активная электроника дороже 8000. Здесь уже наушники, ноутбуки и телефоны, категории 6–8.

```sql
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
```

![дорогая электроника из той же выборки](img/filtr_dorogie.png)

## BETWEEN, IN и LIKE

`BETWEEN 1000 AND 2500` — закрытый диапазон, обе границы входят. `IN (6, 7, 8)` — те же три категории электроники. `LIKE '%елефон%'` оставляет строки, в которых эта последовательность встречается где угодно. `%` — любая последовательность символов, в том числе пустая. Первая буква в шаблоне пропущена: `LIKE` различает регистр, а так шаблон совпадает и с «телефон», и с «Телефон».

Ноутбуки и наушники шаблон не проходят, поэтому в результате одна категория 6 и 24 строки.

```sql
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
```

![телефоны от 1000 до 2500](img/like.png)

## NULL

В карточке товара нет пустого описания, все её столбцы обязательные. Пустое описание бывает у магазина, поэтому проверка на `NULL` идёт по `sellers.description`.

Сравнение `description = NULL` не бывает истиной. В трёхзначной логике результат такого сравнения — UNKNOWN, и `WHERE` такую строку не берёт. Предикат `IS NULL` как раз проверяет отсутствие значения. `COALESCE` подставляет текст, если описания нет.

```sql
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
```

Сравнение с `NULL` вернуло 0 строк. `IS NULL` нашёл 12 магазинов, у всех в выдаче стоит «нет описания».

![сравнение с NULL и IS NULL](img/null.png)

## Сортировка

Два ключа в разные стороны: цена по убыванию, при равной цене название по возрастанию. Цена в данных с шагом 50 рублей, поэтому совпадения есть и второй ключ виден.

```sql
SELECT
    title AS name,
    price,
    category_id AS category
FROM products
WHERE is_active
ORDER BY price DESC, title ASC
LIMIT 12;
```

На 9950 сначала «велосипед», потом «наушники», «ноутбук», «телефон». У двух ноутбуков с одной ценой «ноутбук 1057» стоит раньше «ноутбук 529»: после общего начала сравниваются символы `1` и `5`.

![сортировка по цене и названию](img/sort.png)

## Страницы

Страница по 10 товаров. `OFFSET` задаёт, сколько строк пропустить. Первая страница — `OFFSET 0`, вторая — `OFFSET 10`. Вторым ключом стоит `id`: при одинаковой цене порядок не прыгает между запусками.

Большой `OFFSET` всё равно заставляет СУБД прочитать и выкинуть пропущенные строки. Для этой работы страницы короткие, поэтому `LIMIT`/`OFFSET` достаточно.

```sql
SELECT
    id AS product_id,
    title AS name,
    price
FROM products
ORDER BY price DESC, id ASC
LIMIT 10 OFFSET 0;
```

![первая страница](img/page1.png)

```sql
SELECT
    id AS product_id,
    title AS name,
    price
FROM products
ORDER BY price DESC, id ASC
LIMIT 10 OFFSET 10;
```

![вторая страница](img/page2.png)

Первая страница кончается товаром 1053 за 9900. Вторая начинается с 1054, тоже за 9900. Общих строк нет, цена не растёт обратно.
