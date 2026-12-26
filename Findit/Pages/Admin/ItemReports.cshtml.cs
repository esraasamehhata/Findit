using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Admin
{
    // Screen 25 - Item Reports (every lost and found report)
    public class ItemReportsModel : PageModel
    {
        private readonly string ConString;

        public string search { get; set; } = "";
        public string type { get; set; } = "";
        public List<AdminReport> reports { get; set; } = new List<AdminReport>();
        public string err_msg { get; set; } = "";

        public ItemReportsModel(IConfiguration config)
        {
            ConString = config.GetConnectionString("DefaultConnection")!;   // from appsettings.json
        }

        // search and type come from the form (name="search", name="type")
        public IActionResult OnGet(string? search, string? type)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            this.type = AdminData.CleanType(type);
            this.search = (search ?? "").Trim();
            if (this.search.Length > 100) this.search = this.search.Substring(0, 100);

            // empty type or search = no filter
            string querystring = "SELECT * FROM (" + AdminData.AllReports + @") AS r
                                  WHERE (@type = '' OR r.type = @type)
                                    AND (@search = '' OR r.item_name LIKE '%' + @search + '%'
                                                      OR r.category  LIKE '%' + @search + '%'
                                                      OR r.location  LIKE '%' + @search + '%')
                                  ORDER BY r.report_date DESC, r.report_id DESC";

            SqlConnection con = new SqlConnection(ConString);
            SqlCommand cmd = new SqlCommand(querystring, con);
            cmd.Parameters.AddWithValue("@type", this.type);
            cmd.Parameters.AddWithValue("@search", this.search);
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
                    row.category = reader["category"].ToString()!;
                    row.location = reader["location"].ToString()!;
                    row.report_date = (DateTime)reader["report_date"];
                    row.report_status = reader["report_status"].ToString()!;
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