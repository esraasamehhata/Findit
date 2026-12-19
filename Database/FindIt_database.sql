-- =====================================================================
-- FindIt - Lost and Found Management System (CIE 206, Fall 2026, Team 14)
-- Database creation script with ready sample data
-- 1) creates the database   2) creates the 15 tables   3) inserts sample data
-- Sample data: at least 20 rows in every table except ROLE (3 roles only).
-- Free text columns are NVARCHAR, so Arabic text is saved correctly.
-- The data follows the rules in the report (sections 5 and 5.2), for example:
--   * a found report is in_storage / claimed / returned / archived only if it
--     has a storage record, and it is stored only after an admin approved it
--   * an item return exists only for an approved claim
--   * a returned item resolves the owner's matched lost report
--   * a flagged report stays pending_review until it is approved or rejected
--   * staff columns hold Staff Members, admin columns hold Administrators
-- =====================================================================

CREATE DATABASE FindIt;
GO

USE FindIt;
GO

-- =====================================================================
-- PART 1: TABLES
-- =====================================================================

-- 1. ROLE (Regular Entity)
CREATE TABLE role
( role_id    INT          NOT NULL,
  role_name  VARCHAR(50)  NOT NULL UNIQUE,
  PRIMARY KEY (role_id),
  CHECK (role_name IN ('Registered User', 'Administrator', 'Staff Member')) );

-- 2. USERS (Regular Entity USER + HAS_ROLE 1:N, total for User)
--    Named 'users' because USER is a reserved word in SQL.
CREATE TABLE users
( user_id         INT           NOT NULL,
  name            NVARCHAR(120) NOT NULL,
  email           VARCHAR(150)  NOT NULL UNIQUE,
  phone           VARCHAR(30),
  password_hash   VARCHAR(255)  NOT NULL,
  account_status  VARCHAR(20)   NOT NULL DEFAULT 'active',
  role_id         INT           NOT NULL,
  PRIMARY KEY (user_id),
  FOREIGN KEY (role_id) REFERENCES role(role_id),
  CHECK (account_status IN ('active', 'suspended', 'deactivated')) );

-- 3. CATEGORY (Regular Entity)
CREATE TABLE category
( category_id  INT           NOT NULL,
  name         NVARCHAR(100) NOT NULL UNIQUE,
  PRIMARY KEY (category_id) );

-- 4. LOCATION (Regular Entity)
CREATE TABLE location
( location_id  INT           NOT NULL,
  building     NVARCHAR(100) NOT NULL,
  floor        NVARCHAR(30),
  room         NVARCHAR(50),
  PRIMARY KEY (location_id) );

-- 5. LOST_REPORT (Regular Entity + LOSES, CLASSIFIES_LOST, LAST_SEEN)
CREATE TABLE lost_report
( lost_id        INT           NOT NULL,
  item_name      NVARCHAR(150) NOT NULL,
  description    NVARCHAR(500),
  color          NVARCHAR(50),
  date_lost      DATE          NOT NULL,
  report_status  VARCHAR(20)   NOT NULL DEFAULT 'pending_review',
  user_id        INT           NOT NULL,
  category_id    INT           NOT NULL,
  location_id    INT           NOT NULL,
  PRIMARY KEY (lost_id),
  FOREIGN KEY (user_id) REFERENCES users(user_id),
  FOREIGN KEY (category_id) REFERENCES category(category_id),
  FOREIGN KEY (location_id) REFERENCES location(location_id),
  CHECK (report_status IN ('pending_review', 'approved', 'rejected', 'matched', 'resolved', 'cancelled')) );

-- 6. FOUND_REPORT (Regular Entity + FINDS, CLASSIFIES_FOUND, FOUND_AT)
CREATE TABLE found_report
( found_id       INT           NOT NULL,
  item_name      NVARCHAR(150) NOT NULL,
  description    NVARCHAR(500),
  color          NVARCHAR(50),
  date_found     DATE          NOT NULL,
  report_status  VARCHAR(20)   NOT NULL DEFAULT 'pending_review',
  user_id        INT           NOT NULL,
  category_id    INT           NOT NULL,
  location_id    INT           NOT NULL,
  PRIMARY KEY (found_id),
  FOREIGN KEY (user_id) REFERENCES users(user_id),
  FOREIGN KEY (category_id) REFERENCES category(category_id),
  FOREIGN KEY (location_id) REFERENCES location(location_id),
  CHECK (report_status IN ('pending_review', 'approved', 'rejected', 'in_storage', 'claimed', 'returned', 'archived', 'cancelled')) );

-- 7. FOUND_ITEM_IMAGE (Weak Entity identified by FOUND_REPORT via HAS)
CREATE TABLE found_item_image
( found_id   INT           NOT NULL,
  image_no   INT           NOT NULL,
  image_url  VARCHAR(500)  NOT NULL,
  PRIMARY KEY (found_id, image_no),
  FOREIGN KEY (found_id) REFERENCES found_report(found_id) );

-- 8. MATCHES (M:N Relationship between LOST_REPORT and FOUND_REPORT)
CREATE TABLE matches
( lost_id       INT          NOT NULL,
  found_id      INT          NOT NULL,
  match_date    DATE         NOT NULL,
  match_status  VARCHAR(20)  NOT NULL DEFAULT 'suggested',
  PRIMARY KEY (lost_id, found_id),
  FOREIGN KEY (lost_id) REFERENCES lost_report(lost_id),
  FOREIGN KEY (found_id) REFERENCES found_report(found_id),
  CHECK (match_status IN ('suggested', 'confirmed', 'rejected')) );

-- 9. STORAGE_RECORD (Regular Entity + STORED_IN, HOLDS, STORED_BY)
CREATE TABLE storage_record
( storage_id     INT       NOT NULL,
  stored_on      DATETIME  NOT NULL,
  found_id       INT       NOT NULL,
  location_id    INT       NOT NULL,
  staff_user_id  INT       NOT NULL,
  PRIMARY KEY (storage_id),
  FOREIGN KEY (found_id) REFERENCES found_report(found_id),
  FOREIGN KEY (location_id) REFERENCES location(location_id),
  FOREIGN KEY (staff_user_id) REFERENCES users(user_id) );

-- 10. CLAIM (Regular Entity + CLAIMED_BY total, MAKES total, ASSIGNED_TO partial)
--     A user can submit only one claim for the same found report.
CREATE TABLE claim
( claim_id           INT           NOT NULL,
  claim_date         DATE          NOT NULL,
  claim_details      NVARCHAR(500) NOT NULL,
  claim_status       VARCHAR(20)   NOT NULL DEFAULT 'pending',
  found_id           INT           NOT NULL,
  claimant_user_id   INT           NOT NULL,
  assigned_staff_id  INT,
  PRIMARY KEY (claim_id),
  UNIQUE (found_id, claimant_user_id),
  FOREIGN KEY (found_id) REFERENCES found_report(found_id),
  FOREIGN KEY (claimant_user_id) REFERENCES users(user_id),
  FOREIGN KEY (assigned_staff_id) REFERENCES users(user_id),
  CHECK (claim_status IN ('pending', 'under_review', 'escalated', 'approved', 'rejected', 'cancelled')) );

-- 11. VERIFICATION_RECORD (Regular Entity + VERIFIED_BY total, HANDLES total)
CREATE TABLE verification_record
( verification_id  INT           NOT NULL,
  result           VARCHAR(25)   NOT NULL,
  notes            NVARCHAR(500),
  claim_id         INT           NOT NULL,
  staff_user_id    INT           NOT NULL,
  PRIMARY KEY (verification_id),
  FOREIGN KEY (claim_id) REFERENCES claim(claim_id),
  FOREIGN KEY (staff_user_id) REFERENCES users(user_id),
  CHECK (result IN ('approved', 'rejected', 'escalated', 'more_info_needed')) );

-- 12. ITEM_RETURN (Regular Entity + 1:1 RESULTS_IN total, PERFORMS total, RECEIVED_BY total)
--     claim_id is UNIQUE to enforce the 1:1 relationship with CLAIM.
CREATE TABLE item_return
( return_id                  INT           NOT NULL,
  scheduled_collection_date  DATETIME      NOT NULL,
  collection_location        NVARCHAR(200) NOT NULL,
  return_date                DATETIME,
  claim_id                   INT           NOT NULL UNIQUE,
  staff_user_id              INT           NOT NULL,
  recipient_user_id          INT           NOT NULL,
  PRIMARY KEY (return_id),
  FOREIGN KEY (claim_id) REFERENCES claim(claim_id),
  FOREIGN KEY (staff_user_id) REFERENCES users(user_id),
  FOREIGN KEY (recipient_user_id) REFERENCES users(user_id) );

-- 13. NOTIFICATION (Regular Entity + RECEIVES total)
CREATE TABLE notification
( notification_id  INT           NOT NULL,
  type             VARCHAR(50)   NOT NULL,
  message          NVARCHAR(500) NOT NULL,
  sent_on          DATETIME      NOT NULL,
  user_id          INT           NOT NULL,
  PRIMARY KEY (notification_id),
  FOREIGN KEY (user_id) REFERENCES users(user_id),
  CHECK (type IN ('potential_match', 'report_review', 'claim_decision', 'collection')) );

-- 14. REPORT_REVIEW (Regular Entity + CONDUCTS total, REVIEWS_LOST partial, REVIEWS_FOUND partial)
--     Each review applies to either a lost report or a found report, never both.
CREATE TABLE report_review
( review_id      INT           NOT NULL,
  decision       VARCHAR(20)   NOT NULL,
  review_date    DATETIME      NOT NULL,
  notes          NVARCHAR(500),
  admin_user_id  INT           NOT NULL,
  lost_id        INT,
  found_id       INT,
  PRIMARY KEY (review_id),
  FOREIGN KEY (admin_user_id) REFERENCES users(user_id),
  FOREIGN KEY (lost_id) REFERENCES lost_report(lost_id),
  FOREIGN KEY (found_id) REFERENCES found_report(found_id),
  CHECK (decision IN ('approved', 'rejected', 'flagged')),
  CHECK ((lost_id IS NOT NULL AND found_id IS NULL) OR (lost_id IS NULL AND found_id IS NOT NULL)) );

-- 15. ADMIN_REVIEW (Regular Entity + DECIDES total, ESCALATED_TO total)
CREATE TABLE admin_review
( admin_review_id  INT           NOT NULL,
  decision         VARCHAR(20)   NOT NULL,
  review_date      DATETIME      NOT NULL,
  notes            NVARCHAR(500),
  admin_user_id    INT           NOT NULL,
  claim_id         INT           NOT NULL,
  PRIMARY KEY (admin_review_id),
  FOREIGN KEY (admin_user_id) REFERENCES users(user_id),
  FOREIGN KEY (claim_id) REFERENCES claim(claim_id),
  CHECK (decision IN ('approved', 'rejected')) );

GO


-- =====================================================================
-- PART 2: SAMPLE DATA
-- =====================================================================


-- ROLE (3 rows)
--   Role names are fixed by the CHECK constraint, so this table has 3 rows only.
-- (role_id, role_name)
INSERT INTO role VALUES (1, 'Registered User');
INSERT INTO role VALUES (2, 'Staff Member');
INSERT INTO role VALUES (3, 'Administrator');

