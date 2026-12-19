SET NOCOUNT ON;

DECLARE @Today DATE = CAST(GETDATE() AS DATE);

/* -----------------------------------------------------------
   1. READ EXISTING USERS ONLY (zero inserts/updates on users or role)
----------------------------------------------------------- */
DECLARE @StaffUserId INT = (
    SELECT TOP 1 u.user_id
    FROM dbo.users u
    INNER JOIN dbo.role r ON u.role_id = r.role_id
    WHERE u.account_status = 'active'
      AND r.role_name = 'Staff Member'
    ORDER BY u.user_id ASC
);

DECLARE @User1Id INT = (
    SELECT TOP 1 u.user_id
    FROM dbo.users u
    INNER JOIN dbo.role r ON u.role_id = r.role_id
    WHERE u.account_status = 'active'
      AND r.role_name = 'Registered User'
    ORDER BY u.user_id ASC
);

DECLARE @User2Id INT = (
    SELECT TOP 1 u.user_id
    FROM dbo.users u
    INNER JOIN dbo.role r ON u.role_id = r.role_id
    WHERE u.account_status = 'active'
      AND r.role_name = 'Registered User'
      AND u.user_id <> @User1Id
    ORDER BY u.user_id ASC
);

DECLARE @AdminUserId INT = (
    SELECT TOP 1 u.user_id
    FROM dbo.users u
    INNER JOIN dbo.role r ON u.role_id = r.role_id
    WHERE u.account_status = 'active'
      AND r.role_name = 'Administrator'
    ORDER BY u.user_id ASC
);

IF @StaffUserId IS NULL OR @User1Id IS NULL
BEGIN
    RAISERROR('Need at least one active Staff Member and one active Registered User in dbo.users. No demo data was inserted.', 16, 1);
    RETURN;
END;

DECLARE @ReporterUserId INT = COALESCE(@User2Id, @User1Id);

IF @User2Id IS NULL
    PRINT 'Note: Only one active Registered User found; skipping the competing second-user claim on Portable SSD Drive.';

IF @AdminUserId IS NULL
    PRINT 'Note: No active Administrator user found in dbo.users; skipping the sample admin_review row (pending escalated claims will still be created).';

/* -----------------------------------------------------------
   2. CATEGORIES (reuses existing by name, inserts only missing)
----------------------------------------------------------- */
DECLARE @CatBags INT = (SELECT TOP 1 category_id FROM dbo.category WHERE name = 'Bags');
IF @CatBags IS NULL
BEGIN
    SELECT @CatBags = ISNULL(MAX(category_id), 0) + 1 FROM dbo.category;
    INSERT INTO dbo.category (category_id, name) VALUES (@CatBags, 'Bags');
END;

DECLARE @CatElec INT = (SELECT TOP 1 category_id FROM dbo.category WHERE name = 'Electronics');
IF @CatElec IS NULL
BEGIN
    SELECT @CatElec = ISNULL(MAX(category_id), 0) + 1 FROM dbo.category;
    INSERT INTO dbo.category (category_id, name) VALUES (@CatElec, 'Electronics');
END;

DECLARE @CatPersonal INT = (SELECT TOP 1 category_id FROM dbo.category WHERE name = 'Personal Items');
IF @CatPersonal IS NULL
BEGIN
    SELECT @CatPersonal = ISNULL(MAX(category_id), 0) + 1 FROM dbo.category;
    INSERT INTO dbo.category (category_id, name) VALUES (@CatPersonal, 'Personal Items');
END;

DECLARE @CatStationery INT = (SELECT TOP 1 category_id FROM dbo.category WHERE name = 'Stationery');
IF @CatStationery IS NULL
BEGIN
    SELECT @CatStationery = ISNULL(MAX(category_id), 0) + 1 FROM dbo.category;
    INSERT INTO dbo.category (category_id, name) VALUES (@CatStationery, 'Stationery');
END;

DECLARE @CatClothing INT = (SELECT TOP 1 category_id FROM dbo.category WHERE name = 'Clothing');
IF @CatClothing IS NULL
BEGIN
    SELECT @CatClothing = ISNULL(MAX(category_id), 0) + 1 FROM dbo.category;
    INSERT INTO dbo.category (category_id, name) VALUES (@CatClothing, 'Clothing');
