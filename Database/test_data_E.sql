-- TEST DATA for Student E's screens (Student D owns the real demo_data.sql).
-- Run in SSMS after schema.sql, on the FindIt database.

USE FindIt;
GO

INSERT INTO role VALUES (1, 'Registered User');
INSERT INTO role VALUES (2, 'Administrator');
INSERT INTO role VALUES (3, 'Staff Member');

-- password_hash = SHA-256 of the password, same as DB.HashPassword. All test users: Demo@1234
INSERT INTO users VALUES (1, 'Mona Adel',     'mona.adel@zewailcity.edu.eg',     '01000000001', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 2);
INSERT INTO users VALUES (2, 'Karim Fathy',   'karim.fathy@zewailcity.edu.eg',   '01000000002', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 3);
INSERT INTO users VALUES (3, 'Nour Hassan',   'nour.hassan@zewailcity.edu.eg',   '01000000003', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 1);
INSERT INTO users VALUES (4, 'Omar Saeed',    'omar.saeed@zewailcity.edu.eg',    '01000000004', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 1);
INSERT INTO users VALUES (5, 'Salma Youssef', 'salma.youssef@zewailcity.edu.eg', '01000000005', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 1);
INSERT INTO users VALUES (6, 'Youssef Tarek', 'youssef.tarek@zewailcity.edu.eg', '01000000006', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 1);
INSERT INTO users VALUES (7, 'Hana Magdy',    'hana.magdy@zewailcity.edu.eg',    '01000000007', '2ac4757802ddfa9540f285b04d7ba282b55f206b9a4700c11010ebc410cdb4ab', 'active', 2);

INSERT INTO category VALUES (1, 'Electronics');
INSERT INTO category VALUES (2, 'Bags');
INSERT INTO category VALUES (3, 'Keys');
INSERT INTO category VALUES (4, 'ID Cards');
INSERT INTO category VALUES (5, 'Books');
INSERT INTO category VALUES (6, 'Clothing');
INSERT INTO category VALUES (7, 'Wallets');
INSERT INTO category VALUES (8, 'Other');

INSERT INTO location VALUES (1, 'Helmy Building', 'Floor 1', 'Room 105');
INSERT INTO location VALUES (2, 'Library', 'Ground', NULL);
INSERT INTO location VALUES (3, 'Cafeteria', NULL, NULL);
INSERT INTO location VALUES (4, 'Nano Building', 'Floor 2', 'Room 210');
INSERT INTO location VALUES (5, 'Sports Hall', NULL, NULL);
INSERT INTO location VALUES (6, 'Security Office', 'Ground', 'Room G01');

INSERT INTO lost_report VALUES (1,  'Black backpack',    'Laptop sleeve inside, small keychain', 'Black',  '2026-09-08', 'resolved',       3, 2, 2);
INSERT INTO lost_report VALUES (2,  'iPhone 13',         'Blue case with a sticker',             'Blue',   '2026-09-21', 'matched',        4, 1, 3);
INSERT INTO lost_report VALUES (3,  'Car keys',          'Toyota key with a red tag',            'Silver', '2026-10-03', 'approved',       5, 3, 1);
INSERT INTO lost_report VALUES (4,  'Student ID card',   'Zewail City ID card',                  'White',  '2026-10-15', 'approved',       6, 4, 4);
INSERT INTO lost_report VALUES (5,  'Calculus textbook', 'Name written inside the cover',        'Green',  '2026-10-27', 'rejected',       3, 5, 2);
INSERT INTO lost_report VALUES (6,  'Grey hoodie',       'Size M with the university logo',      'Grey',   '2026-11-09', 'approved',       4, 6, 5);
INSERT INTO lost_report VALUES (7,  'AirPods case',      'White case, scratched on the back',    'White',  '2026-11-18', 'pending_review', 5, 1, 1);
INSERT INTO lost_report VALUES (8,  'Brown wallet',      'Bank card and some cash',              'Brown',  '2026-11-28', 'pending_review', 6, 7, 3);
INSERT INTO lost_report VALUES (9,  'USB flash drive',   '32GB, has project files',              'Black',  '2026-12-02', 'pending_review', 3, 1, 4);
INSERT INTO lost_report VALUES (10, 'Blue umbrella',     'Foldable umbrella',                    'Blue',   '2026-12-04', 'pending_review', 4, 8, 2);

INSERT INTO found_report VALUES (1,  'Black backpack', 'Found under a study table',  'Black',  '2026-09-09', 'returned',       6, 2, 2);
INSERT INTO found_report VALUES (2,  'iPhone',         'Blue case with a sticker',   'Blue',   '2026-09-22', 'claimed',        5, 1, 3);
INSERT INTO found_report VALUES (3,  'Set of keys',    'Keys with a red tag',        'Silver', '2026-10-04', 'in_storage',     4, 3, 1);
INSERT INTO found_report VALUES (4,  'Laptop charger', 'Dell charger',               'Black',  '2026-10-12', 'returned',       3, 1, 4);
INSERT INTO found_report VALUES (5,  'Scarf',          'Wool scarf',                 'Red',    '2026-10-20', 'archived',       6, 6, 5);
INSERT INTO found_report VALUES (6,  'Notebook',       'Lecture notes, no name',     'Yellow', '2026-11-05', 'in_storage',     5, 5, 2);
INSERT INTO found_report VALUES (7,  'Sunglasses',     'In a black case',            'Black',  '2026-11-14', 'approved',       6, 8, 3);
INSERT INTO found_report VALUES (8,  'ID card',        'Found near the main gate',   'White',  '2026-11-25', 'pending_review', 3, 4, 4);
INSERT INTO found_report VALUES (9,  'Headphones',     'Over-ear, wireless',         'White',  '2026-12-01', 'pending_review', 4, 1, 2);
INSERT INTO found_report VALUES (10, 'Keychain',       'Three keys on a ring',       'Silver', '2026-12-05', 'pending_review', 5, 3, 5);

