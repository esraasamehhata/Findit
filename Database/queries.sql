-- =====================================================================
-- FindIt - Lost and Found Management System (CIE 206, Fall 2026, Team 14)
-- SQL queries used by the application
--
-- * Queries are grouped by screen. The screen numbers match the numbers
--   used in the report (section 5.2) and in the code comments.
-- * Values that start with @ are sent from C# as SqlParameters.
-- * IDs are not IDENTITY in the schema, so every INSERT takes MAX + 1.
-- * Optional filters are written as (@x IS NULL OR ...). In the C# code
--   some pages add these conditions to the string only when a filter is
--   chosen; the result is the same.
-- * Role rule (report 5.2): every page checks the role saved in the session
--   at sign in (Access.RequireRole). Staff pages also run query 15.1.
-- * Queries that save data run in a transaction in C#. The table locks used
--   there (UPDLOCK, HOLDLOCK) are left out here to keep the queries short.
--
-- Screens
--   Student A:  1 Sign In, 2 Create Account, 3 Forgot Password,
--               5 Enter New Password, 11 Notifications, 28 Manage Users
--   Student B:  6 Home, 7 Browse Items, 8 Item Details, 9 Report Lost Item,
--               10 Report Found Item, 29 Categories & Locations
--   Student C: 12 My Reports & Claims, 13 Potential Matches, 14 Submit Claim,
--              17 Matches, 18 Assigned Claims, 19 Verify Claim
--   Student D: 15 Staff Home, 16 Record Received Item,
--              20 Schedule & Record Return, 21 Unclaimed Items,
--              22 Found Report History, 30 Escalated Claims
--   Student E: 23 Admin Home, 24 Administration Workspace, 25 Item Reports,
--              26 Report Review Queue, 27 Review Report, 32 Statistics
-- =====================================================================

USE FindIt;
GO

-- =====================================================================
-- 1. SIGN IN  (Student A)
-- =====================================================================

-- 1.1 Sign in: find the user by email and password hash
--     (the page then lets the user in only if account_status is 'active')
SELECT u.user_id, u.name, u.email, u.account_status, r.role_name
FROM   users u JOIN role r ON u.role_id = r.role_id
WHERE  u.email = @email AND u.password_hash = @password_hash;

-- =====================================================================
-- 2. CREATE ACCOUNT  (Student A)
-- =====================================================================

-- 2.1 Check if the email already has an account
SELECT COUNT(*) FROM users WHERE email = @email;

-- 2.2 Create the account with the Registered User role
INSERT INTO users (user_id, name, email, phone, password_hash, account_status, role_id)
SELECT ISNULL(MAX(user_id), 0) + 1, @name, @email, @phone, @password_hash, 'active',
       (SELECT role_id FROM role WHERE role_name = 'Registered User')
FROM   users;

-- =====================================================================
-- 3. FORGOT PASSWORD  (Student A)
-- =====================================================================

-- 3.1 Check that an account uses this email before sending the code
SELECT COUNT(*) FROM users WHERE email = @email;

-- =====================================================================
-- 5. ENTER NEW PASSWORD  (Student A)
-- =====================================================================

-- 5.1 Save the new password (stored only as a hash)
UPDATE users SET password_hash = @password_hash WHERE email = @email;

-- =====================================================================
-- 6. HOME - REGISTERED USER  (Student B)
-- =====================================================================

-- 6.1 The 6 newest reports shown to users (public statuses only)
SELECT TOP 6 *
FROM ( SELECT 'Lost' AS report_type, lr.lost_id AS id, lr.item_name,
              ISNULL(lr.description, '') AS description, lr.category_id, c.name AS category_name,
              l.building, l.building + ISNULL(' - ' + l.room, '') AS location_name,
              lr.date_lost AS item_date, lr.report_status AS status,
              CAST(NULL AS VARCHAR(500)) AS image_url
       FROM lost_report lr
       JOIN category c ON lr.category_id = c.category_id
       JOIN location l ON lr.location_id = l.location_id
       WHERE lr.report_status IN ('approved', 'matched', 'resolved')
       UNION ALL
       SELECT 'Found', f.found_id, f.item_name,
              ISNULL(f.description, ''), f.category_id, c.name,
              l.building, l.building + ISNULL(' - ' + l.room, ''),
              f.date_found, f.report_status,
              (SELECT TOP 1 i.image_url FROM found_item_image i
               WHERE i.found_id = f.found_id ORDER BY i.image_no)
       FROM found_report f
       JOIN category c ON f.category_id = c.category_id
       JOIN location l ON f.location_id = l.location_id
       WHERE f.report_status IN ('approved', 'in_storage', 'claimed', 'returned') ) AS reports
ORDER BY item_date DESC, id DESC;

-- =====================================================================
-- 7. BROWSE ITEMS  (Student B)
--    @q ('%text%'), @type ('Lost' / 'Found'), @category_id, @building,
--    @since   (NULL = no filter)
-- =====================================================================

-- 7.1 Search the public lost and found reports
SELECT *
FROM ( SELECT 'Lost' AS report_type, lr.lost_id AS id, lr.item_name,
              ISNULL(lr.description, '') AS description, lr.category_id, c.name AS category_name,
              l.building, l.building + ISNULL(' - ' + l.room, '') AS location_name,
              lr.date_lost AS item_date, lr.report_status AS status,
              CAST(NULL AS VARCHAR(500)) AS image_url
       FROM lost_report lr
       JOIN category c ON lr.category_id = c.category_id
       JOIN location l ON lr.location_id = l.location_id
       WHERE lr.report_status IN ('approved', 'matched', 'resolved')
       UNION ALL
       SELECT 'Found', f.found_id, f.item_name,
              ISNULL(f.description, ''), f.category_id, c.name,
              l.building, l.building + ISNULL(' - ' + l.room, ''),
              f.date_found, f.report_status,
              (SELECT TOP 1 i.image_url FROM found_item_image i
               WHERE i.found_id = f.found_id ORDER BY i.image_no)
       FROM found_report f
       JOIN category c ON f.category_id = c.category_id
       JOIN location l ON f.location_id = l.location_id
       WHERE f.report_status IN ('approved', 'in_storage', 'claimed', 'returned') ) AS reports
WHERE (@q IS NULL OR item_name LIKE @q OR description LIKE @q)
  AND (@type IS NULL OR report_type = @type)
  AND (@category_id IS NULL OR category_id = @category_id)
  AND (@building IS NULL OR building = @building)
  AND (@since IS NULL OR item_date >= @since)
ORDER BY item_date DESC, id DESC;

-- 7.2 Lists for the filter drop-downs
SELECT category_id, name FROM category ORDER BY name;
SELECT location_id, building, floor, room FROM location ORDER BY building, floor, room;

-- =====================================================================
-- 8. ITEM DETAILS  (Student B)
-- =====================================================================

-- 8.1 Lost report details. A report that is not public is shown only to its
--     owner (@uid) or to staff and admins (@priv = 1).
SELECT lr.lost_id AS id, lr.item_name, ISNULL(lr.description, '') AS description,
       ISNULL(lr.color, '') AS color, c.name AS category_name,
       l.building, ISNULL(l.floor, '') AS floor_name, ISNULL(l.room, '') AS room_name,
       lr.date_lost AS item_date, lr.report_status AS status, lr.user_id
