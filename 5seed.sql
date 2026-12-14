-- ЛР5. Тестовые данные для проверки представлений.
-- Даты заданы относительно CURRENT_DATE, поэтому окна «последние 7/30 дней» всегда содержат данные.
-- Запускать после schema.sql на пустой БД.

-- пользователи: 1 админ, 2 менеджера, 8 клиентов
INSERT INTO users (username, password_hash, email, role) VALUES
    ('admin',    'hash', 'admin@rent.local',    'ADMIN'),     -- 1
    ('ivanov_m', 'hash', 'ivanov@rent.local',   'MANAGER'),   -- 2
    ('petrova_m','hash', 'petrova@rent.local',  'MANAGER'),   -- 3
    ('anna',     'hash', 'anna@mail.test',      'CUSTOMER'),  -- 4
    ('boris',    'hash', 'boris@mail.test',     'CUSTOMER'),  -- 5
    ('vera',     'hash', 'vera@mail.test',      'CUSTOMER'),  -- 6
    ('gleb',     'hash', 'gleb@mail.test',      'CUSTOMER'),  -- 7
    ('dina',     'hash', 'dina@mail.test',      'CUSTOMER'),  -- 8 (аренд нет)
    ('egor',     'hash', 'egor@mail.test',      'CUSTOMER'),  -- 9 (только «зависшая» бронь)
    ('zhanna',   'hash', 'zhanna@mail.test',    'CUSTOMER'),  -- 10
    ('kirill',   'hash', 'kirill@mail.test',    'CUSTOMER');  -- 11 (аренд нет)

-- модели
INSERT INTO equipment_model (category_prefix, brand, name, description, daily_rate) VALUES
    ('CAM', 'Sony',      'A7 IV',          'Беззеркальная полнокадровая камера', 3500.00), -- 1
    ('CAM', 'Canon',     'EOS R6',         'Беззеркальная полнокадровая камера', 3200.00), -- 2
    ('LEN', 'Sigma',     '24-70mm f/2.8',  'Универсальный зум',                  1200.00), -- 3
    ('LIG', 'Aputure',   '300d II',        'Студийный LED-осветитель',           1800.00), -- 4
    ('TRI', 'Manfrotto', '055',            'Штатив',                              400.00), -- 5
    ('AUD', 'Rode',      'NTG3',           'Пушка-микрофон',                      600.00), -- 6
    ('AUD', 'Zoom',      'H6',             'Портативный рекордер',                500.00), -- 7
    ('ACC', 'DJI',       'RS 3',           'Стабилизатор',                       1500.00); -- 8

-- экземпляры
INSERT INTO equipment (model_id, serial_number, status, condition) VALUES
    (1, 'CAM-00001', 'AVAILABLE',   'GOOD'),           -- 1
    (1, 'CAM-00002', 'RENTED',      'GOOD'),           -- 2
    (2, 'CAM-00003', 'AVAILABLE',   'NEW'),            -- 3
    (2, 'CAM-00004', 'MAINTENANCE', 'NEEDS_REPAIR'),   -- 4
    (3, 'LEN-00001', 'AVAILABLE',   'GOOD'),           -- 5
    (3, 'LEN-00002', 'AVAILABLE',   'WORN'),           -- 6
    (4, 'LIG-00001', 'AVAILABLE',   'GOOD'),           -- 7
    (4, 'LIG-00002', 'RETIRED',     'DECOMMISSIONED'), -- 8
    (5, 'TRI-00001', 'AVAILABLE',   'GOOD'),           -- 9
    (6, 'AUD-00001', 'RENTED',      'NEW'),            -- 10
    (7, 'AUD-00002', 'AVAILABLE',   'GOOD'),           -- 11
    (8, 'ACC-00001', 'AVAILABLE',   'GOOD'),           -- 12 (ни разу не арендована)
    (5, 'TRI-00002', 'AVAILABLE',   'NEW'),            -- 13 (без заметок и аренд)
    (2, 'CAM-00005', 'AVAILABLE',   'GOOD');           -- 14 (ни разу не арендована)

-- счётчики серийных номеров приводим в соответствие с вставленными данными
UPDATE equipment_category c
   SET last_serial_number = COALESCE((SELECT max(substr(e.serial_number, 5)::int)
                                        FROM equipment e
                                       WHERE left(e.serial_number, 3) = c.serial_prefix), 0);

