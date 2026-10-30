using Genie.Router
using Genie.Renderer.Html

include(joinpath(@__DIR__, "app", "controllers", "ReportsController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "MapController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "AdminController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "PagesController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "ConfigController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "ImportController.jl"))

using .ReportsController
using .MapController
using .AdminController
using .PagesController
using .ConfigController
using .ImportController

# ── Public ────────────────────────────────────────────────────────────────────

route("/") do
    redirect("/map")
end

route("/submit", ReportsController.submit_form)
route("/submit", ReportsController.submit_report, method = POST)
route("/thanks", ReportsController.thanks)
route("/about", PagesController.about)
route("/privacy", PagesController.privacy)

route("/map", MapController.index)
route("/map/public.geojson", MapController.public_geojson)
route("/map/registry.geojson", MapController.registry_geojson)   # REAT registry layer
route("/api/buildings", MapController.buildings)   # proxies OSM Overpass server-side

# ── Admin ─────────────────────────────────────────────────────────────────────

route("/admin") do
    redirect("/admin/reports")  # bounces to /admin/login when not authenticated
end

route("/admin/login", AdminController.login_form)
route("/admin/login", AdminController.login, method = POST)
route("/admin/logout", AdminController.logout, method = POST)

route("/admin/reports", AdminController.reports)
route("/admin/reports/bulk", AdminController.bulk_status, method = POST)
route("/admin/export.csv", AdminController.export_reports_csv)  # outside /admin/reports/:id
route("/admin/reports/:id", AdminController.report_detail)
route("/admin/reports/:id/approve", AdminController.approve, method = POST)
route("/admin/reports/:id/reject", AdminController.reject, method = POST)
route("/admin/reports/:id/needs-review", AdminController.needs_review, method = POST)
route("/admin/reports/:id/update", AdminController.update_report, method = POST)
route("/admin/reports/:id/erase-contact", AdminController.erase_contact, method = POST)
route("/admin/reports/:id/delete", AdminController.delete_report, method = POST)

route("/admin/profile", AdminController.profile_form)
route("/admin/profile/password", AdminController.change_password, method = POST)

# Configuration (admin role)
route("/admin/categories", ConfigController.categories_index)
route("/admin/categories/new", ConfigController.category_form)
route("/admin/categories", ConfigController.category_create, method = POST)
route("/admin/categories/:slug", ConfigController.category_form)
route("/admin/categories/:slug", ConfigController.category_update, method = POST)
route("/admin/categories/:slug/delete", ConfigController.category_delete, method = POST)
route("/admin/zones", ConfigController.zones_index)
route("/admin/zones", ConfigController.zone_create, method = POST)
route("/admin/zones/:slug", ConfigController.zone_update, method = POST)
route("/admin/zones/:slug/delete", ConfigController.zone_delete, method = POST)
route("/admin/texts/:page", ConfigController.texts_index)
route("/admin/texts/:page", ConfigController.text_save, method = POST)
route("/admin/texts/:page/reset", ConfigController.text_reset, method = POST)
route("/admin/import", ImportController.import_form)
route("/admin/import", ImportController.import_preview, method = POST)
route("/admin/import/:token", ImportController.import_status)
route("/admin/import/:token/run", ImportController.import_run, method = POST)

route("/admin/users", AdminController.users_index)
route("/admin/users/new", AdminController.new_user_form)
route("/admin/users", AdminController.create_user, method = POST)
route("/admin/users/:id/delete", AdminController.delete_user, method = POST)
route("/admin/users/:id/password", AdminController.set_user_password, method = POST)

route("/admin/registry", AdminController.registry_index)
route("/admin/registry/:license", AdminController.registry_detail)
route("/admin/registry/:license/position", AdminController.registry_set_position, method = POST)
route("/admin/registry/:license/position/reset", AdminController.registry_reset_position, method = POST)
