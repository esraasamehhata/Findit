using System.Data;
using Findit.Data;
using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Claims
{
    // Screen 12 - My Reports & Claims
    public class MyReportsModel : PageModel
    {
        private readonly ClaimsData data;

        public MyReportsModel(DB db)
        {
            data = new ClaimsData(db);
        }

        [BindProperty(SupportsGet = true)]
        public string Tab { get; set; } = "lost"; // lost | found | claims

        [BindProperty(SupportsGet = true)]
        public string? Search { get; set; }

        [BindProperty(SupportsGet = true)]
        public string? StatusFilter { get; set; }

        public List<ReportRow> Rows { get; set; } = new List<ReportRow>();
        public List<string> StatusOptions { get; set; } = new List<string>();

        public IActionResult OnGet()
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleRegisteredUser);
            if (guard != null) return guard;

            if (Tab != "found" && Tab != "claims") Tab = "lost";

            SetStatusOptions();
            LoadRows();
            return Page();
        }

        // Cancel a report or claim owned by the signed-in user
        public IActionResult OnPostCancel(string tab, int id)
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleRegisteredUser);
            if (guard != null) return guard;

            if (tab != "lost" && tab != "found" && tab != "claims")
            {
                TempData["ErrorMessage"] = "Invalid report category.";
                return RedirectToPage(new { tab = "lost" });
            }

            if (id <= 0)
            {
                TempData["ErrorMessage"] = "Invalid record ID.";
                return RedirectToPage(new { tab });
            }

            int userId = Access.GetUserId(HttpContext)!.Value;

            string sql;
            if (tab == "found")
            {
                sql = "UPDATE found_report SET report_status = 'cancelled' WHERE found_id = @id AND user_id = @uid AND report_status NOT IN ('returned', 'archived', 'cancelled')";
            }
            else if (tab == "claims")
            {
                sql = "UPDATE claim SET claim_status = 'cancelled' WHERE claim_id = @id AND claimant_user_id = @uid AND claim_status NOT IN ('approved', 'rejected', 'cancelled')";
            }
            else
            {
                sql = "UPDATE lost_report SET report_status = 'cancelled' WHERE lost_id = @id AND user_id = @uid AND report_status NOT IN ('resolved', 'cancelled')";
            }

            int rows = data.Execute(sql,
                ClaimsData.P("@id", id),
                ClaimsData.P("@uid", userId));

            if (data.LastError != "" || rows == 0)
            {
                TempData["ErrorMessage"] = "Record could not be cancelled (not found or already closed).";
                return RedirectToPage(new { tab });
            }

            TempData["SuccessMessage"] = "Record cancelled.";
            return RedirectToPage(new { tab });
        }

        // Update report description or claim details
        public IActionResult OnPostEdit(string tab, int id, string newText)
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleRegisteredUser);
            if (guard != null) return guard;

            if (tab != "lost" && tab != "found" && tab != "claims")
            {
                TempData["ErrorMessage"] = "Invalid report category.";
                return RedirectToPage(new { tab = "lost" });
            }

            if (id <= 0)
            {
                TempData["ErrorMessage"] = "Invalid record ID.";
                return RedirectToPage(new { tab });
            }

            if (string.IsNullOrWhiteSpace(newText))
            {
                TempData["ErrorMessage"] = "Text cannot be empty.";
                return RedirectToPage(new { tab });
            }

            string cleanText = newText.Trim();
            if (cleanText.Length > 500)
            {
                TempData["ErrorMessage"] = "Text cannot exceed 500 characters.";
                return RedirectToPage(new { tab });
            }

            int userId = Access.GetUserId(HttpContext)!.Value;

            string sql;
            if (tab == "found")
            {
                sql = "UPDATE found_report SET description = @txt WHERE found_id = @id AND user_id = @uid AND report_status NOT IN ('returned', 'archived', 'cancelled')";
            }
            else if (tab == "claims")
            {
                sql = "UPDATE claim SET claim_details = @txt WHERE claim_id = @id AND claimant_user_id = @uid AND claim_status NOT IN ('approved', 'rejected', 'cancelled')";
            }
            else
            {
                sql = "UPDATE lost_report SET description = @txt WHERE lost_id = @id AND user_id = @uid AND report_status NOT IN ('resolved', 'cancelled')";
            }

            int rows = data.Execute(sql,
                ClaimsData.P("@txt", cleanText),
                ClaimsData.P("@id", id),
                ClaimsData.P("@uid", userId));

            if (data.LastError != "" || rows == 0)
            {
                TempData["ErrorMessage"] = "Changes could not be saved (record not found or cannot be edited).";
                return RedirectToPage(new { tab });
            }

            TempData["SuccessMessage"] = "Changes saved.";
            return RedirectToPage(new { tab });
        }

        private void SetStatusOptions()
        {
            if (Tab == "found")
            {
                StatusOptions = new List<string> { "pending_review", "approved", "in_storage", "claimed", "returned", "rejected", "archived", "cancelled" };
            }
            else if (Tab == "claims")
            {
                StatusOptions = new List<string> { "pending", "under_review", "escalated", "approved", "rejected", "cancelled" };
            }
            else
            {
                StatusOptions = new List<string> { "pending_review", "approved", "matched", "resolved", "rejected", "cancelled" };
            }
        }

        private void LoadRows()
        {
            int userId = Access.GetUserId(HttpContext)!.Value;

            string sql;
            if (Tab == "found")
            {
                sql = @"
                    SELECT f.found_id AS id, f.item_name, c.name AS category_name,
                           l.building + ISNULL(' - ' + l.room, '') AS location_name,
                           f.date_found AS item_date, f.report_status AS status,
                           ISNULL(f.description, '') AS details, f.found_id AS found_ref
                    FROM found_report f
                    JOIN category c ON f.category_id = c.category_id
                    JOIN location l ON f.location_id = l.location_id
                    WHERE f.user_id = @uid";
                if (!string.IsNullOrWhiteSpace(Search))
                    sql += " AND (f.item_name LIKE @q OR CAST(f.found_id AS VARCHAR) LIKE @q)";
                if (!string.IsNullOrWhiteSpace(StatusFilter))
                    sql += " AND f.report_status = @st";
                sql += " ORDER BY f.date_found DESC";
            }
            else if (Tab == "claims")
            {
                sql = @"
                    SELECT cl.claim_id AS id, f.item_name, c.name AS category_name,
                           l.building + ISNULL(' - ' + l.room, '') AS location_name,
                           cl.claim_date AS item_date, cl.claim_status AS status,
                           cl.claim_details AS details, cl.found_id AS found_ref,
                           ir.scheduled_collection_date, ir.collection_location, ir.return_date
                    FROM claim cl
                    JOIN found_report f ON cl.found_id = f.found_id
                    JOIN category c ON f.category_id = c.category_id
                    JOIN location l ON f.location_id = l.location_id
                    LEFT JOIN item_return ir ON cl.claim_id = ir.claim_id
                    WHERE cl.claimant_user_id = @uid";
                if (!string.IsNullOrWhiteSpace(Search))
                    sql += " AND (f.item_name LIKE @q OR CAST(cl.claim_id AS VARCHAR) LIKE @q)";
                if (!string.IsNullOrWhiteSpace(StatusFilter))
                    sql += " AND cl.claim_status = @st";
                sql += " ORDER BY cl.claim_date DESC";
            }
            else
            {
                sql = @"
                    SELECT lr.lost_id AS id, lr.item_name, c.name AS category_name,
                           l.building + ISNULL(' - ' + l.room, '') AS location_name,
                           lr.date_lost AS item_date, lr.report_status AS status,
                           ISNULL(lr.description, '') AS details, 0 AS found_ref,
                           ir.scheduled_collection_date, ir.collection_location, ir.return_date
                    FROM lost_report lr
                    JOIN category c ON lr.category_id = c.category_id
                    JOIN location l ON lr.location_id = l.location_id
                    LEFT JOIN item_return ir ON ir.return_id =
                         (SELECT MAX(r.return_id)
                          FROM item_return r
                          JOIN claim cl ON r.claim_id = cl.claim_id
                          JOIN matches m ON m.found_id = cl.found_id
                          WHERE m.lost_id = lr.lost_id
                            AND m.match_status <> 'rejected'
                            AND cl.claim_status = 'approved'
                            AND cl.claimant_user_id = lr.user_id)
                    WHERE lr.user_id = @uid";
                if (!string.IsNullOrWhiteSpace(Search))
                    sql += " AND (lr.item_name LIKE @q OR CAST(lr.lost_id AS VARCHAR) LIKE @q)";
                if (!string.IsNullOrWhiteSpace(StatusFilter))
                    sql += " AND lr.report_status = @st";
                sql += " ORDER BY lr.date_lost DESC";
            }

            List<SqlParameter> parameters = new List<SqlParameter>();
            parameters.Add(ClaimsData.P("@uid", userId));
            if (!string.IsNullOrWhiteSpace(Search))
                parameters.Add(ClaimsData.P("@q", "%" + Search.Trim() + "%"));
            if (!string.IsNullOrWhiteSpace(StatusFilter))
                parameters.Add(ClaimsData.P("@st", StatusFilter));

            DataTable dt = data.Read(sql, parameters.ToArray());

            for (int i = 0; i < dt.Rows.Count; i++)
            {
                DataRow row = dt.Rows[i];
                string st = row["status"].ToString() ?? "";
                bool canModify = st != "resolved" && st != "returned" && st != "cancelled" && st != "archived" && st != "approved" && st != "rejected";
                if (Tab != "claims" && (st == "approved" || st == "matched" || st == "in_storage"))
                    canModify = true;

                // when and where to collect the item (lost reports and claims)
                string collectionInfo = "";
                if (Tab != "found")
                {
                    if (row["return_date"] != DBNull.Value)
                    {
                        collectionInfo = "Returned on " + Convert.ToDateTime(row["return_date"]).ToString("dd MMM yyyy, HH:mm");
                    }
                    else if (row["scheduled_collection_date"] != DBNull.Value)
                    {
                        string schedDate = Convert.ToDateTime(row["scheduled_collection_date"]).ToString("dd MMM yyyy, HH:mm");
                        string schedLoc = row["collection_location"] == DBNull.Value ? "" : row["collection_location"].ToString() ?? "";
                        collectionInfo = string.IsNullOrWhiteSpace(schedLoc) ? schedDate : $"{schedDate} — {schedLoc}";
                    }
                    else if ((Tab == "claims" && st == "approved") || (Tab == "lost" && st == "matched"))
                    {
                        collectionInfo = "Not scheduled yet";
                    }
                    else
                    {
                        collectionInfo = "—";
                    }
                }

                Rows.Add(new ReportRow
                {
                    Id = Convert.ToInt32(row["id"]),
                    ItemName = row["item_name"].ToString() ?? "",
                    Category = row["category_name"].ToString() ?? "",
                    Location = row["location_name"].ToString() ?? "",
                    DateText = Convert.ToDateTime(row["item_date"]).ToString("dd MMM yyyy"),
                    Status = st,
                    Details = row["details"].ToString() ?? "",
                    FoundRefId = Convert.ToInt32(row["found_ref"]),
                    CanModify = canModify,
                    CollectionInfo = collectionInfo
                });
            }
        }

        public class ReportRow
        {
            public int Id { get; set; }
            public string ItemName { get; set; } = "";
            public string Category { get; set; } = "";
            public string Location { get; set; } = "";
            public string DateText { get; set; } = "";
            public string Status { get; set; } = "";
            public string Details { get; set; } = "";
            public int FoundRefId { get; set; }
            public bool CanModify { get; set; }
            public string CollectionInfo { get; set; } = "";
        }
    }
}