END;

/* -----------------------------------------------------------
   3. NEW LOCATIONS (distinct from old Main Library / Student Center)
----------------------------------------------------------- */
DECLARE @LocEng INT = (
    SELECT TOP 1 location_id FROM dbo.location
    WHERE building = 'Engineering Wing' AND floor = '2nd Floor' AND room = 'Room 215'
);
IF @LocEng IS NULL
BEGIN
    SELECT @LocEng = ISNULL(MAX(location_id), 0) + 1 FROM dbo.location;
    INSERT INTO dbo.location (location_id, building, floor, room)
    VALUES (@LocEng, 'Engineering Wing', '2nd Floor', 'Room 215');
END;

DECLARE @LocSci INT = (
    SELECT TOP 1 location_id FROM dbo.location
    WHERE building = 'Science Complex' AND floor = 'Ground Floor' AND room = 'Room 102'
);
IF @LocSci IS NULL
BEGIN
    SELECT @LocSci = ISNULL(MAX(location_id), 0) + 1 FROM dbo.location;
    INSERT INTO dbo.location (location_id, building, floor, room)
    VALUES (@LocSci, 'Science Complex', 'Ground Floor', 'Room 102');
END;

DECLARE @LocAdmin INT = (
    SELECT TOP 1 location_id FROM dbo.location
    WHERE building = 'Admin Annex' AND floor = '1st Floor' AND room = 'Vault B'
);
IF @LocAdmin IS NULL
BEGIN
    SELECT @LocAdmin = ISNULL(MAX(location_id), 0) + 1 FROM dbo.location;
    INSERT INTO dbo.location (location_id, building, floor, room)
    VALUES (@LocAdmin, 'Admin Annex', '1st Floor', 'Vault B');
END;

/* -----------------------------------------------------------
   4. FRESH FOUND REPORTS (all new item names, auto-incremented IDs)
----------------------------------------------------------- */
-- RecordRecievedItem: Initial Storage ('approved')
DECLARE @F_Pencil INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Titanium Mechanical Pencil');
IF @F_Pencil IS NULL
BEGIN
    SELECT @F_Pencil = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Pencil, 'Titanium Mechanical Pencil', 'Drafting pencil left on desk 4B', 'Silver', DATEADD(day, -4, @Today), 'approved', @ReporterUserId, @CatStationery, @LocEng);
END;

DECLARE @F_Bag INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Canvas Messenger Bag');
IF @F_Bag IS NULL
BEGIN
    SELECT @F_Bag = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Bag, 'Canvas Messenger Bag', 'Waxed canvas bag with brass buckles', 'Olive', DATEADD(day, -3, @Today), 'approved', @ReporterUserId, @CatBags, @LocSci);
END;

-- RecordRecievedItem: Relocation ('in_storage') + Matches + AssignedClaims
DECLARE @F_Hub INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'USB-C Docking Hub');
IF @F_Hub IS NULL
BEGIN
    SELECT @F_Hub = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Hub, 'USB-C Docking Hub', '7-port aluminum adapter with HDMI and Ethernet', 'Grey', DATEADD(day, -6, @Today), 'in_storage', @ReporterUserId, @CatElec, @LocEng);
END;

-- UnclaimedItems: Aging buckets (80d / 45d / 20d, zero active claims -> archivable)
DECLARE @F_Thermos INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Insulated Steel Thermos');
IF @F_Thermos IS NULL
BEGIN
    SELECT @F_Thermos = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Thermos, 'Insulated Steel Thermos', '750ml matte vacuum flask found near auditorium', 'Green', DATEADD(day, -81, @Today), 'in_storage', @ReporterUserId, @CatPersonal, @LocSci);
END;

DECLARE @F_Calc INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Casio Scientific Calculator');
IF @F_Calc IS NULL
BEGIN
    SELECT @F_Calc = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Calc, 'Casio Scientific Calculator', 'Non-programmable exam calculator with slide cover', 'Black', DATEADD(day, -46, @Today), 'in_storage', @ReporterUserId, @CatElec, @LocEng);
END;

