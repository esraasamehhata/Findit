using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Admin
{
    // Screen 26 - Report Review Queue
    public class ReportReviewQueueModel : PageModel
    {
        private readonly string ConString;

        public string tab { get; set; } = "";     // pending, flagged or reviewed
        public string type { get; set; } = "";    // Lost, Found or "" (both)
        public string sort { get; set; } = "";    // newest or oldest
        public List<AdminReport> reports { get; set; } = new List<AdminReport>();
        public string err_msg { get; set; } = "";

        public ReportReviewQueueModel(IConfiguration config)
        {
            ConString = config.GetConnectionString("DefaultConnection")!;   // from appsettings.json
        }

        public IActionResult OnGet(string? tab, string? type, string? sort)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            // any other value goes back to the default
            if (tab != "flagged" && tab != "reviewed") tab = "pending";
            if (sort != "oldest") sort = "newest";
            this.tab = tab;
            this.sort = sort;
            this.type = AdminData.CleanType(type);

            // the tab depends on the last decision of the report
            string tabCondition;
            if (tab == "flagged")
                tabCondition = "q.last_decision = 'flagged'";
            else if (tab == "reviewed")
                tabCondition = "q.last_decision IN ('approved', 'rejected')";
            else
                tabCondition = "q.report_status = 'pending_review' AND (q.last_decision IS NULL OR q.last_decision <> 'flagged')";

            string order = "DESC";
            if (sort == "oldest") order = "ASC";

            string querystring = @"SELECT *
                                   FROM (SELECT r.*,
                                                (SELECT TOP 1 rr.decision
                                                 FROM report_review AS rr
                                                 WHERE (r.type = 'Lost'  AND rr.lost_id  = r.report_id)
                                                    OR (r.type = 'Found' AND rr.found_id = r.report_id)
                                                 ORDER BY rr.review_date DESC, rr.review_id DESC) AS last_decision
                                         FROM (" + AdminData.AllReports + @") AS r) AS q
                                   WHERE " + tabCondition + @"
                                     AND (@type = '' OR q.type = @type)
                                   ORDER BY q.report_date " + order + ", q.report_id " + order;

            SqlConnection con = new SqlConnection(ConString);
            SqlCommand cmd = new SqlCommand(querystring, con);
            cmd.Parameters.AddWithValue("@type", this.type);
            try
            {
                con.Open();
                SqlDataReader reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    AdminReport row = new AdminReport();
                    row.type = reader["type"].ToString()!;
                    row.report_id = (int)reader["report_id"];
                    row.item_name = reader["item_name"].ToString()!;
                    row.report_date = (DateTime)reader["report_date"];
                    row.report_status = reader["report_status"].ToString()!;
                    row.reported_by = reader["reported_by"].ToString()!;
                    reports.Add(row);
                }
            }
            catch (SqlException ex)
            {
                err_msg = ex.Message;
            }
            finally
            {
                con.Close();
            }

            return Page();
        }
    }
}