--Possible duplicates, to test "View potential duplicates" (Screen 27, TA feedback #5)
--Lost 11 = same item as Lost 2 (iPhone 13), Found 11 = same item as Found 3 (Set of keys)
INSERT INTO lost_report VALUES
    (11, 'iPhone 13', 'Blue case, sticker on the back', 'Blue',   '2026-12-10', 'pending_review', 4, 1, 3);
INSERT INTO found_report VALUES
    (11, 'Keys',      'Two keys with a red tag',        'Silver', '2026-12-09', 'pending_review', 6, 3, 1);

INSERT INTO matches VALUES (1, 1, '2026-09-10', 'confirmed');
INSERT INTO matches VALUES (2, 2, '2026-09-23', 'confirmed');
INSERT INTO matches VALUES (3, 3, '2026-10-05', 'suggested');

INSERT INTO storage_record VALUES (1, '2026-09-09 14:00', 1, 6, 2);
INSERT INTO storage_record VALUES (2, '2026-09-22 16:00', 2, 6, 2);
INSERT INTO storage_record VALUES (3, '2026-10-04 12:00', 3, 6, 2);
INSERT INTO storage_record VALUES (4, '2026-10-12 10:00', 4, 6, 2);
INSERT INTO storage_record VALUES (5, '2026-10-20 11:00', 5, 6, 2);
INSERT INTO storage_record VALUES (6, '2026-11-05 13:00', 6, 6, 2);

INSERT INTO claim VALUES (1, '2026-09-11', 'Laptop sleeve inside and a small keychain', 'approved', 1, 3, 2);
INSERT INTO claim VALUES (2, '2026-09-24', 'Sticker of a cat on the back of the case', 'approved', 2, 4, 2);
INSERT INTO claim VALUES (3, '2026-10-14', 'Dell charger with tape on the cable',      'approved', 4, 3, 2);

INSERT INTO item_return VALUES (1, '2026-09-14 12:00', 'Security Office', '2026-09-14 12:10', 1, 2, 3);
INSERT INTO item_return VALUES (2, '2026-12-08 13:00', 'Security Office', NULL,               2, 2, 4);
INSERT INTO item_return VALUES (3, '2026-10-16 11:00', 'Security Office', '2026-10-16 11:20', 3, 2, 3);

-- report_review: (review_id, decision, review_date, notes, admin_user_id, lost_id, found_id)
INSERT INTO report_review VALUES (1,  'approved', '2026-09-09 10:00', 'Clear description',                1, 1,    NULL);
INSERT INTO report_review VALUES (2,  'approved', '2026-09-22 09:30', NULL,                               1, 2,    NULL);
INSERT INTO report_review VALUES (3,  'approved', '2026-10-04 11:00', NULL,                               7, 3,    NULL);
INSERT INTO report_review VALUES (4,  'approved', '2026-10-16 12:00', NULL,                               1, 4,    NULL);
INSERT INTO report_review VALUES (5,  'rejected', '2026-10-28 09:00', 'Duplicate of an older report',     7, 5,    NULL);
INSERT INTO report_review VALUES (6,  'flagged',  '2026-11-10 10:00', 'Description too short, ask owner', 1, 6,    NULL);
INSERT INTO report_review VALUES (7,  'approved', '2026-11-11 14:00', 'Owner added details',              7, 6,    NULL);
INSERT INTO report_review VALUES (8,  'flagged',  '2026-12-05 09:00', 'Location is not clear',            1, 10,   NULL);
INSERT INTO report_review VALUES (9,  'approved', '2026-09-09 15:00', NULL,                               1, NULL, 1);
INSERT INTO report_review VALUES (10, 'approved', '2026-09-22 17:00', NULL,                               1, NULL, 2);
INSERT INTO report_review VALUES (11, 'approved', '2026-10-04 13:00', NULL,                               7, NULL, 3);
INSERT INTO report_review VALUES (12, 'approved', '2026-10-12 11:00', NULL,                               7, NULL, 4);
INSERT INTO report_review VALUES (13, 'approved', '2026-10-20 12:00', NULL,                               1, NULL, 5);
INSERT INTO report_review VALUES (14, 'approved', '2026-11-05 14:00', NULL,                               1, NULL, 6);
INSERT INTO report_review VALUES (15, 'approved', '2026-11-15 10:00', NULL,                               7, NULL, 7);
INSERT INTO report_review VALUES (16, 'flagged',  '2026-12-06 09:00', 'Might be the same keys as L-3',    7, NULL, 10);
