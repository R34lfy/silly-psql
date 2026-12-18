-- Лабораторная: права, функция выборки части данных, SECURITY DEFINER.
-- Задание со слайда 62.
-- Запускать в psql от суперпользователя (postgres):
--   psql -U postgres -d postgres -f lab_security_definer.sql
--
-- Роли:
--   postgres  — администратор
--   lab_user  — непривилегированный пользователь, пароль lab_user
--
-- Схемы:
--   vault    — критичные данные, доступа у lab_user нет
--   reports  — функции для пользователей, USAGE выдаётся lab_user

\pset pager off
\set ON_ERROR_STOP off
\set ON_ERROR_ROLLBACK off

-- Повторный запуск: убрать старые объекты и роль.
DROP SCHEMA IF EXISTS reports CASCADE;
DROP SCHEMA IF EXISTS vault CASCADE;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lab_user') THEN
        DROP OWNED BY lab_user;
        DROP ROLE lab_user;
    END IF;
END
$$;

-- ============================================================
-- Администратор. Создать таблицу с критичными данными,
-- к которой нет доступа у пользователей.
-- ============================================================
CREATE ROLE lab_user LOGIN PASSWORD 'lab_user'
    NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;

CREATE SCHEMA vault;
CREATE SCHEMA reports;

-- PUBLIC по умолчанию не должен видеть критичную схему.
REVOKE ALL ON SCHEMA vault FROM PUBLIC;
REVOKE ALL ON SCHEMA reports FROM PUBLIC;

CREATE TABLE vault.customer_secrets (
    customer_id   serial PRIMARY KEY,
    email         varchar(100) NOT NULL UNIQUE,
    full_name     varchar(100) NOT NULL,
    phone         varchar(30)  NOT NULL,
    passport_no   varchar(20)  NOT NULL,  -- критичное поле, наружу не отдаём
    card_last4    char(4)      NOT NULL,  -- критичное поле, наружу не отдаём
    registered_at date         NOT NULL DEFAULT current_date
);

INSERT INTO vault.customer_secrets (email, full_name, phone, passport_no, card_last4) VALUES
    ('anna@shop.local',  'Анна Смирнова',  '+7 900 111-22-33', '4510 123456', '1111'),
    ('ivan@shop.local',  'Иван Петров',    '+7 900 222-33-44', '4510 223344', '2222'),
    ('olga@shop.local',  'Ольга Кузнецова','+7 900 333-44-55', '4510 334455', '3333');

REVOKE ALL ON TABLE vault.customer_secrets FROM PUBLIC;
REVOKE ALL ON SEQUENCE vault.customer_secrets_customer_id_seq FROM PUBLIC;

\echo '=== Администратор: таблица создана, у PUBLIC прав нет ==='
\dn+ vault
\dn+ reports
\dt vault.*
SELECT * FROM vault.customer_secrets;


-- ============================================================
-- Непривилегированный пользователь.
-- Нет доступа к таблице. Может не быть доступа к схеме таблицы.
-- Проверка доступа.
-- ============================================================
SET ROLE lab_user;

\echo '=== lab_user: текущая роль ==='
SELECT current_user, session_user;

\echo '=== lab_user: information_schema — критичная таблица не видна ==='
SELECT table_schema, table_name, privilege_type
FROM information_schema.table_privileges
WHERE table_schema IN ('vault', 'reports')
ORDER BY 1, 2, 3;

\echo '=== lab_user: schemas ==='
\dn+

\echo '=== lab_user: таблицы vault ==='
\dt vault.*

\echo '=== lab_user: прямой SELECT из критичной таблицы (ожидается ошибка) ==='
SELECT * FROM vault.customer_secrets;

RESET ROLE;


