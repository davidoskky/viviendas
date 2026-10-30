using Genie.Router
using Genie.Renderer.Html

for controller in (
        "ReportsController", "MapController", "PagesController", "AdminController",
        "RegistryController", "AccountsController", "ConfigController", "ImportController",
    )
    include(joinpath(@__DIR__, "app", "controllers", controller * ".jl"))
end

using Auth: anyone, staff, admin   # app/controllers is on LOAD_PATH, like the models
using .ReportsController
using .MapController
using .PagesController
using .AdminController
using .RegistryController
using .AccountsController
using .ConfigController
using .ImportController

# Who may call each route (see app/controllers/Auth.jl): `anyone`, `staff`
# (any logged-in member) or `admin`. Every POST is wrapped, which checks its
# CSRF token; a test checks that none is left unwrapped.

# ── Public ────────────────────────────────────────────────────────────────────

route("/") do
    redirect("/map")
end

route("/submit", ReportsController.submit_form)
route("/submit", anyone(ReportsController.submit_report), method = POST)
route("/thanks", ReportsController.thanks)
route("/about", PagesController.about)
route("/privacy", PagesController.privacy)
route("/stats", PagesController.stats)

route("/map", MapController.index)
route("/map/public.geojson", MapController.public_geojson)
route("/map/registry.geojson", MapController.registry_geojson)   # REAT registry layer
route("/api/buildings", MapController.buildings)   # proxies OSM Overpass server-side

# ── Staff accounts ────────────────────────────────────────────────────────────

route("/admin") do
    redirect("/admin/reports")  # bounces to /admin/login when not authenticated
end

route("/admin/login", AccountsController.login_form)
route("/admin/login", anyone(AccountsController.login), method = POST)
route("/admin/logout", staff(AccountsController.logout), method = POST)

route("/admin/profile", staff(AccountsController.profile_form))
route("/admin/profile/password", staff(AccountsController.change_password), method = POST)

route("/admin/users", admin(AccountsController.users_index))
route("/admin/users/new", admin(AccountsController.new_user_form))
route("/admin/users", admin(AccountsController.create_user), method = POST)
route("/admin/users/:id/delete", admin(AccountsController.delete_user), method = POST)
route("/admin/users/:id/password", admin(AccountsController.set_user_password), method = POST)

# ── Reports (staff) ───────────────────────────────────────────────────────────

route("/admin/reports", staff(AdminController.reports))
route("/admin/reports/bulk", staff(AdminController.bulk_status), method = POST)
route("/admin/export.csv", staff(AdminController.export_reports_csv))  # outside /admin/reports/:id
route("/admin/reports/:id", staff(AdminController.report_detail))
route("/admin/reports/:id/approve", staff(AdminController.approve), method = POST)
route("/admin/reports/:id/reject", staff(AdminController.reject), method = POST)
route("/admin/reports/:id/needs-review", staff(AdminController.needs_review), method = POST)
route("/admin/reports/:id/update", staff(AdminController.update_report), method = POST)
route("/admin/reports/:id/reat", staff(AdminController.reat_action), method = POST)
route("/admin/reports/:id/erase-contact", staff(AdminController.erase_contact), method = POST)
route("/admin/reports/:id/delete", staff(AdminController.delete_report), method = POST)

# ── REAT registry positions (staff) ───────────────────────────────────────────

route("/admin/registry", staff(RegistryController.registry_index))
route("/admin/registry/:license", staff(RegistryController.registry_detail))
route("/admin/registry/:license/position", staff(RegistryController.registry_set_position), method = POST)
route("/admin/registry/:license/position/reset", staff(RegistryController.registry_reset_position), method = POST)

# ── Site configuration and imports (admin) ────────────────────────────────────

route("/admin/categories", admin(ConfigController.categories_index))
route("/admin/categories/new", admin(ConfigController.category_form))
route("/admin/categories", admin(ConfigController.category_create), method = POST)
route("/admin/categories/:slug", admin(ConfigController.category_form))
route("/admin/categories/:slug", admin(ConfigController.category_update), method = POST)
route("/admin/categories/:slug/delete", admin(ConfigController.category_delete), method = POST)
route("/admin/zones", admin(ConfigController.zones_index))
route("/admin/zones", admin(ConfigController.zone_create), method = POST)
route("/admin/zones/:slug", admin(ConfigController.zone_update), method = POST)
route("/admin/zones/:slug/delete", admin(ConfigController.zone_delete), method = POST)
route("/admin/texts/:page", admin(ConfigController.texts_index))
route("/admin/texts/:page", admin(ConfigController.text_save), method = POST)
route("/admin/texts/:page/reset", admin(ConfigController.text_reset), method = POST)
route("/admin/import", admin(ImportController.import_form))
route("/admin/import", admin(ImportController.import_preview), method = POST)
route("/admin/import/:token", admin(ImportController.import_status))
route("/admin/import/:token/run", admin(ImportController.import_run), method = POST)
