-- ЛР5. Примеры использования представлений (по одному запросу на скриншот в отчёт).

-- 4.1
SELECT * FROM customers_without_rentals ORDER BY username;

-- 4.2
SELECT username, start_date, status, equipment, days_since_last_rental, has_open_rental
FROM last_rental_per_customer
ORDER BY days_since_last_rental DESC;

-- 4.3
SELECT username, camera, start_date, rental_days, rental_amount
FROM last_camera_rental_per_customer
ORDER BY rental_amount DESC;

-- 4.4
SELECT username, stale_bookings, days_stale, blocked_amount
FROM stale_booking_customers;

-- 4.5
SELECT * FROM avg_actions_by_role_30d ORDER BY avg_actions_per_user DESC;

-- 4.6
SELECT username, role, actions_count, rentals_count, notes_count
FROM top5_active_users_7d;

-- 4.7
SELECT username, notes_count, avg_hour, most_common_hour, typical_day_part
FROM staff_typical_note_hour
ORDER BY avg_hour;

-- 4.8
SELECT username, streak_start, streak_end, streak_days, is_ongoing
FROM customers_streak_3plus_days
ORDER BY streak_days DESC, username, streak_start;

-- 4.9
SELECT weekday_name, rentals_count, share_pct, popularity_rank, total_amount
FROM rentals_by_weekday
ORDER BY popularity_rank, weekday_num;

-- 4.10
SELECT serial_number, equipment, days_to_first_rental, rentals_count
FROM fastest_equipment_to_first_rental;
