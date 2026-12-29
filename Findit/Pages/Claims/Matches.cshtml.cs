using System.Data;
using Findit.Data;
using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Claims
{
    // Screen 17/31 - Matches (Staff + Administrator)
    public class MatchesModel : PageModel
    {
        private readonly ClaimsData data;

        public MatchesModel(DB db)
        {
            data = new ClaimsData(db);
        }

        [BindProperty(SupportsGet = true)]
        public string StatusFilter { get; set; } = "all"; // all | suggested | confirmed | rejected

        [BindProperty]
        public int SelectedLostId { get; set; }

        [BindProperty]
        public int SelectedFoundId { get; set; }

        [BindProperty]
        public DateTime MatchDate { get; set; } = DateTime.Today;

        public List<OptionItem> LostReports { get; set; } = new List<OptionItem>();
        public List<OptionItem> FoundReports { get; set; } = new List<OptionItem>();
        public List<MatchRow> AllMatches { get; set; } = new List<MatchRow>();

        public IActionResult OnGet()
        {
            // Shared screen for Staff Members and Administrators
            IActionResult? guard = Access.RequireRole(this, Access.RoleStaffMember, Access.RoleAdministrator);
            if (guard != null) return guard;

            LoadDropdowns();
            LoadMatches();
            return Page();
        }

        // Create a new match with initial status 'suggested'
        public IActionResult OnPostCreate()
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleStaffMember, Access.RoleAdministrator);
            if (guard != null) return guard;

            if (SelectedLostId <= 0 || SelectedFoundId <= 0)
            {
                TempData["ErrorMessage"] = "Please select both a lost report and a found report.";
                return RedirectToPage(new { StatusFilter });
            }

            if (MatchDate == default || MatchDate.Date > DateTime.Today)
            {
                TempData["ErrorMessage"] = "Match date must be a valid date and cannot be in the future.";
                return RedirectToPage(new { StatusFilter });
            }

            // Check if this lost/found pair already exists in matches
            int existing = data.Count(
                "SELECT COUNT(*) FROM matches WHERE lost_id = @lid AND found_id = @fid",
                ClaimsData.P("@lid", SelectedLostId),
                ClaimsData.P("@fid", SelectedFoundId));

            if (existing > 0)
            {
                TempData["ErrorMessage"] = "This lost and found pair is already matched.";
                return RedirectToPage(new { StatusFilter });
            }

            string insertSql = @"
                INSERT INTO matches (lost_id, found_id, match_date, match_status)
                VALUES (@lid, @fid, @dt, 'suggested')";

            int inserted = data.Execute(insertSql,
                ClaimsData.P("@lid", SelectedLostId),
                ClaimsData.P("@fid", SelectedFoundId),
                ClaimsData.P("@dt", MatchDate.Date));

            if (data.LastError != "" || inserted == 0)
            {
                TempData["ErrorMessage"] = "Could not create match.";
                return RedirectToPage(new { StatusFilter });
            }

            TempData["SuccessMessage"] = "Match created as suggested.";
            return RedirectToPage(new { StatusFilter });
        }

        // Confirm or reject an existing match
        public IActionResult OnPostUpdateStatus(int lostId, int foundId, string newStatus)
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleStaffMember, Access.RoleAdministrator);
            if (guard != null) return guard;

            if (lostId <= 0 || foundId <= 0)
            {
                TempData["ErrorMessage"] = "Invalid lost or found report ID.";
                return RedirectToPage(new { StatusFilter });
            }

            if (newStatus != "confirmed" && newStatus != "rejected")
            {
                TempData["ErrorMessage"] = "Invalid match status.";
                return RedirectToPage(new { StatusFilter });
            }

            int updated = data.Execute(
                "UPDATE matches SET match_status = @st WHERE lost_id = @lid AND found_id = @fid AND match_status <> @st",
                ClaimsData.P("@st", newStatus),
                ClaimsData.P("@lid", lostId),
                ClaimsData.P("@fid", foundId));

            if (data.LastError != "" || updated == 0)
            {
                TempData["ErrorMessage"] = "Match not found or already has this status.";
                return RedirectToPage(new { StatusFilter });
            }

            // If confirmed, update the lost report status and notify its owner
            if (newStatus == "confirmed")
            {
                data.Execute(
                    "UPDATE lost_report SET report_status = 'matched' WHERE lost_id = @lid AND report_status = 'approved'",
                    ClaimsData.P("@lid", lostId));

                DataTable ownerTable = data.Read(
                    "SELECT user_id, item_name FROM lost_report WHERE lost_id = @lid",
                    ClaimsData.P("@lid", lostId));

                if (ownerTable.Rows.Count > 0)
                {
                    int ownerId = Convert.ToInt32(ownerTable.Rows[0]["user_id"]);
                    string lostName = ownerTable.Rows[0]["item_name"].ToString() ?? "";

                    int nextNotifId = data.Count("SELECT ISNULL(MAX(notification_id), 500) + 1 FROM notification");

                    string notifSql = @"
                        INSERT INTO notification (notification_id, type, message, sent_on, user_id)
                        VALUES (@nid, 'potential_match', @msg, GETDATE(), @uid)";

                    data.Execute(notifSql,
                        ClaimsData.P("@nid", nextNotifId),
                        ClaimsData.P("@msg", $"A match was confirmed for your lost item: {lostName} (FR-{foundId})."),
                        ClaimsData.P("@uid", ownerId));
                }
            }

            TempData["SuccessMessage"] = $"Match updated to {newStatus}.";
            return RedirectToPage(new { StatusFilter });
        }

        private void LoadDropdowns()
        {
            DataTable lostTable = data.Read(
                "SELECT lost_id, item_name FROM lost_report WHERE report_status IN ('approved', 'matched') ORDER BY lost_id DESC");

            for (int i = 0; i < lostTable.Rows.Count; i++)
            {
                DataRow r = lostTable.Rows[i];
                LostReports.Add(new OptionItem
                {
                    Id = Convert.ToInt32(r["lost_id"]),
                    Label = $"LR-{r["lost_id"]} — {r["item_name"]}"
                });
            }

            DataTable foundTable = data.Read(
                "SELECT found_id, item_name FROM found_report WHERE report_status IN ('approved', 'in_storage') ORDER BY found_id DESC");

            for (int i = 0; i < foundTable.Rows.Count; i++)
            {
                DataRow r = foundTable.Rows[i];
                FoundReports.Add(new OptionItem
                {
                    Id = Convert.ToInt32(r["found_id"]),
                    Label = $"FR-{r["found_id"]} — {r["item_name"]}"
                });
            }
        }

        private void LoadMatches()
        {
            string sql = @"
                SELECT m.lost_id, lr.item_name AS lost_item,
                       m.found_id, fr.item_name AS found_item,
                       m.match_date, m.match_status
                FROM matches m
                JOIN lost_report lr ON m.lost_id = lr.lost_id
                JOIN found_report fr ON m.found_id = fr.found_id";

            List<SqlParameter> parameters = new List<SqlParameter>();
            if (StatusFilter == "suggested" || StatusFilter == "confirmed" || StatusFilter == "rejected")
            {
                sql += " WHERE m.match_status = @st";
                parameters.Add(ClaimsData.P("@st", StatusFilter));
            }

            sql += " ORDER BY m.match_date DESC";

            DataTable dt = data.Read(sql, parameters.ToArray());

            for (int i = 0; i < dt.Rows.Count; i++)
            {
                DataRow r = dt.Rows[i];
                AllMatches.Add(new MatchRow
                {
                    LostId = Convert.ToInt32(r["lost_id"]),
                    LostItem = r["lost_item"].ToString() ?? "",
                    FoundId = Convert.ToInt32(r["found_id"]),
                    FoundItem = r["found_item"].ToString() ?? "",
                    MatchDateText = Convert.ToDateTime(r["match_date"]).ToString("dd MMM yyyy"),
                    Status = r["match_status"].ToString() ?? ""
                });
            }
        }

        public class OptionItem
        {
            public int Id { get; set; }
            public string Label { get; set; } = "";
        }

        public class MatchRow
        {
            public int LostId { get; set; }
            public string LostItem { get; set; } = "";
            public int FoundId { get; set; }
            public string FoundItem { get; set; } = "";
            public string MatchDateText { get; set; } = "";
            public string Status { get; set; } = "";
        }
    }
}
