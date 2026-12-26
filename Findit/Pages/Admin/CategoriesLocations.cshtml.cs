using Findit.Helpers;
using Findit.Pages.User;                       // CategoryRow, LocationRow, ReportHelpers (Student B's helper file)
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Data.SqlClient;

namespace Findit.Pages.Admin
{
    public class CategoriesLocationsModel : PageModel
    {
        private readonly IConfiguration _config;

        public CategoriesLocationsModel(IConfiguration config)
        {
            _config = config;
        }

        public List<CategoryRow> Categories { get; set; } = new();
        public List<LocationRow> Locations { get; set; } = new();

        public IActionResult OnGet()
        {
            // administrators only
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            using var conn = ReportHelpers.Connect(_config);
            Categories = ReportHelpers.LoadCategories(conn);
            Locations = ReportHelpers.LoadLocations(conn);
            return Page();
        }

        // =============== CATEGORIES ===============
        // The form field names (name, id, ...) must match the parameter names below.

        public IActionResult OnPostAddCategory(string? name)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            string? error = CheckCategoryName(name);
            if (error != null) return Fail(error);

            using var conn = ReportHelpers.Connect(_config);
            if (CategoryNameExists(conn, name!.Trim(), 0)) return Fail("A category with this name already exists.");

            using var tx = conn.BeginTransaction();
            int newId = ReportHelpers.NextId(conn, tx, "category", "category_id");
            using (var cmd = new SqlCommand("INSERT INTO category (category_id, name) VALUES (@id, @name)", conn, tx))
            {
                cmd.Parameters.AddWithValue("@id", newId);
                cmd.Parameters.AddWithValue("@name", name.Trim());
                cmd.ExecuteNonQuery();
            }
            tx.Commit();

            return Done("Category added.");
        }

        public IActionResult OnPostEditCategory(int id, string? name)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            string? error = CheckCategoryName(name);
            if (error != null) return Fail(error);

            using var conn = ReportHelpers.Connect(_config);
            if (CategoryNameExists(conn, name!.Trim(), id)) return Fail("A category with this name already exists.");

            using var cmd = new SqlCommand("UPDATE category SET name = @name WHERE category_id = @id", conn);
            cmd.Parameters.AddWithValue("@name", name.Trim());
            cmd.Parameters.AddWithValue("@id", id);
            cmd.ExecuteNonQuery();

            return Done("Category updated.");
        }

        public IActionResult OnPostDeleteCategory(int id)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            using var conn = ReportHelpers.Connect(_config);

            // a category that is used by reports cannot be deleted (foreign key), so we check first
            int used = CountRows(conn,
                "SELECT (SELECT COUNT(*) FROM lost_report WHERE category_id = @id) + " +
                "(SELECT COUNT(*) FROM found_report WHERE category_id = @id)", id);
            if (used > 0) return Fail($"This category is used by {used} report(s), so it cannot be deleted.");

            using var cmd = new SqlCommand("DELETE FROM category WHERE category_id = @id", conn);
            cmd.Parameters.AddWithValue("@id", id);
            cmd.ExecuteNonQuery();

            return Done("Category deleted.");
        }

        // =============== LOCATIONS ===============

        public IActionResult OnPostAddLocation(string? building, string? floor, string? room)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            string? error = CheckLocation(building, floor, room);
            if (error != null) return Fail(error);

            using var conn = ReportHelpers.Connect(_config);
            using var tx = conn.BeginTransaction();
            int newId = ReportHelpers.NextId(conn, tx, "location", "location_id");
            using (var cmd = new SqlCommand(
                "INSERT INTO location (location_id, building, [floor], room) VALUES (@id, @b, @f, @r)", conn, tx))
            {
                cmd.Parameters.AddWithValue("@id", newId);
                cmd.Parameters.AddWithValue("@b", building!.Trim());
                cmd.Parameters.AddWithValue("@f", ReportHelpers.ToDb(floor));
                cmd.Parameters.AddWithValue("@r", ReportHelpers.ToDb(room));
                cmd.ExecuteNonQuery();
            }
            tx.Commit();

            return Done("Location added.");
        }

        public IActionResult OnPostEditLocation(int id, string? building, string? floor, string? room)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            string? error = CheckLocation(building, floor, room);
            if (error != null) return Fail(error);

            using var conn = ReportHelpers.Connect(_config);
            using var cmd = new SqlCommand(
                "UPDATE location SET building = @b, [floor] = @f, room = @r WHERE location_id = @id", conn);
            cmd.Parameters.AddWithValue("@b", building!.Trim());
            cmd.Parameters.AddWithValue("@f", ReportHelpers.ToDb(floor));
            cmd.Parameters.AddWithValue("@r", ReportHelpers.ToDb(room));
            cmd.Parameters.AddWithValue("@id", id);
            cmd.ExecuteNonQuery();

            return Done("Location updated.");
        }

        public IActionResult OnPostDeleteLocation(int id)
        {
            var guard = Access.RequireRole(this, Access.RoleAdministrator);
            if (guard != null) return guard;

            using var conn = ReportHelpers.Connect(_config);

            // locations are referenced by lost reports, found reports and storage records
            int used = CountRows(conn,
                "SELECT (SELECT COUNT(*) FROM lost_report WHERE location_id = @id) + " +
                "(SELECT COUNT(*) FROM found_report WHERE location_id = @id) + " +
                "(SELECT COUNT(*) FROM storage_record WHERE location_id = @id)", id);
            if (used > 0) return Fail($"This location is used by {used} record(s), so it cannot be deleted.");

            using var cmd = new SqlCommand("DELETE FROM location WHERE location_id = @id", conn);
            cmd.Parameters.AddWithValue("@id", id);
            cmd.ExecuteNonQuery();

            return Done("Location deleted.");
        }

        // =============== small helpers ===============

        // returns an error text, or null when the name is fine (max 100 chars = size of the column)
        private static string? CheckCategoryName(string? name)
        {
            if (string.IsNullOrWhiteSpace(name)) return "Category name is required.";
            if (name.Trim().Length > 100) return "Category name can be at most 100 characters.";
            return null;
        }

        private static string? CheckLocation(string? building, string? floor, string? room)
        {
            if (string.IsNullOrWhiteSpace(building)) return "Building is required.";
            if (building.Trim().Length > 100) return "Building can be at most 100 characters.";
            if (floor != null && floor.Trim().Length > 30) return "Floor can be at most 30 characters.";
            if (room != null && room.Trim().Length > 50) return "Room can be at most 50 characters.";
            return null;
        }

        // is there another category (a different id) with the same name?
        private static bool CategoryNameExists(SqlConnection conn, string name, int ignoreId)
        {
            using var cmd = new SqlCommand("SELECT COUNT(*) FROM category WHERE name = @name AND category_id <> @id", conn);
            cmd.Parameters.AddWithValue("@name", name);
            cmd.Parameters.AddWithValue("@id", ignoreId);
            return Convert.ToInt32(cmd.ExecuteScalar()) > 0;
        }

        // runs a COUNT query that has one @id parameter
        private static int CountRows(SqlConnection conn, string sql, int id)
        {
            using var cmd = new SqlCommand(sql, conn);
            cmd.Parameters.AddWithValue("@id", id);
            return Convert.ToInt32(cmd.ExecuteScalar());
        }

        private IActionResult Done(string message)
        {
            TempData["SuccessMessage"] = message;
            return RedirectToPage();
        }

        private IActionResult Fail(string message)
        {
            TempData["ErrorMessage"] = message;
            return RedirectToPage();
        }
    }
}
