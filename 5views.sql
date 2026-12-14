-- ЛР5. Аналитические представления для системы проката фото- и видеотехники.
-- «Действием» пользователя считается:
--   * для клиента   - начало аренды (rental.start_date);
--   * для сотрудника - запись в журнале состояния техники (equipment_note.created_at).
-- В схеме нет таблицы входов (logins) и даты регистрации пользователя, поэтому запросы 4, 7 и 10
-- из методички адаптированы к имеющимся данным (см. комментарии у каждого представления).

-- DROP VIEW IF EXISTS customers_without_rentals, last_rental_per_customer, last_camera_rental_per_customer,
--     stale_booking_customers, avg_actions_by_role_30d, top5_active_users_7d, staff_typical_note_hour,
--     customers_streak_3plus_days, rentals_by_weekday, fastest_equipment_to_first_rental;


-- ============================================================================
-- 1. Клиенты, ни разу не бравшие технику в аренду (NOT EXISTS)
-- Витрина «Неактивная клиентская база»: список для рассылок и реактивации.
-- ============================================================================
CREATE OR REPLACE VIEW customers_without_rentals AS
SELECT u.id       AS user_id,
       u.username,
       u.email
FROM users u
WHERE u.role = 'CUSTOMER'
  AND NOT EXISTS (SELECT 1
                  FROM rental r
                  WHERE r.customer_id = u.id);


-- ============================================================================
-- 2. Последняя аренда каждого клиента (ROW_NUMBER)
-- Витрина «Карточка клиента»: что и когда арендовал в последний раз, сколько
-- дней прошло, сколько всего аренд, есть ли незавершённая аренда.
-- ============================================================================
CREATE OR REPLACE VIEW last_rental_per_customer AS
SELECT t.customer_id,
       t.username,
       t.rental_id,
       t.start_date,
       t.end_date,
       t.status,
       t.serial_number,
       t.brand || ' ' || t.model_name AS equipment,
       t.category_name,
       CURRENT_DATE - t.start_date    AS days_since_last_rental,
       t.total_rentals,
       t.status IN ('BOOKED', 'ACTIVE', 'OVERDUE') AS has_open_rental
FROM (SELECT r.customer_id,
             u.username,
             r.id         AS rental_id,
             r.start_date,
             r.end_date,
             r.status,
             e.serial_number,
             m.brand,
             m.name       AS model_name,
             c.name       AS category_name,
             ROW_NUMBER() OVER (PARTITION BY r.customer_id
                                ORDER BY r.start_date DESC, r.id DESC) AS rn,
             COUNT(*)     OVER (PARTITION BY r.customer_id)             AS total_rentals
      FROM rental r
      JOIN users u              ON u.id = r.customer_id
      JOIN equipment e          ON e.id = r.equipment_id
      JOIN equipment_model m    ON m.id = e.model_id
      JOIN equipment_category c ON c.serial_prefix = m.category_prefix
      WHERE r.start_date <= CURRENT_DATE) t   -- будущие брони «визитом» ещё не являются
WHERE t.rn = 1;


-- ============================================================================
-- 3. Последняя аренда камер у каждого клиента (фильтр по группе - категория «Камеры»)
-- Витрина «Спрос на камеры»: кто из клиентов регулярно берёт камеры, какая сумма
-- последнего заказа; основа для персональных предложений по камерам.
-- ============================================================================
CREATE OR REPLACE VIEW last_camera_rental_per_customer AS
SELECT t.customer_id,
       t.username,
       t.start_date,
       t.end_date,
       t.status,
       t.serial_number,
       t.brand || ' ' || t.model_name AS camera,
       t.rental_days,
       t.daily_rate,
       t.rental_days * t.daily_rate   AS rental_amount
FROM (SELECT r.customer_id,
             u.username,
             r.start_date,
             r.end_date,
             r.status,
             e.serial_number,
             m.brand,
             m.name                         AS model_name,
             m.daily_rate,
             (r.end_date - r.start_date + 1) AS rental_days,
             ROW_NUMBER() OVER (PARTITION BY r.customer_id
                                ORDER BY r.start_date DESC, r.id DESC) AS rn
      FROM rental r
      JOIN users u           ON u.id = r.customer_id
      JOIN equipment e       ON e.id = r.equipment_id
      JOIN equipment_model m ON m.id = e.model_id
      WHERE r.start_date <= CURRENT_DATE
        AND m.category_prefix IN (SELECT c.serial_prefix
                                  FROM equipment_category c
                                  WHERE c.name = 'Камеры')) t
WHERE t.rn = 1;


