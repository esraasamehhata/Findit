USE FindIt;
GO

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
  name            NVARCHAR(120)  NOT NULL,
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
  name         NVARCHAR(100)  NOT NULL UNIQUE,
  PRIMARY KEY (category_id) );

-- 4. LOCATION (Regular Entity)
CREATE TABLE location
( location_id  INT           NOT NULL,
  building     NVARCHAR(100)  NOT NULL,
  floor        NVARCHAR(30),
  room         NVARCHAR(50),
  PRIMARY KEY (location_id) );

-- 5. LOST_REPORT (Regular Entity + LOSES, CLASSIFIES_LOST, LAST_SEEN)
CREATE TABLE lost_report
( lost_id        INT           NOT NULL,
  item_name      NVARCHAR(150)  NOT NULL,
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
  item_name      NVARCHAR(150)  NOT NULL,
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
  claim_details      NVARCHAR(500)  NOT NULL,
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
  collection_location        NVARCHAR(200)  NOT NULL,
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
  message          NVARCHAR(500)  NOT NULL,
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
