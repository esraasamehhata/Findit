namespace Findit.Pages.Admin
{
    // One row of the reports lists (lost or found)
    public class AdminReport
    {
        public string type { get; set; } = "";
        public int report_id { get; set; }
        public string item_name { get; set; } = "";
        public string description { get; set; } = "";
        public string color { get; set; } = "";
        public int category_id { get; set; }
        public string category { get; set; } = "";
        public string location { get; set; } = "";
        public DateTime report_date { get; set; }
        public string report_status { get; set; } = "";
        public string reported_by { get; set; } = "";
        public string image_url { get; set; } = "";
    }

    // One row of the review history
    public class AdminReview
    {
        public int review_id { get; set; }
        public string admin_name { get; set; } = "";
        public string decision { get; set; } = "";
        public DateTime review_date { get; set; }
        public string notes { get; set; } = "";
    }

    // Shared by the Admin pages (Student E)
    public static class AdminData
    {
        // Every lost + found report in one list (same columns for both).
        // Pages use it like: SELECT ... FROM ( AllReports ) AS r WHERE ...
        public const string AllReports = @"
            SELECT 'Lost' AS type, l.lost_id AS report_id, l.item_name, c.name AS category,
                   loc.building + ISNULL(' / ' + loc.floor, '') + ISNULL(' / ' + loc.room, '') AS location,
                   l.date_lost AS report_date, l.report_status, u.name AS reported_by,
                   NULL AS image_url
            FROM lost_report l
            JOIN category c   ON c.category_id = l.category_id
            JOIN location loc ON loc.location_id = l.location_id
            JOIN users u      ON u.user_id = l.user_id
            UNION ALL
            SELECT 'Found', f.found_id, f.item_name, c.name,
                   loc.building + ISNULL(' / ' + loc.floor, '') + ISNULL(' / ' + loc.room, ''),
                   f.date_found, f.report_status, u.name,
                   (SELECT TOP 1 i.image_url FROM found_item_image i
                    WHERE i.found_id = f.found_id ORDER BY i.image_no)
            FROM found_report f
            JOIN category c   ON c.category_id = f.category_id
            JOIN location loc ON loc.location_id = f.location_id
            JOIN users u      ON u.user_id = f.user_id";

        // Returns "Lost", "Found" or "" (anything else)
        public static string CleanType(string? type)
        {
            if (type == null) return "";
            if (type.ToLower() == "lost") return "Lost";
            if (type.ToLower() == "found") return "Found";
            return "";
        }
    }
}