-- ============================================================================
-- 4. Клиенты с «зависшими» бронями (NOT EXISTS)
-- В схеме нет даты регистрации, поэтому аналог запроса «зарегистрировался более
-- месяца назад, но не совершил ни одного действия» - «забронировал более 30 дней
-- назад и так и не забрал технику (нет ни одной ACTIVE/RETURNED/OVERDUE аренды)».
-- Витрина «Потерянные брони»: менеджеру - кому позвонить и какие брони снять,
-- так как они блокируют технику для других клиентов (EXCLUDE-ограничение).
-- ============================================================================
CREATE OR REPLACE VIEW stale_booking_customers AS
SELECT u.id                                AS user_id,
       u.username,
       u.email,
       COUNT(*)                            AS stale_bookings,
       MIN(r.start_date)                   AS oldest_booking_start,
       CURRENT_DATE - MIN(r.start_date)    AS days_stale,
       SUM((r.end_date - r.start_date + 1) * m.daily_rate) AS blocked_amount
FROM users u
JOIN rental r          ON r.customer_id = u.id
JOIN equipment e       ON e.id = r.equipment_id
JOIN equipment_model m ON m.id = e.model_id
WHERE r.status = 'BOOKED'
  AND r.start_date < CURRENT_DATE - INTERVAL '30 days'
  AND NOT EXISTS (SELECT 1
                  FROM rental r2
                  WHERE r2.customer_id = u.id
                    AND r2.status IN ('ACTIVE', 'RETURNED', 'OVERDUE'))
GROUP BY u.id, u.username, u.email;


-- ============================================================================
-- 5. Среднее число действий на одного пользователя за последние 30 дней - по ролям
-- Витрина «Вовлечённость по ролям»: показывает нагрузку на сотрудников и
-- активность клиентов; в среднее включены и пользователи без действий (LEFT JOIN).
-- ============================================================================
CREATE OR REPLACE VIEW avg_actions_by_role_30d AS
WITH actions AS (
    SELECT customer_id AS user_id, start_date::timestamp AS action_time
    FROM rental
    UNION ALL
    SELECT author_id, created_at
    FROM equipment_note
),
per_user AS (
    SELECT u.id, u.role, COUNT(a.user_id) AS actions_cnt
    FROM users u
    LEFT JOIN actions a
           ON a.user_id = u.id
          AND a.action_time >= CURRENT_DATE - INTERVAL '30 days'
          AND a.action_time <  CURRENT_DATE + INTERVAL '1 day'
    GROUP BY u.id, u.role
)
SELECT role,
       COUNT(*)                                          AS users_total,
       COUNT(*) FILTER (WHERE actions_cnt > 0)           AS users_active,
       SUM(actions_cnt)                                  AS actions_total,
       ROUND(AVG(actions_cnt), 2)                        AS avg_actions_per_user,
       ROUND(AVG(actions_cnt) FILTER (WHERE actions_cnt > 0), 2) AS avg_actions_per_active_user
FROM per_user
GROUP BY role;


-- ============================================================================
-- 6. Топ-5 самых активных пользователей за последние 7 дней
-- Витрина «Лидеры недели»: кто больше всех работает с системой; разбивка на
-- аренды и заметки позволяет отличать клиентскую активность от служебной.
-- ============================================================================
CREATE OR REPLACE VIEW top5_active_users_7d AS
WITH actions AS (
    SELECT customer_id AS user_id, 'rental' AS action_type, start_date::timestamp AS action_time
    FROM rental
    UNION ALL
    SELECT author_id, 'note', created_at
    FROM equipment_note
)
SELECT u.id                                        AS user_id,
       u.username,
       u.role,
       COUNT(*)                                    AS actions_count,
       COUNT(*) FILTER (WHERE a.action_type = 'rental') AS rentals_count,
       COUNT(*) FILTER (WHERE a.action_type = 'note')   AS notes_count,
       MAX(a.action_time)::date                    AS last_action_date
FROM actions a
JOIN users u ON u.id = a.user_id
WHERE a.action_time >= CURRENT_DATE - INTERVAL '6 days'
  AND a.action_time <  CURRENT_DATE + INTERVAL '1 day'
GROUP BY u.id, u.username, u.role
ORDER BY actions_count DESC, u.username
LIMIT 5;


-- ============================================================================
-- 7. Типичное время работы сотрудников с системой (среднее/модальное время записи заметок)
-- Входов в систему в схеме нет, поэтому берётся время создания заметок (единственная
-- временная метка с часами). Допускается округление до часа.
-- Витрина «График работы персонала»: планирование смен и дежурств; учитываются
-- только сотрудники, оставившие минимум 2 заметки (HAVING).
-- ============================================================================
CREATE OR REPLACE VIEW staff_typical_note_hour AS
SELECT u.id                                               AS user_id,
       u.username,
       u.role,
       COUNT(*)                                           AS notes_count,
       ROUND(AVG(EXTRACT(HOUR FROM n.created_at)))::int   AS avg_hour,
       MODE() WITHIN GROUP (ORDER BY EXTRACT(HOUR FROM n.created_at))::int AS most_common_hour,
       MIN(EXTRACT(HOUR FROM n.created_at))::int         AS earliest_hour,
       MAX(EXTRACT(HOUR FROM n.created_at))::int         AS latest_hour,
       CASE
           WHEN AVG(EXTRACT(HOUR FROM n.created_at)) < 12 THEN 'утро'
           WHEN AVG(EXTRACT(HOUR FROM n.created_at)) < 18 THEN 'день'
           ELSE 'вечер/ночь'
       END                                                AS typical_day_part
