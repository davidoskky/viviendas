using Genie.Router
using Genie.Renderer.Html

using ReportsController
using AdminController
using MapController

# ── Public ───────────────────────────────────────────────────────────────────

route("/") do
  redirect("/submit")
end

route("/submit", ReportsController.submit_form)
route("/submit", ReportsController.submit_report, method = POST)
route("/thanks", ReportsController.thanks)

route("/map", MapController.index)
route("/map/public.geojson", MapController.public_geojson)

# ── Admin ─────────────────────────────────────────────────────────────────────

route("/admin/login", AdminController.login_form)
route("/admin/login", AdminController.login, method = POST)
route("/admin/logout", AdminController.logout, method = POST)

route("/admin/reports", AdminController.reports)
route("/admin/reports/:id", AdminController.report_detail)
route("/admin/reports/:id/approve", AdminController.approve, method = POST)
route("/admin/reports/:id/reject", AdminController.reject, method = POST)
route("/admin/reports/:id/needs-review", AdminController.needs_review, method = POST)
route("/admin/reports/:id/update", AdminController.update_report, method = POST)
