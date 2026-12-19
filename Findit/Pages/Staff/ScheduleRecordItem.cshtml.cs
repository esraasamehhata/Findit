using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;
using Findit.Data;
using Findit.Helpers;

namespace Findit.Pages.Staff;

public class ScheduleRecordItemModel : PageModel
{
    private readonly string _connectionString;

    public ScheduleRecordItemModel(DB db)
    {
        _connectionString = db.con.ConnectionString;
    }

    public string LoggedInStaff { get; set; } = "Staff Member";
    public int StaffUserId { get; set; }

    public List<ApprovedClaimReturnRow> ApprovedClaims { get; set; } = new();
    public List<UserOption> RegisteredUsers { get; set; } = new();

    [BindProperty(SupportsGet = true)]
    public int SelectedClaimId { get; set; }

    public string SelectedClaimLabel { get; set; } = string.Empty;
    public int SelectedClaimantUserId { get; set; }
    public bool IsSelectedCompleted { get; set; }

    [BindProperty]
    public DateTime ScheduledCollectionDate { get; set; }

    [BindProperty]
    public string CollectionLocation { get; set; } = string.Empty;

    [BindProperty]
    public int RecipientUserId { get; set; }

    [BindProperty]
    public DateTime ReturnDate { get; set; }

    public string? StatusMessage { get; set; }
    public string? ErrorMessage { get; set; }

    public IActionResult OnGet()
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        var now = DateTime.Now;
        var cleanNow = new DateTime(now.Year, now.Month, now.Day, now.Hour, now.Minute, 0);
        ScheduledCollectionDate = cleanNow.AddDays(1);
        ReturnDate = cleanNow;

        try
        {
            LoadPageData(applySelectedReturnValues: true);
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error loading returns page: {ex.Message}";
        }

