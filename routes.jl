using Genie.Router
using Genie.Renderer.Html

include(joinpath(@__DIR__, "app", "controllers", "ReportsController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "MapController.jl"))
include(joinpath(@__DIR__, "app", "controllers", "AdminController.jl"))

using .ReportsController
using .MapController
using .AdminController

# ── Public ────────────────────────────────────────────────────────────────────

route("/") do
  redirect("/map")
end

route("/submit", ReportsController.submit_form)
route("/submit", ReportsController.submit_report, method = POST)
route("/thanks",  ReportsController.thanks)

route("/map",                MapController.index)
route("/map/public.geojson", MapController.public_geojson)

# ── Admin ─────────────────────────────────────────────────────────────────────

route("/admin") do
  redirect("/admin/reports")  # bounces to /admin/login when not authenticated
end

route("/admin/login",  AdminController.login_form)
route("/admin/login",  AdminController.login,   method = POST)
route("/admin/logout", AdminController.logout,  method = POST)

route("/admin/reports",                     AdminController.reports)
route("/admin/reports/:id",                 AdminController.report_detail)
route("/admin/reports/:id/approve",         AdminController.approve,      method = POST)
route("/admin/reports/:id/reject",          AdminController.reject,       method = POST)
route("/admin/reports/:id/needs-review",    AdminController.needs_review, method = POST)
route("/admin/reports/:id/update",          AdminController.update_report, method = POST)

route("/admin/profile",          AdminController.profile_form)
route("/admin/profile/password", AdminController.change_password, method = POST)

route("/admin/users",          AdminController.users_index)
route("/admin/users/new",      AdminController.new_user_form)
route("/admin/users",          AdminController.create_user,  method = POST)
route("/admin/users/:id/delete", AdminController.delete_user, method = POST)
