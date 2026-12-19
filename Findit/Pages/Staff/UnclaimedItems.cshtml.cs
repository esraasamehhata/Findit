using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;
using Findit.Data;
using Findit.Helpers;

namespace Findit.Pages.Staff;

public class UnclaimedItemsModel : PageModel
{
    private readonly string _connectionString;

    public UnclaimedItemsModel(DB db)
    {
        _connectionString = db.con.ConnectionString;
    }

    public string LoggedInStaff { get; set; } = "Staff Member";
    public int StaffUserId { get; set; }

    [BindProperty(SupportsGet = true)]
    public int MinDays { get; set; } = 30;

    [BindProperty(SupportsGet = true)]
    public int? CategoryId { get; set; }

    [BindProperty(SupportsGet = true)]
    public int? LocationId { get; set; }

    public List<CategoryOption> Categories { get; set; } = new();
    public List<LocationOption> StorageLocations { get; set; } = new();
    public List<UnclaimedItemRow> Items { get; set; } = new();

    public int? HistoryFoundId { get; set; }
    public string? HistoryItemName { get; set; }
    public List<HistoryEntry> HistoryEntries { get; set; } = new();

    public string? StatusMessage { get; set; }
    public string? ErrorMessage { get; set; }

    public IActionResult OnGet()
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        SafeLoadPageData();
        return Page();
    }

    public IActionResult OnPostViewHistory(int foundId)
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        SafeLoadPageData();
        if (foundId > 0)
        {
            try
            {
                LoadItemHistory(foundId);
            }
            catch (SqlException ex)
            {
                ErrorMessage ??= $"Database error loading item history: {ex.Message}";
            }
        }

        return Page();
    }

    public IActionResult OnPostArchive(int foundId)
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        if (foundId <= 0)
        {
            ErrorMessage = "Invalid found item selected.";
            SafeLoadPageData();
            return Page();
        }

        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();

            if (!ResolveActiveStaff(con))
            {
                ErrorMessage = "Only an active Staff Member can archive unclaimed items.";
                LoadPageData(con);
                return Page();
            }

            using var tx = con.BeginTransaction();

            const string checkSql = @"
                SELECT fr.item_name, fr.report_status,
                       (SELECT COUNT(*)
                        FROM dbo.claim c WITH (UPDLOCK, HOLDLOCK)
                        WHERE c.found_id = fr.found_id
                          AND c.claim_status IN ('pending', 'under_review', 'escalated', 'approved')) AS active_claims
                FROM dbo.found_report fr WITH (UPDLOCK, HOLDLOCK)
                WHERE fr.found_id = @found_id;";

            string itemName;
            string status;
            int activeClaims;

            using (var checkCmd = new SqlCommand(checkSql, con, tx))
            {
                checkCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                using var reader = checkCmd.ExecuteReader();
                if (!reader.Read())
                {
                    tx.Rollback();
                    ErrorMessage = $"Found report #{foundId} was not found.";
                    LoadPageData(con);
                    return Page();
                }

                itemName = reader["item_name"]?.ToString() ?? "item";
                status = reader["report_status"]?.ToString() ?? "";
                activeClaims = Convert.ToInt32(reader["active_claims"]);
            }

            if (activeClaims > 0)
            {
                tx.Rollback();
                ErrorMessage = $"Found #{foundId} ({itemName}) has active or approved claims and cannot be archived.";
                LoadPageData(con);
                return Page();
            }

            if (!string.Equals(status, "in_storage", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Found #{foundId} ({itemName}) is currently '{status}' and cannot be archived from storage.";
                LoadPageData(con);
                return Page();
            }

            const string archiveSql = @"
                UPDATE dbo.found_report
                SET report_status = 'archived'
                WHERE found_id = @found_id
                  AND report_status = 'in_storage'
                  AND NOT EXISTS (
                      SELECT 1
                      FROM dbo.claim cl
                      WHERE cl.found_id = dbo.found_report.found_id
                        AND cl.claim_status IN ('pending', 'under_review', 'escalated', 'approved')
                  );";

            using (var updCmd = new SqlCommand(archiveSql, con, tx))
            {
                updCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
                if (updCmd.ExecuteNonQuery() != 1)
                {
                    tx.Rollback();
                    ErrorMessage = $"Found #{foundId} ({itemName}) could not be archived because its status or claims changed.";
                    LoadPageData(con);
                    return Page();
                }
            }

            tx.Commit();
            StatusMessage = $"Archived found item #{foundId} ({itemName}). Status set to 'archived'.";
            LoadPageData(con);
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error: {ex.Message}";
            SafeLoadPageData();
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

    private void SafeLoadPageData()
    {
        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();
            ResolveActiveStaff(con);
            LoadPageData(con);
        }
        catch (SqlException ex)
        {
            ErrorMessage ??= $"Database error loading unclaimed items: {ex.Message}";
        }
    }

    private void LoadPageData(SqlConnection con)
    {
        Categories.Clear();
        StorageLocations.Clear();
        Items.Clear();

        const string catSql = "SELECT category_id, name FROM dbo.category ORDER BY name ASC;";
        using (var catCmd = new SqlCommand(catSql, con))
        using (var catReader = catCmd.ExecuteReader())
        {
            while (catReader.Read())
            {
                Categories.Add(new CategoryOption(
                    Convert.ToInt32(catReader["category_id"]),
                    catReader["name"]?.ToString() ?? ""
                ));
            }
        }

        const string locSql = @"
            SELECT DISTINCT l.location_id, l.building, l.floor, l.room
            FROM dbo.found_report fr
            LEFT JOIN dbo.storage_record sr ON sr.storage_id =
                (SELECT TOP 1 s.storage_id
                 FROM dbo.storage_record s
                 WHERE s.found_id = fr.found_id
                 ORDER BY s.stored_on DESC, s.storage_id DESC)
            INNER JOIN dbo.location l ON COALESCE(sr.location_id, fr.location_id) = l.location_id
            WHERE fr.report_status = 'in_storage'
            ORDER BY l.building ASC, l.floor ASC, l.room ASC;";

        using (var locCmd = new SqlCommand(locSql, con))
        using (var locReader = locCmd.ExecuteReader())
        {
            while (locReader.Read())
            {
                var id = Convert.ToInt32(locReader["location_id"]);
                var label = FormatLocation(
                    locReader["building"]?.ToString(),
                    locReader["floor"]?.ToString(),
                    locReader["room"]?.ToString()
                );
                StorageLocations.Add(new LocationOption(id, label));
            }
        }

        const string itemsSql = @"
            SELECT
                fr.found_id,
                fr.item_name,
                c.name AS category_name,
                l.location_id,
                l.building,
                l.floor,
                l.room,
                COALESCE(sr.stored_on, CAST(fr.date_found AS DATETIME)) AS stored_on,
                DATEDIFF(day, COALESCE(sr.stored_on, CAST(fr.date_found AS DATETIME)), GETDATE()) AS days_stored,
                fr.report_status
            FROM dbo.found_report fr
            INNER JOIN dbo.category c ON fr.category_id = c.category_id
            LEFT JOIN dbo.storage_record sr ON sr.storage_id =
                (SELECT TOP 1 s.storage_id
                 FROM dbo.storage_record s
                 WHERE s.found_id = fr.found_id
                 ORDER BY s.stored_on DESC, s.storage_id DESC)
            LEFT JOIN dbo.location l ON COALESCE(sr.location_id, fr.location_id) = l.location_id
            WHERE fr.report_status = 'in_storage'
              AND NOT EXISTS (
                  SELECT 1
                  FROM dbo.claim cl
                  WHERE cl.found_id = fr.found_id
                    AND cl.claim_status IN ('pending', 'under_review', 'escalated', 'approved')
              )
              AND (@min_days <= 0 OR DATEDIFF(day, COALESCE(sr.stored_on, CAST(fr.date_found AS DATETIME)), GETDATE()) > @min_days)
              AND (@category_id IS NULL OR fr.category_id = @category_id)
              AND (@location_id IS NULL OR COALESCE(sr.location_id, fr.location_id) = @location_id)
            ORDER BY days_stored DESC, fr.found_id ASC;";

        using (var cmd = new SqlCommand(itemsSql, con))
        {
            cmd.Parameters.Add("@min_days", SqlDbType.Int).Value = MinDays;
            cmd.Parameters.Add("@category_id", SqlDbType.Int).Value = (object?)CategoryId ?? DBNull.Value;
            cmd.Parameters.Add("@location_id", SqlDbType.Int).Value = (object?)LocationId ?? DBNull.Value;

            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var foundId = Convert.ToInt32(reader["found_id"]);
                var locLabel = FormatLocation(
                    reader["building"]?.ToString(),
                    reader["floor"]?.ToString(),
                    reader["room"]?.ToString()
                );

                DateTime storedOn = reader["stored_on"] is DateTime s ? s : DateTime.Now;
                int daysStored = reader["days_stored"] != DBNull.Value
                    ? Convert.ToInt32(reader["days_stored"])
                    : 0;

                Items.Add(new UnclaimedItemRow(
                    FoundId: foundId,
                    FoundCode: $"FN-{foundId:D4}",
                    ItemName: reader["item_name"]?.ToString() ?? "",
                    CategoryName: reader["category_name"]?.ToString() ?? "",
                    StorageLocation: locLabel,
                    StoredOn: storedOn,
                    DaysStored: daysStored,
                    Status: reader["report_status"]?.ToString() ?? "in_storage"
                ));
            }
        }
    }

    private void LoadItemHistory(int foundId)
    {
        HistoryFoundId = foundId;
        HistoryEntries.Clear();

        using var con = new SqlConnection(_connectionString);
        con.Open();

        const string nameSql = "SELECT item_name FROM dbo.found_report WHERE found_id = @found_id;";
        using (var nameCmd = new SqlCommand(nameSql, con))
        {
            nameCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
            HistoryItemName = nameCmd.ExecuteScalar()?.ToString() ?? $"Found #{foundId}";
        }

        const string histSql = @"
            SELECT sr.stored_on AS event_date,
                   'Storage' AS event_type,
                   CONCAT('Stored at ', l.building, COALESCE(' · ' + NULLIF(l.floor, ''), ''), COALESCE(' · ' + NULLIF(l.room, ''), ''), ' by ', u.name) AS details
            FROM dbo.storage_record sr
            INNER JOIN dbo.location l ON sr.location_id = l.location_id
            INNER JOIN dbo.users u ON sr.staff_user_id = u.user_id
            WHERE sr.found_id = @found_id

            UNION ALL

            SELECT CAST(m.match_date AS DATETIME) AS event_date,
                   'Match' AS event_type,
                   CONCAT('Lost #', m.lost_id, ' (', lr.item_name, ') — status: ', m.match_status) AS details
            FROM dbo.matches m
            INNER JOIN dbo.lost_report lr ON m.lost_id = lr.lost_id
            WHERE m.found_id = @found_id

            UNION ALL

            SELECT CAST(c.claim_date AS DATETIME) AS event_date,
                   'Claim' AS event_type,
                   CONCAT('Claim #', c.claim_id, ' by ', u.name, ' — status: ', c.claim_status) AS details
            FROM dbo.claim c
            INNER JOIN dbo.users u ON c.claimant_user_id = u.user_id
            WHERE c.found_id = @found_id

            ORDER BY event_date DESC;";

        using var cmd = new SqlCommand(histSql, con);
        cmd.Parameters.Add("@found_id", SqlDbType.Int).Value = foundId;
        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            var dt = reader["event_date"] is DateTime d ? d : DateTime.MinValue;
            HistoryEntries.Add(new HistoryEntry(
                EventDate: dt == DateTime.MinValue ? "—" : dt.ToString("dd MMM yyyy, HH:mm"),
                EventType: reader["event_type"]?.ToString() ?? "",
                Details: reader["details"]?.ToString() ?? ""
            ));
        }
    }

    private static string FormatLocation(string? building, string? floor, string? room)
    {
        return string.Join(" · ", new[] { building, floor, room }.Where(s => !string.IsNullOrWhiteSpace(s)));
    }

    public record CategoryOption(int CategoryId, string Name);
    public record LocationOption(int LocationId, string Label);

    public record UnclaimedItemRow(
        int FoundId,
        string FoundCode,
        string ItemName,
        string CategoryName,
        string StorageLocation,
        DateTime StoredOn,
        int DaysStored,
        string Status
    );

    public record HistoryEntry(string EventDate, string EventType, string Details);
}