FROM   lost_report lr
JOIN   category c ON lr.category_id = c.category_id
JOIN   location l ON lr.location_id = l.location_id
WHERE  lr.lost_id = @lost_id
  AND  (lr.report_status IN ('approved', 'matched', 'resolved') OR lr.user_id = @uid OR @priv = 1);

-- 8.2 Found report details (same rule)
SELECT f.found_id AS id, f.item_name, ISNULL(f.description, '') AS description,
       ISNULL(f.color, '') AS color, c.name AS category_name,
       l.building, ISNULL(l.floor, '') AS floor_name, ISNULL(l.room, '') AS room_name,
       f.date_found AS item_date, f.report_status AS status, f.user_id
FROM   found_report f
JOIN   category c ON f.category_id = c.category_id
JOIN   location l ON f.location_id = l.location_id
WHERE  f.found_id = @found_id
  AND  (f.report_status IN ('approved', 'in_storage', 'claimed', 'returned') OR f.user_id = @uid OR @priv = 1);

-- 8.3 Images of the found report
SELECT image_no, image_url FROM found_item_image WHERE found_id = @found_id ORDER BY image_no;

-- =====================================================================
-- 9. REPORT A LOST ITEM  (Student B)
-- =====================================================================

-- 9.1 Create the lost report (waits for admin review)
INSERT INTO lost_report (lost_id, item_name, description, color, date_lost, report_status,
                         user_id, category_id, location_id)
SELECT ISNULL(MAX(lost_id), 0) + 1, @item_name, @description, @color, @date_lost, 'pending_review',
       @user_id, @category_id, @location_id
FROM   lost_report;

-- =====================================================================
-- 10. REPORT A FOUND ITEM  (Student B)
-- =====================================================================

-- 10.1 Create the found report (waits for admin review)
INSERT INTO found_report (found_id, item_name, description, color, date_found, report_status,
                          user_id, category_id, location_id)
SELECT ISNULL(MAX(found_id), 0) + 1, @item_name, @description, @color, @date_found, 'pending_review',
       @user_id, @category_id, @location_id
FROM   found_report;

-- 10.2 The new id is read first, in the same transaction, so 10.3 can use it
SELECT ISNULL(MAX(found_id), 0) + 1 FROM found_report;

-- 10.3 Save an optional image (image_no counts from 1 for each report)
INSERT INTO found_item_image (found_id, image_no, image_url)
SELECT @found_id, ISNULL(MAX(image_no), 0) + 1, @image_url
FROM   found_item_image
WHERE  found_id = @found_id;

-- =====================================================================
-- 11. NOTIFICATIONS  (Student A)
-- =====================================================================

-- 11.1 The user's notifications, newest first, with an optional type filter
SELECT notification_id, type, message, sent_on
FROM   notification
WHERE  user_id = @user_id
  AND  (@type IS NULL OR type = @type)
ORDER BY sent_on DESC;

-- =====================================================================
-- 12. MY REPORTS & CLAIMS  (Student C - Claims/MyReports)
--     @q ('%text%') and @status are optional filters
-- =====================================================================

