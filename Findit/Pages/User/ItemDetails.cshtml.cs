using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.User
{
    public class ItemDetailsModel : PageModel
    {
        private readonly IConfiguration _config;

        public ItemDetailsModel(IConfiguration config)
        {
            _config = config;
        }

        // /User/ItemDetails?type=found&id=12
        [BindProperty(Name = "type", SupportsGet = true)]
        public string ReportType { get; set; } = "found";

        [BindProperty(SupportsGet = true)]
        public int Id { get; set; }

        public ItemDetail? Item { get; set; }
        public List<string> Images { get; set; } = new();

        public bool CanClaim { get; set; }              // show the active "Claim this item" button
        public string ClaimNote { get; set; } = "";     // explains why the button is not available
        public bool IsOwner { get; set; }               // the signed-in user wrote this report

        public IActionResult OnGet()
        {
            var guard = Access.RequireRole(this, Access.RoleRegisteredUser, Access.RoleStaffMember, Access.RoleAdministrator);
            if (guard != null) return guard;

            int userId = Access.GetUserId(HttpContext)!.Value;
            string role = ReportHelpers.CurrentRole(HttpContext);
            bool isLost = ReportType.Equals("lost", StringComparison.OrdinalIgnoreCase);

            // TA feedback #8: a report that is not public yet (pending_review, rejected, cancelled...)
            // may only be opened by its owner or by staff / admin. Everyone else gets "not found".
            // @priv = 1 means "staff or admin", so the status condition is skipped for them.
            int priv = (role == ReportHelpers.RoleStaff || role == ReportHelpers.RoleAdmin) ? 1 : 0;

            string sql;
            if (isLost)
            {
                sql = @"
                    SELECT lr.lost_id AS id, lr.item_name, ISNULL(lr.description, '') AS description,
                           ISNULL(lr.color, '') AS color, c.name AS category_name,
                           l.building, ISNULL(l.[floor], '') AS floor_name, ISNULL(l.room, '') AS room_name,
                           lr.date_lost AS item_date, lr.report_status AS status, lr.user_id
                    FROM lost_report lr
                    JOIN category c ON lr.category_id = c.category_id
                    JOIN location l ON lr.location_id = l.location_id
                    WHERE lr.lost_id = @id
                      AND (lr.report_status IN (" + ReportHelpers.PublicLostStatuses + @")
                           OR lr.user_id = @uid OR @priv = 1)";
            }
            else
            {
                sql = @"
                    SELECT f.found_id AS id, f.item_name, ISNULL(f.description, '') AS description,
                           ISNULL(f.color, '') AS color, c.name AS category_name,
                           l.building, ISNULL(l.[floor], '') AS floor_name, ISNULL(l.room, '') AS room_name,
                           f.date_found AS item_date, f.report_status AS status, f.user_id
                    FROM found_report f
                    JOIN category c ON f.category_id = c.category_id
                    JOIN location l ON f.location_id = l.location_id
                    WHERE f.found_id = @id
                      AND (f.report_status IN (" + ReportHelpers.PublicFoundStatuses + @")
                           OR f.user_id = @uid OR @priv = 1)";
            }

            using var conn = ReportHelpers.Connect(_config);

            using (var cmd = new SqlCommand(sql, conn))
            {
                cmd.Parameters.AddWithValue("@id", Id);
                cmd.Parameters.AddWithValue("@uid", userId);
                cmd.Parameters.AddWithValue("@priv", priv);

                using var r = cmd.ExecuteReader();
                if (r.Read())
                {
                    Item = new ItemDetail
                    {
                        IsFound = !isLost,
                        Id = Convert.ToInt32(r["id"]),
                        ItemName = r["item_name"].ToString() ?? "",
                        Description = r["description"].ToString() ?? "",
                        Color = r["color"].ToString() ?? "",
                        Category = r["category_name"].ToString() ?? "",
                        Location = BuildLocationText(r["building"].ToString(), r["floor_name"].ToString(), r["room_name"].ToString()),
                        DateText = Convert.ToDateTime(r["item_date"]).ToString("dd MMM yyyy"),
                        Status = r["status"].ToString() ?? "",
                        OwnerId = Convert.ToInt32(r["user_id"])
                    };
                }
            }

            // no row = wrong id, or the report is not public and this person is not allowed to see it
            if (Item == null)
            {
                TempData["ErrorMessage"] = "That report was not found.";
                return RedirectToPage("/User/Browse");
            }

            IsOwner = Item.OwnerId == userId;

            // photos exist only for found reports
            if (Item.IsFound)
            {
                using var imgCmd = new SqlCommand("SELECT image_url FROM found_item_image WHERE found_id = @id ORDER BY image_no", conn);
                imgCmd.Parameters.AddWithValue("@id", Item.Id);
                using var ir = imgCmd.ExecuteReader();
                while (ir.Read()) Images.Add(ir["image_url"].ToString() ?? "");
            }

            DecideClaimButton(role);
            return Page();
        }

        // rules for the "Claim this item" button
        private void DecideClaimButton(string role)
        {
            if (Item == null || !Item.IsFound || role != ReportHelpers.RoleUser) return;

            if (IsOwner)
                ClaimNote = "This is your own report, so you cannot claim it.";
            else if (Item.Status != "in_storage")
                ClaimNote = "This item can be claimed once the Lost & Found office has registered it in storage.";
            else
                CanClaim = true;
        }

        // "Building A, Floor 2, Room 204" (the words Floor / Room are already saved in the table; empty parts are skipped)
        private static string BuildLocationText(string? building, string? floor, string? room)
        {
            var parts = new List<string>();
            if (!string.IsNullOrEmpty(building)) parts.Add(building);
            if (!string.IsNullOrEmpty(floor)) parts.Add(floor);
            if (!string.IsNullOrEmpty(room)) parts.Add(room);
            return string.Join(", ", parts);
        }

        public class ItemDetail
        {
            public bool IsFound { get; set; }
            public int Id { get; set; }
            public string ItemName { get; set; } = "";
            public string Description { get; set; } = "";
            public string Color { get; set; } = "";
            public string Category { get; set; } = "";
            public string Location { get; set; } = "";
            public string DateText { get; set; } = "";
            public string Status { get; set; } = "";
            public int OwnerId { get; set; }
        }
    }
}
