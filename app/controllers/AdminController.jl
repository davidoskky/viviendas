__precompile__(false)
module AdminController

using Genie
using Genie.Router
using Genie.Renderer.Html
using Genie.Requests
using SearchLight
using Dates
using GenieSession
using GenieSessionFileSession

using UserModel
using ReportModel

export login_form, login, logout, reports, report_detail,
       approve, reject, needs_review, update_report

# ── Auth helpers ──────────────────────────────────────────────────────────────

function require_admin()
  isnothing(GenieSession.get(:admin_id)) ? redirect("/admin/login") : nothing
end

function current_admin_id()
  GenieSession.get(:admin_id)
end

function check_csrf()
  CsrfHelper.validate_csrf(postpayload(:_csrf_token, "")) ? nothing :
    html("Forbidden"; status = 403)
end

# ── Login / logout ────────────────────────────────────────────────────────────

function login_form()
  html(:admin, "login"; layout = nothing)
end

function login()
  r = check_csrf(); isnothing(r) || return r

  email    = postpayload(:email, "")
  password = postpayload(:password, "")

  user = UserModel.find_by_email(email)

  if !isnothing(user) && UserModel.verify_password(password, user.password_hash)
    GenieSession.set!(:admin_id, string(user.id))
    redirect("/admin/reports")
  else
    html(:admin, "login"; layout = nothing, error = "Email ou contrasinal incorrectos.")
  end
end

function logout()
  r = check_csrf(); isnothing(r) || return r
  GenieSession.unset!(GenieSession.session(), :admin_id)
  redirect("/admin/login")
end

# ── Report list ───────────────────────────────────────────────────────────────

function reports()
  r = require_admin(); isnothing(r) || return r

  status_filter = getpayload(:status, "pending")
  status_filter in ReportModel.VALID_STATUSES || (status_filter = "pending")

  report_list = SearchLight.find(Report,
    SQLWhereExpression("status = ?", status_filter),
    order = SQLOrder("created_at", "DESC"))

  html(:admin, "reports/index"; reports = report_list, filter = status_filter)
end

# ── Report detail ─────────────────────────────────────────────────────────────

function report_detail()
  r = require_admin(); isnothing(r) || return r

  id     = Router.params(:id)
  report = SearchLight.findone(Report, SQLWhereExpression("id::text = ?", id))
  isnothing(report) && return html("Not found"; status = 404)

  events = SearchLight.find(ReportEvent,
    SQLWhereExpression("report_id::text = ?", id),
    order = SQLOrder("created_at", "ASC"))

  html(:admin, "reports/show"; report = report, events = events)
end

# ── Status transitions ────────────────────────────────────────────────────────

function set_status(new_status::String)
  id     = Router.params(:id)
  report = SearchLight.findone(Report, SQLWhereExpression("id::text = ?", id))
  isnothing(report) && return html("Not found"; status = 404)

  adm_id = current_admin_id()

  event = ReportEvent(
    report_id  = report.id,
    user_id    = isnothing(adm_id) ? nothing : DbId(adm_id),
    event_type = "status_change",
    old_status = report.status,
    new_status = new_status,
    note       = postpayload(:note, nothing),
  )

  report.status      = new_status
  report.reviewed_at = now()
  report.reviewed_by = isnothing(adm_id) ? nothing : DbId(adm_id)

  SearchLight.save(report)
  SearchLight.save(event)
  redirect("/admin/reports/$(id)")
end

function approve()
  r = require_admin(); isnothing(r) || return r
  r = check_csrf();    isnothing(r) || return r
  set_status("approved")
end

function reject()
  r = require_admin(); isnothing(r) || return r
  r = check_csrf();    isnothing(r) || return r
  set_status("rejected")
end

function needs_review()
  r = require_admin(); isnothing(r) || return r
  r = check_csrf();    isnothing(r) || return r
  set_status("needs_review")
end

# ── Update editable fields ────────────────────────────────────────────────────

function update_report()
  r = require_admin(); isnothing(r) || return r
  r = check_csrf();    isnothing(r) || return r

  id     = Router.params(:id)
  report = SearchLight.findone(Report, SQLWhereExpression("id::text = ?", id))
  isnothing(report) && return html("Not found"; status = 404)

  for (field, key) in [
    (:category,           :category),
    (:address,            :address),
    (:public_description, :public_description),
    (:internal_notes,     :internal_notes),
    (:evidence_url,       :evidence_url),
  ]
    val = postpayload(key, nothing)
    isnothing(val) || setproperty!(report, field, isempty(strip(val)) ? nothing : strip(val))
  end

  lat_str  = postpayload(:latitude,   "")
  lon_str  = postpayload(:longitude,  "")
  conf_str = postpayload(:confidence, "")
  !isempty(lat_str)  && (report.latitude   = tryparse(Float64, lat_str))
  !isempty(lon_str)  && (report.longitude  = tryparse(Float64, lon_str))
  !isempty(conf_str) && (report.confidence = tryparse(Int, conf_str))

  adm_id = current_admin_id()
  event = ReportEvent(
    report_id  = report.id,
    user_id    = isnothing(adm_id) ? nothing : DbId(adm_id),
    event_type = "edit",
    note       = postpayload(:note, nothing),
  )

  SearchLight.save(report)
  SearchLight.save(event)
  redirect("/admin/reports/$(id)")
end

end
