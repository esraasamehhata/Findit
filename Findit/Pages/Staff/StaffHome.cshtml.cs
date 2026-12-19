using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;
using Findit.Data;
using Findit.Helpers;

namespace Findit.Pages.Staff;

public class StaffHomeModel : PageModel
{
    private readonly string _connectionString;

    public StaffHomeModel(DB db)
    {
        _connectionString = db.con.ConnectionString;
    }

    public string LoggedInStaff { get; set; } = "Staff Member";
    public int StaffUserId { get; set; }

    public int ItemsToStoreCount { get; set; }
    public int AssignedClaimsCount { get; set; }
    public int ReturnsScheduledCount { get; set; }
    public int UnclaimedItemsCount { get; set; }

    public List<AssignedClaimRow> AssignedClaims { get; set; } = new();
    public List<PendingStorageRow> ItemsWaitingForStorage { get; set; } = new();

    public string? ErrorMessage { get; set; }

    public IActionResult OnGet()
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();

            if (!ResolveActiveStaff(con))
            {
                ErrorMessage = "No active Staff Member account was found.";
                return Page();
            }

            LoadKpis(con, StaffUserId);
            LoadAssignedClaims(con, StaffUserId);
            LoadItemsWaitingForStorage(con);
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error loading dashboard: {ex.Message}";
        }

        return Page();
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

    private void LoadKpis(SqlConnection con, int staffUserId)
    {
        const string kpiSql = @"
            SELECT
                (SELECT COUNT(*)
                 FROM dbo.found_report fr
                 WHERE fr.report_status = 'approved'
                   AND NOT EXISTS (SELECT 1 FROM dbo.storage_record sr WHERE sr.found_id = fr.found_id)) AS items_to_store,

                (SELECT COUNT(*)
                 FROM dbo.claim c
                 WHERE c.assigned_staff_id = @staff_user_id
                   AND c.claim_status IN ('pending', 'under_review', 'escalated')) AS assigned_claims,

                (SELECT COUNT(*)
                 FROM dbo.item_return ir
                 INNER JOIN dbo.claim c ON ir.claim_id = c.claim_id
                 INNER JOIN dbo.found_report fr ON c.found_id = fr.found_id
                 WHERE ir.staff_user_id = @staff_user_id
                   AND ir.return_date IS NULL
                   AND c.claim_status = 'approved'
                   AND fr.report_status <> 'returned') AS returns_scheduled,

                (SELECT COUNT(*)
                 FROM dbo.found_report fr
                 WHERE fr.report_status = 'in_storage'
                   AND NOT EXISTS (
                       SELECT 1
                       FROM dbo.claim cl
                       WHERE cl.found_id = fr.found_id
                         AND cl.claim_status IN ('pending', 'under_review', 'escalated', 'approved')
                   )
                   AND DATEDIFF(day, COALESCE(
                           (SELECT MIN(s.stored_on) FROM dbo.storage_record s WHERE s.found_id = fr.found_id),
                           CAST(fr.date_found AS DATETIME)), GETDATE()) > 30) AS unclaimed_items;";

        using var cmd = new SqlCommand(kpiSql, con);
        cmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = staffUserId;

        using var reader = cmd.ExecuteReader();
        if (reader.Read())
        {
            ItemsToStoreCount = Convert.ToInt32(reader["items_to_store"]);
            AssignedClaimsCount = Convert.ToInt32(reader["assigned_claims"]);
            ReturnsScheduledCount = Convert.ToInt32(reader["returns_scheduled"]);
            UnclaimedItemsCount = Convert.ToInt32(reader["unclaimed_items"]);
        }
    }

    private void LoadAssignedClaims(SqlConnection con, int staffUserId)
    {
        const string sql = @"
            SELECT TOP 10
                c.claim_id,
                c.found_id,
                fr.item_name,
                u.name AS claimant_name,
                c.claim_date,
                c.claim_status
            FROM dbo.claim c
            INNER JOIN dbo.found_report fr ON c.found_id = fr.found_id
            INNER JOIN dbo.users u ON c.claimant_user_id = u.user_id
            WHERE c.assigned_staff_id = @staff_user_id
              AND c.claim_status IN ('pending', 'under_review', 'escalated')
            ORDER BY c.claim_date DESC, c.claim_id DESC;";

        using var cmd = new SqlCommand(sql, con);
        cmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = staffUserId;

        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            var claimId = Convert.ToInt32(reader["claim_id"]);
            AssignedClaims.Add(new AssignedClaimRow(
                ClaimId: claimId,
                ClaimCode: $"CL-{claimId:D4}",
                FoundId: Convert.ToInt32(reader["found_id"]),
                ItemName: reader["item_name"]?.ToString() ?? "",
                ClaimantName: reader["claimant_name"]?.ToString() ?? "",
                ClaimDate: reader["claim_date"] is DateTime d ? d : DateTime.MinValue,
                Status: reader["claim_status"]?.ToString() ?? "pending"
            ));
        }
    }

    private void LoadItemsWaitingForStorage(SqlConnection con)
    {
        const string sql = @"
            SELECT
                fr.found_id,
                fr.item_name,
                fr.date_found,
                fr.report_status,
                l.building,
                l.floor,
                l.room,
                (SELECT TOP 1 img.image_url
                 FROM dbo.found_item_image img
                 WHERE img.found_id = fr.found_id
                 ORDER BY img.image_no ASC) AS image_url
            FROM dbo.found_report fr
            LEFT JOIN dbo.location l ON fr.location_id = l.location_id
            WHERE fr.report_status = 'approved'
              AND NOT EXISTS (SELECT 1 FROM dbo.storage_record sr WHERE sr.found_id = fr.found_id)
            ORDER BY fr.date_found DESC, fr.found_id DESC;";

        using var cmd = new SqlCommand(sql, con);
        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            var locText = FormatLocation(
                reader["building"]?.ToString(),
                reader["floor"]?.ToString(),
                reader["room"]?.ToString()
            );

            ItemsWaitingForStorage.Add(new PendingStorageRow(
                FoundId: Convert.ToInt32(reader["found_id"]),
                ItemName: reader["item_name"]?.ToString() ?? "",
                LocationText: string.IsNullOrWhiteSpace(locText) ? "Location not specified" : locText,
                DateFound: reader["date_found"] is DateTime df ? df : DateTime.MinValue,
                Status: reader["report_status"]?.ToString() ?? "approved",
                ImageUrl: reader["image_url"]?.ToString()
            ));
        }
    }

    private static string FormatLocation(string? building, string? floor, string? room)
    {
        return string.Join(" · ", new[] { building, floor, room }.Where(s => !string.IsNullOrWhiteSpace(s)));
    }

    public record AssignedClaimRow(
        int ClaimId,
        string ClaimCode,
        int FoundId,
        string ItemName,
        string ClaimantName,
        DateTime ClaimDate,
        string Status
    );

    public record PendingStorageRow(
        int FoundId,
        string ItemName,
        string LocationText,
        DateTime DateFound,
        string Status,
        string? ImageUrl
    );
}