-- ============================================================
-- Администратор. Создать функцию выборки части данных
-- этой таблицы. Функция лежит в другой схеме reports.
-- Пока SECURITY INVOKER (поведение по умолчанию).
-- ============================================================
CREATE OR REPLACE FUNCTION reports.get_customer_contacts()
RETURNS TABLE (
    email     varchar,
    full_name varchar,
    phone     varchar
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = vault, pg_temp
AS $$
    SELECT s.email, s.full_name, s.phone
    FROM vault.customer_secrets s
    ORDER BY s.email;
$$;

-- Чтобы вызвать функцию, нужен USAGE на схему reports.
GRANT USAGE ON SCHEMA reports TO lab_user;

\echo '=== Администратор: функция создана как SECURITY INVOKER ==='
\df+ reports.*
SELECT prosecdef, proname
FROM pg_proc
WHERE proname = 'get_customer_contacts';


-- ============================================================
-- Непривилегированный пользователь.
-- Должен быть доступ к схеме, в которой создана функция (USAGE).
-- Проверка доступа. Запустить функцию. Прокомментировать.
-- ============================================================
SET ROLE lab_user;

\echo '=== lab_user: схемы после GRANT USAGE ON SCHEMA reports ==='
\dn+

\echo '=== lab_user: функции в reports ==='
\df reports.*

\echo '=== lab_user: information_schema по функции ==='
SELECT routine_schema, routine_name, privilege_type
FROM information_schema.routine_privileges
WHERE routine_schema = 'reports';

\echo '=== lab_user: запуск SECURITY INVOKER (ожидается ошибка доступа к таблице) ==='
-- Комментарий: EXECUTE на функцию у PUBLIC есть по умолчанию, USAGE на reports выдан.
-- Но SECURITY INVOKER выполняет тело от имени lab_user. У lab_user нет SELECT
-- на vault.customer_secrets и нет USAGE на схему vault, поэтому вызов падает.
SELECT * FROM reports.get_customer_contacts();

\echo '=== lab_user: прямой SELECT по-прежнему запрещён ==='
SELECT * FROM vault.customer_secrets;

RESET ROLE;


-- ============================================================
-- Администратор. Отозвать излишние права.
-- REVOKE EXECUTE ON ... FROM public;
-- GRANT EXECUTE ON ... TO ...;
-- ============================================================
REVOKE EXECUTE ON FUNCTION reports.get_customer_contacts() FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION reports.get_customer_contacts() TO lab_user;

\echo '=== Администратор: EXECUTE отозван у PUBLIC и выдан lab_user ==='
SELECT grantee, privilege_type
FROM information_schema.routine_privileges
WHERE routine_schema = 'reports'
  AND routine_name = 'get_customer_contacts';


-- ============================================================
-- Непривилегированный пользователь.
-- После GRANT EXECUTE вызов разрешён, но INVOKER всё ещё читает
-- таблицу правами lab_user — ошибка должна сохраниться.
-- ============================================================
SET ROLE lab_user;

\echo '=== lab_user: SECURITY INVOKER после GRANT EXECUTE (ожидается ошибка таблицы) ==='
SELECT * FROM reports.get_customer_contacts();

RESET ROLE;


-- ============================================================
-- Администратор. Переопределить как SECURITY DEFINER.
-- Функция будет выполняться правами владельца (postgres),
-- а не правами вызывающего пользователя.
-- ============================================================
CREATE OR REPLACE FUNCTION reports.get_customer_contacts()
RETURNS TABLE (
    email     varchar,
    full_name varchar,
    phone     varchar
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = vault, pg_temp
AS $$
    SELECT s.email, s.full_name, s.phone
    FROM vault.customer_secrets s
    ORDER BY s.email;
$$;

-- CREATE OR REPLACE сохраняет владельца, но EXECUTE у PUBLIC лучше закрыть снова:
-- у новой функции в некоторых версиях права пересоздаются.
REVOKE EXECUTE ON FUNCTION reports.get_customer_contacts() FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION reports.get_customer_contacts() TO lab_user;

\echo '=== Администратор: функция переопределена как SECURITY DEFINER ==='
SELECT prosecdef, proname
FROM pg_proc
WHERE proname = 'get_customer_contacts';
\df+ reports.get_customer_contacts


-- ============================================================
-- Непривилегированный пользователь.
-- Запустить функцию. Прокомментировать.
-- ============================================================
SET ROLE lab_user;

\echo '=== lab_user: запуск SECURITY DEFINER (ожидается частичная выборка) ==='
-- Комментарий: функция выполняется правами владельца, поэтому читает vault.customer_secrets.
-- Наружу отдаются только email, full_name, phone. Паспорт и карта не возвращаются.
SELECT * FROM reports.get_customer_contacts();

\echo '=== lab_user: критичные столбцы напрямую по-прежнему недоступны ==='
SELECT * FROM vault.customer_secrets;
SELECT passport_no, card_last4 FROM vault.customer_secrets;

\echo '=== lab_user: information_schema после SECURITY DEFINER ==='
SELECT table_schema, table_name
FROM information_schema.tables
WHERE table_schema = 'vault';

RESET ROLE;

\echo '=== Администратор: итоговые права ==='
\dn+ vault
\dn+ reports
\dp vault.customer_secrets
\df+ reports.*

\echo 'Готово.'
