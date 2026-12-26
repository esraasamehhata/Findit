using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Admin
{
    // One month of the bar chart
    public class MonthCount
    {
        public int y { get; set; }
        public int m { get; set; }
        public int lost { get; set; }
        public int found { get; set; }
    }

    // One row of the "By category" table
    public class CategoryCount
    {
        public string category { get; set; } = "";
        public int lost { get; set; }
        public int found { get; set; }
        public int returned { get; set; }
    }

    // Screen 32 - Statistics
    public class StatisticsModel : PageModel
    {
        private readonly string ConString;

        public string period { get; set; } = "";     // semester, year or all
        public int lostTotal { get; set; }
        public int foundTotal { get; set; }
        public int returnsTotal { get; set; }
        public int unresolvedTotal { get; set; }
        public List<MonthCount> perMonth { get; set; } = new List<MonthCount>();
        public List<CategoryCount> byCategory { get; set; } = new List<CategoryCount>();
        public int maxMonth { get; set; } = 1;       // biggest month, 1 so we never divide by 0
        public string err_msg { get; set; } = "";

        public StatisticsModel(IConfiguration config)
        {
            ConString = config.GetConnectionString("DefaultConnection")!;   // from appsettings.json
        }

        public IActionResult OnGet(string? period)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            if (period != "all" && period != "year") period = "semester";
            this.period = period;
            DateTime from = StartDate(period);

            string lostQuery = "SELECT COUNT(*) FROM lost_report WHERE date_lost >= @from";
            string foundQuery = "SELECT COUNT(*) FROM found_report WHERE date_found >= @from";
            string returnsQuery = "SELECT COUNT(*) FROM item_return WHERE return_date IS NOT NULL AND return_date >= @from";
            string unresolvedQuery = @"SELECT (SELECT COUNT(*) FROM lost_report
                                               WHERE report_status IN ('pending_review', 'approved', 'matched') AND date_lost >= @from)
                                            + (SELECT COUNT(*) FROM found_report
                                               WHERE report_status IN ('pending_review', 'approved', 'in_storage', 'claimed') AND date_found >= @from)";

            string monthQuery = @"SELECT YEAR(d) AS y, MONTH(d) AS m, SUM(is_lost) AS lost, SUM(is_found) AS found
                                  FROM (SELECT date_lost AS d, 1 AS is_lost, 0 AS is_found FROM lost_report WHERE date_lost >= @from
                                        UNION ALL
                                        SELECT date_found, 0, 1 FROM found_report WHERE date_found >= @from) AS x
                                  GROUP BY YEAR(d), MONTH(d)
                                  ORDER BY y, m";

            string categoryQuery = @"SELECT c.name AS category,
                                        (SELECT COUNT(*) FROM lost_report l
                                         WHERE l.category_id = c.category_id AND l.date_lost >= @from) AS lost,
                                        (SELECT COUNT(*) FROM found_report f
                                         WHERE f.category_id = c.category_id AND f.date_found >= @from) AS found,
                                        (SELECT COUNT(*) FROM item_return r
                                         JOIN claim cl ON cl.claim_id = r.claim_id
                                         JOIN found_report f ON f.found_id = cl.found_id
                                         WHERE f.category_id = c.category_id
                                           AND r.return_date IS NOT NULL AND r.return_date >= @from) AS returned
                                     FROM category c
                                     ORDER BY c.name";

            SqlConnection con = new SqlConnection(ConString);
            try
            {
                con.Open();

                // the 4 numbers -> ExecuteScalar
                SqlCommand cmd = new SqlCommand(lostQuery, con);
                cmd.Parameters.AddWithValue("@from", from);
                lostTotal = (int)cmd.ExecuteScalar();

                cmd = new SqlCommand(foundQuery, con);
                cmd.Parameters.AddWithValue("@from", from);
                foundTotal = (int)cmd.ExecuteScalar();

                cmd = new SqlCommand(returnsQuery, con);
                cmd.Parameters.AddWithValue("@from", from);
                returnsTotal = (int)cmd.ExecuteScalar();

                cmd = new SqlCommand(unresolvedQuery, con);
                cmd.Parameters.AddWithValue("@from", from);
                unresolvedTotal = (int)cmd.ExecuteScalar();

                // reports per month -> ExecuteReader
                cmd = new SqlCommand(monthQuery, con);
                cmd.Parameters.AddWithValue("@from", from);
                SqlDataReader reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    MonthCount row = new MonthCount();
                    row.y = (int)reader["y"];
                    row.m = (int)reader["m"];
                    row.lost = (int)reader["lost"];
                    row.found = (int)reader["found"];
                    perMonth.Add(row);

                    if (row.lost > maxMonth) maxMonth = row.lost;
                    if (row.found > maxMonth) maxMonth = row.found;
                }
                reader.Close();   // close it before the next query

                // by category -> ExecuteReader
                cmd = new SqlCommand(categoryQuery, con);
                cmd.Parameters.AddWithValue("@from", from);
                reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    CategoryCount row = new CategoryCount();
                    row.category = reader["category"].ToString()!;
                    row.lost = (int)reader["lost"];
                    row.found = (int)reader["found"];
                    row.returned = (int)reader["returned"];
                    byCategory.Add(row);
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

        // First day of the period (assumption: semesters start in September and February)
        private DateTime StartDate(string period)
        {
            DateTime today = DateTime.Now;
            if (period == "all") return new DateTime(1900, 1, 1);
            if (period == "year") return new DateTime(today.Year, 1, 1);

            if (today.Month >= 9) return new DateTime(today.Year, 9, 1);
            if (today.Month >= 2) return new DateTime(today.Year, 2, 1);
            return new DateTime(today.Year - 1, 9, 1);   // January is still the fall semester
        }
    }
}