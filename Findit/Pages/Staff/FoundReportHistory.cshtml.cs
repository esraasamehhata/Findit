using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;
using Findit.Data;
using Findit.Helpers;

namespace Findit.Pages.Staff;

public class FoundReportHistoryModel : PageModel
{
    private readonly string _connectionString;

    public FoundReportHistoryModel(DB db)
    {
        _connectionString = db.con.ConnectionString;
    }

    public string LoggedInStaff { get; set; } = "Staff Member";
    public int StaffUserId { get; set; }

    [BindProperty(SupportsGet = true)]
    public int FoundId { get; set; }

    public FoundReportSummary? Report { get; set; }
    public List<StorageRecordRow> StorageRecords { get; set; } = new();
    public List<ClaimRow> Claims { get; set; } = new();
    public List<VerificationRecordRow> VerificationRecords { get; set; } = new();
    public List<AdminReviewRow> AdminReviews { get; set; } = new();
    public List<ItemReturnRow> ItemReturns { get; set; } = new();

    public string? ErrorMessage { get; set; }

    public IActionResult OnGet()
    {
                // admins open this page (read only) from Escalated Claims
        var guard = Access.RequireRole(this, Access.RoleStaffMember, Access.RoleAdministrator);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        if (FoundId <= 0)
        {
            ErrorMessage = "No found report ID was specified.";
            SafeLoadStaffOnly();
            return Page();
        }

        try
        {
            LoadHistoryData(FoundId);
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error loading report history: {ex.Message}";
        }

        return Page();
    }