DECLARE @F_Beanie INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Navy Knit Beanie');
IF @F_Beanie IS NULL
BEGIN
    SELECT @F_Beanie = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Beanie, 'Navy Knit Beanie', 'Wool cuffed winter hat left on hallway bench', 'Navy', DATEADD(day, -21, @Today), 'in_storage', @ReporterUserId, @CatClothing, @LocAdmin);
END;

-- EscalatedClaims (69d in_storage WITH active claims -> must stay hidden from UnclaimedItems)
DECLARE @F_SSD INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Portable SSD Drive');
IF @F_SSD IS NULL
BEGIN
    SELECT @F_SSD = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_SSD, 'Portable SSD Drive', '1TB external USB-C SSD found in Lab 3', 'Charcoal', DATEADD(day, -70, @Today), 'in_storage', @ReporterUserId, @CatElec, @LocEng);
END;

-- EscalatedClaims: Second escalated claim ('approved' item -> test Reject or Approve)
DECLARE @F_Watch INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Stainless Smartwatch');
IF @F_Watch IS NULL
BEGIN
    SELECT @F_Watch = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Watch, 'Stainless Smartwatch', 'Round dial smartwatch with braided band', 'Silver', DATEADD(day, -5, @Today), 'approved', @ReporterUserId, @CatPersonal, @LocAdmin);
END;

-- ScheduleRecordItem: 1 ready to schedule ('claimed'), 1 scheduled ('in_storage'), 1 completed ('returned')
DECLARE @F_Cardholder INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Leather Cardholder');
IF @F_Cardholder IS NULL
BEGIN
    SELECT @F_Cardholder = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Cardholder, 'Leather Cardholder', 'Slim tan leather sleeve with 4 card slots', 'Tan', DATEADD(day, -11, @Today), 'claimed', @ReporterUserId, @CatPersonal, @LocSci);
END;

DECLARE @F_Earbuds INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Wireless Earbuds Case');
IF @F_Earbuds IS NULL
BEGIN
    SELECT @F_Earbuds = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_Earbuds, 'Wireless Earbuds Case', 'White charging case with left earbud inside', 'White', DATEADD(day, -7, @Today), 'in_storage', @ReporterUserId, @CatElec, @LocSci);
END;

DECLARE @F_LabCoat INT = (SELECT TOP 1 found_id FROM dbo.found_report WHERE item_name = 'Blue Lab Coat');
IF @F_LabCoat IS NULL
BEGIN
    SELECT @F_LabCoat = ISNULL(MAX(found_id), 0) + 1 FROM dbo.found_report;
    INSERT INTO dbo.found_report (found_id, item_name, description, color, date_found, report_status, user_id, category_id, location_id)
    VALUES (@F_LabCoat, 'Blue Lab Coat', 'Size M cotton coat with pocket monogram', 'Light Blue', DATEADD(day, -16, @Today), 'returned', @ReporterUserId, @CatClothing, @LocAdmin);
END;

/* -----------------------------------------------------------
   5. STORAGE RECORDS (one initial record per stored item)
----------------------------------------------------------- */
DECLARE @NextStorageId INT;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_Hub)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 630, CAST(DATEADD(day, -5, @Today) AS DATETIME)), @F_Hub, @LocEng, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_Thermos)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 540, CAST(DATEADD(day, -80, @Today) AS DATETIME)), @F_Thermos, @LocSci, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_Calc)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 795, CAST(DATEADD(day, -45, @Today) AS DATETIME)), @F_Calc, @LocEng, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_Beanie)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 705, CAST(DATEADD(day, -20, @Today) AS DATETIME)), @F_Beanie, @LocAdmin, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_SSD)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 900, CAST(DATEADD(day, -69, @Today) AS DATETIME)), @F_SSD, @LocEng, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_Cardholder)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 570, CAST(DATEADD(day, -10, @Today) AS DATETIME)), @F_Cardholder, @LocSci, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_Earbuds)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 660, CAST(DATEADD(day, -6, @Today) AS DATETIME)), @F_Earbuds, @LocSci, @StaffUserId);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.storage_record WHERE found_id = @F_LabCoat)
BEGIN
    SELECT @NextStorageId = ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record;
    INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
    VALUES (@NextStorageId, DATEADD(minute, 600, CAST(DATEADD(day, -15, @Today) AS DATETIME)), @F_LabCoat, @LocAdmin, @StaffUserId);
