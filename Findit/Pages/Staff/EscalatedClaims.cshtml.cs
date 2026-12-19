using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;
using Findit.Data;
using Findit.Helpers;

namespace Findit.Pages.Staff;

public class EscalatedClaimsModel : PageModel
{
    private readonly string _connectionString;

    public EscalatedClaimsModel(DB db)
    {
        _connectionString = db.con.ConnectionString;
    }

    public string LoggedInAdmin { get; set; } = "Administrator";
    public int AdminUserId { get; set; }

    public List<EscalatedClaimItem> EscalatedClaims { get; set; } = new();
    public List<AdminDecisionHistoryRow> RecentDecisions { get; set; } = new();

    [BindProperty]
    public int ClaimId { get; set; }

    [BindProperty]
    public string Decision { get; set; } = string.Empty;

    [BindProperty]
    public string? Notes { get; set; }
    [TempData]
    public string? StatusMessage { get; set; }
    public string? ErrorMessage { get; set; }

    public IActionResult OnGet()
    {
                var guard = Access.RequireRole(this, Access.RoleAdministrator);
        if (guard != null) return guard;
        AdminUserId = Access.GetUserId(HttpContext)!.Value;

        try
        {
            LoadPageData();
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error loading escalated claims: {ex.Message}";
        }

        return Page();
    }

