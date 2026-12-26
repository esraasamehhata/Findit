using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Admin
{
    // Screen 23 - Admin Home
    public class AdminHomeModel : PageModel
    {
        private readonly string ConString;

        public int pendingCount { get; set; }
        public int lostCount { get; set; }
        public int foundCount { get; set; }
        public List<AdminReport> latest { get; set; } = new List<AdminReport>();
        public string err_msg { get; set; } = "";

        public AdminHomeModel(IConfiguration config)
        {
            ConString = config.GetConnectionString("DefaultConnection")!;   // from appsettings.json
        }

        public IActionResult OnGet()
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            string pendingQuery = @"SELECT (SELECT COUNT(*) FROM lost_report  WHERE report_status = 'pending_review')
                                         + (SELECT COUNT(*) FROM found_report WHERE report_status = 'pending_review')";
            string lostQuery = "SELECT COUNT(*) FROM lost_report";
            string foundQuery = "SELECT COUNT(*) FROM found_report";
            string latestQuery = "SELECT TOP 8 * FROM (" + AdminData.AllReports + @") AS r
                                  ORDER BY r.report_date DESC, r.report_id DESC";

            SqlConnection con = new SqlConnection(ConString);
            try
            {
                con.Open();

                // single values -> ExecuteScalar
                SqlCommand cmd = new SqlCommand(pendingQuery, con);
                pendingCount = (int)cmd.ExecuteScalar();

                cmd = new SqlCommand(lostQuery, con);
                lostCount = (int)cmd.ExecuteScalar();

                cmd = new SqlCommand(foundQuery, con);
                foundCount = (int)cmd.ExecuteScalar();

                // table of data -> ExecuteReader
                cmd = new SqlCommand(latestQuery, con);
                SqlDataReader reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    AdminReport row = new AdminReport();
                    row.type = reader["type"].ToString()!;
                    row.report_id = (int)reader["report_id"];
                    row.item_name = reader["item_name"].ToString()!;
                    row.category = reader["category"].ToString()!;
                    row.location = reader["location"].ToString()!;
                    row.report_date = (DateTime)reader["report_date"];
                    row.report_status = reader["report_status"].ToString()!;
                    row.reported_by = reader["reported_by"].ToString()!;
                    row.image_url = reader["image_url"].ToString()!;
                    latest.Add(row);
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