END;

/* -----------------------------------------------------------
   6. LOST REPORTS & MATCHES
----------------------------------------------------------- */
DECLARE @L_Bag INT = (SELECT TOP 1 lost_id FROM dbo.lost_report WHERE item_name = 'Canvas Messenger Bag');
IF @L_Bag IS NULL
BEGIN
    SELECT @L_Bag = ISNULL(MAX(lost_id), 0) + 1 FROM dbo.lost_report;
    INSERT INTO dbo.lost_report (lost_id, item_name, description, color, date_lost, report_status, user_id, category_id, location_id)
    VALUES (@L_Bag, 'Canvas Messenger Bag', 'Olive canvas crossbody bag lost near café entrance', 'Olive', DATEADD(day, -4, @Today), 'approved', @User1Id, @CatBags, @LocSci);
END;

DECLARE @L_Hub INT = (SELECT TOP 1 lost_id FROM dbo.lost_report WHERE item_name = 'USB-C Docking Hub');
IF @L_Hub IS NULL
BEGIN
    SELECT @L_Hub = ISNULL(MAX(lost_id), 0) + 1 FROM dbo.lost_report;
    INSERT INTO dbo.lost_report (lost_id, item_name, description, color, date_lost, report_status, user_id, category_id, location_id)
    VALUES (@L_Hub, 'USB-C Docking Hub', 'Left grey multi-port hub plugged into podium', 'Grey', DATEADD(day, -7, @Today), 'approved', @User1Id, @CatElec, @LocEng);
END;

DECLARE @L_Cardholder INT = (SELECT TOP 1 lost_id FROM dbo.lost_report WHERE item_name = 'Leather Cardholder');
IF @L_Cardholder IS NULL
BEGIN
    SELECT @L_Cardholder = ISNULL(MAX(lost_id), 0) + 1 FROM dbo.lost_report;
    INSERT INTO dbo.lost_report (lost_id, item_name, description, color, date_lost, report_status, user_id, category_id, location_id)
    VALUES (@L_Cardholder, 'Leather Cardholder', 'Tan cardholder with transit pass missing since last week', 'Tan', DATEADD(day, -12, @Today), 'approved', @User1Id, @CatPersonal, @LocSci);
END;

DECLARE @L_Earbuds INT = (SELECT TOP 1 lost_id FROM dbo.lost_report WHERE item_name = 'Wireless Earbuds Case');
IF @L_Earbuds IS NULL
BEGIN
    SELECT @L_Earbuds = ISNULL(MAX(lost_id), 0) + 1 FROM dbo.lost_report;
    INSERT INTO dbo.lost_report (lost_id, item_name, description, color, date_lost, report_status, user_id, category_id, location_id)
    VALUES (@L_Earbuds, 'Wireless Earbuds Case', 'White wireless earbud case with one missing bud', 'White', DATEADD(day, -8, @Today), 'approved', @User1Id, @CatElec, @LocSci);
END;

DECLARE @L_LabCoat INT = (SELECT TOP 1 lost_id FROM dbo.lost_report WHERE item_name = 'Blue Lab Coat');
IF @L_LabCoat IS NULL
BEGIN
    SELECT @L_LabCoat = ISNULL(MAX(lost_id), 0) + 1 FROM dbo.lost_report;
    INSERT INTO dbo.lost_report (lost_id, item_name, description, color, date_lost, report_status, user_id, category_id, location_id)
    VALUES (@L_LabCoat, 'Blue Lab Coat', 'Light blue size M lab coat left in locker room', 'Light Blue', DATEADD(day, -17, @Today), 'resolved', @User1Id, @CatClothing, @LocAdmin);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.matches WHERE lost_id = @L_Bag AND found_id = @F_Bag)
    INSERT INTO dbo.matches (lost_id, found_id, match_date, match_status)
    VALUES (@L_Bag, @F_Bag, DATEADD(day, -2, @Today), 'suggested');

IF NOT EXISTS (SELECT 1 FROM dbo.matches WHERE lost_id = @L_Hub AND found_id = @F_Hub)
    INSERT INTO dbo.matches (lost_id, found_id, match_date, match_status)
    VALUES (@L_Hub, @F_Hub, DATEADD(day, -4, @Today), 'suggested');