-- аренды (equipment_id, customer_id, смещения от сегодняшней даты, статус)
INSERT INTO rental (equipment_id, customer_id, start_date, end_date, status) VALUES
    -- anna
    (1,  4, CURRENT_DATE - 60, CURRENT_DATE - 57, 'RETURNED'),
    (1,  4, CURRENT_DATE - 20, CURRENT_DATE - 18, 'RETURNED'),
    (5,  4, CURRENT_DATE - 10, CURRENT_DATE - 8,  'RETURNED'),
    (2,  4, CURRENT_DATE - 2,  CURRENT_DATE + 3,  'ACTIVE'),
    -- boris
    (3,  5, CURRENT_DATE - 45, CURRENT_DATE - 44, 'RETURNED'),
    (3,  5, CURRENT_DATE - 6,  CURRENT_DATE - 5,  'RETURNED'),
    (6,  5, CURRENT_DATE - 3,  CURRENT_DATE - 1,  'RETURNED'),
    (7,  5, CURRENT_DATE - 2,  CURRENT_DATE - 1,  'RETURNED'),
    -- vera (две аренды встык + просрочка)
    (7,  6, CURRENT_DATE - 30, CURRENT_DATE - 25, 'RETURNED'),
    (9,  6, CURRENT_DATE - 25, CURRENT_DATE - 22, 'RETURNED'),
    (10, 6, CURRENT_DATE - 9,  CURRENT_DATE - 6,  'OVERDUE'),
    -- gleb (есть будущие брони)
    (11, 7, CURRENT_DATE - 3,  CURRENT_DATE - 2,  'RETURNED'),
    (11, 7, CURRENT_DATE + 5,  CURRENT_DATE + 8,  'BOOKED'),
    (1,  7, CURRENT_DATE + 2,  CURRENT_DATE + 4,  'BOOKED'),
    -- egor: забронировал давно и так и не забрал технику
    (9,  9, CURRENT_DATE - 50, CURRENT_DATE - 47, 'BOOKED'),
    -- zhanna (аренды встык -> серия дней подряд)
    (3,  10, CURRENT_DATE - 15, CURRENT_DATE - 12, 'RETURNED'),
    (6,  10, CURRENT_DATE - 12, CURRENT_DATE - 10, 'RETURNED'),
    (1,  10, CURRENT_DATE - 14, CURRENT_DATE - 13, 'RETURNED'),
    (11, 10, CURRENT_DATE - 8,  CURRENT_DATE - 7,  'RETURNED');

-- заметки о состоянии техники: (техника, автор, сколько дней назад, время суток, текст)
INSERT INTO equipment_note (equipment_id, author_id, created_at, note_text)
SELECT v.eq, v.author, (CURRENT_DATE - v.days) + v.t::time, v.txt
FROM (VALUES
    (1,  2, 70, '10:15', 'Принята на баланс'),
    (1,  2, 19, '09:40', 'Осмотр после аренды, без замечаний'),
    (3,  3, 46, '15:00', 'Принята на баланс'),
    (3,  2,  6, '11:05', 'Почищена матрица'),
    (5,  3, 20, '16:30', 'Принят на баланс'),
    (5,  3,  7, '17:10', 'Протёрты линзы'),
    (6,  2, 40, '10:50', 'Принят на баланс, потёртости корпуса'),
    (7,  3, 33, '14:20', 'Принят на баланс'),
    (9,  3, 55, '15:45', 'Принят на баланс'),
    (10, 2, 12, '09:10', 'Принят на баланс'),
    (11, 3, 10, '16:00', 'Принят на баланс'),
    (2,  2,  5, '10:30', 'Принята на баланс'),
    (2,  2,  1, '09:55', 'Проверка перед выдачей'),
    (4,  1,  3, '22:30', 'Не включается, отправлена в ремонт'),
    (4,  1,  2, '23:10', 'Диагностика: неисправна плата'),
    (8,  1, 15, '21:50', 'Списан: выход из строя блока питания'),
    (12, 3, 60, '14:00', 'Принят на баланс'),
    (14, 2, 45, '11:30', 'Принята на баланс')
) AS v(eq, author, days, t, txt);