    private void SafeLoadStaffOnly()
    {
        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();
            ResolveActiveStaff(con);
        }
        catch (SqlException ex)
        {
            ErrorMessage ??= $"Database error: {ex.Message}";
        }
    }

    private void ResolveActiveStaff(SqlConnection con)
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
        }
    }

    private void LoadHistoryData(int foundId)
    {
        using var con = new SqlConnection(_connectionString);
        con.Open();
        ResolveActiveStaff(con);

        const string reportSql = @"
            SELECT
                fr.found_id,
                fr.item_name,
                fr.description,
                fr.color,
                fr.date_found,
                fr.report_status,
                c.name AS category_name,
                l.building,
                l.floor,
                l.room,
                (SELECT TOP 1 img.image_url
                 FROM dbo.found_item_image img
                 WHERE img.found_id = fr.found_id
                 ORDER BY img.image_no ASC) AS image_url
            FROM dbo.found_report fr
            LEFT JOIN dbo.category c ON fr.category_id = c.category_id
            LEFT JOIN dbo.location l ON fr.location_id = l.location_id
            WHERE fr.found_id = @found_id;";

        using (var cmd = new SqlCommand(reportSql, con))
        {
            cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            using var reader = cmd.ExecuteReader();
            if (!reader.Read())
            {
                ErrorMessage = $"Found report #{foundId} was not found.";
                return;
            }

            var id = Convert.ToInt32(reader["found_id"]);
            var loc = FormatLocation(
                reader["building"]?.ToString(),
                reader["floor"]?.ToString(),
                reader["room"]?.ToString()
            );

            Report = new FoundReportSummary(
                FoundId: id,
                FoundCode: $"FN-{id:D4}",
                ItemName: reader["item_name"]?.ToString() ?? "",
                Description: reader["description"]?.ToString() ?? "",
                Color: reader["color"]?.ToString() ?? "",
                DateFound: reader["date_found"] is DateTime df ? df : DateTime.MinValue,
                ReportStatus: reader["report_status"]?.ToString() ?? "",
                CategoryName: reader["category_name"]?.ToString() ?? "Uncategorized",
                FoundLocation: string.IsNullOrWhiteSpace(loc) ? "Location not specified" : loc,
                ImageUrl: reader["image_url"]?.ToString()
            );
        }

        const string storageSql = @"
            SELECT
                sr.storage_id,
                l.building,
                l.floor,
                l.room,
                sr.stored_on,
                u.name AS staff_name
            FROM dbo.storage_record sr
            LEFT JOIN dbo.location l ON sr.location_id = l.location_id
            LEFT JOIN dbo.users u ON sr.staff_user_id = u.user_id
            WHERE sr.found_id = @found_id
            ORDER BY sr.stored_on DESC, sr.storage_id DESC;";

        using (var cmd = new SqlCommand(storageSql, con))
        {
            cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var loc = FormatLocation(
                    reader["building"]?.ToString(),
                    reader["floor"]?.ToString(),
                    reader["room"]?.ToString()
                );

                StorageRecords.Add(new StorageRecordRow(
                    StorageId: Convert.ToInt32(reader["storage_id"]),
                    Location: string.IsNullOrWhiteSpace(loc) ? "—" : loc,
                    StoredOn: reader["stored_on"] is DateTime s ? s : DateTime.MinValue,
                    StaffName: reader["staff_name"]?.ToString() ?? "—"
                ));
            }
        }

        const string claimsSql = @"
            SELECT
                c.claim_id,
                u.name AS claimant_name,
                c.claim_date,
                c.claim_status
            FROM dbo.claim c
            LEFT JOIN dbo.users u ON c.claimant_user_id = u.user_id
            WHERE c.found_id = @found_id
            ORDER BY c.claim_date DESC, c.claim_id DESC;";

        using (var cmd = new SqlCommand(claimsSql, con))
        {
            cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var claimId = Convert.ToInt32(reader["claim_id"]);
                Claims.Add(new ClaimRow(
                    ClaimId: claimId,
                    ClaimCode: $"CL-{claimId:D4}",
                    ClaimantName: reader["claimant_name"]?.ToString() ?? "—",
                    ClaimDate: reader["claim_date"] is DateTime cd ? cd : DateTime.MinValue,
                    Status: reader["claim_status"]?.ToString() ?? ""
                ));
            }
        }

        const string verSql = @"
            SELECT
                vr.claim_id,
                u.name AS staff_name,
                vr.result,
                vr.notes
            FROM dbo.verification_record vr
            INNER JOIN dbo.claim c ON vr.claim_id = c.claim_id
            LEFT JOIN dbo.users u ON vr.staff_user_id = u.user_id
            WHERE c.found_id = @found_id
            ORDER BY vr.verification_id DESC;";

        using (var cmd = new SqlCommand(verSql, con))
        {
            cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var claimId = Convert.ToInt32(reader["claim_id"]);
                VerificationRecords.Add(new VerificationRecordRow(
                    ClaimId: claimId,
                    ClaimCode: $"CL-{claimId:D4}",
                    StaffName: reader["staff_name"]?.ToString() ?? "—",
                    Result: reader["result"]?.ToString() ?? "",
                    Notes: reader["notes"]?.ToString() ?? ""
                ));
            }
        }

        const string adminSql = @"
            SELECT
                ar.claim_id,
                u.name AS admin_name,
                ar.decision,
                ar.review_date,
                ar.notes
            FROM dbo.admin_review ar
            INNER JOIN dbo.claim c ON ar.claim_id = c.claim_id
            LEFT JOIN dbo.users u ON ar.admin_user_id = u.user_id
            WHERE c.found_id = @found_id
            ORDER BY ar.review_date DESC, ar.admin_review_id DESC;";

        using (var cmd = new SqlCommand(adminSql, con))
        {
            cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var claimId = Convert.ToInt32(reader["claim_id"]);
                AdminReviews.Add(new AdminReviewRow(
                    ClaimId: claimId,
                    ClaimCode: $"CL-{claimId:D4}",
                    AdminName: reader["admin_name"]?.ToString() ?? "—",
                    Decision: reader["decision"]?.ToString() ?? "",
                    ReviewDate: reader["review_date"] is DateTime rd ? rd : DateTime.MinValue,
                    Notes: reader["notes"]?.ToString() ?? ""
                ));
            }
        }

        const string returnSql = @"
            SELECT
                ir.return_id,
                ir.claim_id,
                ir.scheduled_collection_date,
                ir.collection_location,
                ir.return_date,
                rec.name AS recipient_name,
                stf.name AS staff_name
            FROM dbo.item_return ir
            INNER JOIN dbo.claim c ON ir.claim_id = c.claim_id
            LEFT JOIN dbo.users rec ON ir.recipient_user_id = rec.user_id
            LEFT JOIN dbo.users stf ON ir.staff_user_id = stf.user_id
            WHERE c.found_id = @found_id
            ORDER BY ir.return_id DESC;";

        using (var cmd = new SqlCommand(returnSql, con))
        {
            cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var claimId = Convert.ToInt32(reader["claim_id"]);
                ItemReturns.Add(new ItemReturnRow(
                    ReturnId: Convert.ToInt32(reader["return_id"]),
                    ClaimId: claimId,
                    ClaimCode: $"CL-{claimId:D4}",
                    ScheduledCollection: reader["scheduled_collection_date"] is DateTime sc ? sc : null,
                    CollectionLocation: reader["collection_location"]?.ToString() ?? "",
                    ReturnDate: reader["return_date"] is DateTime rdt ? rdt : null,
                    RecipientName: reader["recipient_name"]?.ToString() ?? "—",
                    StaffName: reader["staff_name"]?.ToString() ?? "—"
                ));
            }
        }
    }

    private static string FormatLocation(string? building, string? floor, string? room)
    {
        return string.Join(" · ", new[] { building, floor, room }.Where(s => !string.IsNullOrWhiteSpace(s)));
    }

    public record FoundReportSummary(
        int FoundId,
        string FoundCode,
        string ItemName,
        string Description,
        string Color,
        DateTime DateFound,
        string ReportStatus,
        string CategoryName,
        string FoundLocation,
        string? ImageUrl
    );

    public record StorageRecordRow(int StorageId, string Location, DateTime StoredOn, string StaffName);
    public record ClaimRow(int ClaimId, string ClaimCode, string ClaimantName, DateTime ClaimDate, string Status);
    public record VerificationRecordRow(int ClaimId, string ClaimCode, string StaffName, string Result, string Notes);
    public record AdminReviewRow(int ClaimId, string ClaimCode, string AdminName, string Decision, DateTime ReviewDate, string Notes);
    public record ItemReturnRow(
        int ReturnId,
        int ClaimId,
        string ClaimCode,
        DateTime? ScheduledCollection,
        string CollectionLocation,
        DateTime? ReturnDate,
        string RecipientName,
        string StaffName
    );
}