IF NOT EXISTS (SELECT 1 FROM dbo.matches WHERE lost_id = @L_Cardholder AND found_id = @F_Cardholder)
    INSERT INTO dbo.matches (lost_id, found_id, match_date, match_status)
    VALUES (@L_Cardholder, @F_Cardholder, DATEADD(day, -10, @Today), 'suggested');

IF NOT EXISTS (SELECT 1 FROM dbo.matches WHERE lost_id = @L_Earbuds AND found_id = @F_Earbuds)
    INSERT INTO dbo.matches (lost_id, found_id, match_date, match_status)
    VALUES (@L_Earbuds, @F_Earbuds, DATEADD(day, -6, @Today), 'suggested');

IF NOT EXISTS (SELECT 1 FROM dbo.matches WHERE lost_id = @L_LabCoat AND found_id = @F_LabCoat)
    INSERT INTO dbo.matches (lost_id, found_id, match_date, match_status)
    VALUES (@L_LabCoat, @F_LabCoat, DATEADD(day, -14, @Today), 'suggested');

/* -----------------------------------------------------------
   7. CLAIMS
----------------------------------------------------------- */
DECLARE @C_Hub INT = (SELECT TOP 1 claim_id FROM dbo.claim WHERE found_id = @F_Hub AND claimant_user_id = @User1Id);
IF @C_Hub IS NULL
BEGIN
    SELECT @C_Hub = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_Hub, DATEADD(day, -2, @Today), 'Small white paint speck near the Ethernet port.', 'under_review', @F_Hub, @User1Id, @StaffUserId);
END;

DECLARE @C_SSD_Esc INT = (SELECT TOP 1 claim_id FROM dbo.claim WHERE found_id = @F_SSD AND claimant_user_id = @User1Id);
IF @C_SSD_Esc IS NULL
BEGIN
    SELECT @C_SSD_Esc = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_SSD_Esc, DATEADD(day, -5, @Today), 'Samsung T7 1TB with red silicone bumper and sticker on back.', 'escalated', @F_SSD, @User1Id, @StaffUserId);
END;

-- Competing pending claim (only created if a 2nd active Registered User exists)
IF @User2Id IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM dbo.claim WHERE found_id = @F_SSD AND claimant_user_id = @User2Id)
BEGIN
    DECLARE @C_SSD_Comp INT;
    SELECT @C_SSD_Comp = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_SSD_Comp, DATEADD(day, -4, @Today), 'Charcoal external SSD left near bench 2 with scuffed corner.', 'pending', @F_SSD, @User2Id, @StaffUserId);
END;

DECLARE @C_Watch INT = (SELECT TOP 1 claim_id FROM dbo.claim WHERE found_id = @F_Watch AND claimant_user_id = @User1Id);
IF @C_Watch IS NULL
BEGIN
    SELECT @C_Watch = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_Watch, DATEADD(day, -3, @Today), 'Braided sport loop band; lock screen wallpaper shows mountains.', 'escalated', @F_Watch, @User1Id, @StaffUserId);
END;

DECLARE @C_Cardholder INT = (SELECT TOP 1 claim_id FROM dbo.claim WHERE found_id = @F_Cardholder AND claimant_user_id = @User1Id);
IF @C_Cardholder IS NULL
BEGIN
    SELECT @C_Cardholder = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_Cardholder, DATEADD(day, -9, @Today), 'Contains a yellow library card in the rear slot.', 'approved', @F_Cardholder, @User1Id, @StaffUserId);
END;

DECLARE @C_Earbuds INT = (SELECT TOP 1 claim_id FROM dbo.claim WHERE found_id = @F_Earbuds AND claimant_user_id = @User1Id);
IF @C_Earbuds IS NULL
BEGIN
    SELECT @C_Earbuds = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_Earbuds, DATEADD(day, -4, @Today), 'Serial inside lid ends with K9X4; right earbud is at home.', 'approved', @F_Earbuds, @User1Id, @StaffUserId);
END;

