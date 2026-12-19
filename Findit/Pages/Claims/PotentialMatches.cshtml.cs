using System.Data;
using Findit.Data;
using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace Findit.Pages.Claims
{
    // Screen 13 - Potential Matches
    public class PotentialMatchesModel : PageModel
    {
        private readonly ClaimsData data;

        public PotentialMatchesModel(DB db)
        {
            data = new ClaimsData(db);
        }

        [BindProperty(SupportsGet = true)]
        public int LostId { get; set; }

        public bool ReportFound { get; set; }
        public string LostItemName { get; set; } = "";
        public string LostDescription { get; set; } = "";
        public string LostMeta { get; set; } = "";
        public string LostStatus { get; set; } = "";

        public List<MatchItem> MatchesList { get; set; } = new List<MatchItem>();

        public IActionResult OnGet()
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleRegisteredUser);
            if (guard != null) return guard;

            if (LostId <= 0)
            {
                return Page();
            }

            LoadLostReportAndMatches();
            return Page();
        }

        private void LoadLostReportAndMatches()
        {
            int userId = Access.GetUserId(HttpContext)!.Value;

            // Load the signed-in user's lost report
            string lostSql = @"
                SELECT lr.item_name, ISNULL(lr.description, '') AS description, lr.color,
                       lr.date_lost, lr.report_status, c.name AS cat_name, l.building, ISNULL(' (' + l.room + ')', '') AS room
                FROM lost_report lr
                JOIN category c ON lr.category_id = c.category_id
                JOIN location l ON lr.location_id = l.location_id
                WHERE lr.lost_id = @lid AND lr.user_id = @uid";

            DataTable lostTable = data.Read(lostSql,
                ClaimsData.P("@lid", LostId),
                ClaimsData.P("@uid", userId));

            if (lostTable.Rows.Count == 0) return;

            DataRow lostRow = lostTable.Rows[0];
            ReportFound = true;
            LostItemName = lostRow["item_name"].ToString() ?? "";
            LostDescription = lostRow["description"].ToString() ?? "";
            LostStatus = lostRow["report_status"].ToString() ?? "";
            string dateTxt = Convert.ToDateTime(lostRow["date_lost"]).ToString("dd MMM yyyy");
            LostMeta = $"{lostRow["cat_name"]} • {lostRow["building"]}{lostRow["room"]} • Lost on {dateTxt}";

            // Load suggested and confirmed found matches for this lost report
            string matchesSql = @"
                SELECT m.found_id, m.match_status, m.match_date,
                       f.item_name, ISNULL(f.description, '') AS description, f.date_found,
                       c.name AS cat_name, l.building, ISNULL(' (' + l.room + ')', '') AS room,
                       (SELECT TOP 1 image_url FROM found_item_image i WHERE i.found_id = f.found_id ORDER BY i.image_no) AS img
                FROM matches m
                JOIN found_report f ON m.found_id = f.found_id
                JOIN category c ON f.category_id = c.category_id
                JOIN location l ON f.location_id = l.location_id
                WHERE m.lost_id = @lid AND m.match_status IN ('suggested', 'confirmed')
                ORDER BY m.match_date DESC";

            DataTable matchesTable = data.Read(matchesSql, ClaimsData.P("@lid", LostId));

            for (int i = 0; i < matchesTable.Rows.Count; i++)
            {
                DataRow r = matchesTable.Rows[i];
                string dateFound = Convert.ToDateTime(r["date_found"]).ToString("dd MMM yyyy");
                MatchesList.Add(new MatchItem
                {
                    FoundId = Convert.ToInt32(r["found_id"]),
                    ItemName = r["item_name"].ToString() ?? "",
                    Description = r["description"].ToString() ?? "",
                    Meta = $"{r["cat_name"]} • {r["building"]}{r["room"]} • Found on {dateFound}",
                    MatchStatus = r["match_status"].ToString() ?? "",
                    ImageUrl = r["img"] == DBNull.Value ? null : r["img"].ToString()
                });
            }
        }

        public class MatchItem
        {
            public int FoundId { get; set; }
            public string ItemName { get; set; } = "";
            public string Description { get; set; } = "";
            public string Meta { get; set; } = "";
            public string MatchStatus { get; set; } = "";
            public string? ImageUrl { get; set; }
        }
    }
}