-- 12.1 My lost reports (with the collection / return details of the owner's approved claim if any)
SELECT lr.lost_id AS id, lr.item_name, c.name AS category_name,
       l.building + ISNULL(' - ' + l.room, '') AS location_name,
       lr.date_lost AS item_date, lr.report_status AS status, ISNULL(lr.description, '') AS details,
       ir.scheduled_collection_date, ir.collection_location, ir.return_date
FROM   lost_report lr
JOIN   category c ON lr.category_id = c.category_id
JOIN   location l ON lr.location_id = l.location_id
LEFT JOIN item_return ir ON ir.return_id =
       (SELECT MAX(r.return_id)
        FROM   item_return r
        JOIN   claim cl ON r.claim_id = cl.claim_id
        JOIN   matches m ON m.found_id = cl.found_id
        WHERE  m.lost_id = lr.lost_id
          AND  m.match_status <> 'rejected'
          AND  cl.claim_status = 'approved'
          AND  cl.claimant_user_id = lr.user_id)
WHERE  lr.user_id = @uid
  AND  (@q IS NULL OR lr.item_name LIKE @q OR CAST(lr.lost_id AS VARCHAR) LIKE @q)
  AND  (@status IS NULL OR lr.report_status = @status)
ORDER BY lr.date_lost DESC;

-- 12.2 My found reports
SELECT f.found_id AS id, f.item_name, c.name AS category_name,
       l.building + ISNULL(' - ' + l.room, '') AS location_name,
       f.date_found AS item_date, f.report_status AS status, ISNULL(f.description, '') AS details
FROM   found_report f
JOIN   category c ON f.category_id = c.category_id
JOIN   location l ON f.location_id = l.location_id
WHERE  f.user_id = @uid
  AND  (@q IS NULL OR f.item_name LIKE @q OR CAST(f.found_id AS VARCHAR) LIKE @q)
  AND  (@status IS NULL OR f.report_status = @status)
ORDER BY f.date_found DESC;

-- 12.3 My claims (with scheduled collection / return details if any)
SELECT cl.claim_id AS id, f.item_name, c.name AS category_name,
       l.building + ISNULL(' - ' + l.room, '') AS location_name,
       cl.claim_date AS item_date, cl.claim_status AS status, cl.claim_details AS details,
       cl.found_id AS found_ref,
       ir.scheduled_collection_date, ir.collection_location, ir.return_date
FROM   claim cl
JOIN   found_report f ON cl.found_id = f.found_id
JOIN   category c ON f.category_id = c.category_id
JOIN   location l ON f.location_id = l.location_id
LEFT JOIN item_return ir ON cl.claim_id = ir.claim_id
WHERE  cl.claimant_user_id = @uid
  AND  (@q IS NULL OR f.item_name LIKE @q OR CAST(cl.claim_id AS VARCHAR) LIKE @q)
  AND  (@status IS NULL OR cl.claim_status = @status)
ORDER BY cl.claim_date DESC;

-- 12.4 Edit a lost report (not after it is resolved or cancelled)
UPDATE lost_report SET description = @txt
WHERE  lost_id = @id AND user_id = @uid
  AND  report_status NOT IN ('resolved', 'cancelled');

-- 12.5 Cancel a lost report (not after it is resolved or cancelled)
UPDATE lost_report SET report_status = 'cancelled'
WHERE  lost_id = @id AND user_id = @uid
  AND  report_status NOT IN ('resolved', 'cancelled');

-- 12.6 Edit a found report (not after it is returned, archived or cancelled)
UPDATE found_report SET description = @txt
WHERE  found_id = @id AND user_id = @uid
  AND  report_status NOT IN ('returned', 'archived', 'cancelled');

-- 12.7 Cancel a found report (not after it is returned, archived or cancelled)
UPDATE found_report SET report_status = 'cancelled'
WHERE  found_id = @id AND user_id = @uid
  AND  report_status NOT IN ('returned', 'archived', 'cancelled');

-- 12.8 Cancel a claim (only before a final decision)
UPDATE claim SET claim_status = 'cancelled'
WHERE  claim_id = @id AND claimant_user_id = @uid
  AND  claim_status NOT IN ('approved', 'rejected', 'cancelled');

-- 12.9 Edit the details of a claim (only before a final decision)
UPDATE claim SET claim_details = @txt
WHERE  claim_id = @id AND claimant_user_id = @uid
  AND  claim_status NOT IN ('approved', 'rejected', 'cancelled');

-- =====================================================================
-- 13. POTENTIAL MATCHES  (Student C - Claims/PotentialMatches)
-- =====================================================================

-- 13.1 The user's lost report
SELECT lr.item_name, ISNULL(lr.description, '') AS description, lr.color,
       lr.date_lost, lr.report_status, c.name AS cat_name,
       l.building, ISNULL(' (' + l.room + ')', '') AS room
FROM   lost_report lr
JOIN   category c ON lr.category_id = c.category_id
JOIN   location l ON lr.location_id = l.location_id
WHERE  lr.lost_id = @lid AND lr.user_id = @uid;

-- 13.2 Found reports matched with it (suggested or confirmed)
SELECT m.found_id, m.match_status, m.match_date,
       f.item_name, ISNULL(f.description, '') AS description, f.date_found,
       c.name AS cat_name, l.building, ISNULL(' (' + l.room + ')', '') AS room,
       (SELECT TOP 1 image_url FROM found_item_image i
        WHERE i.found_id = f.found_id ORDER BY i.image_no) AS img
FROM   matches m
JOIN   found_report f ON m.found_id = f.found_id
JOIN   category c ON f.category_id = c.category_id
JOIN   location l ON f.location_id = l.location_id
WHERE  m.lost_id = @lid AND m.match_status IN ('suggested', 'confirmed')
ORDER BY m.match_date DESC;

-- =====================================================================
-- 14. SUBMIT CLAIM  (Student C - Claims/SubmitClaim)
-- =====================================================================

-- 14.1 The found item being claimed (the finder can not claim it)
SELECT f.item_name, f.user_id AS finder_user_id, c.name AS cat_name,
       l.building, l.floor, l.room, f.date_found, f.report_status,
       (SELECT TOP 1 image_url FROM found_item_image i
        WHERE i.found_id = f.found_id ORDER BY i.image_no) AS img
FROM   found_report f
JOIN   category c ON f.category_id = c.category_id
JOIN   location l ON f.location_id = l.location_id
WHERE  f.found_id = @fid;

-- 14.2 One claim per user for the same found report
SELECT COUNT(*) FROM claim WHERE found_id = @fid AND claimant_user_id = @uid;

-- 14.3 Assign the claim to the active staff member with the fewest open claims
SELECT TOP 1 u.user_id
FROM   users u
JOIN   role r ON u.role_id = r.role_id
LEFT JOIN claim c ON c.assigned_staff_id = u.user_id
                 AND c.claim_status IN ('pending', 'under_review')
WHERE  r.role_name = 'Staff Member' AND u.account_status = 'active'
GROUP BY u.user_id
ORDER BY COUNT(c.claim_id), u.user_id;

-- 14.4 Save the claim
INSERT INTO claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
SELECT ISNULL(MAX(claim_id), 0) + 1, CAST(GETDATE() AS DATE), @details, 'pending', @fid, @uid, @sid
FROM   claim;

-- =====================================================================
-- 15. STAFF HOME  (Student D - Staff/StaffHome)
-- =====================================================================

-- 15.1 Staff check: the signed-in user must be an active staff member
SELECT u.user_id, u.name
FROM   users u JOIN role r ON u.role_id = r.role_id
WHERE  u.user_id = @staff_user_id
  AND  u.account_status = 'active'
  AND  r.role_name = 'Staff Member';

-- 15.2 Dashboard counters (unclaimed = in storage more than 30 days with no active claim)
SELECT (SELECT COUNT(*) FROM found_report fr
        WHERE fr.report_status = 'approved'
          AND NOT EXISTS (SELECT 1 FROM storage_record sr WHERE sr.found_id = fr.found_id)) AS items_to_store,
       (SELECT COUNT(*) FROM claim c
        WHERE c.assigned_staff_id = @staff_user_id
          AND c.claim_status IN ('pending', 'under_review', 'escalated')) AS assigned_claims,
       (SELECT COUNT(*) FROM item_return ir
        JOIN claim c ON ir.claim_id = c.claim_id
        JOIN found_report fr ON c.found_id = fr.found_id
        WHERE ir.staff_user_id = @staff_user_id AND ir.return_date IS NULL
          AND c.claim_status = 'approved' AND fr.report_status <> 'returned') AS returns_scheduled,
       (SELECT COUNT(*) FROM found_report fr
        WHERE fr.report_status = 'in_storage'
          AND NOT EXISTS (SELECT 1 FROM claim cl
                          WHERE cl.found_id = fr.found_id
                            AND cl.claim_status IN ('pending', 'under_review', 'escalated', 'approved'))
          AND DATEDIFF(day, COALESCE((SELECT MIN(s.stored_on) FROM storage_record s WHERE s.found_id = fr.found_id),
                                     CAST(fr.date_found AS DATETIME)), GETDATE()) > 30) AS unclaimed_items;

-- 15.3 Latest open claims assigned to this staff member
SELECT TOP 10 c.claim_id, c.found_id, fr.item_name, u.name AS claimant_name, c.claim_date, c.claim_status
FROM   claim c
JOIN   found_report fr ON c.found_id = fr.found_id
JOIN   users u ON c.claimant_user_id = u.user_id
WHERE  c.assigned_staff_id = @staff_user_id
  AND  c.claim_status IN ('pending', 'under_review', 'escalated')
ORDER BY c.claim_date DESC, c.claim_id DESC;

-- 15.4 Approved found reports waiting to be stored
SELECT fr.found_id, fr.item_name, fr.date_found, fr.report_status, l.building, l.room,
       (SELECT TOP 1 img.image_url FROM found_item_image img
        WHERE img.found_id = fr.found_id ORDER BY img.image_no) AS image_url
FROM   found_report fr
JOIN   location l ON fr.location_id = l.location_id
WHERE  fr.report_status = 'approved'
  AND  NOT EXISTS (SELECT 1 FROM storage_record sr WHERE sr.found_id = fr.found_id)
ORDER BY fr.date_found DESC, fr.found_id DESC;

-- =====================================================================
-- 16. RECORD RECEIVED ITEM  (Student D - Staff/RecordRecievedItem)
-- =====================================================================

-- 16.1 Found reports to store (approved) or to move (in_storage), with the current place
SELECT fr.found_id, fr.item_name, fr.date_found, fr.report_status,
       cur.building, cur.floor, cur.room
FROM   found_report fr
LEFT JOIN storage_record sr ON sr.storage_id =
          (SELECT TOP 1 s.storage_id FROM storage_record s
           WHERE s.found_id = fr.found_id
           ORDER BY s.stored_on DESC, s.storage_id DESC)
LEFT JOIN location cur ON sr.location_id = cur.location_id
WHERE  fr.report_status IN ('approved', 'in_storage')
ORDER BY CASE WHEN fr.report_status = 'approved' THEN 0 ELSE 1 END,
         fr.date_found DESC, fr.found_id DESC;

-- 16.2 Create the storage record
INSERT INTO storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
SELECT ISNULL(MAX(storage_id), 0) + 1, @stored_on, @found_id, @location_id, @staff_user_id
FROM   storage_record;

-- 16.3 Mark the found report in_storage (runs after 16.2 in the same transaction)
UPDATE found_report SET report_status = 'in_storage'
WHERE  found_id = @found_id
  AND  report_status IN ('approved', 'in_storage');

-- 16.4 Storage locations
SELECT location_id, building, floor, room FROM location ORDER BY building, floor, room;

-- 16.5 Latest storage records
SELECT TOP 20 sr.storage_id, sr.found_id, fr.item_name, l.building, l.floor, l.room,
       sr.stored_on, u.name AS staff_name
FROM   storage_record sr
JOIN   found_report fr ON sr.found_id = fr.found_id
JOIN   location l ON sr.location_id = l.location_id
JOIN   users u ON sr.staff_user_id = u.user_id
ORDER BY sr.storage_id DESC;

-- =====================================================================
-- 17. MATCHES - STAFF AND ADMIN  (Student C - Claims/Matches)
--     (screen 31 in the Administration Workspace opens this page too)
-- =====================================================================

-- 17.1 Lost reports that can be matched (approved by an admin)
SELECT lost_id, item_name FROM lost_report
WHERE  report_status IN ('approved', 'matched')
ORDER BY lost_id DESC;

-- 17.2 Found reports that can be matched
SELECT found_id, item_name FROM found_report
WHERE  report_status IN ('approved', 'in_storage')
ORDER BY found_id DESC;

-- 17.3 All matches, with an optional status filter
SELECT m.lost_id, lr.item_name AS lost_item, m.found_id, fr.item_name AS found_item,
       m.match_date, m.match_status
FROM   matches m
JOIN   lost_report lr ON m.lost_id = lr.lost_id
JOIN   found_report fr ON m.found_id = fr.found_id
WHERE  (@st IS NULL OR m.match_status = @st)
ORDER BY m.match_date DESC;

-- 17.4 The pair must not be matched already
SELECT COUNT(*) FROM matches WHERE lost_id = @lid AND found_id = @fid;

-- 17.5 Create a match
INSERT INTO matches (lost_id, found_id, match_date, match_status)
VALUES (@lid, @fid, @dt, 'suggested');

-- 17.6 Confirm or reject a match
UPDATE matches SET match_status = @st
WHERE  lost_id = @lid AND found_id = @fid AND match_status <> @st;

-- 17.7 A confirmed match sets the lost report to matched
UPDATE lost_report SET report_status = 'matched'
WHERE  lost_id = @lid AND report_status = 'approved';

-- 17.8 Notify the owner of the lost report
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT (SELECT ISNULL(MAX(notification_id), 0) + 1 FROM notification),
       'potential_match',
       'A found item may match your lost report "' + item_name + '".',
       GETDATE(), user_id
FROM   lost_report
WHERE  lost_id = @lid;

-- =====================================================================
-- 18. ASSIGNED CLAIMS  (Student C - Claims/AssignedClaims)
-- =====================================================================

-- 18.1 Claims assigned to this staff member (or not assigned yet), with filters
SELECT cl.claim_id, f.item_name AS found_item, u.name AS claimant_name,
       cl.claim_date, cl.claim_status
FROM   claim cl
JOIN   found_report f ON cl.found_id = f.found_id
JOIN   users u ON cl.claimant_user_id = u.user_id
WHERE  (cl.assigned_staff_id = @sid OR cl.assigned_staff_id IS NULL)
  AND  (@q  IS NULL OR CAST(cl.claim_id AS VARCHAR) LIKE @q OR f.item_name LIKE @q OR u.name LIKE @q)
  AND  (@st IS NULL OR cl.claim_status = @st)
  AND  (@dt IS NULL OR cl.claim_date = @dt)
ORDER BY cl.claim_date DESC, cl.claim_id DESC;

-- =====================================================================
-- 19. VERIFY CLAIM  (Student C - Claims/VerifyClaim)
--     Steps 19.3 - 19.6 run together in one transaction.
-- =====================================================================

-- 19.1 Claim details with the item's current storage place
SELECT cl.claim_id, cl.claim_date, cl.claim_details, cl.claim_status,
       cl.claimant_user_id, u.name AS claimant_name, u.email, ISNULL(u.phone, '') AS phone,
       f.found_id, f.item_name,
       (SELECT TOP 1 image_url FROM found_item_image i
        WHERE i.found_id = f.found_id ORDER BY i.image_no) AS img,
       (SELECT TOP 1 l.building + ISNULL(' - ' + l.room, '')
        FROM storage_record sr JOIN location l ON sr.location_id = l.location_id
        WHERE sr.found_id = f.found_id
        ORDER BY sr.stored_on DESC) AS storage_loc
FROM   claim cl
JOIN   users u ON cl.claimant_user_id = u.user_id
JOIN   found_report f ON cl.found_id = f.found_id
WHERE  cl.claim_id = @cid;

-- 19.2 Earlier verification records of the claim
SELECT v.verification_id, u.name AS staff_name, v.result, ISNULL(v.notes, '') AS notes
FROM   verification_record v
JOIN   users u ON v.staff_user_id = u.user_id
WHERE  v.claim_id = @cid
ORDER BY v.verification_id DESC;

-- 19.3 Save the verification result
--      (approved, rejected, escalated or more_info_needed)
INSERT INTO verification_record (verification_id, result, notes, claim_id, staff_user_id)
SELECT ISNULL(MAX(verification_id), 0) + 1, @res, @notes, @cid, @sid
FROM   verification_record;

-- 19.4 Update the claim status (more_info_needed keeps it under_review).
--      Only open claims can be verified.
UPDATE claim SET claim_status = @st, assigned_staff_id = @sid
WHERE  claim_id = @cid AND claim_status IN ('pending', 'under_review');

-- 19.5 An approved claim sets its found report to claimed
UPDATE found_report SET report_status = 'claimed'
WHERE  found_id = @fid AND report_status IN ('approved', 'in_storage');

-- 19.6 Notify the claimant
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT ISNULL(MAX(notification_id), 0) + 1, 'claim_decision', @msg, GETDATE(), @uid
FROM   notification;

-- 19.7 Other active claims on the same item
SELECT COUNT(*) FROM claim
WHERE  found_id = @fid AND claim_id <> @cid
  AND  claim_status IN ('pending', 'under_review', 'escalated', 'approved');

-- =====================================================================
-- 20. SCHEDULE & RECORD RETURN  (Student D - Staff/ScheduleRecordItem)
-- =====================================================================

-- 20.1 Approved claims with their return (if already scheduled)
SELECT c.claim_id, c.found_id, c.claim_status, c.claimant_user_id, fr.item_name,
       fr.report_status AS found_status, u.name AS claimant_name,
       ir.scheduled_collection_date, ir.collection_location,
       ir.return_date, ir.recipient_user_id
FROM   claim c
JOIN   found_report fr ON c.found_id = fr.found_id
JOIN   users u ON c.claimant_user_id = u.user_id
LEFT JOIN item_return ir ON c.claim_id = ir.claim_id
WHERE  c.claim_status = 'approved'
ORDER BY c.claim_id DESC;

-- 20.2 Schedule the collection. It takes the recipient from an approved
--      claim only, so it inserts nothing for a claim that is not approved.
INSERT INTO item_return (return_id, scheduled_collection_date, collection_location,
                         return_date, claim_id, staff_user_id, recipient_user_id)
SELECT (SELECT ISNULL(MAX(return_id), 0) + 1 FROM item_return),
       @scheduled_date, @collection_location, NULL, c.claim_id, @staff_user_id,
       ISNULL(@recipient_user_id, c.claimant_user_id)
FROM   claim c
WHERE  c.claim_id = @claim_id AND c.claim_status = 'approved';

-- 20.3 Change a scheduled collection (before the handover)
UPDATE item_return
SET    scheduled_collection_date = @scheduled_date,
       collection_location = @collection_location,
       staff_user_id = @staff_user_id,
       recipient_user_id = @recipient_user_id
WHERE  claim_id = @claim_id AND return_date IS NULL;

-- 20.4 Record the handover (only once)
UPDATE item_return
SET    return_date = @return_date,
       staff_user_id = @staff_user_id,
       recipient_user_id = @recipient_user_id
WHERE  claim_id = @claim_id AND return_date IS NULL;

-- 20.5 A completed return sets the found report to returned
UPDATE found_report SET report_status = 'returned'
WHERE  found_id = @found_id AND report_status IN ('claimed', 'in_storage', 'approved');

-- 20.6 ... and resolves the claimant's matched lost reports for this item
UPDATE lost_report SET report_status = 'resolved'
WHERE  user_id = @claimant_user_id
  AND  report_status NOT IN ('resolved', 'cancelled', 'rejected')
  AND  lost_id IN (SELECT m.lost_id FROM matches m
                   WHERE m.found_id = @found_id AND m.match_status <> 'rejected');

-- 20.7 Tell the claimant when and where to collect the item
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT ISNULL(MAX(notification_id), 0) + 1, 'collection', @message, GETDATE(), @user_id
FROM   notification;

-- 20.8 Registered users who can collect on the claimant's behalf
SELECT u.user_id, u.name
FROM   users u JOIN role r ON u.role_id = r.role_id
WHERE  u.account_status = 'active' AND r.role_name = 'Registered User'
ORDER BY u.name;

-- =====================================================================
-- 21. UNCLAIMED ITEMS  (Student D - Staff/UnclaimedItems)
-- =====================================================================

-- 21.1 Items in storage with no active claim, stored more than @min_days days
SELECT fr.found_id, fr.item_name, c.name AS category_name,
       l.location_id, l.building, l.floor, l.room,
       COALESCE(sr.stored_on, CAST(fr.date_found AS DATETIME)) AS stored_on,
       DATEDIFF(day, COALESCE(sr.stored_on, CAST(fr.date_found AS DATETIME)), GETDATE()) AS days_stored,
       fr.report_status
FROM   found_report fr
JOIN   category c ON fr.category_id = c.category_id
LEFT JOIN storage_record sr ON sr.storage_id =
          (SELECT TOP 1 s.storage_id FROM storage_record s
           WHERE s.found_id = fr.found_id
           ORDER BY s.stored_on DESC, s.storage_id DESC)
LEFT JOIN location l ON COALESCE(sr.location_id, fr.location_id) = l.location_id
WHERE  fr.report_status = 'in_storage'
  AND  NOT EXISTS (SELECT 1 FROM claim cl
                   WHERE cl.found_id = fr.found_id
                     AND cl.claim_status IN ('pending', 'under_review', 'escalated', 'approved'))
  AND  (@min_days <= 0 OR DATEDIFF(day, COALESCE(sr.stored_on, CAST(fr.date_found AS DATETIME)), GETDATE()) > @min_days)
  AND  (@category_id IS NULL OR fr.category_id = @category_id)
  AND  (@location_id IS NULL OR COALESCE(sr.location_id, fr.location_id) = @location_id)
ORDER BY days_stored DESC, fr.found_id;

-- 21.2 Filter lists: categories, and the places where items are stored now
SELECT category_id, name FROM category ORDER BY name;
SELECT DISTINCT l.location_id, l.building, l.floor, l.room
FROM   found_report fr
LEFT JOIN storage_record sr ON sr.storage_id =
          (SELECT TOP 1 s.storage_id FROM storage_record s
           WHERE s.found_id = fr.found_id
           ORDER BY s.stored_on DESC, s.storage_id DESC)
JOIN   location l ON COALESCE(sr.location_id, fr.location_id) = l.location_id
WHERE  fr.report_status = 'in_storage'
ORDER BY l.building, l.floor, l.room;

-- 21.3 Check before archiving: no active claim on the item
SELECT fr.item_name, fr.report_status,
       (SELECT COUNT(*) FROM claim c
        WHERE c.found_id = fr.found_id
          AND c.claim_status IN ('pending', 'under_review', 'escalated', 'approved')) AS active_claims
FROM   found_report fr
WHERE  fr.found_id = @found_id;

-- 21.4 Archive the item (only if it still has no active claim)
UPDATE found_report SET report_status = 'archived'
WHERE  found_id = @found_id AND report_status = 'in_storage'
  AND  NOT EXISTS (SELECT 1 FROM claim cl
                   WHERE cl.found_id = @found_id
                     AND cl.claim_status IN ('pending', 'under_review', 'escalated', 'approved'));

-- 21.5 Timeline of an item: storage, matches and claims
SELECT sr.stored_on AS event_date, 'Storage' AS event_type,
       CONCAT('Stored at ', l.building, ' - ' + l.floor, ' - ' + l.room, ' by ', u.name) AS details
FROM   storage_record sr
JOIN   location l ON sr.location_id = l.location_id
JOIN   users u ON sr.staff_user_id = u.user_id
WHERE  sr.found_id = @found_id
UNION ALL
SELECT CAST(m.match_date AS DATETIME), 'Match',
       CONCAT('Lost #', m.lost_id, ' (', lr.item_name, ') - status: ', m.match_status)
FROM   matches m JOIN lost_report lr ON m.lost_id = lr.lost_id
WHERE  m.found_id = @found_id
UNION ALL
SELECT CAST(c.claim_date AS DATETIME), 'Claim',
       CONCAT('Claim #', c.claim_id, ' by ', u.name, ' - status: ', c.claim_status)
FROM   claim c JOIN users u ON c.claimant_user_id = u.user_id
WHERE  c.found_id = @found_id
ORDER BY event_date DESC;

-- =====================================================================
-- 22. FOUND REPORT HISTORY  (Student D - Staff/FoundReportHistory)
-- =====================================================================

-- 22.1 The found report
SELECT fr.found_id, fr.item_name, fr.description, fr.color, fr.date_found, fr.report_status,
       c.name AS category_name, l.building, l.floor, l.room,
       (SELECT TOP 1 img.image_url FROM found_item_image img
        WHERE img.found_id = fr.found_id ORDER BY img.image_no) AS image_url
FROM   found_report fr
JOIN   category c ON fr.category_id = c.category_id
JOIN   location l ON fr.location_id = l.location_id
WHERE  fr.found_id = @found_id;

-- 22.2 Storage records
SELECT sr.storage_id, l.building, l.floor, l.room, sr.stored_on, u.name AS staff_name
FROM   storage_record sr
JOIN   location l ON sr.location_id = l.location_id
JOIN   users u ON sr.staff_user_id = u.user_id
WHERE  sr.found_id = @found_id
ORDER BY sr.stored_on DESC, sr.storage_id DESC;

-- 22.3 Claims
SELECT c.claim_id, u.name AS claimant_name, c.claim_date, c.claim_status
FROM   claim c JOIN users u ON c.claimant_user_id = u.user_id
WHERE  c.found_id = @found_id
ORDER BY c.claim_date DESC, c.claim_id DESC;

-- 22.4 Verification records
SELECT vr.claim_id, u.name AS staff_name, vr.result, vr.notes
FROM   verification_record vr
JOIN   claim c ON vr.claim_id = c.claim_id
JOIN   users u ON vr.staff_user_id = u.user_id
WHERE  c.found_id = @found_id
ORDER BY vr.verification_id DESC;

-- 22.5 Admin reviews
SELECT ar.claim_id, u.name AS admin_name, ar.decision, ar.review_date, ar.notes
FROM   admin_review ar
JOIN   claim c ON ar.claim_id = c.claim_id
JOIN   users u ON ar.admin_user_id = u.user_id
WHERE  c.found_id = @found_id
ORDER BY ar.review_date DESC, ar.admin_review_id DESC;

-- 22.6 Item return
SELECT ir.return_id, ir.claim_id, ir.scheduled_collection_date, ir.collection_location,
       ir.return_date, rec.name AS recipient_name, stf.name AS staff_name
FROM   item_return ir
JOIN   claim c ON ir.claim_id = c.claim_id
JOIN   users rec ON ir.recipient_user_id = rec.user_id
JOIN   users stf ON ir.staff_user_id = stf.user_id
WHERE  c.found_id = @found_id
ORDER BY ir.return_id DESC;

-- =====================================================================
-- 23. ADMIN HOME  (Student E - Admin/AdminHome)
-- =====================================================================

-- 23.1 Admin check: there is no query. Access.RequireRole reads the role that
--      query 1.1 saved in the session at sign in.

-- 23.2 Reports waiting for review
SELECT (SELECT COUNT(*) FROM lost_report  WHERE report_status = 'pending_review')
     + (SELECT COUNT(*) FROM found_report WHERE report_status = 'pending_review');

-- 23.3 Total lost reports
SELECT COUNT(*) FROM lost_report;

-- 23.4 Total found reports
SELECT COUNT(*) FROM found_report;

-- 23.5 Latest Activity: the 8 newest reports
SELECT TOP 8 *
FROM ( SELECT 'Lost' AS type, l.lost_id AS report_id, l.item_name, c.name AS category,
              loc.building AS location, loc.floor, loc.room,
              l.date_lost AS report_date, l.report_status, u.name AS reported_by,
              NULL AS image_url
       FROM lost_report l
       JOIN category c   ON c.category_id = l.category_id
       JOIN location loc ON loc.location_id = l.location_id
       JOIN users u      ON u.user_id = l.user_id
       UNION ALL
       SELECT 'Found', f.found_id, f.item_name, c.name,
              loc.building, loc.floor, loc.room,
              f.date_found, f.report_status, u.name,
              (SELECT TOP 1 i.image_url FROM found_item_image i
               WHERE i.found_id = f.found_id ORDER BY i.image_no)
       FROM found_report f
       JOIN category c   ON c.category_id = f.category_id
       JOIN location loc ON loc.location_id = f.location_id
       JOIN users u      ON u.user_id = f.user_id ) AS r
ORDER BY r.report_date DESC, r.report_id DESC;

-- =====================================================================
-- 24. ADMINISTRATION WORKSPACE  (Student E)
--     Only links to the other admin pages, so it has no queries.
-- =====================================================================

-- =====================================================================
-- 25. ITEM REPORTS  (Student E - Admin/ItemReports)
--     @type = '' (all), 'Lost' or 'Found';  @search = '' or text
-- =====================================================================

-- 25.1 All reports with search and type filter
SELECT *
FROM ( SELECT 'Lost' AS type, l.lost_id AS report_id, l.item_name, c.name AS category,
              loc.building AS location, loc.floor, loc.room,
              l.date_lost AS report_date, l.report_status, u.name AS reported_by,
              NULL AS image_url
       FROM lost_report l
       JOIN category c   ON c.category_id = l.category_id
       JOIN location loc ON loc.location_id = l.location_id
       JOIN users u      ON u.user_id = l.user_id
       UNION ALL
       SELECT 'Found', f.found_id, f.item_name, c.name,
              loc.building, loc.floor, loc.room,
              f.date_found, f.report_status, u.name,
              (SELECT TOP 1 i.image_url FROM found_item_image i
               WHERE i.found_id = f.found_id ORDER BY i.image_no)
       FROM found_report f
       JOIN category c   ON c.category_id = f.category_id
       JOIN location loc ON loc.location_id = f.location_id
       JOIN users u      ON u.user_id = f.user_id ) AS r
WHERE (@type = '' OR r.type = @type)
  AND (@search = '' OR r.item_name LIKE '%' + @search + '%'
                    OR r.category  LIKE '%' + @search + '%'
                    OR r.location  LIKE '%' + @search + '%'
                    OR r.room      LIKE '%' + @search + '%')
ORDER BY r.report_date DESC, r.report_id DESC;

-- =====================================================================
-- 26. REPORT REVIEW QUEUE  (Student E - Admin/ReportReviewQueue)
--     @type = '' / 'Lost' / 'Found'
-- =====================================================================

-- 26.1 Pending tab: pending_review and the latest review is not 'flagged'
--      (last_decision = the decision of the latest review, NULL if there is none)
SELECT *
FROM ( SELECT r.*,
              (SELECT TOP 1 rr.decision FROM report_review rr
               WHERE (r.type = 'Lost'  AND rr.lost_id  = r.report_id)
                  OR (r.type = 'Found' AND rr.found_id = r.report_id)
               ORDER BY rr.review_date DESC, rr.review_id DESC) AS last_decision
       FROM ( SELECT 'Lost' AS type, lost_id AS report_id, item_name, date_lost AS report_date, report_status
              FROM lost_report
              UNION ALL
              SELECT 'Found', found_id, item_name, date_found, report_status
              FROM found_report ) AS r ) AS q
WHERE q.report_status = 'pending_review'
  AND (q.last_decision IS NULL OR q.last_decision <> 'flagged')
  AND (@type = '' OR q.type = @type)
ORDER BY q.report_date DESC, q.report_id DESC;

-- 26.2 Flagged tab: the latest review is 'flagged'
SELECT *
FROM ( SELECT r.*,
              (SELECT TOP 1 rr.decision FROM report_review rr
               WHERE (r.type = 'Lost'  AND rr.lost_id  = r.report_id)
                  OR (r.type = 'Found' AND rr.found_id = r.report_id)
               ORDER BY rr.review_date DESC, rr.review_id DESC) AS last_decision
       FROM ( SELECT 'Lost' AS type, lost_id AS report_id, item_name, date_lost AS report_date, report_status
              FROM lost_report
              UNION ALL
              SELECT 'Found', found_id, item_name, date_found, report_status
              FROM found_report ) AS r ) AS q
WHERE q.last_decision = 'flagged'
  AND (@type = '' OR q.type = @type)
ORDER BY q.report_date DESC, q.report_id DESC;

-- 26.3 Reviewed tab: the latest review is 'approved' or 'rejected'
SELECT *
FROM ( SELECT r.*,
              (SELECT TOP 1 rr.decision FROM report_review rr
               WHERE (r.type = 'Lost'  AND rr.lost_id  = r.report_id)
                  OR (r.type = 'Found' AND rr.found_id = r.report_id)
               ORDER BY rr.review_date DESC, rr.review_id DESC) AS last_decision
       FROM ( SELECT 'Lost' AS type, lost_id AS report_id, item_name, date_lost AS report_date, report_status
              FROM lost_report
              UNION ALL
              SELECT 'Found', found_id, item_name, date_found, report_status
              FROM found_report ) AS r ) AS q
WHERE q.last_decision IN ('approved', 'rejected')
  AND (@type = '' OR q.type = @type)
ORDER BY q.report_date DESC, q.report_id DESC;

-- =====================================================================
-- 27. REVIEW REPORT  (Student E - Admin/ReviewReport)
--     On save: 27.8, then 27.3 or 27.4 (approved / rejected only),
--     then 27.11 or 27.12, in one transaction. 27.9 and 27.10 = View potential duplicates.
-- =====================================================================

-- 27.1 Lost report details
SELECT l.lost_id AS report_id, l.item_name, l.description, l.color,
       l.date_lost AS report_date, l.report_status, l.category_id, c.name AS category,
       loc.building AS location, loc.floor, loc.room, u.name AS reported_by
FROM   lost_report l
JOIN   category c   ON c.category_id = l.category_id
JOIN   location loc ON loc.location_id = l.location_id
JOIN   users u      ON u.user_id = l.user_id
WHERE  l.lost_id = @id;

-- 27.2 Found report details
SELECT f.found_id AS report_id, f.item_name, f.description, f.color,
       f.date_found AS report_date, f.report_status, f.category_id, c.name AS category,
       loc.building AS location, loc.floor, loc.room, u.name AS reported_by
FROM   found_report f
JOIN   category c   ON c.category_id = f.category_id
JOIN   location loc ON loc.location_id = f.location_id
JOIN   users u      ON u.user_id = f.user_id
WHERE  f.found_id = @id;

-- 27.3 Update the lost report status (approved / rejected only;
--      a flagged report stays pending_review)
UPDATE lost_report SET report_status = @decision
WHERE  lost_id = @id AND report_status IN ('pending_review', 'approved', 'rejected');

-- 27.4 Update the found report status (approved / rejected only)
UPDATE found_report SET report_status = @decision
WHERE  found_id = @id AND report_status IN ('pending_review', 'approved', 'rejected');

-- 27.5 Images of a found report
SELECT image_url FROM found_item_image WHERE found_id = @id ORDER BY image_no;

-- 27.6 Review history of a lost report
SELECT rr.review_id, u.name AS admin_name, rr.decision, rr.review_date, rr.notes
FROM   report_review rr JOIN users u ON u.user_id = rr.admin_user_id
WHERE  rr.lost_id = @id
ORDER BY rr.review_date DESC;

-- 27.7 Review history of a found report
SELECT rr.review_id, u.name AS admin_name, rr.decision, rr.review_date, rr.notes
FROM   report_review rr JOIN users u ON u.user_id = rr.admin_user_id
WHERE  rr.found_id = @id
ORDER BY rr.review_date DESC;

-- 27.8 Save the review (@lost or @found is NULL)
INSERT INTO report_review (review_id, decision, review_date, notes, admin_user_id, lost_id, found_id)
SELECT ISNULL(MAX(review_id), 0) + 1, @decision, GETDATE(), @notes, @admin, @lost, @found
FROM   report_review;

-- 27.9 Potential duplicates of a lost report: same category and a similar
--      item name, without the report itself
SELECT l.lost_id AS report_id, l.item_name, l.date_lost AS report_date,
       l.report_status, u.name AS reported_by
FROM   lost_report l
JOIN   users u ON u.user_id = l.user_id
WHERE  l.category_id = @catId
  AND  l.lost_id <> @id
  AND  (l.item_name LIKE '%' + @keyword + '%' OR @keyword LIKE '%' + l.item_name + '%')
ORDER BY l.date_lost DESC;

-- 27.10 Potential duplicates of a found report
SELECT f.found_id AS report_id, f.item_name, f.date_found AS report_date,
       f.report_status, u.name AS reported_by
FROM   found_report f
JOIN   users u ON u.user_id = f.user_id
WHERE  f.category_id = @catId
  AND  f.found_id <> @id
  AND  (f.item_name LIKE '%' + @keyword + '%' OR @keyword LIKE '%' + f.item_name + '%')
ORDER BY f.date_found DESC;

-- 27.11 Notify the owner of a lost report about the decision
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT (SELECT ISNULL(MAX(notification_id), 0) + 1 FROM notification),
       'report_review', @message, GETDATE(), user_id
FROM   lost_report WHERE lost_id = @id;

-- 27.12 Notify the finder of a found report about the decision
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT (SELECT ISNULL(MAX(notification_id), 0) + 1 FROM notification),
       'report_review', @message, GETDATE(), user_id
FROM   found_report WHERE found_id = @id;

-- =====================================================================
-- 28. MANAGE USERS  (Student A - Administrator)
-- =====================================================================

-- 28.1 All users with their role, with optional search and filters
SELECT u.user_id, u.name, u.email, u.phone, u.account_status, u.role_id, r.role_name
FROM   users u JOIN role r ON u.role_id = r.role_id
WHERE  (@search IS NULL OR u.name LIKE '%' + @search + '%' OR u.email LIKE '%' + @search + '%')
  AND  (@role_id IS NULL OR u.role_id = @role_id)
  AND  (@status IS NULL OR u.account_status = @status)
ORDER BY u.user_id;

-- 28.2 Update a user's details and role
UPDATE users SET name = @name, phone = @phone, role_id = @role_id WHERE user_id = @user_id;

-- 28.3 Suspend, deactivate or reactivate an account (users are never deleted)
UPDATE users SET account_status = @status WHERE user_id = @user_id;

-- 28.4 Roles for the drop-down
SELECT role_id, role_name FROM role ORDER BY role_id;

-- =====================================================================
-- 29. CATEGORIES & LOCATIONS  (Student B - Administrator)
-- =====================================================================

-- 29.1 Categories with how many reports use each one
SELECT c.category_id, c.name,
       (SELECT COUNT(*) FROM lost_report  l WHERE l.category_id = c.category_id)
     + (SELECT COUNT(*) FROM found_report f WHERE f.category_id = c.category_id) AS reports
FROM   category c
ORDER BY c.name;

-- 29.2 Add a category
INSERT INTO category (category_id, name)
SELECT ISNULL(MAX(category_id), 0) + 1, @name FROM category;

-- 29.3 Rename a category
UPDATE category SET name = @name WHERE category_id = @category_id;

-- 29.4 Remove a category (only if no report uses it)
DELETE FROM category
WHERE  category_id = @category_id
  AND  NOT EXISTS (SELECT 1 FROM lost_report  WHERE category_id = @category_id)
  AND  NOT EXISTS (SELECT 1 FROM found_report WHERE category_id = @category_id);

-- 29.5 Locations
SELECT location_id, building, floor, room FROM location ORDER BY building, floor, room;

-- 29.6 Add a location
INSERT INTO location (location_id, building, floor, room)
SELECT ISNULL(MAX(location_id), 0) + 1, @building, @floor, @room FROM location;

-- 29.7 Edit a location
UPDATE location SET building = @building, floor = @floor, room = @room
WHERE  location_id = @location_id;

-- 29.8 Remove a location (only if nothing uses it)
DELETE FROM location
WHERE  location_id = @location_id
  AND  NOT EXISTS (SELECT 1 FROM lost_report    WHERE location_id = @location_id)
  AND  NOT EXISTS (SELECT 1 FROM found_report   WHERE location_id = @location_id)
  AND  NOT EXISTS (SELECT 1 FROM storage_record WHERE location_id = @location_id);

-- 29.9 Check that no other category has this name (before 29.2 and 29.3)
SELECT COUNT(*) FROM category WHERE name = @name AND category_id <> @category_id;

-- =====================================================================
-- 30. ESCALATED CLAIMS  (Administrator)
--     Steps 30.2 - 30.7 run together in one transaction.
-- =====================================================================

-- 30.1 Claims waiting for the admin's final decision
SELECT c.claim_id, c.claim_date, c.claim_details, c.claim_status, c.found_id,
       fr.item_name, fr.color, fr.date_found, fr.report_status AS found_status,
       cat.name AS category_name, l.building, l.floor, l.room,
       (SELECT TOP 1 img.image_url FROM found_item_image img
        WHERE img.found_id = fr.found_id ORDER BY img.image_no) AS image_url,
       claimant.name AS claimant_name, claimant.email AS claimant_email,
       staff.name AS assigned_staff_name,
       (SELECT COUNT(*) FROM claim c2
        WHERE c2.found_id = c.found_id
          AND c2.claim_status IN ('pending', 'under_review', 'escalated')) AS open_claims_on_item
FROM   claim c
JOIN   found_report fr ON c.found_id = fr.found_id
JOIN   category cat ON fr.category_id = cat.category_id
JOIN   location l ON fr.location_id = l.location_id
JOIN   users claimant ON c.claimant_user_id = claimant.user_id
LEFT JOIN users staff ON c.assigned_staff_id = staff.user_id
WHERE  c.claim_status = 'escalated'
ORDER BY c.found_id, c.claim_date, c.claim_id;

-- 30.2 Save the admin's decision (approved or rejected)
INSERT INTO admin_review (admin_review_id, decision, review_date, notes, admin_user_id, claim_id)
SELECT ISNULL(MAX(admin_review_id), 0) + 1, @decision, GETDATE(), @notes, @admin_user_id, @claim_id
FROM   admin_review;

-- 30.3 Update the claim status
UPDATE claim SET claim_status = @decision
WHERE  claim_id = @claim_id AND claim_status = 'escalated';

-- 30.4 An approved claim sets its found report to claimed
UPDATE found_report SET report_status = 'claimed'
WHERE  found_id = @found_id AND report_status IN ('approved', 'in_storage');

-- 30.5 Notify the claimant (the page builds the text in @message)
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT ISNULL(MAX(notification_id), 0) + 1, 'claim_decision', @message, GETDATE(), @user_id
FROM   notification;

-- 30.6 Other open claims on the approved item (each claimant is notified with 30.5)
SELECT claim_id, claimant_user_id FROM claim
WHERE  found_id = @found_id AND claim_id <> @claim_id
  AND  claim_status IN ('pending', 'under_review', 'escalated');

-- 30.7 Reject those other claims
UPDATE claim SET claim_status = 'rejected'
WHERE  found_id = @found_id AND claim_id <> @claim_id
  AND  claim_status IN ('pending', 'under_review', 'escalated');

-- 30.8 Verification records of the escalated claims
SELECT vr.verification_id, vr.claim_id, vr.result, vr.notes, u.name AS staff_name
FROM   verification_record vr
JOIN   claim c ON vr.claim_id = c.claim_id
JOIN   users u ON vr.staff_user_id = u.user_id
WHERE  c.claim_status = 'escalated'
ORDER BY vr.verification_id DESC;

-- 30.9 Latest admin decisions
SELECT TOP 15 ar.admin_review_id, ar.claim_id, fr.found_id, fr.item_name,
       claimant.name AS claimant_name, a.name AS admin_name,
       ar.decision, ar.review_date, ar.notes
FROM   admin_review ar
JOIN   claim c ON ar.claim_id = c.claim_id
JOIN   found_report fr ON c.found_id = fr.found_id
JOIN   users claimant ON c.claimant_user_id = claimant.user_id
JOIN   users a ON ar.admin_user_id = a.user_id
ORDER BY ar.review_date DESC, ar.admin_review_id DESC;

-- =====================================================================
-- 32. STATISTICS  (Student E - Admin/Statistics)
--     @from = start of the chosen period (semester, year or all)
-- =====================================================================

-- 32.1 Total lost reports
SELECT COUNT(*) FROM lost_report WHERE date_lost >= @from;

-- 32.2 Total found reports
SELECT COUNT(*) FROM found_report WHERE date_found >= @from;

-- 32.3 Successful returns
SELECT COUNT(*) FROM item_return WHERE return_date IS NOT NULL AND return_date >= @from;

-- 32.4 Unresolved cases (reports still open)
SELECT (SELECT COUNT(*) FROM lost_report
        WHERE report_status IN ('pending_review', 'approved', 'matched') AND date_lost >= @from)
     + (SELECT COUNT(*) FROM found_report
        WHERE report_status IN ('pending_review', 'approved', 'in_storage', 'claimed') AND date_found >= @from);

-- 32.5 Reports per month
SELECT YEAR(d) AS y, MONTH(d) AS m, SUM(is_lost) AS lost, SUM(is_found) AS found
FROM ( SELECT date_lost AS d, 1 AS is_lost, 0 AS is_found FROM lost_report WHERE date_lost >= @from
       UNION ALL
       SELECT date_found, 0, 1 FROM found_report WHERE date_found >= @from ) AS x
GROUP BY YEAR(d), MONTH(d)
ORDER BY y, m;

-- 32.6 Reports and returns by category
SELECT c.name AS category,
       (SELECT COUNT(*) FROM lost_report l
        WHERE l.category_id = c.category_id AND l.date_lost >= @from) AS lost,
       (SELECT COUNT(*) FROM found_report f
        WHERE f.category_id = c.category_id AND f.date_found >= @from) AS found,
       (SELECT COUNT(*) FROM item_return r
        JOIN claim cl ON cl.claim_id = r.claim_id
        JOIN found_report f ON f.found_id = cl.found_id
        WHERE f.category_id = c.category_id
          AND r.return_date IS NOT NULL AND r.return_date >= @from) AS returned
FROM   category c
ORDER BY c.name;