FROM equipment_note n
JOIN users u ON u.id = n.author_id
GROUP BY u.id, u.username, u.role
HAVING COUNT(*) >= 2;


-- ============================================================================
-- 8. Клиенты, у которых технику «на руках» было 3+ дней подряд (gaps and islands)
-- Дни, покрытые арендами (ACTIVE/RETURNED/OVERDUE, до сегодняшнего дня), объединяются
-- по клиентам; аренды встык и внахлёст склеиваются в одну непрерывную серию.
-- Витрина «Постоянные арендаторы»: выявление клиентов с длительным непрерывным
-- использованием техники (кандидаты на скидку или долгосрочный тариф).
-- ============================================================================
CREATE OR REPLACE VIEW customers_streak_3plus_days AS
WITH rental_days AS (
    SELECT DISTINCT r.customer_id, d::date AS day
    FROM rental r
    CROSS JOIN LATERAL generate_series(r.start_date, r.end_date, INTERVAL '1 day') AS d
    WHERE r.status IN ('ACTIVE', 'RETURNED', 'OVERDUE')
      AND d::date <= CURRENT_DATE
),
numbered AS (
    SELECT customer_id,
           day,
           day - (ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY day))::int AS grp
    FROM rental_days
)
SELECT n.customer_id,
       u.username,
       MIN(n.day)                    AS streak_start,
       MAX(n.day)                    AS streak_end,
       COUNT(*)                      AS streak_days,
       MAX(n.day) = CURRENT_DATE     AS is_ongoing
FROM numbered n
JOIN users u ON u.id = n.customer_id
GROUP BY n.customer_id, u.username, n.grp
HAVING COUNT(*) >= 3;


-- ============================================================================
-- 9. Частота начала аренд по дням недели
-- Номер и русское название дня заданы явно (TO_CHAR зависит от локали сервера).
-- Витрина «Недельная сезонность»: в какие дни пик выдач, какая доля и выручка
-- приходится на день; помогает планировать персонал и подготовку техники.
-- ============================================================================
CREATE OR REPLACE VIEW rentals_by_weekday AS
SELECT EXTRACT(ISODOW FROM r.start_date)::int AS weekday_num,
       (ARRAY['Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота', 'Воскресенье'])
           [EXTRACT(ISODOW FROM r.start_date)::int] AS weekday_name,
       COUNT(*)                               AS rentals_count,
       COUNT(DISTINCT r.customer_id)          AS unique_customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS share_pct,
       ROUND(AVG(r.end_date - r.start_date + 1), 1)       AS avg_rental_days,
       SUM((r.end_date - r.start_date + 1) * m.daily_rate) AS total_amount,
       RANK() OVER (ORDER BY COUNT(*) DESC)   AS popularity_rank
FROM rental r
JOIN equipment e       ON e.id = r.equipment_id
JOIN equipment_model m ON m.id = e.model_id
GROUP BY EXTRACT(ISODOW FROM r.start_date);


-- ============================================================================
-- 10. Топ-10 единиц техники по скорости ввода в оборот
-- Даты регистрации пользователя в схеме нет, поэтому «регистрация -> первое действие»
-- заменена на «первая запись в журнале техники (MIN(created_at)) -> начало первой аренды».
-- Витрина «Оборачиваемость нового парка»: какая техника уходит в аренду быстрее всего,
-- а какая простаивает; учитывается только техника, у которой первая аренда не раньше первой заметки.
-- ============================================================================
CREATE OR REPLACE VIEW fastest_equipment_to_first_rental AS
SELECT e.id                          AS equipment_id,
       e.serial_number,
       m.brand || ' ' || m.name      AS equipment,
       c.name                        AS category_name,
       fn.first_note_date,
       fr.first_rental_date,
       fr.first_rental_date - fn.first_note_date AS days_to_first_rental,
       fr.rentals_count
FROM equipment e
JOIN equipment_model m    ON m.id = e.model_id
JOIN equipment_category c ON c.serial_prefix = m.category_prefix
JOIN (SELECT equipment_id, MIN(created_at)::date AS first_note_date
      FROM equipment_note
      GROUP BY equipment_id) fn ON fn.equipment_id = e.id
JOIN (SELECT equipment_id, MIN(start_date) AS first_rental_date, COUNT(*) AS rentals_count
      FROM rental
      GROUP BY equipment_id) fr ON fr.equipment_id = e.id
WHERE fr.first_rental_date >= fn.first_note_date
ORDER BY days_to_first_rental, e.serial_number
LIMIT 10;