-- USERS (27 rows)
--   Every password is 123456 (SHA-256 hash, same as the team file).
--   1-4 Staff Members (user 1 is the staff id used by the Staff pages),
--   5-7 Administrators, 8-27 Registered Users (26 suspended, 27 deactivated).
-- (user_id, name, email, phone, password_hash, account_status, role_id)
INSERT INTO users VALUES (1, 'Karim Fathy', 'karim.fathy@zewailcity.edu.eg', '01000000001', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 2);
INSERT INTO users VALUES (2, 'Mariam Adel', 'mariam.adel@zewailcity.edu.eg', '01000000002', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 2);
INSERT INTO users VALUES (3, 'Tamer Nabil', 'tamer.nabil@zewailcity.edu.eg', '01000000003', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 2);
INSERT INTO users VALUES (4, 'Heba Samir', 'heba.samir@zewailcity.edu.eg', '01000000004', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 2);
INSERT INTO users VALUES (5, 'Mona Khaled', 'mona.khaled@zewailcity.edu.eg', '01000000005', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 3);
INSERT INTO users VALUES (6, 'Hana Magdy', 'hana.magdy@zewailcity.edu.eg', '01000000006', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 3);
INSERT INTO users VALUES (7, 'Sherif Lotfy', 'sherif.lotfy@zewailcity.edu.eg', '01000000007', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 3);
INSERT INTO users VALUES (8, 'Nour Hassan', 'nour.hassan@zewailcity.edu.eg', '01000000008', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (9, 'Omar Saeed', 'omar.saeed@zewailcity.edu.eg', '01000000009', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (10, 'Salma Youssef', 'salma.youssef@zewailcity.edu.eg', '01000000010', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (11, 'Youssef Tarek', 'youssef.tarek@zewailcity.edu.eg', '01000000011', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (12, 'Farah Mostafa', 'farah.mostafa@zewailcity.edu.eg', '01000000012', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (13, 'Ahmed Ibrahim', 'ahmed.ibrahim@zewailcity.edu.eg', '01000000013', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (14, 'Malak Ashraf', 'malak.ashraf@zewailcity.edu.eg', '01000000014', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (15, 'Ziad Hamdy', 'ziad.hamdy@zewailcity.edu.eg', '01000000015', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (16, 'Jana Wael', 'jana.wael@zewailcity.edu.eg', '01000000016', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (17, 'Mostafa Ragab', 'mostafa.ragab@zewailcity.edu.eg', '01000000017', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (18, 'Laila Sherif', 'laila.sherif@zewailcity.edu.eg', '01000000018', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (19, 'Hassan Amr', 'hassan.amr@zewailcity.edu.eg', '01000000019', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (20, 'Rana Gamal', 'rana.gamal@zewailcity.edu.eg', '01000000020', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (21, 'Seif Ehab', 'seif.ehab@zewailcity.edu.eg', '01000000021', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (22, 'Nada Fawzy', 'nada.fawzy@zewailcity.edu.eg', '01000000022', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (23, 'Ali Mahmoud', 'ali.mahmoud@zewailcity.edu.eg', '01000000023', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (24, 'Habiba Osama', 'habiba.osama@zewailcity.edu.eg', '01000000024', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (25, 'Marwan Adel', 'marwan.adel@zewailcity.edu.eg', '01000000025', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'active', 1);
INSERT INTO users VALUES (26, 'Yara Hesham', 'yara.hesham@zewailcity.edu.eg', '01000000026', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'suspended', 1);
INSERT INTO users VALUES (27, 'Karim Ezzat', 'karim.ezzat@zewailcity.edu.eg', '01000000027', '8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92', 'deactivated', 1);

-- CATEGORY (21 rows)
-- (category_id, name)
INSERT INTO category VALUES (1, 'Electronics');
INSERT INTO category VALUES (2, 'Phones');
INSERT INTO category VALUES (3, 'Laptops & Tablets');
INSERT INTO category VALUES (4, 'Chargers & Cables');
INSERT INTO category VALUES (5, 'Headphones & Earbuds');
INSERT INTO category VALUES (6, 'Documents');
INSERT INTO category VALUES (7, 'ID Cards');
INSERT INTO category VALUES (8, 'Books & Notebooks');
INSERT INTO category VALUES (9, 'Stationery');
INSERT INTO category VALUES (10, 'Bags');
INSERT INTO category VALUES (11, 'Wallets & Purses');
INSERT INTO category VALUES (12, 'Keys');
INSERT INTO category VALUES (13, 'Accessories');
INSERT INTO category VALUES (14, 'Jewelry');
INSERT INTO category VALUES (15, 'Watches');
INSERT INTO category VALUES (16, 'Eyewear');
INSERT INTO category VALUES (17, 'Clothing');
INSERT INTO category VALUES (18, 'Sports Equipment');
INSERT INTO category VALUES (19, 'Water Bottles');
INSERT INTO category VALUES (20, 'Umbrellas');
INSERT INTO category VALUES (21, 'Other');

-- LOCATION (20 rows)
-- (location_id, building, floor, room)
INSERT INTO location VALUES (1, 'Helmy Building', 'Floor 1', 'Room 105');
INSERT INTO location VALUES (2, 'Helmy Building', 'Floor 2', 'Lab 210');
INSERT INTO location VALUES (3, 'Nano Building', 'Floor 1', 'Room 115');
INSERT INTO location VALUES (4, 'Nano Building', 'Floor 2', 'Room 210');
INSERT INTO location VALUES (5, 'Library', 'Ground', 'Reading Hall');
INSERT INTO location VALUES (6, 'Library', 'Floor 1', 'Study Rooms');
INSERT INTO location VALUES (7, 'Cafeteria', 'Ground', NULL);
INSERT INTO location VALUES (8, 'Food Court', 'Ground', NULL);
INSERT INTO location VALUES (9, 'Sports Hall', 'Ground', 'Changing Rooms');
INSERT INTO location VALUES (10, 'Football Field', NULL, NULL);
INSERT INTO location VALUES (11, 'Main Auditorium', 'Ground', NULL);
INSERT INTO location VALUES (12, 'Student Activities Center', 'Floor 1', 'Room 101');
INSERT INTO location VALUES (13, 'Engineering Building', 'Floor 3', 'Room 305');
INSERT INTO location VALUES (14, 'Engineering Building', 'Ground', 'Lab G12');
INSERT INTO location VALUES (15, 'Science Building', 'Floor 2', 'Lab 204');
INSERT INTO location VALUES (16, 'Mosque', 'Ground', NULL);
INSERT INTO location VALUES (17, 'Main Gate', NULL, NULL);
INSERT INTO location VALUES (18, 'Bus Station', NULL, NULL);
INSERT INTO location VALUES (19, 'Lost & Found Office', 'Ground', 'Storage Room A');
INSERT INTO location VALUES (20, 'Lost & Found Office', 'Ground', 'Storage Room B');

-- LOST_REPORT (32 rows)
-- (lost_id, item_name, description, color, date_lost, report_status, user_id, category_id, location_id)
INSERT INTO lost_report VALUES (1, 'Black backpack', 'Laptop sleeve inside, small keychain', 'Black', '2026-09-02', 'resolved', 8, 10, 5);
INSERT INTO lost_report VALUES (2, 'Dell laptop charger', 'Tape around the cable near the plug', 'Black', '2026-09-07', 'resolved', 9, 4, 13);
INSERT INTO lost_report VALUES (3, 'Student ID card', 'Zewail City ID card', 'White', '2026-09-14', 'resolved', 10, 7, 17);
INSERT INTO lost_report VALUES (4, 'Casio calculator', 'fx-991ES, name scratched on the back', 'Grey', '2026-09-30', 'resolved', 15, 1, 2);
INSERT INTO lost_report VALUES (5, 'Prescription glasses', 'Brown frame in a black case', 'Brown', '2026-10-08', 'resolved', 17, 16, 6);
INSERT INTO lost_report VALUES (6, 'Blue umbrella', 'Foldable, broken clip', 'Blue', '2026-10-27', 'resolved', 21, 20, 7);
INSERT INTO lost_report VALUES (7, 'Grey hoodie', 'Size M with the university logo', 'Grey', '2026-11-26', 'matched', 23, 17, 10);
INSERT INTO lost_report VALUES (8, 'Pencil case', 'Purple, has a ruler and blue pens', 'Purple', '2026-11-30', 'matched', 25, 9, 3);
INSERT INTO lost_report VALUES (9, 'iPhone 13', 'Blue case, cat sticker on the back', 'Blue', '2026-09-04', 'resolved', 12, 2, 7);
INSERT INTO lost_report VALUES (10, 'Car keys', 'Toyota key with a red tag', 'Silver', '2026-09-11', 'resolved', 16, 12, 17);
INSERT INTO lost_report VALUES (11, 'AirPods Pro', 'White case, scratched on the back', 'White', '2026-09-23', 'resolved', 20, 5, 5);
INSERT INTO lost_report VALUES (12, 'Smart watch', 'Black strap, cracked screen corner', 'Black', '2026-10-13', 'resolved', 11, 15, 9);
INSERT INTO lost_report VALUES (13, 'Silver bracelet', 'Heart charm, engraved "S.Y."', 'Silver', '2026-10-22', 'resolved', 10, 14, 16);
INSERT INTO lost_report VALUES (14, 'Football boots', 'Adidas, size 42, red laces', 'Black', '2026-11-09', 'resolved', 18, 18, 10);
INSERT INTO lost_report VALUES (15, 'Sony headphones', 'Black over-ear, left cushion torn', 'Black', '2026-11-19', 'matched', 22, 5, 11);
INSERT INTO lost_report VALUES (16, 'Laptop bag', 'HP charger and a blue notebook inside', 'Black', '2026-11-23', 'matched', 20, 10, 13);
INSERT INTO lost_report VALUES (17, 'Gold ring', 'Thin ring with a small stone', 'Gold', '2026-11-25', 'approved', 15, 14, 16);
INSERT INTO lost_report VALUES (18, 'USB flash drive', '32GB, has project files', 'Black', '2026-12-01', 'approved', 11, 1, 4);
INSERT INTO lost_report VALUES (19, 'Silver earrings', 'Small hoops', 'Silver', '2026-11-28', 'approved', 8, 14, 12);
INSERT INTO lost_report VALUES (20, 'House keys', 'Three keys on a green ring', 'Silver', '2026-12-04', 'approved', 10, 12, 5);
INSERT INTO lost_report VALUES (21, 'Green bottle', 'Plastic, green, cartoon sticker', 'Green', '2026-12-05', 'approved', 13, 19, 9);
INSERT INTO lost_report VALUES (22, 'Black wallet', 'Small wallet with a zipper', 'Black', '2026-11-12', 'approved', 12, 11, 5);
INSERT INTO lost_report VALUES (23, 'Staff ID card', 'Card in a blue holder', 'Blue', '2026-12-06', 'pending_review', 14, 7, 1);
INSERT INTO lost_report VALUES (24, 'Laptop', 'HP laptop in a grey sleeve', 'Grey', '2026-12-07', 'pending_review', 16, 3, 6);
INSERT INTO lost_report VALUES (25, 'Earbuds', 'Galaxy Buds, white case', 'White', '2026-12-08', 'pending_review', 18, 5, 8);
INSERT INTO lost_report VALUES (26, 'Bag', 'Bag', 'Black', '2026-12-02', 'pending_review', 20, 10, 11);
INSERT INTO lost_report VALUES (27, 'Ring', 'Lost it somewhere', 'Gold', '2026-12-04', 'pending_review', 22, 14, 16);
INSERT INTO lost_report VALUES (28, 'Phone', 'Phone', 'Black', '2026-10-27', 'rejected', 26, 2, 7);
INSERT INTO lost_report VALUES (29, 'Physics notebook', 'Duplicate of an earlier report', 'Red', '2026-11-05', 'rejected', 9, 8, 4);
INSERT INTO lost_report VALUES (30, 'Leather jacket', 'Found it at home', 'Brown', '2026-11-18', 'cancelled', 11, 17, 3);
INSERT INTO lost_report VALUES (31, 'Tablet stylus', 'Apple pencil, white', 'White', '2026-11-08', 'approved', 24, 13, 2);
INSERT INTO lost_report VALUES (32, 'Gym bag', 'Bag', 'Red', '2026-10-30', 'rejected', 25, 18, 9);

-- FOUND_REPORT (36 rows)
-- (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
INSERT INTO found_report VALUES (1, 'Black backpack', 'Found under a study table', 'Black', '2026-09-03', 'returned', 11, 10, 5);
INSERT INTO found_report VALUES (2, 'Laptop charger', 'Dell 65W charger', 'Black', '2026-09-08', 'returned', 14, 4, 13);
INSERT INTO found_report VALUES (3, 'Student ID card', 'Found near the main gate', 'White', '2026-09-15', 'returned', 12, 7, 17);
INSERT INTO found_report VALUES (4, 'Water bottle', 'Metal bottle with stickers', 'Blue', '2026-09-22', 'returned', 16, 19, 9);
INSERT INTO found_report VALUES (5, 'Calculator', 'Casio scientific calculator', 'Grey', '2026-10-01', 'returned', 18, 1, 2);
INSERT INTO found_report VALUES (6, 'Glasses', 'Reading glasses, brown frame', 'Brown', '2026-10-09', 'returned', 20, 16, 6);
INSERT INTO found_report VALUES (7, 'Notebook', 'Spiral notebook with lecture notes', 'Green', '2026-10-19', 'returned', 22, 8, 4);
INSERT INTO found_report VALUES (8, 'Umbrella', 'Foldable umbrella', 'Blue', '2026-10-28', 'returned', 24, 20, 7);
INSERT INTO found_report VALUES (9, 'Grey hoodie', 'Size M, university logo', 'Grey', '2026-11-27', 'claimed', 8, 17, 10);
INSERT INTO found_report VALUES (10, 'Pencil case', 'Purple pencil case with pens', 'Purple', '2026-12-01', 'claimed', 10, 9, 3);
INSERT INTO found_report VALUES (11, 'iPhone 13', 'Blue case with a sticker', 'Blue', '2026-09-05', 'returned', 9, 2, 7);
INSERT INTO found_report VALUES (12, 'Car keys', 'Toyota key with a red tag', 'Silver', '2026-09-12', 'returned', 13, 12, 17);
INSERT INTO found_report VALUES (13, 'AirPods case', 'White case, scratched', 'White', '2026-09-24', 'returned', 15, 5, 5);
INSERT INTO found_report VALUES (14, 'Brown wallet', 'Bank card and some cash', 'Brown', '2026-10-05', 'returned', 17, 11, 8);
INSERT INTO found_report VALUES (15, 'Smart watch', 'Black strap watch', 'Black', '2026-10-14', 'returned', 19, 15, 9);
INSERT INTO found_report VALUES (16, 'Silver bracelet', 'Thin bracelet with a heart charm', 'Silver', '2026-10-23', 'returned', 21, 14, 16);
INSERT INTO found_report VALUES (17, 'iPad', 'iPad in a grey cover', 'Grey', '2026-11-03', 'returned', 23, 3, 6);
INSERT INTO found_report VALUES (18, 'Football boots', 'Adidas boots, size 42', 'Black', '2026-11-10', 'returned', 25, 18, 10);
INSERT INTO found_report VALUES (19, 'Headphones', 'Over-ear, wireless', 'Black', '2026-11-20', 'claimed', 12, 5, 11);
INSERT INTO found_report VALUES (20, 'Black laptop bag', 'Laptop bag with a charger inside', 'Black', '2026-11-24', 'claimed', 16, 10, 13);
INSERT INTO found_report VALUES (21, 'Gold ring', 'Small ring, found in the mosque', 'Gold', '2026-11-26', 'in_storage', 18, 14, 16);
INSERT INTO found_report VALUES (22, 'USB flash drive', '32GB, black', 'Black', '2026-12-02', 'in_storage', 20, 1, 4);
INSERT INTO found_report VALUES (23, 'Power bank', 'White 10000mAh', 'White', '2026-12-03', 'in_storage', 22, 1, 8);
INSERT INTO found_report VALUES (24, 'Scarf', 'Wool scarf', 'Red', '2026-09-18', 'in_storage', 9, 17, 11);
INSERT INTO found_report VALUES (25, 'Jacket', 'Brown leather jacket', 'Brown', '2026-10-03', 'in_storage', 11, 17, 7);
INSERT INTO found_report VALUES (26, 'Sunglasses', 'In a black case', 'Black', '2026-10-21', 'in_storage', 13, 16, 10);
INSERT INTO found_report VALUES (27, 'Earrings', 'Pair of silver earrings', 'Silver', '2026-11-29', 'in_storage', 14, 14, 12);
INSERT INTO found_report VALUES (28, 'Textbook', 'Signals & Systems textbook', 'White', '2026-12-01', 'in_storage', 24, 8, 15);
INSERT INTO found_report VALUES (29, 'Tote bag', 'Cloth tote bag, empty', 'Beige', '2026-09-02', 'archived', 15, 10, 12);
INSERT INTO found_report VALUES (30, 'Keychain', 'Three keys on a ring', 'Silver', '2026-12-05', 'approved', 17, 12, 5);
INSERT INTO found_report VALUES (31, 'Water bottle', 'Green plastic bottle', 'Green', '2026-12-06', 'approved', 19, 19, 9);
INSERT INTO found_report VALUES (32, 'Lanyard', 'Blue lanyard with a card holder', 'Blue', '2026-12-07', 'pending_review', 21, 13, 17);
INSERT INTO found_report VALUES (33, 'Mouse', 'Wireless mouse', 'Black', '2026-12-07', 'pending_review', 23, 1, 14);
INSERT INTO found_report VALUES (34, 'Keys', 'Two keys', 'Silver', '2026-12-04', 'pending_review', 25, 12, 18);
INSERT INTO found_report VALUES (35, 'Envelope', 'Empty paper envelope', 'White', '2026-10-12', 'rejected', 26, 21, 1);
INSERT INTO found_report VALUES (36, 'Bracelet', 'Beaded bracelet', 'Multi', '2026-11-15', 'cancelled', 12, 13, 8);

-- FOUND_ITEM_IMAGE (35 rows)
--   The pictures are simple drawings in wwwroot/images/demo.
-- (found_id, image_no, image_url)
INSERT INTO found_item_image VALUES (1, 1, '/images/demo/backpack.svg');
INSERT INTO found_item_image VALUES (2, 1, '/images/demo/charger.svg');
INSERT INTO found_item_image VALUES (3, 1, '/images/demo/idcard.svg');
INSERT INTO found_item_image VALUES (4, 1, '/images/demo/bluebottle.svg');
INSERT INTO found_item_image VALUES (5, 1, '/images/demo/calculator.svg');
INSERT INTO found_item_image VALUES (6, 1, '/images/demo/glasses.svg');
INSERT INTO found_item_image VALUES (7, 1, '/images/demo/greennotebook.svg');
INSERT INTO found_item_image VALUES (8, 1, '/images/demo/umbrella.svg');
INSERT INTO found_item_image VALUES (9, 1, '/images/demo/hoodie.svg');
INSERT INTO found_item_image VALUES (10, 1, '/images/demo/pencilcase.svg');
INSERT INTO found_item_image VALUES (11, 1, '/images/demo/phone.svg');
INSERT INTO found_item_image VALUES (12, 1, '/images/demo/keys.svg');
INSERT INTO found_item_image VALUES (13, 1, '/images/demo/earbuds.svg');
INSERT INTO found_item_image VALUES (14, 1, '/images/demo/wallet.svg');
INSERT INTO found_item_image VALUES (15, 1, '/images/demo/watch.svg');
INSERT INTO found_item_image VALUES (16, 1, '/images/demo/bracelet.svg');
INSERT INTO found_item_image VALUES (17, 1, '/images/demo/tablet.svg');
INSERT INTO found_item_image VALUES (18, 1, '/images/demo/boots.svg');
INSERT INTO found_item_image VALUES (19, 1, '/images/demo/headphones.svg');
INSERT INTO found_item_image VALUES (20, 1, '/images/demo/laptopbag.svg');
INSERT INTO found_item_image VALUES (21, 1, '/images/demo/ring.svg');
INSERT INTO found_item_image VALUES (22, 1, '/images/demo/usbdrive.svg');
INSERT INTO found_item_image VALUES (23, 1, '/images/demo/powerbank.svg');
INSERT INTO found_item_image VALUES (24, 1, '/images/demo/scarf.svg');
INSERT INTO found_item_image VALUES (25, 1, '/images/demo/jacket.svg');
INSERT INTO found_item_image VALUES (26, 1, '/images/demo/sunglasses.svg');
INSERT INTO found_item_image VALUES (27, 1, '/images/demo/earrings.svg');
INSERT INTO found_item_image VALUES (28, 1, '/images/demo/textbook.svg');
INSERT INTO found_item_image VALUES (29, 1, '/images/demo/totebag.svg');
INSERT INTO found_item_image VALUES (30, 1, '/images/demo/keys.svg');
INSERT INTO found_item_image VALUES (31, 1, '/images/demo/thermos.svg');
INSERT INTO found_item_image VALUES (32, 1, '/images/demo/lanyard.svg');
INSERT INTO found_item_image VALUES (33, 1, '/images/demo/mouse.svg');
INSERT INTO found_item_image VALUES (34, 1, '/images/demo/keys.svg');
INSERT INTO found_item_image VALUES (36, 1, '/images/demo/beads.svg');

-- MATCHES (22 rows)
-- (lost_id, found_id, match_date, match_status)
INSERT INTO matches VALUES (1, 1, '2026-09-05', 'confirmed');
INSERT INTO matches VALUES (2, 2, '2026-09-10', 'confirmed');
INSERT INTO matches VALUES (3, 3, '2026-09-17', 'confirmed');
INSERT INTO matches VALUES (4, 5, '2026-10-03', 'confirmed');
INSERT INTO matches VALUES (5, 6, '2026-10-11', 'confirmed');
INSERT INTO matches VALUES (6, 8, '2026-10-30', 'confirmed');
INSERT INTO matches VALUES (7, 9, '2026-11-29', 'confirmed');
INSERT INTO matches VALUES (8, 10, '2026-12-03', 'confirmed');
INSERT INTO matches VALUES (9, 11, '2026-09-07', 'confirmed');
INSERT INTO matches VALUES (10, 12, '2026-09-14', 'confirmed');
INSERT INTO matches VALUES (11, 13, '2026-09-26', 'confirmed');
INSERT INTO matches VALUES (12, 15, '2026-10-16', 'confirmed');
INSERT INTO matches VALUES (13, 16, '2026-10-25', 'confirmed');
INSERT INTO matches VALUES (14, 18, '2026-11-12', 'confirmed');
INSERT INTO matches VALUES (15, 19, '2026-11-22', 'confirmed');
INSERT INTO matches VALUES (16, 20, '2026-11-26', 'confirmed');
INSERT INTO matches VALUES (17, 21, '2026-11-28', 'suggested');
INSERT INTO matches VALUES (18, 22, '2026-12-04', 'suggested');
INSERT INTO matches VALUES (19, 27, '2026-12-01', 'suggested');
INSERT INTO matches VALUES (20, 30, '2026-12-07', 'suggested');
INSERT INTO matches VALUES (21, 31, '2026-12-08', 'suggested');
INSERT INTO matches VALUES (1, 29, '2026-09-04', 'rejected');

-- STORAGE_RECORD (35 rows)
--   Every stored item starts in Storage Room A; some were moved to Room B later
--   (a new storage record each time, as in the report).
-- (storage_id, stored_on, found_id, location_id, staff_user_id)
INSERT INTO storage_record VALUES (1, '2026-09-04T14:00:00', 1, 19, 1);
INSERT INTO storage_record VALUES (2, '2026-09-09T14:00:00', 2, 19, 1);
INSERT INTO storage_record VALUES (3, '2026-09-16T14:00:00', 3, 19, 1);
INSERT INTO storage_record VALUES (4, '2026-09-23T14:00:00', 4, 19, 1);
INSERT INTO storage_record VALUES (5, '2026-10-02T14:00:00', 5, 19, 1);
INSERT INTO storage_record VALUES (6, '2026-10-13T11:00:00', 5, 20, 1);
INSERT INTO storage_record VALUES (7, '2026-10-10T14:00:00', 6, 19, 4);
INSERT INTO storage_record VALUES (8, '2026-10-20T14:00:00', 7, 19, 1);
INSERT INTO storage_record VALUES (9, '2026-10-29T14:00:00', 8, 19, 1);
INSERT INTO storage_record VALUES (10, '2026-11-28T14:00:00', 9, 19, 1);
INSERT INTO storage_record VALUES (11, '2026-12-02T14:00:00', 10, 19, 1);
INSERT INTO storage_record VALUES (12, '2026-09-06T14:00:00', 11, 19, 1);
INSERT INTO storage_record VALUES (13, '2026-09-13T14:00:00', 12, 19, 1);
INSERT INTO storage_record VALUES (14, '2026-09-24T11:00:00', 12, 20, 4);
INSERT INTO storage_record VALUES (15, '2026-09-25T14:00:00', 13, 19, 1);
INSERT INTO storage_record VALUES (16, '2026-10-06T14:00:00', 14, 19, 1);
INSERT INTO storage_record VALUES (17, '2026-10-15T14:00:00', 15, 19, 1);
INSERT INTO storage_record VALUES (18, '2026-10-24T14:00:00', 16, 19, 1);
INSERT INTO storage_record VALUES (19, '2026-11-04T14:00:00', 17, 19, 1);
INSERT INTO storage_record VALUES (20, '2026-11-11T14:00:00', 18, 19, 1);
INSERT INTO storage_record VALUES (21, '2026-11-21T14:00:00', 19, 19, 1);
INSERT INTO storage_record VALUES (22, '2026-11-25T14:00:00', 20, 19, 1);
INSERT INTO storage_record VALUES (23, '2026-11-27T14:00:00', 21, 19, 2);
INSERT INTO storage_record VALUES (24, '2026-12-03T14:00:00', 22, 19, 1);
INSERT INTO storage_record VALUES (25, '2026-12-04T14:00:00', 23, 19, 1);
INSERT INTO storage_record VALUES (26, '2026-09-19T14:00:00', 24, 19, 3);
INSERT INTO storage_record VALUES (27, '2026-09-30T11:00:00', 24, 20, 1);
INSERT INTO storage_record VALUES (28, '2026-10-04T14:00:00', 25, 19, 1);
INSERT INTO storage_record VALUES (29, '2026-10-15T11:00:00', 25, 20, 1);
INSERT INTO storage_record VALUES (30, '2026-10-22T14:00:00', 26, 19, 1);
INSERT INTO storage_record VALUES (31, '2026-11-02T11:00:00', 26, 20, 2);
INSERT INTO storage_record VALUES (32, '2026-11-30T14:00:00', 27, 19, 3);
INSERT INTO storage_record VALUES (33, '2026-12-02T14:00:00', 28, 19, 1);
INSERT INTO storage_record VALUES (34, '2026-09-03T14:00:00', 29, 19, 1);
INSERT INTO storage_record VALUES (35, '2026-09-14T11:00:00', 29, 20, 4);

-- CLAIM (40 rows)
--   Disputed items have two claims that were escalated; the admin decision is in admin_review.
-- (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
INSERT INTO claim VALUES (1, '2026-09-06', 'Laptop sleeve inside, small keychain', 'approved', 1, 8, 1);
INSERT INTO claim VALUES (2, '2026-09-11', 'Tape around the cable near the plug', 'approved', 2, 9, 2);
INSERT INTO claim VALUES (3, '2026-09-12', 'I think it is mine', 'rejected', 2, 15, 2);
INSERT INTO claim VALUES (4, '2026-09-18', 'Zewail City ID card', 'approved', 3, 10, 1);
INSERT INTO claim VALUES (5, '2026-09-25', 'Blue metal bottle, NASA sticker', 'approved', 4, 13, 3);
INSERT INTO claim VALUES (6, '2026-10-04', 'fx-991ES, name scratched on the back', 'approved', 5, 15, 1);
INSERT INTO claim VALUES (7, '2026-10-12', 'Brown frame in a black case', 'approved', 6, 17, 1);
INSERT INTO claim VALUES (8, '2026-10-13', 'I think it is mine', 'rejected', 6, 21, 1);
INSERT INTO claim VALUES (9, '2026-10-22', 'Green spiral notebook, name on page 1', 'approved', 7, 19, 1);
INSERT INTO claim VALUES (10, '2026-10-31', 'Foldable, broken clip', 'approved', 8, 21, 2);
INSERT INTO claim VALUES (11, '2026-11-30', 'Size M with the university logo', 'approved', 9, 23, 1);
INSERT INTO claim VALUES (12, '2026-12-04', 'Purple, has a ruler and blue pens', 'approved', 10, 25, 3);
INSERT INTO claim VALUES (13, '2026-09-08', 'Blue case, cat sticker on the back', 'approved', 11, 12, 1);
INSERT INTO claim VALUES (14, '2026-09-09', 'It is mine, I lost it the same day', 'rejected', 11, 14, 1);
INSERT INTO claim VALUES (15, '2026-09-15', 'Toyota key with a red tag', 'approved', 12, 16, 1);
INSERT INTO claim VALUES (16, '2026-09-16', 'It is mine, I lost it the same day', 'rejected', 12, 18, 1);
INSERT INTO claim VALUES (17, '2026-09-27', 'White case, scratched on the back', 'approved', 13, 20, 1);
INSERT INTO claim VALUES (18, '2026-09-28', 'It is mine, I lost it the same day', 'rejected', 13, 22, 1);
INSERT INTO claim VALUES (19, '2026-10-08', 'Leather, bank card and a family photo', 'approved', 14, 24, 2);
INSERT INTO claim VALUES (20, '2026-10-09', 'It is mine, I lost it the same day', 'rejected', 14, 8, 2);
INSERT INTO claim VALUES (21, '2026-10-17', 'Black strap, cracked screen corner', 'approved', 15, 11, 1);
INSERT INTO claim VALUES (22, '2026-10-18', 'It is mine, I lost it the same day', 'rejected', 15, 25, 1);
INSERT INTO claim VALUES (23, '2026-10-26', 'Heart charm, engraved "S.Y."', 'approved', 16, 10, 3);
INSERT INTO claim VALUES (24, '2026-10-27', 'It is mine, I lost it the same day', 'rejected', 16, 13, 3);
INSERT INTO claim VALUES (25, '2026-11-06', 'Grey smart cover, crack on top-left corner', 'approved', 17, 14, 1);
INSERT INTO claim VALUES (26, '2026-11-07', 'It is mine, I lost it the same day', 'rejected', 17, 9, 1);
INSERT INTO claim VALUES (27, '2026-11-13', 'Adidas, size 42, red laces', 'approved', 18, 18, 4);
INSERT INTO claim VALUES (28, '2026-11-14', 'It is mine, I lost it the same day', 'rejected', 18, 12, 4);
INSERT INTO claim VALUES (29, '2026-11-23', 'Black over-ear, left cushion torn', 'approved', 19, 22, 1);
INSERT INTO claim VALUES (30, '2026-11-24', 'It is mine, I lost it the same day', 'rejected', 19, 16, 1);
INSERT INTO claim VALUES (31, '2026-11-27', 'HP charger and a blue notebook inside', 'approved', 20, 20, 1);
INSERT INTO claim VALUES (32, '2026-11-28', 'It is mine, I lost it the same day', 'rejected', 20, 24, 1);
INSERT INTO claim VALUES (33, '2026-11-29', 'Thin ring with a small stone', 'escalated', 21, 15, 1);
INSERT INTO claim VALUES (34, '2026-11-30', 'It is mine, I lost it the same day', 'escalated', 21, 21, 1);
INSERT INTO claim VALUES (35, '2026-12-05', '32GB, has project files', 'pending', 22, 11, 1);
INSERT INTO claim VALUES (36, '2026-12-06', 'Anker, white, 10000mAh', 'pending', 23, 19, NULL);
INSERT INTO claim VALUES (37, '2026-09-23', 'I lost a scarf like this', 'rejected', 24, 17, 2);
INSERT INTO claim VALUES (38, '2026-10-07', 'Brown jacket, I think mine', 'cancelled', 25, 23, 3);
INSERT INTO claim VALUES (39, '2026-12-01', 'Small hoops', 'under_review', 27, 8, 1);
INSERT INTO claim VALUES (40, '2026-12-03', 'Oppenheim, highlighted pages', 'under_review', 28, 21, 1);

-- VERIFICATION_RECORD (40 rows)
-- (verification_id, result, notes, claim_id, staff_user_id)
INSERT INTO verification_record VALUES (1, 'more_info_needed', 'Ask for a detail that is not in the public report', 1, 1);
INSERT INTO verification_record VALUES (2, 'approved', 'Owner described hidden details correctly', 1, 1);
INSERT INTO verification_record VALUES (3, 'approved', 'Owner described hidden details correctly', 2, 2);
INSERT INTO verification_record VALUES (4, 'rejected', 'Could not describe the item', 3, 2);
INSERT INTO verification_record VALUES (5, 'approved', 'Owner described hidden details correctly', 4, 1);
INSERT INTO verification_record VALUES (6, 'approved', 'Owner described hidden details correctly', 5, 3);
INSERT INTO verification_record VALUES (7, 'more_info_needed', 'Ask for a detail that is not in the public report', 6, 1);
INSERT INTO verification_record VALUES (8, 'approved', 'Owner described hidden details correctly', 6, 1);
INSERT INTO verification_record VALUES (9, 'approved', 'Owner described hidden details correctly', 7, 1);
INSERT INTO verification_record VALUES (10, 'rejected', 'Could not describe the item', 8, 1);
INSERT INTO verification_record VALUES (11, 'approved', 'Owner described hidden details correctly', 9, 1);
INSERT INTO verification_record VALUES (12, 'approved', 'Owner described hidden details correctly', 10, 2);
INSERT INTO verification_record VALUES (13, 'more_info_needed', 'Ask for a detail that is not in the public report', 11, 1);
INSERT INTO verification_record VALUES (14, 'approved', 'Owner described hidden details correctly', 11, 1);
INSERT INTO verification_record VALUES (15, 'approved', 'Owner described hidden details correctly', 12, 3);
INSERT INTO verification_record VALUES (16, 'escalated', 'Two users claim the same item', 13, 1);
INSERT INTO verification_record VALUES (17, 'escalated', 'Two users claim the same item', 14, 1);
INSERT INTO verification_record VALUES (18, 'escalated', 'Two users claim the same item', 15, 1);
INSERT INTO verification_record VALUES (19, 'escalated', 'Two users claim the same item', 16, 1);
INSERT INTO verification_record VALUES (20, 'escalated', 'Two users claim the same item', 17, 1);
INSERT INTO verification_record VALUES (21, 'escalated', 'Two users claim the same item', 18, 1);
INSERT INTO verification_record VALUES (22, 'escalated', 'Two users claim the same item', 19, 2);
INSERT INTO verification_record VALUES (23, 'escalated', 'Two users claim the same item', 20, 2);
INSERT INTO verification_record VALUES (24, 'escalated', 'Two users claim the same item', 21, 1);
INSERT INTO verification_record VALUES (25, 'escalated', 'Two users claim the same item', 22, 1);
INSERT INTO verification_record VALUES (26, 'escalated', 'Two users claim the same item', 23, 3);
INSERT INTO verification_record VALUES (27, 'escalated', 'Two users claim the same item', 24, 3);
INSERT INTO verification_record VALUES (28, 'escalated', 'Two users claim the same item', 25, 1);
INSERT INTO verification_record VALUES (29, 'escalated', 'Two users claim the same item', 26, 1);
INSERT INTO verification_record VALUES (30, 'escalated', 'Two users claim the same item', 27, 4);
INSERT INTO verification_record VALUES (31, 'escalated', 'Two users claim the same item', 28, 4);
INSERT INTO verification_record VALUES (32, 'escalated', 'Two users claim the same item', 29, 1);
INSERT INTO verification_record VALUES (33, 'escalated', 'Two users claim the same item', 30, 1);
INSERT INTO verification_record VALUES (34, 'escalated', 'Two users claim the same item', 31, 1);
INSERT INTO verification_record VALUES (35, 'escalated', 'Two users claim the same item', 32, 1);
INSERT INTO verification_record VALUES (36, 'escalated', 'Two users claim the same item', 33, 1);
INSERT INTO verification_record VALUES (37, 'escalated', 'Two users claim the same item', 34, 1);
INSERT INTO verification_record VALUES (38, 'rejected', 'Wrong color and material', 37, 2);
INSERT INTO verification_record VALUES (39, 'more_info_needed', 'Please describe a detail that is not in the photo', 39, 1);
INSERT INTO verification_record VALUES (40, 'more_info_needed', 'Please describe a detail that is not in the photo', 40, 1);

-- ITEM_RETURN (20 rows)
--   return_date is NULL for collections that are scheduled but not done yet.
-- (return_id, scheduled_collection_date, collection_location, return_date, claim_id, staff_user_id, recipient_user_id)
INSERT INTO item_return VALUES (1, '2026-09-10T12:00:00', 'Lost & Found Office, Ground', '2026-09-10T12:20:00', 1, 1, 8);
INSERT INTO item_return VALUES (2, '2026-09-15T12:00:00', 'Lost & Found Office, Ground', '2026-09-15T12:20:00', 2, 2, 9);
INSERT INTO item_return VALUES (3, '2026-09-22T12:00:00', 'Lost & Found Office, Ground', '2026-09-22T12:20:00', 4, 1, 10);
INSERT INTO item_return VALUES (4, '2026-09-29T12:00:00', 'Lost & Found Office, Ground', '2026-09-29T12:20:00', 5, 3, 13);
INSERT INTO item_return VALUES (5, '2026-10-08T12:00:00', 'Lost & Found Office, Ground', '2026-10-08T12:20:00', 6, 1, 15);
INSERT INTO item_return VALUES (6, '2026-10-16T12:00:00', 'Lost & Found Office, Ground', '2026-10-16T12:20:00', 7, 1, 17);
INSERT INTO item_return VALUES (7, '2026-10-26T12:00:00', 'Lost & Found Office, Ground', '2026-10-26T12:20:00', 9, 1, 19);
INSERT INTO item_return VALUES (8, '2026-11-04T12:00:00', 'Lost & Found Office, Ground', '2026-11-04T12:20:00', 10, 2, 21);
INSERT INTO item_return VALUES (9, '2026-12-09T12:00:00', 'Lost & Found Office, Ground', NULL, 11, 1, 23);
INSERT INTO item_return VALUES (10, '2026-12-10T12:00:00', 'Lost & Found Office, Ground', NULL, 12, 3, 25);
INSERT INTO item_return VALUES (11, '2026-09-14T12:00:00', 'Lost & Found Office, Ground', '2026-09-14T12:20:00', 13, 1, 12);
INSERT INTO item_return VALUES (12, '2026-09-21T12:00:00', 'Lost & Found Office, Ground', '2026-09-21T12:20:00', 15, 1, 16);
INSERT INTO item_return VALUES (13, '2026-10-03T12:00:00', 'Lost & Found Office, Ground', '2026-10-03T12:20:00', 17, 1, 21);
INSERT INTO item_return VALUES (14, '2026-10-14T12:00:00', 'Lost & Found Office, Ground', '2026-10-14T12:20:00', 19, 2, 24);
INSERT INTO item_return VALUES (15, '2026-10-23T12:00:00', 'Lost & Found Office, Ground', '2026-10-23T12:20:00', 21, 1, 11);
INSERT INTO item_return VALUES (16, '2026-11-01T12:00:00', 'Lost & Found Office, Ground', '2026-11-01T12:20:00', 23, 3, 10);
INSERT INTO item_return VALUES (17, '2026-11-12T12:00:00', 'Lost & Found Office, Ground', '2026-11-12T12:20:00', 25, 1, 14);
INSERT INTO item_return VALUES (18, '2026-11-19T12:00:00', 'Lost & Found Office, Ground', '2026-11-19T12:20:00', 27, 4, 18);
INSERT INTO item_return VALUES (19, '2026-12-10T12:00:00', 'Lost & Found Office, Ground', NULL, 29, 1, 22);
INSERT INTO item_return VALUES (20, '2026-12-11T12:00:00', 'Lost & Found Office, Ground', NULL, 31, 1, 20);

-- REPORT_REVIEW (65 rows)
-- (review_id, decision, review_date, notes, admin_user_id, lost_id, found_id)
INSERT INTO report_review VALUES (1, 'approved', '2026-09-04T10:00:00', NULL, 6, NULL, 1);
INSERT INTO report_review VALUES (2, 'approved', '2026-09-03T09:30:00', NULL, 7, 1, NULL);
INSERT INTO report_review VALUES (3, 'approved', '2026-09-09T10:00:00', NULL, 5, NULL, 2);
INSERT INTO report_review VALUES (4, 'approved', '2026-09-08T09:30:00', NULL, 6, 2, NULL);
INSERT INTO report_review VALUES (5, 'approved', '2026-09-16T10:00:00', NULL, 7, NULL, 3);
INSERT INTO report_review VALUES (6, 'approved', '2026-09-15T09:30:00', NULL, 5, 3, NULL);
INSERT INTO report_review VALUES (7, 'approved', '2026-09-23T10:00:00', NULL, 6, NULL, 4);
INSERT INTO report_review VALUES (8, 'approved', '2026-10-02T10:00:00', NULL, 7, NULL, 5);
INSERT INTO report_review VALUES (9, 'approved', '2026-10-01T09:30:00', NULL, 5, 4, NULL);
INSERT INTO report_review VALUES (10, 'approved', '2026-10-10T10:00:00', NULL, 6, NULL, 6);
INSERT INTO report_review VALUES (11, 'approved', '2026-10-09T09:30:00', NULL, 7, 5, NULL);
INSERT INTO report_review VALUES (12, 'approved', '2026-10-20T10:00:00', NULL, 5, NULL, 7);
INSERT INTO report_review VALUES (13, 'approved', '2026-10-29T10:00:00', NULL, 6, NULL, 8);
INSERT INTO report_review VALUES (14, 'approved', '2026-10-28T09:30:00', NULL, 7, 6, NULL);
INSERT INTO report_review VALUES (15, 'approved', '2026-11-28T10:00:00', NULL, 5, NULL, 9);
INSERT INTO report_review VALUES (16, 'approved', '2026-11-27T09:30:00', NULL, 6, 7, NULL);
INSERT INTO report_review VALUES (17, 'approved', '2026-12-02T10:00:00', NULL, 7, NULL, 10);
INSERT INTO report_review VALUES (18, 'approved', '2026-12-01T09:30:00', NULL, 5, 8, NULL);
INSERT INTO report_review VALUES (19, 'approved', '2026-09-06T10:00:00', NULL, 6, NULL, 11);
INSERT INTO report_review VALUES (20, 'approved', '2026-09-05T09:30:00', NULL, 7, 9, NULL);
INSERT INTO report_review VALUES (21, 'approved', '2026-09-13T10:00:00', NULL, 5, NULL, 12);
INSERT INTO report_review VALUES (22, 'approved', '2026-09-12T09:30:00', NULL, 6, 10, NULL);
INSERT INTO report_review VALUES (23, 'approved', '2026-09-25T10:00:00', NULL, 7, NULL, 13);
INSERT INTO report_review VALUES (24, 'approved', '2026-09-24T09:30:00', NULL, 5, 11, NULL);
INSERT INTO report_review VALUES (25, 'approved', '2026-10-06T10:00:00', NULL, 6, NULL, 14);
INSERT INTO report_review VALUES (26, 'approved', '2026-10-15T10:00:00', NULL, 7, NULL, 15);
INSERT INTO report_review VALUES (27, 'approved', '2026-10-14T09:30:00', NULL, 5, 12, NULL);
INSERT INTO report_review VALUES (28, 'approved', '2026-10-24T10:00:00', NULL, 6, NULL, 16);
INSERT INTO report_review VALUES (29, 'approved', '2026-10-23T09:30:00', NULL, 7, 13, NULL);
INSERT INTO report_review VALUES (30, 'approved', '2026-11-04T10:00:00', NULL, 5, NULL, 17);
INSERT INTO report_review VALUES (31, 'approved', '2026-11-11T10:00:00', NULL, 6, NULL, 18);
INSERT INTO report_review VALUES (32, 'approved', '2026-11-10T09:30:00', NULL, 7, 14, NULL);
INSERT INTO report_review VALUES (33, 'approved', '2026-11-21T10:00:00', NULL, 5, NULL, 19);
INSERT INTO report_review VALUES (34, 'approved', '2026-11-20T09:30:00', NULL, 6, 15, NULL);
INSERT INTO report_review VALUES (35, 'approved', '2026-11-25T10:00:00', NULL, 7, NULL, 20);
INSERT INTO report_review VALUES (36, 'approved', '2026-11-24T09:30:00', NULL, 5, 16, NULL);
INSERT INTO report_review VALUES (37, 'approved', '2026-11-27T10:00:00', NULL, 6, NULL, 21);
INSERT INTO report_review VALUES (38, 'approved', '2026-11-26T09:30:00', NULL, 7, 17, NULL);
INSERT INTO report_review VALUES (39, 'approved', '2026-12-03T10:00:00', NULL, 5, NULL, 22);
INSERT INTO report_review VALUES (40, 'approved', '2026-12-02T09:30:00', NULL, 6, 18, NULL);
INSERT INTO report_review VALUES (41, 'approved', '2026-12-04T10:00:00', NULL, 7, NULL, 23);
INSERT INTO report_review VALUES (42, 'approved', '2026-09-19T10:00:00', NULL, 5, NULL, 24);
INSERT INTO report_review VALUES (43, 'approved', '2026-10-04T10:00:00', NULL, 6, NULL, 25);
INSERT INTO report_review VALUES (44, 'approved', '2026-10-22T10:00:00', NULL, 7, NULL, 26);
INSERT INTO report_review VALUES (45, 'approved', '2026-11-30T10:00:00', NULL, 5, NULL, 27);
INSERT INTO report_review VALUES (46, 'approved', '2026-11-29T09:30:00', NULL, 6, 19, NULL);
INSERT INTO report_review VALUES (47, 'approved', '2026-12-02T10:00:00', NULL, 7, NULL, 28);
INSERT INTO report_review VALUES (48, 'approved', '2026-09-03T10:00:00', NULL, 5, NULL, 29);
INSERT INTO report_review VALUES (49, 'approved', '2026-12-06T10:00:00', NULL, 6, NULL, 30);
INSERT INTO report_review VALUES (50, 'approved', '2026-12-05T09:30:00', NULL, 7, 20, NULL);
INSERT INTO report_review VALUES (51, 'approved', '2026-12-07T10:00:00', NULL, 5, NULL, 31);
INSERT INTO report_review VALUES (52, 'approved', '2026-12-06T09:30:00', NULL, 6, 21, NULL);
INSERT INTO report_review VALUES (53, 'flagged', '2026-12-05T09:00:00', 'Location is not clear, ask the finder', 7, NULL, 34);
INSERT INTO report_review VALUES (54, 'rejected', '2026-10-13T10:00:00', 'Not a lost item', 5, NULL, 35);
INSERT INTO report_review VALUES (55, 'approved', '2026-11-16T10:00:00', NULL, 6, NULL, 36);
INSERT INTO report_review VALUES (56, 'approved', '2026-11-13T09:00:00', NULL, 7, 22, NULL);
INSERT INTO report_review VALUES (57, 'flagged', '2026-12-03T09:00:00', 'Description too short, ask the owner', 5, 26, NULL);
INSERT INTO report_review VALUES (58, 'flagged', '2026-12-05T09:00:00', 'Description too short, ask the owner', 6, 27, NULL);
INSERT INTO report_review VALUES (59, 'rejected', '2026-10-28T09:00:00', 'No identifying details', 7, 28, NULL);
INSERT INTO report_review VALUES (60, 'rejected', '2026-11-06T09:00:00', 'Duplicate of an older report', 5, 29, NULL);
INSERT INTO report_review VALUES (61, 'approved', '2026-11-19T09:00:00', NULL, 6, 30, NULL);
INSERT INTO report_review VALUES (62, 'flagged', '2026-11-09T09:00:00', 'Which building? ask the owner', 7, 31, NULL);
INSERT INTO report_review VALUES (63, 'approved', '2026-11-10T12:00:00', 'Owner added the building', 5, 31, NULL);
INSERT INTO report_review VALUES (64, 'flagged', '2026-10-31T09:00:00', 'Description too short', 6, 32, NULL);
INSERT INTO report_review VALUES (65, 'rejected', '2026-11-02T10:00:00', 'Owner did not add details', 7, 32, NULL);

-- ADMIN_REVIEW (20 rows)
-- (admin_review_id, decision, review_date, notes, admin_user_id, claim_id)
INSERT INTO admin_review VALUES (1, 'approved', '2026-09-12T10:00:00', 'Owner gave the hidden details and a photo', 7, 13);
INSERT INTO admin_review VALUES (2, 'rejected', '2026-09-12T10:05:00', 'Description did not match', 7, 14);
INSERT INTO admin_review VALUES (3, 'approved', '2026-09-19T10:00:00', 'Owner gave the hidden details and a photo', 5, 15);
INSERT INTO admin_review VALUES (4, 'rejected', '2026-09-19T10:05:00', 'Description did not match', 5, 16);
INSERT INTO admin_review VALUES (5, 'approved', '2026-10-01T10:00:00', 'Owner gave the hidden details and a photo', 6, 17);
INSERT INTO admin_review VALUES (6, 'rejected', '2026-10-01T10:05:00', 'Description did not match', 6, 18);
INSERT INTO admin_review VALUES (7, 'approved', '2026-10-12T10:00:00', 'Owner gave the hidden details and a photo', 7, 19);
INSERT INTO admin_review VALUES (8, 'rejected', '2026-10-12T10:05:00', 'Description did not match', 7, 20);
INSERT INTO admin_review VALUES (9, 'approved', '2026-10-21T10:00:00', 'Owner gave the hidden details and a photo', 5, 21);
INSERT INTO admin_review VALUES (10, 'rejected', '2026-10-21T10:05:00', 'Description did not match', 5, 22);
INSERT INTO admin_review VALUES (11, 'approved', '2026-10-30T10:00:00', 'Owner gave the hidden details and a photo', 6, 23);
INSERT INTO admin_review VALUES (12, 'rejected', '2026-10-30T10:05:00', 'Description did not match', 6, 24);
INSERT INTO admin_review VALUES (13, 'approved', '2026-11-10T10:00:00', 'Owner gave the hidden details and a photo', 7, 25);
INSERT INTO admin_review VALUES (14, 'rejected', '2026-11-10T10:05:00', 'Description did not match', 7, 26);
INSERT INTO admin_review VALUES (15, 'approved', '2026-11-17T10:00:00', 'Owner gave the hidden details and a photo', 5, 27);
INSERT INTO admin_review VALUES (16, 'rejected', '2026-11-17T10:05:00', 'Description did not match', 5, 28);
INSERT INTO admin_review VALUES (17, 'approved', '2026-11-27T10:00:00', 'Owner gave the hidden details and a photo', 6, 29);
INSERT INTO admin_review VALUES (18, 'rejected', '2026-11-27T10:05:00', 'Description did not match', 6, 30);
INSERT INTO admin_review VALUES (19, 'approved', '2026-12-01T10:00:00', 'Owner gave the hidden details and a photo', 7, 31);
INSERT INTO admin_review VALUES (20, 'rejected', '2026-12-01T10:05:00', 'Description did not match', 7, 32);

-- NOTIFICATION (166 rows)
--   One notification for every review, match, claim decision and collection, in time order.
-- (notification_id, type, message, sent_on, user_id)
INSERT INTO notification VALUES (1, 'report_review', 'Your lost report "Black backpack" was approved.', '2026-09-03T09:30:00', 8);
INSERT INTO notification VALUES (2, 'report_review', 'Your found report "Tote bag" was approved.', '2026-09-03T10:00:00', 15);
INSERT INTO notification VALUES (3, 'report_review', 'Your found report "Black backpack" was approved.', '2026-09-04T10:00:00', 11);
INSERT INTO notification VALUES (4, 'report_review', 'Your lost report "iPhone 13" was approved.', '2026-09-05T09:30:00', 12);
INSERT INTO notification VALUES (5, 'potential_match', 'A found item "Black backpack" may match your lost report "Black backpack".', '2026-09-05T12:00:00', 8);
INSERT INTO notification VALUES (6, 'report_review', 'Your found report "iPhone 13" was approved.', '2026-09-06T10:00:00', 9);
INSERT INTO notification VALUES (7, 'claim_decision', 'Your claim CL-1 (Black backpack) was waiting for more details from you.', '2026-09-07T10:00:00', 8);
INSERT INTO notification VALUES (8, 'potential_match', 'A found item "iPhone 13" may match your lost report "iPhone 13".', '2026-09-07T12:00:00', 12);
INSERT INTO notification VALUES (9, 'report_review', 'Your lost report "Dell laptop charger" was approved.', '2026-09-08T09:30:00', 9);
INSERT INTO notification VALUES (10, 'claim_decision', 'Your claim CL-1 (Black backpack) was approved.', '2026-09-08T11:00:00', 8);
INSERT INTO notification VALUES (11, 'collection', 'Collect "Black backpack" from the Lost & Found Office on 2026-09-10 at 12:00.', '2026-09-08T15:00:00', 8);
INSERT INTO notification VALUES (12, 'report_review', 'Your found report "Laptop charger" was approved.', '2026-09-09T10:00:00', 14);
INSERT INTO notification VALUES (13, 'potential_match', 'A found item "Laptop charger" may match your lost report "Dell laptop charger".', '2026-09-10T12:00:00', 9);
INSERT INTO notification VALUES (14, 'claim_decision', 'Your claim CL-13 (iPhone 13) was sent to an administrator.', '2026-09-10T13:00:00', 12);
INSERT INTO notification VALUES (15, 'claim_decision', 'Your claim CL-14 (iPhone 13) was sent to an administrator.', '2026-09-10T13:00:00', 14);
INSERT INTO notification VALUES (16, 'report_review', 'Your lost report "Car keys" was approved.', '2026-09-12T09:30:00', 16);
INSERT INTO notification VALUES (17, 'claim_decision', 'Your claim CL-13 (iPhone 13) was approved.', '2026-09-12T10:00:00', 12);
INSERT INTO notification VALUES (18, 'claim_decision', 'Your claim CL-14 (iPhone 13) was rejected.', '2026-09-12T10:05:00', 14);
INSERT INTO notification VALUES (19, 'collection', 'Collect "iPhone 13" from the Lost & Found Office on 2026-09-14 at 12:00.', '2026-09-12T15:00:00', 12);
INSERT INTO notification VALUES (20, 'report_review', 'Your found report "Car keys" was approved.', '2026-09-13T10:00:00', 13);
INSERT INTO notification VALUES (21, 'claim_decision', 'Your claim CL-2 (Laptop charger) was approved.', '2026-09-13T11:00:00', 9);
INSERT INTO notification VALUES (22, 'claim_decision', 'Your claim CL-3 (Laptop charger) was rejected.', '2026-09-13T11:30:00', 15);
INSERT INTO notification VALUES (23, 'collection', 'Collect "Laptop charger" from the Lost & Found Office on 2026-09-15 at 12:00.', '2026-09-13T15:00:00', 9);
INSERT INTO notification VALUES (24, 'potential_match', 'A found item "Car keys" may match your lost report "Car keys".', '2026-09-14T12:00:00', 16);
INSERT INTO notification VALUES (25, 'report_review', 'Your lost report "Student ID card" was approved.', '2026-09-15T09:30:00', 10);
INSERT INTO notification VALUES (26, 'report_review', 'Your found report "Student ID card" was approved.', '2026-09-16T10:00:00', 12);
INSERT INTO notification VALUES (27, 'potential_match', 'A found item "Student ID card" may match your lost report "Student ID card".', '2026-09-17T12:00:00', 10);
INSERT INTO notification VALUES (28, 'claim_decision', 'Your claim CL-15 (Car keys) was sent to an administrator.', '2026-09-17T13:00:00', 16);
INSERT INTO notification VALUES (29, 'claim_decision', 'Your claim CL-16 (Car keys) was sent to an administrator.', '2026-09-17T13:00:00', 18);
INSERT INTO notification VALUES (30, 'claim_decision', 'Your claim CL-15 (Car keys) was approved.', '2026-09-19T10:00:00', 16);
INSERT INTO notification VALUES (31, 'report_review', 'Your found report "Scarf" was approved.', '2026-09-19T10:00:00', 9);
INSERT INTO notification VALUES (32, 'claim_decision', 'Your claim CL-16 (Car keys) was rejected.', '2026-09-19T10:05:00', 18);
INSERT INTO notification VALUES (33, 'collection', 'Collect "Car keys" from the Lost & Found Office on 2026-09-21 at 12:00.', '2026-09-19T15:00:00', 16);
INSERT INTO notification VALUES (34, 'claim_decision', 'Your claim CL-4 (Student ID card) was approved.', '2026-09-20T11:00:00', 10);
INSERT INTO notification VALUES (35, 'collection', 'Collect "Student ID card" from the Lost & Found Office on 2026-09-22 at 12:00.', '2026-09-20T15:00:00', 10);
INSERT INTO notification VALUES (36, 'report_review', 'Your found report "Water bottle" was approved.', '2026-09-23T10:00:00', 16);
INSERT INTO notification VALUES (37, 'report_review', 'Your lost report "AirPods Pro" was approved.', '2026-09-24T09:30:00', 20);
INSERT INTO notification VALUES (38, 'claim_decision', 'Your claim CL-37 (Scarf) was rejected.', '2026-09-24T12:00:00', 17);
INSERT INTO notification VALUES (39, 'report_review', 'Your found report "AirPods case" was approved.', '2026-09-25T10:00:00', 15);
INSERT INTO notification VALUES (40, 'potential_match', 'A found item "AirPods case" may match your lost report "AirPods Pro".', '2026-09-26T12:00:00', 20);
INSERT INTO notification VALUES (41, 'claim_decision', 'Your claim CL-5 (Water bottle) was approved.', '2026-09-27T11:00:00', 13);
INSERT INTO notification VALUES (42, 'collection', 'Collect "Water bottle" from the Lost & Found Office on 2026-09-29 at 12:00.', '2026-09-27T15:00:00', 13);
INSERT INTO notification VALUES (43, 'claim_decision', 'Your claim CL-17 (AirPods case) was sent to an administrator.', '2026-09-29T13:00:00', 20);
INSERT INTO notification VALUES (44, 'claim_decision', 'Your claim CL-18 (AirPods case) was sent to an administrator.', '2026-09-29T13:00:00', 22);
INSERT INTO notification VALUES (45, 'report_review', 'Your lost report "Casio calculator" was approved.', '2026-10-01T09:30:00', 15);
INSERT INTO notification VALUES (46, 'claim_decision', 'Your claim CL-17 (AirPods case) was approved.', '2026-10-01T10:00:00', 20);
INSERT INTO notification VALUES (47, 'claim_decision', 'Your claim CL-18 (AirPods case) was rejected.', '2026-10-01T10:05:00', 22);
INSERT INTO notification VALUES (48, 'collection', 'Collect "AirPods case" from the Lost & Found Office on 2026-10-03 at 12:00.', '2026-10-01T15:00:00', 20);
INSERT INTO notification VALUES (49, 'report_review', 'Your found report "Calculator" was approved.', '2026-10-02T10:00:00', 18);
INSERT INTO notification VALUES (50, 'potential_match', 'A found item "Calculator" may match your lost report "Casio calculator".', '2026-10-03T12:00:00', 15);
INSERT INTO notification VALUES (51, 'report_review', 'Your found report "Jacket" was approved.', '2026-10-04T10:00:00', 11);
INSERT INTO notification VALUES (52, 'claim_decision', 'Your claim CL-6 (Calculator) was waiting for more details from you.', '2026-10-05T10:00:00', 15);
INSERT INTO notification VALUES (53, 'report_review', 'Your found report "Brown wallet" was approved.', '2026-10-06T10:00:00', 17);
INSERT INTO notification VALUES (54, 'claim_decision', 'Your claim CL-6 (Calculator) was approved.', '2026-10-06T11:00:00', 15);
INSERT INTO notification VALUES (55, 'collection', 'Collect "Calculator" from the Lost & Found Office on 2026-10-08 at 12:00.', '2026-10-06T15:00:00', 15);
INSERT INTO notification VALUES (56, 'report_review', 'Your lost report "Prescription glasses" was approved.', '2026-10-09T09:30:00', 17);
INSERT INTO notification VALUES (57, 'report_review', 'Your found report "Glasses" was approved.', '2026-10-10T10:00:00', 20);
INSERT INTO notification VALUES (58, 'claim_decision', 'Your claim CL-19 (Brown wallet) was sent to an administrator.', '2026-10-10T13:00:00', 24);
INSERT INTO notification VALUES (59, 'claim_decision', 'Your claim CL-20 (Brown wallet) was sent to an administrator.', '2026-10-10T13:00:00', 8);
INSERT INTO notification VALUES (60, 'potential_match', 'A found item "Glasses" may match your lost report "Prescription glasses".', '2026-10-11T12:00:00', 17);
INSERT INTO notification VALUES (61, 'claim_decision', 'Your claim CL-19 (Brown wallet) was approved.', '2026-10-12T10:00:00', 24);
INSERT INTO notification VALUES (62, 'claim_decision', 'Your claim CL-20 (Brown wallet) was rejected.', '2026-10-12T10:05:00', 8);
INSERT INTO notification VALUES (63, 'collection', 'Collect "Brown wallet" from the Lost & Found Office on 2026-10-14 at 12:00.', '2026-10-12T15:00:00', 24);
INSERT INTO notification VALUES (64, 'report_review', 'Your found report "Envelope" was rejected: Not a lost item.', '2026-10-13T10:00:00', 26);
INSERT INTO notification VALUES (65, 'report_review', 'Your lost report "Smart watch" was approved.', '2026-10-14T09:30:00', 11);
INSERT INTO notification VALUES (66, 'claim_decision', 'Your claim CL-7 (Glasses) was approved.', '2026-10-14T11:00:00', 17);
INSERT INTO notification VALUES (67, 'claim_decision', 'Your claim CL-8 (Glasses) was rejected.', '2026-10-14T11:30:00', 21);
INSERT INTO notification VALUES (68, 'collection', 'Collect "Glasses" from the Lost & Found Office on 2026-10-16 at 12:00.', '2026-10-14T15:00:00', 17);
INSERT INTO notification VALUES (69, 'report_review', 'Your found report "Smart watch" was approved.', '2026-10-15T10:00:00', 19);
INSERT INTO notification VALUES (70, 'potential_match', 'A found item "Smart watch" may match your lost report "Smart watch".', '2026-10-16T12:00:00', 11);
INSERT INTO notification VALUES (71, 'claim_decision', 'Your claim CL-21 (Smart watch) was sent to an administrator.', '2026-10-19T13:00:00', 11);
INSERT INTO notification VALUES (72, 'claim_decision', 'Your claim CL-22 (Smart watch) was sent to an administrator.', '2026-10-19T13:00:00', 25);
INSERT INTO notification VALUES (73, 'report_review', 'Your found report "Notebook" was approved.', '2026-10-20T10:00:00', 22);
INSERT INTO notification VALUES (74, 'claim_decision', 'Your claim CL-21 (Smart watch) was approved.', '2026-10-21T10:00:00', 11);
INSERT INTO notification VALUES (75, 'claim_decision', 'Your claim CL-22 (Smart watch) was rejected.', '2026-10-21T10:05:00', 25);
INSERT INTO notification VALUES (76, 'collection', 'Collect "Smart watch" from the Lost & Found Office on 2026-10-23 at 12:00.', '2026-10-21T15:00:00', 11);
INSERT INTO notification VALUES (77, 'report_review', 'Your found report "Sunglasses" was approved.', '2026-10-22T10:00:00', 13);
INSERT INTO notification VALUES (78, 'report_review', 'Your lost report "Silver bracelet" was approved.', '2026-10-23T09:30:00', 10);
INSERT INTO notification VALUES (79, 'report_review', 'Your found report "Silver bracelet" was approved.', '2026-10-24T10:00:00', 21);
INSERT INTO notification VALUES (80, 'claim_decision', 'Your claim CL-9 (Notebook) was approved.', '2026-10-24T11:00:00', 19);
INSERT INTO notification VALUES (81, 'collection', 'Collect "Notebook" from the Lost & Found Office on 2026-10-26 at 12:00.', '2026-10-24T15:00:00', 19);
INSERT INTO notification VALUES (82, 'potential_match', 'A found item "Silver bracelet" may match your lost report "Silver bracelet".', '2026-10-25T12:00:00', 10);
INSERT INTO notification VALUES (83, 'report_review', 'Your lost report "Phone" was rejected: No identifying details.', '2026-10-28T09:00:00', 26);
INSERT INTO notification VALUES (84, 'report_review', 'Your lost report "Blue umbrella" was approved.', '2026-10-28T09:30:00', 21);
INSERT INTO notification VALUES (85, 'claim_decision', 'Your claim CL-23 (Silver bracelet) was sent to an administrator.', '2026-10-28T13:00:00', 10);
INSERT INTO notification VALUES (86, 'claim_decision', 'Your claim CL-24 (Silver bracelet) was sent to an administrator.', '2026-10-28T13:00:00', 13);
INSERT INTO notification VALUES (87, 'report_review', 'Your found report "Umbrella" was approved.', '2026-10-29T10:00:00', 24);
INSERT INTO notification VALUES (88, 'claim_decision', 'Your claim CL-23 (Silver bracelet) was approved.', '2026-10-30T10:00:00', 10);
INSERT INTO notification VALUES (89, 'claim_decision', 'Your claim CL-24 (Silver bracelet) was rejected.', '2026-10-30T10:05:00', 13);
INSERT INTO notification VALUES (90, 'potential_match', 'A found item "Umbrella" may match your lost report "Blue umbrella".', '2026-10-30T12:00:00', 21);
INSERT INTO notification VALUES (91, 'collection', 'Collect "Silver bracelet" from the Lost & Found Office on 2026-11-01 at 12:00.', '2026-10-30T15:00:00', 10);
INSERT INTO notification VALUES (92, 'report_review', 'Your lost report "Gym bag" was flagged: Description too short.', '2026-10-31T09:00:00', 25);
INSERT INTO notification VALUES (93, 'report_review', 'Your lost report "Gym bag" was rejected: Owner did not add details.', '2026-11-02T10:00:00', 25);
INSERT INTO notification VALUES (94, 'claim_decision', 'Your claim CL-10 (Umbrella) was approved.', '2026-11-02T11:00:00', 21);
INSERT INTO notification VALUES (95, 'collection', 'Collect "Umbrella" from the Lost & Found Office on 2026-11-04 at 12:00.', '2026-11-02T15:00:00', 21);
INSERT INTO notification VALUES (96, 'report_review', 'Your found report "iPad" was approved.', '2026-11-04T10:00:00', 23);
INSERT INTO notification VALUES (97, 'report_review', 'Your lost report "Physics notebook" was rejected: Duplicate of an older report.', '2026-11-06T09:00:00', 9);
INSERT INTO notification VALUES (98, 'claim_decision', 'Your claim CL-25 (iPad) was sent to an administrator.', '2026-11-08T13:00:00', 14);
INSERT INTO notification VALUES (99, 'claim_decision', 'Your claim CL-26 (iPad) was sent to an administrator.', '2026-11-08T13:00:00', 9);
INSERT INTO notification VALUES (100, 'report_review', 'Your lost report "Tablet stylus" was flagged: Which building? ask the owner.', '2026-11-09T09:00:00', 24);
INSERT INTO notification VALUES (101, 'report_review', 'Your lost report "Football boots" was approved.', '2026-11-10T09:30:00', 18);
INSERT INTO notification VALUES (102, 'claim_decision', 'Your claim CL-25 (iPad) was approved.', '2026-11-10T10:00:00', 14);
INSERT INTO notification VALUES (103, 'claim_decision', 'Your claim CL-26 (iPad) was rejected.', '2026-11-10T10:05:00', 9);
INSERT INTO notification VALUES (104, 'report_review', 'Your lost report "Tablet stylus" was approved.', '2026-11-10T12:00:00', 24);
INSERT INTO notification VALUES (105, 'collection', 'Collect "iPad" from the Lost & Found Office on 2026-11-12 at 12:00.', '2026-11-10T15:00:00', 14);
INSERT INTO notification VALUES (106, 'report_review', 'Your found report "Football boots" was approved.', '2026-11-11T10:00:00', 25);
INSERT INTO notification VALUES (107, 'potential_match', 'A found item "Football boots" may match your lost report "Football boots".', '2026-11-12T12:00:00', 18);
INSERT INTO notification VALUES (108, 'report_review', 'Your lost report "Black wallet" was approved.', '2026-11-13T09:00:00', 12);
INSERT INTO notification VALUES (109, 'claim_decision', 'Your claim CL-27 (Football boots) was sent to an administrator.', '2026-11-15T13:00:00', 18);
INSERT INTO notification VALUES (110, 'claim_decision', 'Your claim CL-28 (Football boots) was sent to an administrator.', '2026-11-15T13:00:00', 12);
INSERT INTO notification VALUES (111, 'report_review', 'Your found report "Bracelet" was approved.', '2026-11-16T10:00:00', 12);
INSERT INTO notification VALUES (112, 'claim_decision', 'Your claim CL-27 (Football boots) was approved.', '2026-11-17T10:00:00', 18);
INSERT INTO notification VALUES (113, 'claim_decision', 'Your claim CL-28 (Football boots) was rejected.', '2026-11-17T10:05:00', 12);
INSERT INTO notification VALUES (114, 'collection', 'Collect "Football boots" from the Lost & Found Office on 2026-11-19 at 12:00.', '2026-11-17T15:00:00', 18);
INSERT INTO notification VALUES (115, 'report_review', 'Your lost report "Leather jacket" was approved.', '2026-11-19T09:00:00', 11);
INSERT INTO notification VALUES (116, 'report_review', 'Your lost report "Sony headphones" was approved.', '2026-11-20T09:30:00', 22);
INSERT INTO notification VALUES (117, 'report_review', 'Your found report "Headphones" was approved.', '2026-11-21T10:00:00', 12);
INSERT INTO notification VALUES (118, 'potential_match', 'A found item "Headphones" may match your lost report "Sony headphones".', '2026-11-22T12:00:00', 22);
INSERT INTO notification VALUES (119, 'report_review', 'Your lost report "Laptop bag" was approved.', '2026-11-24T09:30:00', 20);
INSERT INTO notification VALUES (120, 'report_review', 'Your found report "Black laptop bag" was approved.', '2026-11-25T10:00:00', 16);
INSERT INTO notification VALUES (121, 'claim_decision', 'Your claim CL-29 (Headphones) was sent to an administrator.', '2026-11-25T13:00:00', 22);
INSERT INTO notification VALUES (122, 'claim_decision', 'Your claim CL-30 (Headphones) was sent to an administrator.', '2026-11-25T13:00:00', 16);
INSERT INTO notification VALUES (123, 'report_review', 'Your lost report "Gold ring" was approved.', '2026-11-26T09:30:00', 15);
INSERT INTO notification VALUES (124, 'potential_match', 'A found item "Black laptop bag" may match your lost report "Laptop bag".', '2026-11-26T12:00:00', 20);
INSERT INTO notification VALUES (125, 'report_review', 'Your lost report "Grey hoodie" was approved.', '2026-11-27T09:30:00', 23);
INSERT INTO notification VALUES (126, 'claim_decision', 'Your claim CL-29 (Headphones) was approved.', '2026-11-27T10:00:00', 22);
INSERT INTO notification VALUES (127, 'report_review', 'Your found report "Gold ring" was approved.', '2026-11-27T10:00:00', 18);
INSERT INTO notification VALUES (128, 'claim_decision', 'Your claim CL-30 (Headphones) was rejected.', '2026-11-27T10:05:00', 16);
INSERT INTO notification VALUES (129, 'collection', 'Collect "Headphones" from the Lost & Found Office on 2026-12-10 at 12:00.', '2026-11-27T15:00:00', 22);
INSERT INTO notification VALUES (130, 'report_review', 'Your found report "Grey hoodie" was approved.', '2026-11-28T10:00:00', 8);
INSERT INTO notification VALUES (131, 'potential_match', 'A found item "Gold ring" may match your lost report "Gold ring".', '2026-11-28T12:00:00', 15);
INSERT INTO notification VALUES (132, 'report_review', 'Your lost report "Silver earrings" was approved.', '2026-11-29T09:30:00', 8);
INSERT INTO notification VALUES (133, 'potential_match', 'A found item "Grey hoodie" may match your lost report "Grey hoodie".', '2026-11-29T12:00:00', 23);
INSERT INTO notification VALUES (134, 'claim_decision', 'Your claim CL-31 (Black laptop bag) was sent to an administrator.', '2026-11-29T13:00:00', 20);
INSERT INTO notification VALUES (135, 'claim_decision', 'Your claim CL-32 (Black laptop bag) was sent to an administrator.', '2026-11-29T13:00:00', 24);
INSERT INTO notification VALUES (136, 'report_review', 'Your found report "Earrings" was approved.', '2026-11-30T10:00:00', 14);
INSERT INTO notification VALUES (137, 'report_review', 'Your lost report "Pencil case" was approved.', '2026-12-01T09:30:00', 25);
INSERT INTO notification VALUES (138, 'claim_decision', 'Your claim CL-11 (Grey hoodie) was waiting for more details from you.', '2026-12-01T10:00:00', 23);
INSERT INTO notification VALUES (139, 'claim_decision', 'Your claim CL-31 (Black laptop bag) was approved.', '2026-12-01T10:00:00', 20);
INSERT INTO notification VALUES (140, 'claim_decision', 'Your claim CL-32 (Black laptop bag) was rejected.', '2026-12-01T10:05:00', 24);
INSERT INTO notification VALUES (141, 'potential_match', 'A found item "Earrings" may match your lost report "Silver earrings".', '2026-12-01T12:00:00', 8);
INSERT INTO notification VALUES (142, 'claim_decision', 'Your claim CL-33 (Gold ring) was sent to an administrator.', '2026-12-01T13:00:00', 15);
INSERT INTO notification VALUES (143, 'claim_decision', 'Your claim CL-34 (Gold ring) was sent to an administrator.', '2026-12-01T13:00:00', 21);
INSERT INTO notification VALUES (144, 'collection', 'Collect "Black laptop bag" from the Lost & Found Office on 2026-12-11 at 12:00.', '2026-12-01T15:00:00', 20);
INSERT INTO notification VALUES (145, 'report_review', 'Your lost report "USB flash drive" was approved.', '2026-12-02T09:30:00', 11);
INSERT INTO notification VALUES (146, 'report_review', 'Your found report "Pencil case" was approved.', '2026-12-02T10:00:00', 10);
INSERT INTO notification VALUES (147, 'report_review', 'Your found report "Textbook" was approved.', '2026-12-02T10:00:00', 24);
INSERT INTO notification VALUES (148, 'claim_decision', 'Your claim CL-11 (Grey hoodie) was approved.', '2026-12-02T11:00:00', 23);
INSERT INTO notification VALUES (149, 'collection', 'Collect "Grey hoodie" from the Lost & Found Office on 2026-12-09 at 12:00.', '2026-12-02T15:00:00', 23);
INSERT INTO notification VALUES (150, 'report_review', 'Your lost report "Bag" was flagged: Description too short, ask the owner.', '2026-12-03T09:00:00', 20);
INSERT INTO notification VALUES (151, 'report_review', 'Your found report "USB flash drive" was approved.', '2026-12-03T10:00:00', 20);
INSERT INTO notification VALUES (152, 'claim_decision', 'Your claim CL-39 (Earrings) was waiting for more details from you.', '2026-12-03T10:00:00', 8);
INSERT INTO notification VALUES (153, 'potential_match', 'A found item "Pencil case" may match your lost report "Pencil case".', '2026-12-03T12:00:00', 25);
INSERT INTO notification VALUES (154, 'report_review', 'Your found report "Power bank" was approved.', '2026-12-04T10:00:00', 22);
INSERT INTO notification VALUES (155, 'potential_match', 'A found item "USB flash drive" may match your lost report "USB flash drive".', '2026-12-04T12:00:00', 11);
INSERT INTO notification VALUES (156, 'report_review', 'Your found report "Keys" was flagged: Location is not clear, ask the finder.', '2026-12-05T09:00:00', 25);
INSERT INTO notification VALUES (157, 'report_review', 'Your lost report "Ring" was flagged: Description too short, ask the owner.', '2026-12-05T09:00:00', 22);
INSERT INTO notification VALUES (158, 'report_review', 'Your lost report "House keys" was approved.', '2026-12-05T09:30:00', 10);
INSERT INTO notification VALUES (159, 'claim_decision', 'Your claim CL-40 (Textbook) was waiting for more details from you.', '2026-12-05T10:00:00', 21);
INSERT INTO notification VALUES (160, 'report_review', 'Your lost report "Green bottle" was approved.', '2026-12-06T09:30:00', 13);
INSERT INTO notification VALUES (161, 'report_review', 'Your found report "Keychain" was approved.', '2026-12-06T10:00:00', 17);
INSERT INTO notification VALUES (162, 'claim_decision', 'Your claim CL-12 (Pencil case) was approved.', '2026-12-06T11:00:00', 25);
INSERT INTO notification VALUES (163, 'collection', 'Collect "Pencil case" from the Lost & Found Office on 2026-12-10 at 12:00.', '2026-12-06T15:00:00', 25);
INSERT INTO notification VALUES (164, 'report_review', 'Your found report "Water bottle" was approved.', '2026-12-07T10:00:00', 19);
INSERT INTO notification VALUES (165, 'potential_match', 'A found item "Keychain" may match your lost report "House keys".', '2026-12-07T12:00:00', 10);
INSERT INTO notification VALUES (166, 'potential_match', 'A found item "Water bottle" may match your lost report "Green bottle".', '2026-12-08T12:00:00', 13);

GO
