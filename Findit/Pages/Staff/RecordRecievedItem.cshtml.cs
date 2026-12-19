using System.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;
using Findit.Data;
using Findit.Helpers;

namespace Findit.Pages.Staff;

public class RecordRecievedItemModel : PageModel
{
    private readonly string _connectionString;

    public RecordRecievedItemModel(DB db)
    {
        _connectionString = db.con.ConnectionString;
    }

    public string LoggedInStaff { get; set; } = "Staff Member";
    public int StaffUserId { get; set; }

    public List<EligibleFoundReport> EligibleReports { get; set; } = new();
    public List<LocationOption> Locations { get; set; } = new();
    public List<StorageHistoryEntry> StorageHistory { get; set; } = new();

    [BindProperty]
    public int SelectedFoundId { get; set; }

    [BindProperty]
    public int SelectedLocationId { get; set; }

    [BindProperty]
    public DateTime StoredOn { get; set; }

    public string? StatusMessage { get; set; }
    public string? ErrorMessage { get; set; }

    public IActionResult OnGet(int? foundId = null)
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        var now = DateTime.Now;
        StoredOn = new DateTime(now.Year, now.Month, now.Day, now.Hour, now.Minute, 0);

        try
        {
            LoadPageData();

            if (foundId.HasValue && EligibleReports.Any(r => r.FoundId == foundId.Value))
            {
                SelectedFoundId = foundId.Value;
            }
            else if (EligibleReports.Count > 0 && SelectedFoundId == 0)
            {
                SelectedFoundId = EligibleReports[0].FoundId;
            }
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error loading storage page: {ex.Message}";
        }