    public IActionResult OnPostDecide()
    {
                var guard = Access.RequireRole(this, Access.RoleAdministrator);
        if (guard != null) return guard;
        AdminUserId = Access.GetUserId(HttpContext)!.Value;

        var normalizedDecision = (Decision ?? string.Empty).Trim().ToLowerInvariant();
        if (ClaimId <= 0 || (normalizedDecision != "approved" && normalizedDecision != "rejected"))
        {
            ErrorMessage = "Invalid claim or decision. Please choose approve or reject.";
            SafeLoadPageData();
            return Page();
        }

        var cleanNotes = string.IsNullOrWhiteSpace(Notes) ? null : Notes.Trim();
        if (cleanNotes is { Length: > 500 })
        {
            ErrorMessage = "Admin notes must be 500 characters or fewer.";
            SafeLoadPageData();
            return Page();
        }

        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();

            if (!ResolveActiveAdmin(con))
            {
                ErrorMessage = "Only an active Administrator can decide escalated claims.";
                LoadPageData(con);
                return Page();
            }

            using var tx = con.BeginTransaction();

            int foundId;
            int claimantUserId;
            string claimStatus;
            string itemName;
            string foundStatus;

            const string lookupSql = @"
                SELECT
                    c.found_id,
                    c.claimant_user_id,
                    c.claim_status,
                    fr.item_name,
                    fr.report_status AS found_status
                FROM dbo.claim c WITH (UPDLOCK, HOLDLOCK)
                INNER JOIN dbo.found_report fr WITH (UPDLOCK, HOLDLOCK) ON c.found_id = fr.found_id
                WHERE c.claim_id = @claim_id;";

            using (var cmd = new SqlCommand(lookupSql, con, tx))
            {
                cmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = ClaimId;
                using var reader = cmd.ExecuteReader();
                if (!reader.Read())
                {
                    tx.Rollback();
                    ErrorMessage = $"Claim #{ClaimId} was not found.";
                    LoadPageData(con);
                    return Page();
                }

                foundId = Convert.ToInt32(reader["found_id"]);
                claimantUserId = Convert.ToInt32(reader["claimant_user_id"]);
                claimStatus = reader["claim_status"]?.ToString() ?? string.Empty;
                itemName = reader["item_name"]?.ToString() ?? "item";
                foundStatus = reader["found_status"]?.ToString() ?? string.Empty;
            }

            if (!string.Equals(claimStatus, "escalated", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Claim #{ClaimId} is currently '{claimStatus}' and can no longer be decided here.";
                LoadPageData(con);
                return Page();
            }

            if (normalizedDecision == "approved"
                && !string.Equals(foundStatus, "approved", StringComparison.OrdinalIgnoreCase)
                && !string.Equals(foundStatus, "in_storage", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Found report #{foundId} ({itemName}) is currently '{foundStatus}' and cannot be marked as claimed. You can still reject this escalated claim.";
                LoadPageData(con);
                return Page();
            }

            // Query 30.3: strictly guard on claim_status = 'escalated'
            const string updateClaimSql = @"
                UPDATE dbo.claim
                SET claim_status = @decision
                WHERE claim_id = @claim_id
                  AND claim_status = 'escalated';";

            using (var updCmd = new SqlCommand(updateClaimSql, con, tx))
            {
                updCmd.Parameters.Add("@decision", SqlDbType.VarChar, 20).Value = normalizedDecision;
                updCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = ClaimId;
                if (updCmd.ExecuteNonQuery() != 1)
                {
                    tx.Rollback();
                    ErrorMessage = $"Claim #{ClaimId} was already updated by another action.";
                    LoadPageData(con);
                    return Page();
                }
            }

            const string insertAdminReviewSql = @"
                INSERT INTO dbo.admin_review (
                    admin_review_id,
                    decision,
                    review_date,
                    notes,
                    admin_user_id,
                    claim_id
                )
                VALUES (
                    (SELECT ISNULL(MAX(admin_review_id), 0) + 1 FROM dbo.admin_review WITH (UPDLOCK, HOLDLOCK)),
                    @decision,
                    GETDATE(),
                    @notes,
                    @admin_user_id,
                    @claim_id
                );";

            using (var arCmd = new SqlCommand(insertAdminReviewSql, con, tx))
            {
                arCmd.Parameters.Add("@decision", SqlDbType.VarChar, 20).Value = normalizedDecision;
                arCmd.Parameters.Add("@notes", SqlDbType.NVarChar, 500).Value = (object?)cleanNotes ?? DBNull.Value;
                arCmd.Parameters.Add("@admin_user_id", SqlDbType.Int).Value = AdminUserId;
                arCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = ClaimId;
                arCmd.ExecuteNonQuery();
            }

            var competingRejectedCount = 0;

            if (normalizedDecision == "approved")
            {
                const string updateFoundSql = @"
                    UPDATE dbo.found_report
                    SET report_status = 'claimed'
                    WHERE found_id = @found_id
                      AND report_status IN ('approved', 'in_storage');";

                using (var foundCmd = new SqlCommand(updateFoundSql, con, tx))
                {
                    foundCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                    if (foundCmd.ExecuteNonQuery() != 1)
                    {
                        tx.Rollback();
                        ErrorMessage = $"Unable to update found report #{foundId} to claimed.";
                        LoadPageData(con);
                        return Page();
                    }
                }

                var competingClaims = new List<(int ClaimId, int ClaimantUserId)>();
                const string competingSql = @"
                    SELECT claim_id, claimant_user_id
                    FROM dbo.claim WITH (UPDLOCK, HOLDLOCK)
                    WHERE found_id = @found_id
                      AND claim_id <> @claim_id
                      AND claim_status IN ('pending', 'under_review', 'escalated');";

                using (var compCmd = new SqlCommand(competingSql, con, tx))
                {
                    compCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                    compCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = ClaimId;
                    using var compReader = compCmd.ExecuteReader();
                    while (compReader.Read())
                    {
                        competingClaims.Add((
                            Convert.ToInt32(compReader["claim_id"]),
                            Convert.ToInt32(compReader["claimant_user_id"])
                        ));
                    }
                }

                if (competingClaims.Count > 0)
                {
                    const string rejectCompetingSql = @"
                        UPDATE dbo.claim
                        SET claim_status = 'rejected'
                        WHERE found_id = @found_id
                          AND claim_id <> @claim_id
                          AND claim_status IN ('pending', 'under_review', 'escalated');";

                    using var rejCmd = new SqlCommand(rejectCompetingSql, con, tx);
                    rejCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                    rejCmd.Parameters.Add("@claim_id", SqlDbType.Int).Value = ClaimId;
                    competingRejectedCount = rejCmd.ExecuteNonQuery();

                    foreach (var comp in competingClaims)
                    {
                        var compMsg = $"Your claim #{comp.ClaimId} for '{itemName}' was rejected because another claim for this item was approved.";
                        InsertNotification(con, tx, comp.ClaimantUserId, compMsg);
                    }
                }

                var approvedMsg = cleanNotes is null
                    ? $"Your escalated claim #{ClaimId} for '{itemName}' was approved by an administrator. Staff will contact you to schedule collection."
                    : $"Your escalated claim #{ClaimId} for '{itemName}' was approved by an administrator. Note: {cleanNotes}";
                InsertNotification(con, tx, claimantUserId, approvedMsg);
            }
            else
            {
                var rejectedMsg = cleanNotes is null
                    ? $"Your escalated claim #{ClaimId} for '{itemName}' was rejected by an administrator."
                    : $"Your escalated claim #{ClaimId} for '{itemName}' was rejected by an administrator. Note: {cleanNotes}";
                InsertNotification(con, tx, claimantUserId, rejectedMsg);
            }

            tx.Commit();

            StatusMessage = normalizedDecision == "approved"
                ? competingRejectedCount > 0
                    ? $"Claim #{ClaimId} approved, found report #{foundId} marked as 'claimed', and {competingRejectedCount} competing open claim(s) rejected."
                    : $"Claim #{ClaimId} approved and found report #{foundId} marked as 'claimed'."
                : $"Claim #{ClaimId} rejected and claimant notified.";

            return RedirectToPage();
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error saving admin decision: {ex.Message}";
        }

        SafeLoadPageData();
        return Page();
    }

    private static void InsertNotification(SqlConnection con, SqlTransaction tx, int userId, string message)
    {
        var safeMessage = message.Length <= 500 ? message : $"{message[..497]}...";

        const string notifSql = @"
            INSERT INTO dbo.notification (
                notification_id,
                type,
                message,
                sent_on,
                user_id
            )
            VALUES (
                (SELECT ISNULL(MAX(notification_id), 0) + 1 FROM dbo.notification WITH (UPDLOCK, HOLDLOCK)),
                'claim_decision',
                @message,
                GETDATE(),
                @user_id
            );";

        using var cmd = new SqlCommand(notifSql, con, tx);
        cmd.Parameters.Add("@message", SqlDbType.NVarChar, 500).Value = safeMessage;
        cmd.Parameters.Add("@user_id", SqlDbType.Int).Value = userId;
        cmd.ExecuteNonQuery();
    }

    private bool ResolveActiveAdmin(SqlConnection con)
    {
        // The signed-in user must be an active Administrator
        const string sql = @"
            SELECT TOP 1 u.user_id, u.name
            FROM dbo.users u
            INNER JOIN dbo.role r ON u.role_id = r.role_id
            WHERE u.account_status = 'active'
              AND r.role_name = 'Administrator'
              AND u.user_id = @admin_user_id;";

        using var cmd = new SqlCommand(sql, con);
        cmd.Parameters.AddWithValue("@admin_user_id", AdminUserId);
        using var reader = cmd.ExecuteReader();
        if (reader.Read())
        {
            AdminUserId = Convert.ToInt32(reader["user_id"]);
            LoggedInAdmin = reader["name"]?.ToString() ?? "Administrator";
            return true;
        }

        return false;
    }

    private void SafeLoadPageData()
    {
        try
        {
            LoadPageData();
        }
        catch (SqlException ex)
        {
            ErrorMessage ??= $"Database error refreshing page: {ex.Message}";
        }
    }

    private void LoadPageData()
    {
        using var con = new SqlConnection(_connectionString);
        con.Open();
        ResolveActiveAdmin(con);
        LoadPageData(con);
    }

    private void LoadPageData(SqlConnection con)
    {
        EscalatedClaims.Clear();
        RecentDecisions.Clear();

        const string claimsSql = @"
            SELECT
                c.claim_id,
                c.claim_date,
                c.claim_details,
                c.claim_status,
                c.found_id,
                fr.item_name,
                fr.color,
                fr.date_found,
                fr.report_status AS found_status,
                cat.name AS category_name,
                l.building,
                l.floor,
                l.room,
                (SELECT TOP 1 img.image_url
                 FROM dbo.found_item_image img
                 WHERE img.found_id = fr.found_id
                 ORDER BY img.image_no ASC) AS image_url,
                claimant.name AS claimant_name,
                claimant.email AS claimant_email,
                assigned_staff.name AS assigned_staff_name,
                (SELECT COUNT(*)
                 FROM dbo.claim c2
                 WHERE c2.found_id = c.found_id
                   AND c2.claim_status IN ('pending', 'under_review', 'escalated')) AS open_claims_on_item
            FROM dbo.claim c
            INNER JOIN dbo.found_report fr ON c.found_id = fr.found_id
            LEFT JOIN dbo.category cat ON fr.category_id = cat.category_id
            LEFT JOIN dbo.location l ON fr.location_id = l.location_id
            INNER JOIN dbo.users claimant ON c.claimant_user_id = claimant.user_id
            LEFT JOIN dbo.users assigned_staff ON c.assigned_staff_id = assigned_staff.user_id
            WHERE c.claim_status = 'escalated'
            ORDER BY c.found_id ASC, c.claim_date ASC, c.claim_id ASC;";

        using (var cmd = new SqlCommand(claimsSql, con))
        using (var reader = cmd.ExecuteReader())
        {
            while (reader.Read())
            {
                var claimId = Convert.ToInt32(reader["claim_id"]);
                var foundId = Convert.ToInt32(reader["found_id"]);
                var building = reader["building"]?.ToString() ?? string.Empty;
                var floor = reader["floor"]?.ToString() ?? string.Empty;
                var room = reader["room"]?.ToString() ?? string.Empty;
                var categoryName = reader["category_name"]?.ToString() ?? string.Empty;
                var locParts = new[] { building, floor, room }
                    .Where(s => !string.IsNullOrWhiteSpace(s));
                var foundLocation = string.Join(" · ", locParts);

                EscalatedClaims.Add(new EscalatedClaimItem
                {
                    ClaimId = claimId,
                    ClaimCode = $"CL-{claimId:D4}",
                    ClaimDate = reader["claim_date"] is DateTime cd ? cd : DateTime.MinValue,
                    ClaimDetails = reader["claim_details"]?.ToString() ?? string.Empty,
                    ClaimStatus = reader["claim_status"]?.ToString() ?? "escalated",
                    FoundId = foundId,
                    FoundCode = $"FN-{foundId:D4}",
                    ItemName = reader["item_name"]?.ToString() ?? string.Empty,
                    CategoryName = string.IsNullOrWhiteSpace(categoryName) ? "Uncategorized" : categoryName,
                    Color = reader["color"]?.ToString() ?? string.Empty,
                    DateFound = reader["date_found"] is DateTime df ? df : DateTime.MinValue,
                    FoundStatus = reader["found_status"]?.ToString() ?? string.Empty,
                    FoundLocation = string.IsNullOrWhiteSpace(foundLocation) ? "Location not specified" : foundLocation,
                    ImageUrl = reader["image_url"]?.ToString(),
                    ClaimantName = reader["claimant_name"]?.ToString() ?? string.Empty,
                    ClaimantEmail = reader["claimant_email"]?.ToString() ?? string.Empty,
                    AssignedStaffName = reader["assigned_staff_name"] == DBNull.Value
                        ? "Unassigned"
                        : reader["assigned_staff_name"]?.ToString() ?? "Unassigned",
                    OpenClaimsOnItem = Convert.ToInt32(reader["open_claims_on_item"])
                });
            }
        }

        if (EscalatedClaims.Count > 0)
        {
            var claimMap = EscalatedClaims.ToDictionary(c => c.ClaimId);
            const string verSql = @"
                SELECT
                    vr.verification_id,
                    vr.claim_id,
                    vr.result,
                    vr.notes,
                    u.name AS staff_name
                FROM dbo.verification_record vr
                INNER JOIN dbo.claim c ON vr.claim_id = c.claim_id
                INNER JOIN dbo.users u ON vr.staff_user_id = u.user_id
                WHERE c.claim_status = 'escalated'
                ORDER BY vr.verification_id DESC;";

            using var verCmd = new SqlCommand(verSql, con);
            using var verReader = verCmd.ExecuteReader();
            while (verReader.Read())
            {
                var cId = Convert.ToInt32(verReader["claim_id"]);
                if (claimMap.TryGetValue(cId, out var claimItem))
                {
                    claimItem.Verifications.Add(new VerificationHistoryRow(
                        VerificationId: Convert.ToInt32(verReader["verification_id"]),
                        Result: verReader["result"]?.ToString() ?? string.Empty,
                        Notes: verReader["notes"] == DBNull.Value ? null : verReader["notes"]?.ToString(),
                        StaffName: verReader["staff_name"]?.ToString() ?? string.Empty
                    ));
                }
            }
        }

        const string recentSql = @"
            SELECT TOP 15
                ar.admin_review_id,
                ar.claim_id,
                fr.found_id,
                fr.item_name,
                claimant.name AS claimant_name,
                admin_u.name AS admin_name,
                ar.decision,
                ar.review_date,
                ar.notes
            FROM dbo.admin_review ar
            INNER JOIN dbo.claim c ON ar.claim_id = c.claim_id
            INNER JOIN dbo.found_report fr ON c.found_id = fr.found_id
            INNER JOIN dbo.users claimant ON c.claimant_user_id = claimant.user_id
            INNER JOIN dbo.users admin_u ON ar.admin_user_id = admin_u.user_id
            ORDER BY ar.review_date DESC, ar.admin_review_id DESC;";

        using (var recentCmd = new SqlCommand(recentSql, con))
        using (var recentReader = recentCmd.ExecuteReader())
        {
            while (recentReader.Read())
            {
                var foundId = Convert.ToInt32(recentReader["found_id"]);
                var claimId = Convert.ToInt32(recentReader["claim_id"]);
                RecentDecisions.Add(new AdminDecisionHistoryRow(
                    AdminReviewId: Convert.ToInt32(recentReader["admin_review_id"]),
                    ClaimCode: $"CL-{claimId:D4}",
                    FoundId: foundId,
                    FoundCode: $"FN-{foundId:D4}",
                    ItemName: recentReader["item_name"]?.ToString() ?? string.Empty,
                    ClaimantName: recentReader["claimant_name"]?.ToString() ?? string.Empty,
                    AdminName: recentReader["admin_name"]?.ToString() ?? string.Empty,
                    Decision: recentReader["decision"]?.ToString() ?? string.Empty,
                    ReviewDate: recentReader["review_date"] is DateTime rd ? rd : DateTime.MinValue,
                    Notes: recentReader["notes"] == DBNull.Value ? null : recentReader["notes"]?.ToString()
                ));
            }
        }
    }

    public class EscalatedClaimItem
    {
        public int ClaimId { get; set; }
        public string ClaimCode { get; set; } = string.Empty;
        public DateTime ClaimDate { get; set; }
        public string ClaimDetails { get; set; } = string.Empty;
        public string ClaimStatus { get; set; } = "escalated";
        public int FoundId { get; set; }
        public string FoundCode { get; set; } = string.Empty;
        public string ItemName { get; set; } = string.Empty;
        public string CategoryName { get; set; } = string.Empty;
        public string Color { get; set; } = string.Empty;
        public DateTime DateFound { get; set; }
        public string FoundStatus { get; set; } = string.Empty;
        public string FoundLocation { get; set; } = string.Empty;
        public string? ImageUrl { get; set; }
        public string ClaimantName { get; set; } = string.Empty;
        public string ClaimantEmail { get; set; } = string.Empty;
        public string AssignedStaffName { get; set; } = "Unassigned";
        public int OpenClaimsOnItem { get; set; }
        public List<VerificationHistoryRow> Verifications { get; set; } = new();
    }

    public record VerificationHistoryRow(int VerificationId, string Result, string? Notes, string StaffName);

    public record AdminDecisionHistoryRow(
        int AdminReviewId,
        string ClaimCode,
        int FoundId,
        string FoundCode,
        string ItemName,
        string ClaimantName,
        string AdminName,
        string Decision,
        DateTime ReviewDate,
        string? Notes
    );
}
