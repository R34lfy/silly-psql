-- Лабораторная: индексы и план запроса.
-- Задание со слайда «Задание#» (таблица с большим числом строк, ANALYZE, индексы).
-- Запускать в psql от имени владельца базы:
--   psql -U postgres -d postgres -f lab_indexes.sql

\timing on
\pset pager off

DROP TABLE IF EXISTS tbl_test;
DROP TABLE IF EXISTS tbl_date;

-- ============================================================
-- 1. Таблица tbl_test: числа 0..99, 100 000 строк
-- ============================================================
-- На слайде: Create table tbl_test (id int);
--            insert into tbl_test select random()*99 from generate_series(1, 100000);

CREATE TABLE tbl_test (
    id int
);

INSERT INTO tbl_test
SELECT (random() * 99)::int
FROM generate_series(1, 100000);

-- ANALYZE собирает статистику для планировщика: число строк, число различных
-- значений, гистограмму. Без ANALYZE план часто строится по устаревшим оценкам.
ANALYZE tbl_test;

\echo '=== 1.1 Содержимое и статистика tbl_test ==='
SELECT count(*) AS rows_total,
       min(id)  AS min_id,
       max(id)  AS max_id,
       count(DISTINCT id) AS distinct_ids
FROM tbl_test;

\echo '=== 1.2 GROUP BY без индекса ==='
-- Группировка читает почти всю таблицу, поэтому индекс здесь обычно не нужен:
-- планировщик выбирает Seq Scan + HashAggregate.
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(id), id
FROM tbl_test
GROUP BY id;

\echo '=== 1.3 WHERE id > 60 без индекса ==='
-- id принимает значения 0..99, условие id > 60 отбирает примерно 39% строк.
-- При такой доле Seq Scan часто дешевле индекса: всё равно читается большая часть таблицы.
EXPLAIN (ANALYZE, BUFFERS)
SELECT id
FROM tbl_test
WHERE id > 60;

\echo '=== 1.4 WHERE id = 50 без индекса (для сравнения, высокая селективность) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT id
FROM tbl_test
WHERE id = 50;

-- Индекс по столбцу id. B-tree подходит для =, <, >, BETWEEN, ORDER BY.
CREATE INDEX tbl_test_id_idx ON tbl_test (id);
ANALYZE tbl_test;

\echo '=== 1.5 GROUP BY после индекса ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(id), id
FROM tbl_test
GROUP BY id;

\echo '=== 1.6 WHERE id > 60 после индекса ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT id
FROM tbl_test
WHERE id > 60;

\echo '=== 1.7 WHERE id = 50 после индекса ==='
-- Равенство отбирает около 1% строк (100 различных значений).
-- Здесь индекс обычно даёт Index Scan / Bitmap Index Scan и меньше чтений.
EXPLAIN (ANALYZE, BUFFERS)
SELECT id
FROM tbl_test
WHERE id = 50;

\echo '=== 1.8 Размеры таблицы и индекса ==='
SELECT pg_size_pretty(pg_relation_size('tbl_test'))         AS table_size,
       pg_size_pretty(pg_relation_size('tbl_test_id_idx'))  AS index_size;


-- ============================================================
-- 2. Таблица tbl_date: даты за последние 5 лет
-- ============================================================
-- На слайде generate_series(..., 1000). Для 1000 строк разница между
-- Seq Scan и Index Scan почти не видна, поэтому строк больше: 100 000.
-- Смысл запросов тот же.

CREATE TABLE tbl_date (
    id   serial,
    name varchar,
    dt   date
);

INSERT INTO tbl_date (name, dt)
SELECT md5(random()::text),
       (current_date - (random() * interval '5 years'))::date
FROM generate_series(1, 100000);

ANALYZE tbl_date;

\echo '=== 2.1 Содержимое tbl_date ==='
SELECT count(*) AS rows_total,
       min(dt)  AS min_dt,
       max(dt)  AS max_dt
FROM tbl_date;

-- Берём конкретную дату, которая точно есть в таблице.
SELECT dt AS sample_dt
FROM tbl_date
ORDER BY id
LIMIT 1
\gset

\echo '=== 2.2 Поиск по дате без индекса: dt = конкретный день ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, name, dt
FROM tbl_date
WHERE dt = :'sample_dt'::date;

\echo '=== 2.3 Диапазон дат без индекса: последние 30 дней ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM tbl_date
WHERE dt >= current_date - 30;

\echo '=== 2.4 Функция по дате без индекса: EXTRACT(YEAR FROM dt) = текущий год ==='
-- Условие наложено не на сам столбец dt, а на EXTRACT(YEAR FROM dt).
-- Обычный индекс по dt такой предикат не использует: значение столбца сначала
-- прогоняется через функцию, и порядок дат в индексе уже не помогает.
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM tbl_date
WHERE EXTRACT(YEAR FROM dt) = EXTRACT(YEAR FROM current_date);

\echo '=== 2.5 Функция по дате без индекса: DATE_TRUNC(month) ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM tbl_date
WHERE DATE_TRUNC('month', dt) = DATE_TRUNC('month', current_date);

-- Разные индексы под разные типы условий.

-- 1) B-tree по dt: равенство и диапазон по самой дате.
CREATE INDEX tbl_date_dt_btree ON tbl_date (dt);

-- 2) Индекс по выражению: как раз для WHERE EXTRACT(YEAR FROM dt) = ...
CREATE INDEX tbl_date_year_expr ON tbl_date ((EXTRACT(YEAR FROM dt)));

-- 3) Индекс по выражению для DATE_TRUNC('month', dt).
-- DATE_TRUNC для timestamp устойчивее, чем для date, поэтому столбец приводится к timestamp.
CREATE INDEX tbl_date_month_expr ON tbl_date ((DATE_TRUNC('month', dt::timestamp)));

-- 4) BRIN: компактный индекс для больших таблиц, где даты лежат примерно по порядку.
-- После случайной вставки порядок слабый, поэтому BRIN здесь может почти не помочь.
CREATE INDEX tbl_date_dt_brin ON tbl_date USING brin (dt);

ANALYZE tbl_date;

\echo '=== 2.6 Поиск по дате после индексов ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, name, dt
FROM tbl_date
WHERE dt = :'sample_dt'::date;

\echo '=== 2.7 Диапазон дат после индексов ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM tbl_date
WHERE dt >= current_date - 30;

\echo '=== 2.8 EXTRACT(YEAR FROM dt) после индексов ==='
-- Планировщик должен взять tbl_date_year_expr, а не btree по dt.
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM tbl_date
WHERE EXTRACT(YEAR FROM dt) = EXTRACT(YEAR FROM current_date);

\echo '=== 2.9 DATE_TRUNC(month) после индексов ==='
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*)
FROM tbl_date
WHERE DATE_TRUNC('month', dt::timestamp) = DATE_TRUNC('month', current_date::timestamp);

\echo '=== 2.10 Список индексов и размеры ==='
\di+ tbl_date*
SELECT indexrelid::regclass AS index_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS index_size,
       idx_scan
FROM pg_stat_user_indexes
WHERE relname = 'tbl_date'
ORDER BY 1;

\echo 'Готово. Сравните Seq Scan / Index Scan и время Execution Time до и после CREATE INDEX.'
