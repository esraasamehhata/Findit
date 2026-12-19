using System.Data;
using Findit.Data;
using Findit.Helpers;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace Findit.Pages.Claims
{
    // Screen 19 - Verify Claim (Staff Member)
    public class VerifyClaimModel : PageModel
    {
        private readonly ClaimsData data;

        public VerifyClaimModel(DB db)
        {
            data = new ClaimsData(db);
        }

        [BindProperty(SupportsGet = true)]
        public int ClaimId { get; set; }

        [BindProperty]
        public string VerificationResult { get; set; } = "approved";

        [BindProperty]
        public string? Notes { get; set; }

        public bool ClaimFound { get; set; }
        public string ClaimStatus { get; set; } = "";
        public string ClaimDateText { get; set; } = "";
        public string ClaimDetails { get; set; } = "";
        public int ClaimantUserId { get; set; }
        public string ClaimantName { get; set; } = "";
        public string ClaimantEmail { get; set; } = "";
        public string ClaimantPhone { get; set; } = "";

        public int FoundId { get; set; }
        public string FoundItemName { get; set; } = "";
        public string StorageLocation { get; set; } = "Not in storage yet";
        public string? FoundImageUrl { get; set; }

        // Only pending or under_review claims can be verified by staff
        public bool CanVerify => ClaimFound && (ClaimStatus == "pending" || ClaimStatus == "under_review");

        // Count of other open/approved claims on the same found item
        public int OtherActiveClaimsCount { get; set; }

        public List<HistoryRow> History { get; set; } = new List<HistoryRow>();

        public IActionResult OnGet()
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleStaffMember);
            if (guard != null) return guard;

            if (ClaimId <= 0)
            {
                return Page();
            }

            LoadClaimData();
            if (OtherActiveClaimsCount > 0)
            {
                VerificationResult = "escalated";
            }
            return Page();
        }

        // Save the verification record, update the claim status, and notify the claimant
        public IActionResult OnPostSave()
        {
            IActionResult? guard = Access.RequireRole(this, Access.RoleStaffMember);
            if (guard != null) return guard;

            if (ClaimId <= 0)
            {
                TempData["ErrorMessage"] = "Invalid claim ID.";
                return RedirectToPage("/Claims/AssignedClaims");
            }

            string[] validResults = { "approved", "rejected", "escalated", "more_info_needed" };
            if (!validResults.Contains(VerificationResult))
            {
                TempData["ErrorMessage"] = "Invalid verification result.";
                return RedirectToPage(new { claimId = ClaimId });
            }

            if (!string.IsNullOrWhiteSpace(Notes) && Notes.Trim().Length > 500)
            {
                TempData["ErrorMessage"] = "Verification notes cannot exceed 500 characters.";
                return RedirectToPage(new { claimId = ClaimId });
            }

            LoadClaimData();
            if (!ClaimFound) return RedirectToPage("/Claims/AssignedClaims");

            // Block modifying escalated, approved, rejected, or cancelled claims
            if (!CanVerify)
            {
                TempData["ErrorMessage"] = $"This claim cannot be modified because its current status is '{ClaimStatus}'.";
                return RedirectToPage(new { claimId = ClaimId });
            }

            // Block direct approval if another open or approved claim exists on the same found item
            if (VerificationResult == "approved" && OtherActiveClaimsCount > 0)
            {
                TempData["ErrorMessage"] = "Another open or approved claim exists for this found item. Escalate disputed claims to an Administrator instead of approving directly.";
                return RedirectToPage(new { claimId = ClaimId });
            }

            int staffId = Access.GetUserId(HttpContext)!.Value;

            // 1) Update claim status ONLY if it is still pending or under_review (Query 19.4 guarded)
            string newClaimStatus = VerificationResult == "more_info_needed" ? "under_review" : VerificationResult;
            int updatedRows = data.Execute(
                @"UPDATE claim
                  SET claim_status = @st, assigned_staff_id = @sid
                  WHERE claim_id = @cid
                    AND claim_status IN ('pending', 'under_review')",
                ClaimsData.P("@st", newClaimStatus),
                ClaimsData.P("@sid", staffId),
                ClaimsData.P("@cid", ClaimId));

            if (data.LastError != "" || updatedRows == 0)
            {
                TempData["ErrorMessage"] = "Could not save verification result because the claim is no longer open for staff verification.";
                return RedirectToPage(new { claimId = ClaimId });
            }

            // 2) Insert into verification_record
            int nextVerId = data.Count("SELECT ISNULL(MAX(verification_id), 400) + 1 FROM verification_record");

            string insertVerSql = @"
                INSERT INTO verification_record (verification_id, result, notes, claim_id, staff_user_id)
                VALUES (@vid, @res, @notes, @cid, @sid)";

            data.Execute(insertVerSql,
                ClaimsData.P("@vid", nextVerId),
                ClaimsData.P("@res", VerificationResult),
                ClaimsData.P("@notes", string.IsNullOrWhiteSpace(Notes) ? null : Notes.Trim()),
                ClaimsData.P("@cid", ClaimId),
                ClaimsData.P("@sid", staffId));

            if (data.LastError != "")
            {
                TempData["ErrorMessage"] = "Claim updated, but verification record could not be saved.";
                return RedirectToPage(new { claimId = ClaimId });
            }

            // 3) If approved, mark the found report as claimed
            if (VerificationResult == "approved")
            {
                data.Execute(
                    "UPDATE found_report SET report_status = 'claimed' WHERE found_id = @fid AND report_status IN ('approved', 'in_storage')",
                    ClaimsData.P("@fid", FoundId));
            }

            // 4) Insert a notification for the claimant
            int nextNotifId = data.Count("SELECT ISNULL(MAX(notification_id), 500) + 1 FROM notification");
            string notifMsg = $"Update on your claim CL-{ClaimId} ({FoundItemName}): {VerificationResult}.";

            string insertNotifSql = @"
                INSERT INTO notification (notification_id, type, message, sent_on, user_id)
                VALUES (@nid, 'claim_decision', @msg, GETDATE(), @uid)";

            data.Execute(insertNotifSql,
                ClaimsData.P("@nid", nextNotifId),
                ClaimsData.P("@msg", notifMsg),
                ClaimsData.P("@uid", ClaimantUserId));

            TempData["SuccessMessage"] = $"Verification saved ({VerificationResult}).";
            return RedirectToPage(new { claimId = ClaimId });
        }

        private void LoadClaimData()
        {
            // Load claim, claimant, and found item details
            string claimSql = @"
                SELECT cl.claim_id, cl.claim_date, cl.claim_details, cl.claim_status,
                       cl.claimant_user_id, u.name AS claimant_name, u.email, ISNULL(u.phone, '') AS phone,
                       f.found_id, f.item_name,
                       (SELECT TOP 1 image_url FROM found_item_image i WHERE i.found_id = f.found_id ORDER BY i.image_no) AS img,
                       (SELECT TOP 1 l.building + ISNULL(' - ' + l.room, '')
                        FROM storage_record sr
                        JOIN location l ON sr.location_id = l.location_id
                        WHERE sr.found_id = f.found_id
                        ORDER BY sr.stored_on DESC) AS storage_loc
                FROM claim cl
                JOIN users u ON cl.claimant_user_id = u.user_id
                JOIN found_report f ON cl.found_id = f.found_id
                WHERE cl.claim_id = @cid";

            DataTable dt = data.Read(claimSql, ClaimsData.P("@cid", ClaimId));

            if (dt.Rows.Count == 0) return;

            DataRow r = dt.Rows[0];
            ClaimFound = true;
            ClaimStatus = r["claim_status"].ToString() ?? "";
            ClaimDateText = Convert.ToDateTime(r["claim_date"]).ToString("dd MMM yyyy");
            ClaimDetails = r["claim_details"].ToString() ?? "";
            ClaimantUserId = Convert.ToInt32(r["claimant_user_id"]);
            ClaimantName = r["claimant_name"].ToString() ?? "";
            ClaimantEmail = r["email"].ToString() ?? "";
            ClaimantPhone = r["phone"].ToString() ?? "";
            FoundId = Convert.ToInt32(r["found_id"]);
            FoundItemName = r["item_name"].ToString() ?? "";
            FoundImageUrl = r["img"] == DBNull.Value ? null : r["img"].ToString();
            if (r["storage_loc"] != DBNull.Value)
                StorageLocation = r["storage_loc"].ToString() ?? StorageLocation;

            // Check if any other open or approved claim exists on this found item
            OtherActiveClaimsCount = data.Count(
                @"SELECT COUNT(*)
                  FROM claim
                  WHERE found_id = @fid
                    AND claim_id <> @cid
                    AND claim_status IN ('pending', 'under_review', 'escalated', 'approved')",
                ClaimsData.P("@fid", FoundId),
                ClaimsData.P("@cid", ClaimId));

            // Load verification history for this claim
            string historySql = @"
                SELECT v.verification_id, u.name AS staff_name, v.result, ISNULL(v.notes, '') AS notes
                FROM verification_record v
                JOIN users u ON v.staff_user_id = u.user_id
                WHERE v.claim_id = @cid
                ORDER BY v.verification_id DESC";

            DataTable historyTable = data.Read(historySql, ClaimsData.P("@cid", ClaimId));

            for (int i = 0; i < historyTable.Rows.Count; i++)
            {
                DataRow hr = historyTable.Rows[i];
                History.Add(new HistoryRow
                {
                    VerificationId = Convert.ToInt32(hr["verification_id"]),
                    StaffName = hr["staff_name"].ToString() ?? "",
                    Result = hr["result"].ToString() ?? "",
                    Notes = hr["notes"].ToString() ?? ""
                });
            }
        }

        public class HistoryRow
        {
            public int VerificationId { get; set; }
            public string StaffName { get; set; } = "";
            public string Result { get; set; } = "";
            public string Notes { get; set; } = "";
        }
    }
}
