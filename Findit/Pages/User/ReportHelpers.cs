using Microsoft.AspNetCore.Http;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.User
{
    // =====================================================================
    // Helper code shared by Student B's pages
    // (Home, Browse, ItemDetails, ReportLost, ReportFound, CategoriesLocations).
    // It replaces the old DB.cs: same idea, but it reads the connection string
    // from appsettings.json through IConfiguration, like Student C's pages do.
    // =====================================================================
    public static class ReportHelpers
    {
        // role names exactly as stored in the role table / session
        public const string RoleUser = "Registered User";
        public const string RoleStaff = "Staff Member";
        public const string RoleAdmin = "Administrator";

        // TA feedback #8: only these statuses may be shown to the public.
        // Anything else (pending_review, rejected, cancelled, ...) is visible only to its owner or staff/admin.
        public const string PublicLostStatuses = "'approved', 'matched', 'resolved'";
        public const string PublicFoundStatuses = "'approved', 'in_storage', 'claimed', 'returned'";

        // role of the signed-in person (stored in the session at sign in)
        public static string CurrentRole(HttpContext ctx)
        {
            return ctx.Session.GetString("RoleName")
                ?? ctx.Session.GetString("UserRole")
                ?? "";
        }

        // opens a connection using the DefaultConnection string from appsettings.json
        public static SqlConnection Connect(IConfiguration config)
        {
            var conn = new SqlConnection(config.GetConnectionString("DefaultConnection")!);
            conn.Open();
            return conn;
        }

        // The tables have no IDENTITY column, so we generate the next id ourselves.
        // UPDLOCK + HOLDLOCK inside a transaction stops two users from getting the same id.
        // (table / column names only come from our own code, never from the user, so it is safe)
        public static int NextId(SqlConnection conn, SqlTransaction tx, string table, string column)
        {
            using var cmd = new SqlCommand(
                $"SELECT ISNULL(MAX({column}), 0) + 1 FROM {table} WITH (UPDLOCK, HOLDLOCK)", conn, tx);
            return Convert.ToInt32(cmd.ExecuteScalar());
        }

        // empty text is saved as NULL in the database, real text is trimmed
        public static object ToDb(string? text)
        {
            if (string.IsNullOrWhiteSpace(text)) return DBNull.Value;
            return text.Trim();
        }

        public static List<CategoryRow> LoadCategories(SqlConnection conn)
        {
            var list = new List<CategoryRow>();
            using var cmd = new SqlCommand("SELECT category_id, name FROM category ORDER BY name", conn);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                list.Add(new CategoryRow { Id = Convert.ToInt32(r["category_id"]), Name = r["name"].ToString() ?? "" });
            }
            return list;
        }

        public static List<LocationRow> LoadLocations(SqlConnection conn)
        {
            var list = new List<LocationRow>();
            using var cmd = new SqlCommand(
                "SELECT location_id, building, ISNULL([floor], '') AS floor_name, ISNULL(room, '') AS room_name " +
                "FROM location ORDER BY building, [floor], room", conn);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                list.Add(new LocationRow
                {
                    Id = Convert.ToInt32(r["location_id"]),
                    Building = r["building"].ToString() ?? "",
                    Floor = r["floor_name"].ToString() ?? "",
                    Room = r["room_name"].ToString() ?? ""
                });
            }
            return list;
        }

        // One query that returns lost AND found reports in the same shape (UNION ALL),
        // filtered to public statuses only. Home and Browse both wrap it:
        //     SELECT ... FROM ( PublicReportsSql ) AS reports WHERE ...
        public static readonly string PublicReportsSql = @"
            SELECT 'Lost' AS report_type, lr.lost_id AS id, lr.item_name,
                   ISNULL(lr.description, '') AS description,
                   lr.category_id, c.name AS category_name, l.building,
                   l.building + ISNULL(' - ' + l.room, '') AS location_name,
                   lr.date_lost AS item_date, lr.report_status AS status,
                   CAST(NULL AS VARCHAR(500)) AS image_url
            FROM lost_report lr
            JOIN category c ON lr.category_id = c.category_id
            JOIN location l ON lr.location_id = l.location_id
            WHERE lr.report_status IN (" + PublicLostStatuses + @")
            UNION ALL
            SELECT 'Found', f.found_id, f.item_name,
                   ISNULL(f.description, ''),
                   f.category_id, c.name, l.building,
                   l.building + ISNULL(' - ' + l.room, ''),
                   f.date_found, f.report_status,
                   (SELECT TOP 1 i.image_url FROM found_item_image i WHERE i.found_id = f.found_id ORDER BY i.image_no)
            FROM found_report f
            JOIN category c ON f.category_id = c.category_id
            JOIN location l ON f.location_id = l.location_id
            WHERE f.report_status IN (" + PublicFoundStatuses + ")";

        // turns the rows of PublicReportsSql into ReportCard objects
        public static List<ReportCard> ReadCards(SqlDataReader r)
        {
            var list = new List<ReportCard>();
            while (r.Read())
            {
                list.Add(new ReportCard
                {
                    Type = r["report_type"].ToString() ?? "",
                    Id = Convert.ToInt32(r["id"]),
                    ItemName = r["item_name"].ToString() ?? "",
                    Description = r["description"].ToString() ?? "",
                    Category = r["category_name"].ToString() ?? "",
                    Location = r["location_name"].ToString() ?? "",
                    DateText = Convert.ToDateTime(r["item_date"]).ToString("dd MMM yyyy"),
                    Status = r["status"].ToString() ?? "",
                    ImageUrl = r["image_url"] == DBNull.Value ? null : r["image_url"].ToString()
                });
            }
            return list;
        }
    }

    // ---------- small data classes used by the pages ----------

    public class CategoryRow
    {
        public int Id { get; set; }
        public string Name { get; set; } = "";
    }

    public class LocationRow
    {
        public int Id { get; set; }
        public string Building { get; set; } = "";
        public string Floor { get; set; } = "";
        public string Room { get; set; } = "";

        // text shown in the "Floor / Room" dropdown
        public string FloorRoomLabel
        {
            get
            {
                var parts = new List<string>();
                if (Floor != "") parts.Add(Floor);
                if (Room != "") parts.Add(Room);
                return parts.Count == 0 ? "General area" : string.Join(" / ", parts);
            }
        }
    }

    // one lost or found report as shown in a list (Home, Browse)
    public class ReportCard
    {
        public string Type { get; set; } = "";          // "Lost" or "Found"
        public int Id { get; set; }
        public string ItemName { get; set; } = "";
        public string Description { get; set; } = "";
        public string Category { get; set; } = "";
        public string Location { get; set; } = "";
        public string DateText { get; set; } = "";
        public string Status { get; set; } = "";
        public string? ImageUrl { get; set; }

        public string Prefix => Type == "Lost" ? "LR-" : "FR-";
        public string ShortDescription => Description.Length > 110 ? Description.Substring(0, 110) + "..." : Description;
    }
}