        return Page();
    }

    public IActionResult OnPost()
    {
                var guard = Access.RequireRole(this, Access.RoleStaffMember);
        if (guard != null) return guard;
        StaffUserId = Access.GetUserId(HttpContext)!.Value;

        if (SelectedFoundId <= 0 || SelectedLocationId <= 0)
        {
            ErrorMessage = "Please select a found report and a storage location.";
            SafeLoadPageData();
            return Page();
        }

        try
        {
            using var con = new SqlConnection(_connectionString);
            con.Open();

            if (!ResolveActiveStaff(con))
            {
                ErrorMessage = "Only an active Staff Member can record or relocate stored items.";
                LoadPageData(con);
                return Page();
            }

            using var tx = con.BeginTransaction();

            const string locCheckSql = "SELECT COUNT(*) FROM dbo.location WHERE location_id = @location_id;";
            using (var locCmd = new SqlCommand(locCheckSql, con, tx))
            {
                locCmd.Parameters.Add("@location_id", SqlDbType.Int).Value = SelectedLocationId;
                if (Convert.ToInt32(locCmd.ExecuteScalar()) == 0)
                {
                    tx.Rollback();
                    ErrorMessage = "The selected storage location does not exist.";
                    LoadPageData(con);
                    return Page();
                }
            }

            string currentStatus;
            DateTime dateFound;
            string itemName;

            const string foundCheckSql = @"
                SELECT item_name, date_found, report_status
                FROM dbo.found_report WITH (UPDLOCK, HOLDLOCK)
                WHERE found_id = @found_id;";

            using (var foundCmd = new SqlCommand(foundCheckSql, con, tx))
            {
                foundCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = SelectedFoundId;
                using var reader = foundCmd.ExecuteReader();
                if (!reader.Read())
                {
                    tx.Rollback();
                    ErrorMessage = $"Found report #{SelectedFoundId} was not found.";
                    LoadPageData(con);
                    return Page();
                }

                itemName = reader["item_name"]?.ToString() ?? $"Found #{SelectedFoundId}";
                dateFound = reader["date_found"] is DateTime df ? df : DateTime.MinValue;
                currentStatus = reader["report_status"]?.ToString() ?? string.Empty;
            }

            if (!string.Equals(currentStatus, "approved", StringComparison.OrdinalIgnoreCase)
                && !string.Equals(currentStatus, "in_storage", StringComparison.OrdinalIgnoreCase))
            {
                tx.Rollback();
                ErrorMessage = $"Found report #{SelectedFoundId} ({itemName}) is '{currentStatus}' and cannot be stored or relocated.";
                LoadPageData(con);
                return Page();
            }

            if (dateFound != DateTime.MinValue && StoredOn.Date < dateFound.Date)
            {
                tx.Rollback();
                ErrorMessage = $"Stored date cannot be earlier than the date found ({dateFound:dd MMM yyyy}).";
                LoadPageData(con);
                return Page();
            }

            var isRelocation = string.Equals(currentStatus, "in_storage", StringComparison.OrdinalIgnoreCase);

            int nextStorageId;
            const string nextIdSql = "SELECT ISNULL(MAX(storage_id), 0) + 1 FROM dbo.storage_record WITH (UPDLOCK, HOLDLOCK);";
            using (var nextIdCmd = new SqlCommand(nextIdSql, con, tx))
            {
                nextStorageId = Convert.ToInt32(nextIdCmd.ExecuteScalar());
            }

            const string insertSql = @"
                INSERT INTO dbo.storage_record (storage_id, stored_on, found_id, location_id, staff_user_id)
                VALUES (@storage_id, @stored_on, @found_id, @location_id, @staff_user_id);";

            using (var insertCmd = new SqlCommand(insertSql, con, tx))
            {
                insertCmd.Parameters.Add("@storage_id", SqlDbType.Int).Value = nextStorageId;
                insertCmd.Parameters.Add("@stored_on", SqlDbType.DateTime).Value = StoredOn;
                insertCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = SelectedFoundId;
                insertCmd.Parameters.Add("@location_id", SqlDbType.Int).Value = SelectedLocationId;
                insertCmd.Parameters.Add("@staff_user_id", SqlDbType.Int).Value = StaffUserId;
                insertCmd.ExecuteNonQuery();
            }

            const string updateSql = @"
                UPDATE dbo.found_report
                SET report_status = 'in_storage'
                WHERE found_id = @found_id
                  AND report_status IN ('approved', 'in_storage');";

            using (var updateCmd = new SqlCommand(updateSql, con, tx))
            {
                updateCmd.Parameters.Add("@found_id", SqlDbType.Int).Value = SelectedFoundId;
                if (updateCmd.ExecuteNonQuery() != 1)
                {
                    tx.Rollback();
                    ErrorMessage = $"Found report #{SelectedFoundId} could not be updated.";
                    LoadPageData(con);
                    return Page();
                }
            }

            tx.Commit();

            StatusMessage = isRelocation
                ? $"Relocation recorded (Storage Record #{nextStorageId}) for found report #{SelectedFoundId} ({itemName})."
                : $"Initial storage recorded (Storage Record #{nextStorageId}) and found report #{SelectedFoundId} ({itemName}) marked as 'in_storage'.";

            ModelState.Clear();
            var now = DateTime.Now;
            StoredOn = new DateTime(now.Year, now.Month, now.Day, now.Hour, now.Minute, 0);
            SelectedLocationId = 0;
        }
        catch (SqlException ex)
        {
            ErrorMessage = $"Database error: {ex.Message}";
        }

        SafeLoadPageData();
        if (EligibleReports.Count > 0 && !EligibleReports.Any(r => r.FoundId == SelectedFoundId))
        {
            SelectedFoundId = EligibleReports[0].FoundId;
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
            LoadPageData();
        }
        catch (SqlException ex)
        {
            ErrorMessage ??= $"Database error refreshing storage page: {ex.Message}";
        }
    }

    private void LoadPageData()
    {
        using var con = new SqlConnection(_connectionString);
        con.Open();
        ResolveActiveStaff(con);
        LoadPageData(con);
    }

    private void LoadPageData(SqlConnection con)
    {
        EligibleReports.Clear();
        Locations.Clear();
        StorageHistory.Clear();

        // Query 16.1: include both 'approved' (Initial Storage) and 'in_storage' (Relocation)
        const string reportsSql = @"
            SELECT
                fr.found_id,
                fr.item_name,
                fr.date_found,
                fr.report_status,
                cur.building,
                cur.floor,
                cur.room
            FROM dbo.found_report fr
            LEFT JOIN dbo.storage_record sr ON sr.storage_id =
                (SELECT TOP 1 s.storage_id
                 FROM dbo.storage_record s
                 WHERE s.found_id = fr.found_id
                 ORDER BY s.stored_on DESC, s.storage_id DESC)
            LEFT JOIN dbo.location cur ON sr.location_id = cur.location_id
            WHERE fr.report_status IN ('approved', 'in_storage')
            ORDER BY
                CASE WHEN fr.report_status = 'approved' THEN 0 ELSE 1 END,
                fr.date_found DESC,
                fr.found_id DESC;";

        using (var cmd = new SqlCommand(reportsSql, con))
        using (var reader = cmd.ExecuteReader())
        {
            while (reader.Read())
            {
                var currentLoc = string.Join(" - ", new[]
                {
                    reader["building"]?.ToString(),
                    reader["floor"]?.ToString(),
                    reader["room"]?.ToString()
                }.Where(s => !string.IsNullOrWhiteSpace(s)));

                EligibleReports.Add(new EligibleFoundReport(
                    FoundId: Convert.ToInt32(reader["found_id"]),
                    Item: reader["item_name"]?.ToString() ?? "",
                    Date: reader["date_found"] is DateTime dt ? dt.ToString("dd MMM yyyy") : reader["date_found"]?.ToString() ?? "",
                    Status: reader["report_status"]?.ToString() ?? "approved",
                    CurrentLocation: string.IsNullOrWhiteSpace(currentLoc) ? "Not stored yet" : currentLoc
                ));
            }
        }

        const string locSql = @"
            SELECT location_id, building, floor, room
            FROM dbo.location
            ORDER BY building, floor, room;";

        using (var cmd = new SqlCommand(locSql, con))
        using (var reader = cmd.ExecuteReader())
        {
            while (reader.Read())
            {
                var id = Convert.ToInt32(reader["location_id"]);
                var building = reader["building"]?.ToString() ?? "";
                var floor = reader["floor"]?.ToString() ?? "";
                var room = reader["room"]?.ToString() ?? "";
                var label = string.Join(" - ", new[] { building, floor, room }.Where(s => !string.IsNullOrWhiteSpace(s)));
                Locations.Add(new LocationOption(id, label));
            }
        }

        const string historySql = @"
            SELECT TOP 20
                sr.storage_id,
                sr.found_id,
                fr.item_name,
                l.building,
                l.floor,
                l.room,
                sr.stored_on,
                u.name AS staff_name
            FROM dbo.storage_record sr
            INNER JOIN dbo.found_report fr ON sr.found_id = fr.found_id
            INNER JOIN dbo.location l ON sr.location_id = l.location_id
            INNER JOIN dbo.users u ON sr.staff_user_id = u.user_id
            ORDER BY sr.storage_id DESC;";

        using (var cmd = new SqlCommand(historySql, con))
        using (var reader = cmd.ExecuteReader())
        {
            while (reader.Read())
            {
                var locText = string.Join(" - ", new[]
                {
                    reader["building"]?.ToString(),
                    reader["floor"]?.ToString(),
                    reader["room"]?.ToString()
                }.Where(s => !string.IsNullOrWhiteSpace(s)));

                StorageHistory.Add(new StorageHistoryEntry
                {
                    StorageId = Convert.ToInt32(reader["storage_id"]),
                    FoundId = Convert.ToInt32(reader["found_id"]),
                    Item = reader["item_name"]?.ToString() ?? "",
                    Location = locText,
                    StoredOn = reader["stored_on"] is DateTime sdt ? sdt.ToString("dd MMM yyyy, HH:mm") : reader["stored_on"]?.ToString() ?? "",
                    Staff = reader["staff_name"]?.ToString() ?? LoggedInStaff
                });
            }
        }
    }

    public record EligibleFoundReport(int FoundId, string Item, string Date, string Status, string CurrentLocation);
    public record LocationOption(int LocationId, string DisplayName);

    public class StorageHistoryEntry
    {
        public int StorageId { get; set; }
        public int FoundId { get; set; }
        public string Item { get; set; } = string.Empty;
        public string Location { get; set; } = string.Empty;
        public string StoredOn { get; set; } = string.Empty;
        public string Staff { get; set; } = string.Empty;
    }
}