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
  Main.CsrfHelper.validate_csrf(postpayload(:_csrf_token, "")) ? nothing :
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
    html(:admin, "login"; layout = nothing, error = Main.I18n.t("login.error"))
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

  report_list = SearchLight.find(Report;
    status = status_filter,
    order = SQLOrder("created_at", "DESC"))

  html(:admin, "reports/index"; reports = report_list, filter = status_filter)
end

# ── Report detail ─────────────────────────────────────────────────────────────

# Look up by UUID primary key. Bound kwargs let Postgres infer the parameter as
# uuid; a manual "id::text = ?" SQLWhereExpression produces invalid SQL in this
# SearchLight version, and findone has no positional SQLWhereExpression method.
find_report(id) = SearchLight.findone(Report; id = id)

function render_detail(report; error = nothing)
  events = SearchLight.find(ReportEvent;
    report_id = string(report.id),
    order = SQLOrder("created_at", "ASC"))

  html(:admin, "reports/show"; report = report, events = events, error = error)
end

function report_detail()
  r = require_admin(); isnothing(r) || return r

  id     = Router.params(:id)
  report = find_report(id)
  isnothing(report) && return html("Not found"; status = 404)

  render_detail(report)
end

# ── Status transitions ────────────────────────────────────────────────────────

function set_status(new_status::String)
  id     = Router.params(:id)
  report = find_report(id)
  isnothing(report) && return html("Not found"; status = 404)

  adm_id = current_admin_id()

  event = ReportEvent(
    report_id  = report.id,
    user_id    = adm_id,
    event_type = "status_change",
    old_status = report.status,
    new_status = new_status,
    note       = postpayload(:note, nothing),
  )

  report.status      = new_status
  report.reviewed_at = now()
  report.reviewed_by = adm_id

  try
    SearchLight.save!(report)   # persist the status change first
    SearchLight.save!(event)    # then the audit entry, so it can't claim an unsaved change
  catch ex
    @error "Failed to change report status" report_id = id status = new_status exception = (ex, catch_backtrace())
    return render_detail(report; error = Main.I18n.t("admin.detail.err_status"))
  end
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
  report = find_report(id)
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

  # Only overwrite numeric fields when the input parses; a failed parse must not
  # clobber a valid stored value with `nothing`.
  lat_str  = postpayload(:latitude,   "")
  lon_str  = postpayload(:longitude,  "")
  conf_str = postpayload(:confidence, "")
  if !isempty(lat_str)
    lat = tryparse(Float64, lat_str)
    isnothing(lat) || (report.latitude = lat)
  end
  if !isempty(lon_str)
    lon = tryparse(Float64, lon_str)
    isnothing(lon) || (report.longitude = lon)
  end
  if !isempty(conf_str)
    conf = tryparse(Int, conf_str)
    isnothing(conf) || (report.confidence = conf)
  end

  adm_id = current_admin_id()
  event = ReportEvent(
    report_id  = report.id,
    user_id    = adm_id,
    event_type = "edit",
    note       = postpayload(:note, nothing),
  )

  try
    SearchLight.save!(report)
    SearchLight.save!(event)
  catch ex
    @error "Failed to update report" report_id = id exception = (ex, catch_backtrace())
    return render_detail(report; error = Main.I18n.t("admin.detail.err_update"))
  end
  redirect("/admin/reports/$(id)")
end

end