        return Page();
    }

    public IActionResult OnPostSelectClaim(int claimId)
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        SelectedClaimId = claimId;
        ModelState.Clear();
        SafeLoadPageData(applySelectedReturnValues: true);
        return Page();
    }

    public IActionResult OnPostScheduleCollection()
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        if (SelectedClaimId <= 0 || string.IsNullOrWhiteSpace(CollectionLocation))
        {
            ErrorMessage = "Please select an approved claim and enter a collection location.";
            SafeLoadPageData();
            return Page();
        }

        var cleanLocation = CollectionLocation.Trim();
        if (cleanLocation.Length > 200)
        {
            ErrorMessage = "Collection location must be 200 characters or fewer.";
            SafeLoadPageData();
            return Page();
        }

        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();

            if (!ResolveActiveStaff(con))
            {
                ErrorMessage = "Only an active Staff Member can schedule item collections.";
                LoadPageData(con);
                return Page();
            }

            using var tx = con.BeginTransaction();

            const string claimLookupSql = @"
                SELECT c.claim_id, c.claim_date, c.claim_status, c.claimant_user_id, fr.item_name, fr.report_status AS found_status
                FROM dbo.claim c WITH (UPDLOCK, HOLDLOCK)
                INNER JOIN dbo.found_report fr WITH (UPDLOCK, HOLDLOCK) ON c.found_id = fr.found_id
                WHERE c.claim_id = @claim_id;";

            DateTime claimDate;
            int claimantUserId;
            string claimStatus;
            string itemName;
            string foundStatus;

            using (var cmd = new SqlCommand(claimLookupSql, con, tx))
            {
                cmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                using var reader = cmd.ExecuteReader();
                if (!reader.Read())
                {
                    tx.Rollback();
                    ErrorMessage = $"Claim #{SelectedClaimId} was not found.";
                    LoadPageData(con);
                    return Page();
                }

                claimDate = reader["claim_date"] is DateTime cd ? cd : DateTime.MinValue;
                claimStatus = reader["claim_status"]?.ToString() ?? string.Empty;
                claimantUserId = Convert.ToInt32(reader["claimant_user_id"]);
                itemName = reader["item_name"]?.ToString() ?? "item";
                foundStatus = reader["found_status"]?.ToString() ?? string.Empty;
            }

            if (!string.Equals(claimStatus, "approved", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Claim #{SelectedClaimId} must be approved before scheduling a return.";
                LoadPageData(con);
                return Page();
            }

            if (string.Equals(foundStatus, "returned", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"The item for Claim #{SelectedClaimId} has already been returned.";
                LoadPageData(con);
                return Page();
            }

            if (claimDate != DateTime.MinValue && ScheduledCollectionDate.Date < claimDate.Date)
            {
                tx.Rollback();
                ErrorMessage = $"Scheduled collection date cannot be earlier than the claim date ({claimDate:dd MMM yyyy}).";
                LoadPageData(con);
                return Page();
            }

           

            const string existsReturnSql = @"
                SELECT return_id, return_date, recipient_user_id
                FROM dbo.item_return WITH (UPDLOCK, HOLDLOCK)
                WHERE claim_id = @claim_id;";

            int? existingReturnId = null;
            int? existingRecipientId = null;
            bool isAlreadyReturned = false;

            using (var checkCmd = new SqlCommand(existsReturnSql, con, tx))
            {
                checkCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                using var checkReader = checkCmd.ExecuteReader();
                if (checkReader.Read())
                {
                    existingReturnId = Convert.ToInt32(checkReader["return_id"]);
                    isAlreadyReturned = checkReader["return_date"] != DBNull.Value;
                    if (checkReader["recipient_user_id"] != DBNull.Value)
                    {
                        existingRecipientId = Convert.ToInt32(checkReader["recipient_user_id"]);
                    }
                }
            }

            if (isAlreadyReturned)
            {
                tx.Rollback();
                ErrorMessage = $"Claim #{SelectedClaimId} already has a completed return recorded.";
                LoadPageData(con);
                return Page();
            }

            var effectiveRecipientId = RecipientUserId > 0
                ? RecipientUserId
                : existingRecipientId ?? claimantUserId;

            if (!IsActiveRegisteredUser(con, tx, effectiveRecipientId))
            {
                tx.Rollback();
                ErrorMessage = "Recipient must be an active Registered User.";
                LoadPageData(con);
                return Page();
            }

            if (existingReturnId.HasValue)
            {
                const string updateScheduleSql = @"
                    UPDATE dbo.item_return
                    SET scheduled_collection_date = @scheduled_date,
                        collection_location = @collection_location,
                        staff_user_id = @staff_user_id,
                        recipient_user_id = @recipient_user_id
                    WHERE claim_id = @claim_id
                      AND return_date IS NULL;";

                using var updCmd = new SqlCommand(updateScheduleSql, con, tx);
                updCmd.Parameters.Add("@scheduled_date", SqlDbType.DateTime).Value = ScheduledCollectionDate;
                updCmd.Parameters.Add("@collection_location", SqlDbType.NVarChar, 200).Value = cleanLocation;
                updCmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = StaffUserId;
                updCmd.Parameters.Add("@recipient_user_id", SqlDbType.Int).Value = effectiveRecipientId;
                updCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                if (updCmd.ExecuteNonQuery() != 1)
                {
                    tx.Rollback();
                    ErrorMessage = $"Claim #{SelectedClaimId} already has a completed return recorded.";
                    LoadPageData(con);
                    return Page();
                }
            }
            else
            {
                const string insertReturnSql = @"
                    INSERT INTO dbo.item_return (
                        return_id,
                        scheduled_collection_date,
                        collection_location,
                        return_date,
                        claim_id,
                        staff_user_id,
                        recipient_user_id
                    )
                    VALUES (
                        (SELECT ISNULL(MAX(return_id), 0) + 1 FROM dbo.item_return WITH (UPDLOCK, HOLDLOCK)),
                        @scheduled_date,
                        @collection_location,
                        NULL,
                        @claim_id,
                        @staff_user_id,
                        @recipient_user_id
                    );";

                using var insCmd = new SqlCommand(insertReturnSql, con, tx);
                insCmd.Parameters.Add("@scheduled_date", SqlDbType.DateTime).Value = ScheduledCollectionDate;
                insCmd.Parameters.Add("@collection_location", SqlDbType.NVarChar, 200).Value = cleanLocation;
                insCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                insCmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = StaffUserId;
                insCmd.Parameters.Add("@recipient_user_id", SqlDbType.Int).Value = effectiveRecipientId;
                insCmd.ExecuteNonQuery();
            }

            var notifMessage = $"Collection for '{itemName}' (Claim #{SelectedClaimId}) scheduled for {ScheduledCollectionDate:dd MMM yyyy HH:mm} at {cleanLocation}.";
            if (notifMessage.Length > 500)
            {
                notifMessage = $"{notifMessage[..497]}...";
            }

            const string insertNotifSql = @"
                INSERT INTO dbo.notification (
                    notification_id,
                    type,
                    message,
                    sent_on,
                    user_id
                )
                VALUES (
                    (SELECT ISNULL(MAX(notification_id), 0) + 1 FROM dbo.notification WITH (UPDLOCK, HOLDLOCK)),
                    'collection',
                    @message,
                    GETDATE(),
                    @user_id
                );";

            using (var notifCmd = new SqlCommand(insertNotifSql, con, tx))
            {
                notifCmd.Parameters.Add("@message", SqlDbType.NVarChar, 500).Value = notifMessage;
                notifCmd.Parameters.Add("@user_id", SqlDbType.Int).Value = effectiveRecipientId;
                notifCmd.ExecuteNonQuery();
            }

            tx.Commit();
            StatusMessage = $"Collection scheduled for Claim #{SelectedClaimId} ({itemName}).";
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error: {ex.Message}";
        }

        SafeLoadPageData();
        return Page();
    }

    public IActionResult OnPostConfirmHandover()
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        if (SelectedClaimId <= 0 || RecipientUserId <= 0)
        {
            ErrorMessage = "Please select an approved claim and a valid recipient user.";
            SafeLoadPageData();
            return Page();
        }

        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();

            if (!ResolveActiveStaff(con))
            {
                ErrorMessage = "Only an active Staff Member can confirm item handovers.";
                LoadPageData(con);
                return Page();
            }

            using var tx = con.BeginTransaction();

            const string lookupSql = @"
                SELECT c.found_id, c.claim_date, c.claim_status, c.claimant_user_id, fr.item_name, fr.report_status AS found_status
                FROM dbo.claim c WITH (UPDLOCK, HOLDLOCK)
                INNER JOIN dbo.found_report fr WITH (UPDLOCK, HOLDLOCK) ON c.found_id = fr.found_id
                WHERE c.claim_id = @claim_id;";

            int foundId;
            int claimantUserId;
            DateTime claimDate;
            string claimStatus;
            string itemName;
            string foundStatus;

            using (var lookupCmd = new SqlCommand(lookupSql, con, tx))
            {
                lookupCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                using var reader = lookupCmd.ExecuteReader();
                if (!reader.Read())
                {
                    tx.Rollback();
                    ErrorMessage = $"Claim #{SelectedClaimId} was not found.";
                    LoadPageData(con);
                    return Page();
                }

                foundId = Convert.ToInt32(reader["found_id"]);
                claimantUserId = Convert.ToInt32(reader["claimant_user_id"]);
                claimDate = reader["claim_date"] is DateTime cd ? cd : DateTime.MinValue;
                claimStatus = reader["claim_status"]?.ToString() ?? string.Empty;
                itemName = reader["item_name"]?.ToString() ?? "item";
                foundStatus = reader["found_status"]?.ToString() ?? string.Empty;
            }

            if (!string.Equals(claimStatus, "approved", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Claim #{SelectedClaimId} must be approved before confirming handover.";
                LoadPageData(con);
                return Page();
            }

            if (!string.Equals(foundStatus, "claimed", StringComparison.OrdinalIgnoreCase)
                && !string.Equals(foundStatus, "in_storage", StringComparison.OrdinalIgnoreCase)
                && !string.Equals(foundStatus, "approved", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Found report #{foundId} ({itemName}) is currently '{foundStatus}' and cannot be marked as returned.";
                LoadPageData(con);
                return Page();
            }

            if (!IsActiveRegisteredUser(con, tx, RecipientUserId))
            {
                tx.Rollback();
                ErrorMessage = "Recipient must be an active Registered User.";
                LoadPageData(con);
                return Page();
            }

            var effectiveReturnDate = ReturnDate == default ? DateTime.Now : ReturnDate;
            if (claimDate != DateTime.MinValue && effectiveReturnDate.Date < claimDate.Date)
            {
                tx.Rollback();
                ErrorMessage = $"Return date cannot be earlier than the claim date ({claimDate:dd MMM yyyy}).";
                LoadPageData(con);
                return Page();
            }

            var fallbackLocation = string.IsNullOrWhiteSpace(CollectionLocation)
                ? "Lost & Found Office"
                : CollectionLocation.Trim();
            if (fallbackLocation.Length > 200)
            {
                fallbackLocation = fallbackLocation[..200];
            }

            const string checkReturnSql = @"
                SELECT return_id, return_date
                FROM dbo.item_return WITH (UPDLOCK, HOLDLOCK)
                WHERE claim_id = @claim_id;";

            int? existingReturnId = null;
            bool isAlreadyReturned = false;

            using (var checkCmd = new SqlCommand(checkReturnSql, con, tx))
            {
                checkCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                using var checkReader = checkCmd.ExecuteReader();
                if (checkReader.Read())
                {
                    existingReturnId = Convert.ToInt32(checkReader["return_id"]);
                    isAlreadyReturned = checkReader["return_date"] != DBNull.Value;
                }
            }

            if (isAlreadyReturned)
            {
                tx.Rollback();
                ErrorMessage = $"Claim #{SelectedClaimId} already has a completed handover recorded.";
                LoadPageData(con);
                return Page();
            }

            if (existingReturnId.HasValue)
            {
                const string updateReturnSql = @"
                    UPDATE dbo.item_return
                    SET return_date = @return_date,
                        staff_user_id = @staff_user_id,
                        recipient_user_id = @recipient_user_id
                    WHERE claim_id = @claim_id
                      AND return_date IS NULL;";

                using var updCmd = new SqlCommand(updateReturnSql, con, tx);
                updCmd.Parameters.Add("@return_date", SqlDbType.DateTime).Value = effectiveReturnDate;
                updCmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = StaffUserId;
                updCmd.Parameters.Add("@recipient_user_id", SqlDbType.Int).Value = RecipientUserId;
                updCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                if (updCmd.ExecuteNonQuery() != 1)
                {
                    tx.Rollback();
                    ErrorMessage = $"Claim #{SelectedClaimId} already has a completed handover recorded.";
                    LoadPageData(con);
                    return Page();
                }
            }
            else
            {
                const string insertReturnSql = @"
                    INSERT INTO dbo.item_return (
                        return_id,
                        scheduled_collection_date,
                        collection_location,
                        return_date,
                        claim_id,
                        staff_user_id,
                        recipient_user_id
                    )
                    VALUES (
                        (SELECT ISNULL(MAX(return_id), 0) + 1 FROM dbo.item_return WITH (UPDLOCK, HOLDLOCK)),
                        @scheduled_date,
                        @collection_location,
                        @return_date,
                        @claim_id,
                        @staff_user_id,
                        @recipient_user_id
                    );";

                using var insCmd = new SqlCommand(insertReturnSql, con, tx);
                insCmd.Parameters.Add("@scheduled_date", SqlDbType.DateTime).Value = effectiveReturnDate;
                insCmd.Parameters.Add("@collection_location", SqlDbType.NVarChar, 200).Value = fallbackLocation;
                insCmd.Parameters.Add("@return_date", SqlDbType.DateTime).Value = effectiveReturnDate;
                insCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = SelectedClaimId;
                insCmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = StaffUserId;
                insCmd.Parameters.Add("@recipient_user_id", SqlDbType.Int).Value = RecipientUserId;
                insCmd.ExecuteNonQuery();
            }

            const string updateFoundSql = @"
                UPDATE dbo.found_report
                SET report_status = 'returned'
                WHERE found_id = @found_id
                  AND report_status IN ('claimed', 'in_storage', 'approved');";

            using (var foundCmd = new SqlCommand(updateFoundSql, con, tx))
            {
                foundCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                if (foundCmd.ExecuteNonQuery() != 1)
                {
                    tx.Rollback();
                    ErrorMessage = $"Found report #{foundId} could not be marked as returned.";
                    LoadPageData(con);
                    return Page();
                }
            }

            // Report Section 5.2: mark the claimant's matched lost report as 'resolved'
            const string resolveLostSql = @"
                UPDATE lr
                SET lr.report_status = 'resolved'
                FROM dbo.lost_report lr
                INNER JOIN dbo.matches m ON lr.lost_id = m.lost_id
                WHERE m.found_id = @found_id
                  AND m.match_status <> 'rejected'
                  AND lr.user_id = @claimant_user_id
                  AND lr.report_status NOT IN ('resolved', 'cancelled', 'rejected');";

            int resolvedLostCount;
            using (var lostCmd = new SqlCommand(resolveLostSql, con, tx))
            {
                lostCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                lostCmd.Parameters.Add("@claimant_user_id", SqlDbType.Int).Value = claimantUserId;
                resolvedLostCount = lostCmd.ExecuteNonQuery();
            }

            tx.Commit();

            StatusMessage = resolvedLostCount > 0
                ? $"Handover confirmed for Claim #{SelectedClaimId} ({itemName}). Found report #{foundId} marked as 'returned' and {resolvedLostCount} matched lost report(s) marked as 'resolved'."
                : $"Handover confirmed for Claim #{SelectedClaimId} ({itemName}). Found report #{foundId} marked as 'returned'.";
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error: {ex.Message}";
        }

        SafeLoadPageData(applySelectedReturnValues: true);
        return Page();
    }

    private static bool IsActiveRegisteredUser(SqlConnection con, SqlTransaction tx, int userId)
    {
        const string sql = @"
            SELECT COUNT(*)
            FROM dbo.users u
            INNER JOIN dbo.role r ON u.role_id = r.role_id
            WHERE u.user_id = @user_id
              AND u.account_status = 'active'
              AND r.role_name = 'Registered User';";

        using var cmd = new SqlCommand(sql, con, tx);
        cmd.Parameters.Add("@user_id", SqlDbType.Int).Value = userId;
        return Convert.ToInt32(cmd.ExecuteScalar()) > 0;
    }

    private bool ResolveActiveStaff(SqlConnection con)
    {
        // The signed-in user must be an active Staff Member
        const string sql = @"
            SELECT TOP 1 u.user_id, u.name
            FROM dbo.users u
            INNER JOIN dbo.role r ON u.role_id = r.role_id
            WHERE u.account_status = 'active'
              AND r.role_name = 'Staff Member'
              AND u.user_id = @staff_user_id;";

        using var cmd = new SqlCommand(sql, con);
        cmd.Parameters.AddWithValue("@staff_user_id", StaffUserId);
        using var reader = cmd.ExecuteReader();
        if (reader.Read())
        {
            StaffUserId = Convert.ToInt32(reader["user_id"]);
            LoggedInStaff = reader["name"]?.ToString() ?? "Staff Member";
            return true;
        }

        return false;
    }

    private void SafeLoadPageData(bool applySelectedReturnValues = false)
    {
        try
        {
            LoadPageData(applySelectedReturnValues);
        }
        catch (SqlException ex)
        {
            ErrorMessage ??= $"Database error refreshing returns page: {ex.Message}";
        }
    }

    private void LoadPageData(bool applySelectedReturnValues = false)
    {
        using var con = new SqlConnection(_connectionString);
        con.Open();
        ResolveActiveStaff(con);
        LoadPageData(con, applySelectedReturnValues);
    }

    private void LoadPageData(SqlConnection con, bool applySelectedReturnValues = false)
    {
        ApprovedClaims.Clear();
        RegisteredUsers.Clear();

        const string usersSql = @"
            SELECT u.user_id, u.name
            FROM dbo.users u
            INNER JOIN dbo.role r ON u.role_id = r.role_id
            WHERE u.account_status = 'active'
              AND r.role_name = 'Registered User'
            ORDER BY u.name ASC;";

        using (var usersCmd = new SqlCommand(usersSql, con))
        using (var usersReader = usersCmd.ExecuteReader())
        {
            while (usersReader.Read())
            {
                RegisteredUsers.Add(new UserOption
                {
                    UserId = Convert.ToInt32(usersReader["user_id"]),
                    Name = usersReader["name"]?.ToString() ?? string.Empty
                });
            }
        }

        const string claimsSql = @"
            SELECT
                c.claim_id,
                c.found_id,
                c.claim_status,
                c.claimant_user_id,
                fr.item_name,
                fr.report_status AS found_status,
                u.name AS claimant_name,
                ir.scheduled_collection_date,
                ir.collection_location,
                ir.return_date,
                ir.recipient_user_id
            FROM dbo.claim c
            INNER JOIN dbo.found_report fr ON c.found_id = fr.found_id
            INNER JOIN dbo.users u ON c.claimant_user_id = u.user_id
            LEFT JOIN dbo.item_return ir ON c.claim_id = ir.claim_id
            WHERE c.claim_status = 'approved'
            ORDER BY c.claim_id DESC;";

        using (var cmd = new SqlCommand(claimsSql, con))
        using (var reader = cmd.ExecuteReader())
        {
            while (reader.Read())
            {
                var claimId = Convert.ToInt32(reader["claim_id"]);
                var foundId = Convert.ToInt32(reader["found_id"]);
                var itemName = reader["item_name"]?.ToString() ?? string.Empty;
                var claimantName = reader["claimant_name"]?.ToString() ?? string.Empty;
                var claimantUserId = Convert.ToInt32(reader["claimant_user_id"]);
                var foundStatus = reader["found_status"]?.ToString() ?? string.Empty;

                DateTime? schedDate = reader["scheduled_collection_date"] is DateTime sd ? sd : null;
                var location = reader["collection_location"]?.ToString();
                DateTime? retDate = reader["return_date"] is DateTime rd ? rd : null;
                int? recUserId = reader["recipient_user_id"] != DBNull.Value
                    ? Convert.ToInt32(reader["recipient_user_id"])
                    : null;

                string collectionSummary;
                if (retDate.HasValue)
                {
                    collectionSummary = $"Returned {retDate.Value:dd MMM yyyy, HH:mm}";
                }
                else if (schedDate.HasValue)
                {
                    collectionSummary = string.IsNullOrWhiteSpace(location)
                        ? $"{schedDate.Value:dd MMM yyyy, HH:mm}"
                        : $"{schedDate.Value:dd MMM yyyy, HH:mm} · {location}";
                }
                else
                {
                    collectionSummary = "Not scheduled";
                }

                ApprovedClaims.Add(new ApprovedClaimReturnRow
                {
                    ClaimId = claimId,
                    ClaimCode = $"CL-{claimId:D4}",
                    FoundId = foundId,
                    ItemName = itemName,
                    ClaimantName = claimantName,
                    ClaimantUserId = claimantUserId,
                    ClaimStatus = reader["claim_status"]?.ToString() ?? "approved",
                    FoundStatus = foundStatus,
                    CollectionSummary = collectionSummary,
                    ScheduledDate = schedDate,
                    CollectionLocation = location ?? string.Empty,
                    ReturnDate = retDate,
                    RecipientUserId = recUserId
                });
            }
        }

        if (ApprovedClaims.Count > 0)
        {
            var selected = ApprovedClaims.FirstOrDefault(x => x.ClaimId == SelectedClaimId) ?? ApprovedClaims[0];
            SelectedClaimId = selected.ClaimId;
            SelectedClaimantUserId = selected.ClaimantUserId;
            SelectedClaimLabel = $"{selected.ClaimCode} — {selected.ItemName} ({selected.ClaimantName})";
            IsSelectedCompleted = selected.ReturnDate.HasValue;

            if (RecipientUserId <= 0 || applySelectedReturnValues)
            {
                RecipientUserId = selected.RecipientUserId ?? selected.ClaimantUserId;
            }

            if (applySelectedReturnValues)
            {
                var now = DateTime.Now;
                var cleanNow = new DateTime(now.Year, now.Month, now.Day, now.Hour, now.Minute, 0);

                ScheduledCollectionDate = selected.ScheduledDate ?? cleanNow.AddDays(1);
                ReturnDate = selected.ReturnDate ?? cleanNow;
                CollectionLocation = selected.CollectionLocation;
            }
        }
        else
        {
            SelectedClaimId = 0;
            SelectedClaimantUserId = 0;
            SelectedClaimLabel = string.Empty;
            IsSelectedCompleted = false;
        }
    }

    public class ApprovedClaimReturnRow
    {
        public int ClaimId { get; set; }
        public string ClaimCode { get; set; } = string.Empty;
        public int FoundId { get; set; }
        public string ItemName { get; set; } = string.Empty;
        public string ClaimantName { get; set; } = string.Empty;
        public int ClaimantUserId { get; set; }
        public string ClaimStatus { get; set; } = "approved";
        public string FoundStatus { get; set; } = string.Empty;
        public string CollectionSummary { get; set; } = "Not scheduled";
        public DateTime? ScheduledDate { get; set; }
        public string CollectionLocation { get; set; } = string.Empty;
        public DateTime? ReturnDate { get; set; }
        public int? RecipientUserId { get; set; }
    }

    public class UserOption
    {
        public int UserId { get; set; }
        public string Name { get; set; } = string.Empty;
    }
}