-- DEMO HISTORY: verification records and notifications that match the sample claims, matches and reviews.
-- Run after test_data_E.sql and demo_data.sql, on the FindIt database. Running it again adds nothing new.

-- 1. Verification records: one for every claim that staff already checked.
--    A claim that also has an admin review was escalated by the staff member first.
INSERT INTO verification_record (verification_id, result, notes, claim_id, staff_user_id)
SELECT 400 + c.claim_id, 'escalated', 'Details are not enough to decide. Sent to the administrator.', c.claim_id, c.assigned_staff_id
FROM   claim c
WHERE  c.assigned_staff_id IS NOT NULL
  AND  (c.claim_status = 'escalated' OR c.claim_id IN (SELECT claim_id FROM admin_review))
  AND  c.claim_id NOT IN (SELECT claim_id FROM verification_record);

INSERT INTO verification_record (verification_id, result, notes, claim_id, staff_user_id)
SELECT 400 + c.claim_id, c.claim_status, 'Claim details compared with the item in storage.', c.claim_id, c.assigned_staff_id
FROM   claim c
WHERE  c.assigned_staff_id IS NOT NULL
  AND  c.claim_status IN ('approved', 'rejected')
  AND  c.claim_id NOT IN (SELECT claim_id FROM verification_record);

-- 2. Notification to the claimant when a claim is decided
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT 100 + c.claim_id, 'claim_decision',
       'Update on your claim CL-' + CAST(c.claim_id AS VARCHAR(10)) + ' (' + f.item_name + '): ' + c.claim_status + '.',
       DATEADD(hour, 15, CAST(c.claim_date AS DATETIME)), c.claimant_user_id
FROM   claim c
JOIN   found_report f ON f.found_id = c.found_id
WHERE  c.claim_status IN ('approved', 'rejected', 'escalated')
  AND  100 + c.claim_id NOT IN (SELECT notification_id FROM notification);

-- 3. Notification to the claimant when the collection is scheduled
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT 200 + r.return_id, 'collection',
       'Your item (' + f.item_name + ') is ready for collection at ' + r.collection_location + '.',
       DATEADD(hour, 16, CAST(c.claim_date AS DATETIME)), r.recipient_user_id
FROM   item_return r
JOIN   claim c ON c.claim_id = r.claim_id
JOIN   found_report f ON f.found_id = c.found_id
WHERE  200 + r.return_id NOT IN (SELECT notification_id FROM notification);

-- 4. Notification to the owner of the lost report when a match is confirmed
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT 300 + m.found_id, 'potential_match',
       'A match was confirmed for your lost item: ' + l.item_name + ' (FR-' + CAST(m.found_id AS VARCHAR(10)) + ').',
       DATEADD(hour, 12, CAST(m.match_date AS DATETIME)), l.user_id
FROM   matches m
JOIN   lost_report l ON l.lost_id = m.lost_id
WHERE  m.match_status = 'confirmed'
  AND  300 + m.found_id NOT IN (SELECT notification_id FROM notification);

-- 5. Notification to the reporter when the admin reviews a lost report
INSERT INTO notification (notification_id, type, message, sent_on, user_id)
SELECT 400 + v.review_id, 'report_review',
       'Your lost report LR-' + CAST(l.lost_id AS VARCHAR(10)) + ' (' + l.item_name + ') was ' + v.decision + '.',
       v.review_date, l.user_id
FROM   report_review v
JOIN   lost_report l ON l.lost_id = v.lost_id
WHERE  v.decision IN ('approved', 'rejected')
  AND  400 + v.review_id NOT IN (SELECT notification_id FROM notification);