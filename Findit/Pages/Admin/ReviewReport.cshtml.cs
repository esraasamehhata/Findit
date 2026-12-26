using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Admin
{
    // Screen 27 - Review Report
    public class ReviewReportModel : PageModel
    {
        private readonly string ConString;

        public string type { get; set; } = "";
        public int id { get; set; }
        public bool duplicates { get; set; }
        public string decision { get; set; } = "approved";
        public string? notes { get; set; }              // optional

        public AdminReport? report { get; set; }      // null = report not found
        public List<string> images { get; set; } = new List<string>();
        public List<AdminReview> history { get; set; } = new List<AdminReview>();
        public List<AdminReport> possibleDuplicates { get; set; } = new List<AdminReport>();
        public string err_msg { get; set; } = "";

        public ReviewReportModel(IConfiguration config)
        {
            ConString = config.GetConnectionString("DefaultConnection")!;   // from appsettings.json
        }

        // Open the page: /Admin/ReviewReport?type=Lost&id=3
        public IActionResult OnGet(string? type, int id, bool duplicates)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            this.type = AdminData.CleanType(type);
            this.id = id;
            this.duplicates = duplicates;

            LoadReport();
            return Page();
        }

        // Submit Decision: type and id come from asp-route, decision and notes from the form
        public IActionResult OnPost(string? type, int id, string? decision, string? notes)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            this.type = AdminData.CleanType(type);
            this.id = id;
            this.decision = decision ?? "";
            this.notes = (notes ?? "").Replace("\r\n", "\n").Trim();   // a new line counts as 1 character

            LoadReport();
            if (report == null) return Page();

            // validation
            if (this.decision != "approved" && this.decision != "rejected" && this.decision != "flagged")
            {
                err_msg = "Choose Approve, Reject or Flag.";
                return Page();
            }
            if (this.notes.Length > 500)
            {
                err_msg = "Notes can not be more than 500 characters.";
                return Page();
            }

            int adminId = Access.GetUserId(HttpContext)!.Value;

            // the review is saved for a lost report OR a found report
            string idColumn = "lost_id";
            string table = "lost_report";
            if (this.type == "Found")
            {
                idColumn = "found_id";
                table = "found_report";
            }

            string insertQuery = "INSERT INTO report_review (review_id, decision, review_date, notes, admin_user_id, " + idColumn + @")
                                  SELECT ISNULL(MAX(review_id), 0) + 1, @decision, @date, @notes, @admin, @id
                                  FROM report_review";

            // only reports that are still in the review stage can change
            string updateQuery = "UPDATE " + table + @" SET report_status = @decision
                                  WHERE " + idColumn + @" = @id
                                    AND report_status IN ('pending_review', 'approved', 'rejected')";

            // tell the user who made the report about the decision
            string notifyQuery = @"INSERT INTO notification (notification_id, type, message, sent_on, user_id)
                                   SELECT (SELECT ISNULL(MAX(notification_id), 0) + 1 FROM notification),
                                          'report_review', @message, @date, user_id
                                   FROM " + table + " WHERE " + idColumn + " = @id";

            string message = "Your " + this.type.ToLower() + " report \"" + report.item_name + "\" was " + this.decision;
            if (this.notes != "")
                message = message + ": " + this.notes;
            else
                message = message + ".";
            if (message.Length > 500)
                message = message.Substring(0, 500);   // notification.message is NVARCHAR(500)

            SqlConnection con = new SqlConnection(ConString);
            try
            {
                con.Open();

                // the review, the new status and the notification are saved together, or not at all
                SqlTransaction tr = con.BeginTransaction();

                SqlCommand cmd = new SqlCommand(insertQuery, con, tr);
                cmd.Parameters.AddWithValue("@decision", this.decision);
                cmd.Parameters.AddWithValue("@date", DateTime.Now);
                cmd.Parameters.AddWithValue("@admin", adminId);
                cmd.Parameters.AddWithValue("@id", id);
                if (this.notes == "")
                    cmd.Parameters.AddWithValue("@notes", DBNull.Value);
                else
                    cmd.Parameters.AddWithValue("@notes", this.notes);
                cmd.ExecuteNonQuery();

                // flagged = the report keeps its status
                if (this.decision != "flagged")
                {
                    cmd = new SqlCommand(updateQuery, con, tr);
                    cmd.Parameters.AddWithValue("@decision", this.decision);
                    cmd.Parameters.AddWithValue("@id", id);
                    int rows = cmd.ExecuteNonQuery();

                    if (rows == 0)
                    {
                        tr.Rollback();   // cancel the INSERT too
                        err_msg = "The review was not saved: this report already passed the review stage, so it can not be approved or rejected.";
                        return Page();
                    }
                }

                cmd = new SqlCommand(notifyQuery, con, tr);
                cmd.Parameters.AddWithValue("@message", message);
                cmd.Parameters.AddWithValue("@date", DateTime.Now);
                cmd.Parameters.AddWithValue("@id", id);
                cmd.ExecuteNonQuery();

                tr.Commit();
            }
            catch (SqlException ex)
            {
                // closing the connection before Commit cancels every query
                err_msg = "The review was not saved: " + ex.Message;
                return Page();
            }
            finally
            {
                con.Close();
            }

            return RedirectToPage("/Admin/ReportReviewQueue");
        }

        // Fills report, images, history and possibleDuplicates
        private void LoadReport()
        {
            if (type == "")
            {
                err_msg = "Report type is missing (use ?type=Lost or ?type=Found).";
                return;
            }
            if (id <= 0)
            {
                err_msg = "Report ID is not valid.";
                return;
            }

            // same queries for both types, only the table and the columns change
            string table = "lost_report";
            string idColumn = "lost_id";
            string dateColumn = "date_lost";
            if (type == "Found")
            {
                table = "found_report";
                idColumn = "found_id";
                dateColumn = "date_found";
            }

            string reportQuery = "SELECT r." + idColumn + " AS report_id, r.item_name, r.description, r.color, r." + dateColumn + @" AS report_date,
                                         r.report_status, r.category_id, c.name AS category, u.name AS reported_by,
                                         loc.building + ISNULL(' / ' + loc.floor, '') + ISNULL(' / ' + loc.room, '') AS location
                                  FROM " + table + @" r
                                  JOIN category c   ON c.category_id = r.category_id
                                  JOIN location loc ON loc.location_id = r.location_id
                                  JOIN users u      ON u.user_id = r.user_id
                                  WHERE r." + idColumn + " = @id";

            string imagesQuery = "SELECT image_url FROM found_item_image WHERE found_id = @id ORDER BY image_no";

            string historyQuery = @"SELECT rr.review_id, u.name AS admin_name, rr.decision, rr.review_date, rr.notes
                                    FROM report_review rr
                                    JOIN users u ON u.user_id = rr.admin_user_id
                                    WHERE rr." + idColumn + @" = @id
                                    ORDER BY rr.review_date DESC";

            // same type, same category and a similar name (one name contains the other)
            string duplicatesQuery = "SELECT r." + idColumn + " AS report_id, r.item_name, r." + dateColumn + @" AS report_date,
                                             r.report_status, u.name AS reported_by
                                      FROM " + table + @" r
                                      JOIN users u ON u.user_id = r.user_id
                                      WHERE r.category_id = @catId
                                        AND r." + idColumn + @" <> @id
                                        AND (r.item_name LIKE '%' + @keyword + '%' OR @keyword LIKE '%' + r.item_name + '%')
                                      ORDER BY r." + dateColumn + " DESC";

            SqlConnection con = new SqlConnection(ConString);
            try
            {
                con.Open();

                // 1. the report
                SqlCommand cmd = new SqlCommand(reportQuery, con);
                cmd.Parameters.AddWithValue("@id", id);
                SqlDataReader reader = cmd.ExecuteReader();
                if (reader.Read())
                {
                    report = new AdminReport();
                    report.type = type;
                    report.report_id = (int)reader["report_id"];
                    report.item_name = reader["item_name"].ToString()!;
                    report.description = reader["description"].ToString()!;
                    report.color = reader["color"].ToString()!;
                    report.report_date = (DateTime)reader["report_date"];
                    report.report_status = reader["report_status"].ToString()!;
                    report.category_id = (int)reader["category_id"];
                    report.category = reader["category"].ToString()!;
                    report.location = reader["location"].ToString()!;
                    report.reported_by = reader["reported_by"].ToString()!;
                }
                reader.Close();   // close it before the next query

                if (report == null)
                {
                    err_msg = "Report not found.";
                    return;
                }

                // 2. the images (found reports only)
                if (type == "Found")
                {
                    cmd = new SqlCommand(imagesQuery, con);
                    cmd.Parameters.AddWithValue("@id", id);
                    reader = cmd.ExecuteReader();
                    while (reader.Read())
                    {
                        images.Add(reader["image_url"].ToString()!);
                    }
                    reader.Close();
                }

                // 3. the old reviews
                cmd = new SqlCommand(historyQuery, con);
                cmd.Parameters.AddWithValue("@id", id);
                reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    AdminReview row = new AdminReview();
                    row.review_id = (int)reader["review_id"];
                    row.admin_name = reader["admin_name"].ToString()!;
                    row.decision = reader["decision"].ToString()!;
                    row.review_date = (DateTime)reader["review_date"];
                    row.notes = reader["notes"].ToString()!;
                    history.Add(row);
                }
                reader.Close();

                // 4. "View potential duplicates"
                if (duplicates)
                {
                    cmd = new SqlCommand(duplicatesQuery, con);
                    cmd.Parameters.AddWithValue("@catId", report.category_id);
                    cmd.Parameters.AddWithValue("@id", id);
                    cmd.Parameters.AddWithValue("@keyword", report.item_name);
                    reader = cmd.ExecuteReader();
                    while (reader.Read())
                    {
                        AdminReport row = new AdminReport();
                        row.report_id = (int)reader["report_id"];
                        row.item_name = reader["item_name"].ToString()!;
                        row.report_date = (DateTime)reader["report_date"];
                        row.report_status = reader["report_status"].ToString()!;
                        row.reported_by = reader["reported_by"].ToString()!;
                        possibleDuplicates.Add(row);
                    }
                    reader.Close();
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
        }
    }
}