DECLARE @C_LabCoat INT = (SELECT TOP 1 claim_id FROM dbo.claim WHERE found_id = @F_LabCoat AND claimant_user_id = @User1Id);
IF @C_LabCoat IS NULL
BEGIN
    SELECT @C_LabCoat = ISNULL(MAX(claim_id), 0) + 1 FROM dbo.claim;
    INSERT INTO dbo.claim (claim_id, claim_date, claim_details, claim_status, found_id, claimant_user_id, assigned_staff_id)
    VALUES (@C_LabCoat, DATEADD(day, -12, @Today), 'Two initials stitched above the left chest pocket.', 'approved', @F_LabCoat, @User1Id, @StaffUserId);
END;

/* -----------------------------------------------------------
   8. ITEM RETURNS (1 scheduled handover, 1 completed/locked handover)
----------------------------------------------------------- */
DECLARE @NextReturnId INT;

IF NOT EXISTS (SELECT 1 FROM dbo.item_return WHERE claim_id = @C_Earbuds)
BEGIN
    SELECT @NextReturnId = ISNULL(MAX(return_id), 0) + 1 FROM dbo.item_return;
    INSERT INTO dbo.item_return (return_id, scheduled_collection_date, collection_location, return_date, claim_id, staff_user_id, recipient_user_id)
    VALUES (@NextReturnId, DATEADD(minute, 840, CAST(DATEADD(day, 1, @Today) AS DATETIME)), 'Science Complex - Room 102', NULL, @C_Earbuds, @StaffUserId, @User1Id);
END;

IF NOT EXISTS (SELECT 1 FROM dbo.item_return WHERE claim_id = @C_LabCoat)
BEGIN
    SELECT @NextReturnId = ISNULL(MAX(return_id), 0) + 1 FROM dbo.item_return;
    INSERT INTO dbo.item_return (return_id, scheduled_collection_date, collection_location, return_date, claim_id, staff_user_id, recipient_user_id)
    VALUES (@NextReturnId, DATEADD(minute, 660, CAST(DATEADD(day, -8, @Today) AS DATETIME)), 'Admin Annex - Vault B', DATEADD(minute, 690, CAST(DATEADD(day, -8, @Today) AS DATETIME)), @C_LabCoat, @StaffUserId, @User1Id);
END;

/* -----------------------------------------------------------
   9. OPTIONAL ADMIN REVIEW (only runs if an active Admin user exists)
----------------------------------------------------------- */
IF @AdminUserId IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM dbo.admin_review WHERE claim_id = @C_Cardholder)
BEGIN
    DECLARE @NextReviewId INT;
    SELECT @NextReviewId = ISNULL(MAX(admin_review_id), 0) + 1 FROM dbo.admin_review;
    INSERT INTO dbo.admin_review (admin_review_id, decision, review_date, notes, admin_user_id, claim_id)
    VALUES (@NextReviewId, 'approved', DATEADD(minute, 840, CAST(DATEADD(day, -7, @Today) AS DATETIME)), 'Verified matching lost report details and card description.', @AdminUserId, @C_Cardholder);
END;

/* -----------------------------------------------------------
   10. VERIFY FRESH SEEDED ROWS
----------------------------------------------------------- */
SELECT
    fr.found_id,
    fr.item_name,
    fr.report_status AS found_status,
    sr.stored_on,
    c.claim_id,
    c.claim_status,
    ir.scheduled_collection_date,
    ir.return_date
FROM dbo.found_report fr
LEFT JOIN dbo.storage_record sr ON sr.storage_id =
    (SELECT TOP 1 s.storage_id
     FROM dbo.storage_record s
     WHERE s.found_id = fr.found_id
     ORDER BY s.stored_on DESC, s.storage_id DESC)
LEFT JOIN dbo.claim c ON c.found_id = fr.found_id
LEFT JOIN dbo.item_return ir ON ir.claim_id = c.claim_id
WHERE fr.item_name IN (
    'Titanium Mechanical Pencil',
    'Canvas Messenger Bag',
    'USB-C Docking Hub',
    'Insulated Steel Thermos',
    'Casio Scientific Calculator',
    'Navy Knit Beanie',
    'Portable SSD Drive',
    'Stainless Smartwatch',
    'Leather Cardholder',
    'Wireless Earbuds Case',
    'Blue Lab Coat'
)
ORDER BY fr.found_id ASC, c.claim_id ASC;