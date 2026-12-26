using System.Data;
using Microsoft.Data.SqlClient;
using Findit.Data;

namespace Findit.Pages.Claims
{
    // Helper class for the Claims & Matches pages.
    // Reuses the shared DB connection (db.con) with parameterized queries.
    public class ClaimsData
    {
        private readonly DB db;
        public string LastError { get; set; } = "";

        public ClaimsData(DB db)
        {
            this.db = db;
        }

        // Read rows into a DataTable
        public DataTable Read(string query, params SqlParameter[] parameters)
        {
            DataTable dt = new DataTable();
            try
            {
                db.con.Open();
                SqlCommand cmd = new SqlCommand(query, db.con);
                cmd.Parameters.AddRange(parameters);
                dt.Load(cmd.ExecuteReader());
            }
            catch (SqlException ex)
            {
                LastError = ex.Message;
            }
            finally
            {
                db.con.Close();
            }
            return dt;
        }

        // ExecuteScalar returning an integer (COUNT, MAX + 1, etc.)
        public int Count(string query, params SqlParameter[] parameters)
        {
            int result = 0;
            try
            {
                db.con.Open();
                SqlCommand cmd = new SqlCommand(query, db.con);
                cmd.Parameters.AddRange(parameters);
                object? val = cmd.ExecuteScalar();
                if (val != null && val != DBNull.Value)
                {
                    result = Convert.ToInt32(val);
                }
            }
            catch (SqlException ex)
            {
                LastError = ex.Message;
            }
            finally
            {
                db.con.Close();
            }
            return result;
        }

        // ExecuteScalar returning a nullable object (e.g., looking up a single value)
        public object? Scalar(string query, params SqlParameter[] parameters)
        {
            object? val = null;
            try
            {
                db.con.Open();
                SqlCommand cmd = new SqlCommand(query, db.con);
                cmd.Parameters.AddRange(parameters);
                val = cmd.ExecuteScalar();
            }
            catch (SqlException ex)
            {
                LastError = ex.Message;
            }
            finally
            {
                db.con.Close();
            }
            return val;
        }

        // ExecuteNonQuery for INSERT / UPDATE / DELETE
        public int Execute(string query, params SqlParameter[] parameters)
        {
            int rows = 0;
            LastError = "";
            try
            {
                db.con.Open();
                SqlCommand cmd = new SqlCommand(query, db.con);
                cmd.Parameters.AddRange(parameters);
                rows = cmd.ExecuteNonQuery();
            }
            catch (SqlException ex)
            {
                LastError = ex.Message;
            }
            finally
            {
                db.con.Close();
            }
            return rows;
        }

        // Save a verification result (queries 19.3 - 19.7) in one transaction:
        // the claim status, the verification record, the found report and the
        // notification are all saved together, or not at all.
        public bool SaveVerification(int claimId, int foundId, int claimantId, int staffId,
                                     string result, string? notes, string message)
        {
            LastError = "";
            string newStatus = result == "more_info_needed" ? "under_review" : result;

            try
            {
                db.con.Open();
                SqlTransaction tr = db.con.BeginTransaction();

                // an item with another active claim can not be approved directly
                if (result == "approved")
                {
                    SqlCommand check = new SqlCommand(
                        @"SELECT COUNT(*) FROM claim WITH (UPDLOCK, HOLDLOCK)
                          WHERE found_id = @fid AND claim_id <> @cid
                            AND claim_status IN ('pending', 'under_review', 'escalated', 'approved')", db.con, tr);
                    check.Parameters.AddWithValue("@fid", foundId);
                    check.Parameters.AddWithValue("@cid", claimId);
                    if ((int)check.ExecuteScalar() > 0)
                    {
                        tr.Rollback();
                        LastError = "Another open or approved claim exists for this found item. Escalate disputed claims to an Administrator instead of approving directly.";
                        return false;
                    }
                }

                // only open claims can be verified
                SqlCommand cmd = new SqlCommand(
                    @"UPDATE claim SET claim_status = @st, assigned_staff_id = @sid
                      WHERE claim_id = @cid AND claim_status IN ('pending', 'under_review')", db.con, tr);
                cmd.Parameters.AddWithValue("@st", newStatus);
                cmd.Parameters.AddWithValue("@sid", staffId);
                cmd.Parameters.AddWithValue("@cid", claimId);
                if (cmd.ExecuteNonQuery() == 0)
                {
                    tr.Rollback();
                    LastError = "Could not save verification result because the claim is no longer open for staff verification.";
                    return false;
                }

                cmd = new SqlCommand(
                    @"INSERT INTO verification_record (verification_id, result, notes, claim_id, staff_user_id)
                      SELECT ISNULL(MAX(verification_id), 0) + 1, @res, @notes, @cid, @sid
                      FROM verification_record", db.con, tr);
                cmd.Parameters.AddWithValue("@res", result);
                cmd.Parameters.Add(P("@notes", string.IsNullOrWhiteSpace(notes) ? null : notes.Trim()));
                cmd.Parameters.AddWithValue("@cid", claimId);
                cmd.Parameters.AddWithValue("@sid", staffId);
                cmd.ExecuteNonQuery();

                // an approved claim sets its found report to claimed
                if (result == "approved")
                {
                    cmd = new SqlCommand(
                        @"UPDATE found_report SET report_status = 'claimed'
                          WHERE found_id = @fid AND report_status IN ('approved', 'in_storage')", db.con, tr);
                    cmd.Parameters.AddWithValue("@fid", foundId);
                    if (cmd.ExecuteNonQuery() == 0)
                    {
                        tr.Rollback();
                        LastError = "This claim cannot be approved because the found item is no longer available.";
                        return false;
                    }
                }

                cmd = new SqlCommand(
                    @"INSERT INTO notification (notification_id, type, message, sent_on, user_id)
                      SELECT ISNULL(MAX(notification_id), 0) + 1, 'claim_decision', @msg, GETDATE(), @uid
                      FROM notification", db.con, tr);
                cmd.Parameters.AddWithValue("@msg", message);
                cmd.Parameters.AddWithValue("@uid", claimantId);
                cmd.ExecuteNonQuery();

                tr.Commit();
                return true;
            }
            catch (SqlException ex)
            {
                // closing the connection before Commit cancels every query
                LastError = "The verification was not saved: " + ex.Message;
                return false;
            }
            finally
            {
                db.con.Close();
            }
        }

        // Build a SqlParameter safely (converts null to DBNull.Value)
        public static SqlParameter P(string name, object? value)
        {
            return new SqlParameter(name, value ?? DBNull.Value);
        }
    }
}
