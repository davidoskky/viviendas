module AdminController

using Genie
using Genie.Router
using Genie.Renderer.Html
using Genie.Requests
using Genie.Sessions
using SearchLight
using Dates

using UserModel
using ReportModel

export login_form, login, logout, reports, report_detail,
       approve, reject, needs_review, update_report

# ── Auth helpers ──────────────────────────────────────────────────────────────

function require_admin()
  isnothing(Sessions.get(:admin_id)) && redirect("/admin/login")
end

function current_admin_id()
  Sessions.get(:admin_id)
end

# ── Login / logout ────────────────────────────────────────────────────────────

function login_form()
  html(:admin, "login")
end

function login()
  params = Genie.Requests.postpayload()
  email    = get(params, :email, "")
  password = get(params, :password, "")

  user = UserModel.find_by_email(email)

  if !isnothing(user) && UserModel.verify_password(password, user.password_hash)
    Sessions.set!(:admin_id, string(user.id))
    redirect("/admin/reports")
  else
    html(:admin, "login"; error = "Email ou contrasinal incorrectos.")
  end
end

function logout()
  Sessions.unset!(:admin_id)
  redirect("/admin/login")
end

# ── Report list ───────────────────────────────────────────────────────────────

function reports()
  isnothing(require_admin()) || return

  status_filter = Genie.Requests.getpayload(:status, "pending")
  status_filter in ReportModel.VALID_STATUSES || (status_filter = "pending")

  report_list = SearchLight.find(Report,
    SQLWhereExpression("status = ?", status_filter),
    order = "created_at DESC")

  html(:admin, "reports/index"; reports = report_list, filter = status_filter)
end

# ── Report detail ─────────────────────────────────────────────────────────────

function report_detail()
  isnothing(require_admin()) || return

  id = Genie.Router.@params(:id)
  report = SearchLight.findone(Report, id = id)
  isnothing(report) && return Genie.Renderer.Html.html("Not found", status = 404)

  events = SearchLight.find(ReportEvent,
    SQLWhereExpression("report_id = ?", id),
    order = "created_at ASC")

  html(:admin, "reports/show"; report = report, events = events)
end

# ── Status transitions ────────────────────────────────────────────────────────

function set_status(new_status::String)
  id      = Genie.Router.@params(:id)
  report  = SearchLight.findone(Report, id = id)
  isnothing(report) && return Genie.Renderer.Html.html("Not found", status = 404)

  note = get(Genie.Requests.postpayload(), :note, nothing)

  event = ReportEvent(
    report_id  = report.id,
    user_id    = DbId(current_admin_id()),
    event_type = "status_change",
    old_status = report.status,
    new_status = new_status,
    note       = note,
  )

  report.status      = new_status
  report.reviewed_at = now()
  report.reviewed_by = DbId(current_admin_id())

  SearchLight.save!(report)
  SearchLight.save!(event)
  redirect("/admin/reports/$(id)")
end

approve(     ) = (isnothing(require_admin()) || return; set_status("approved"))
reject(      ) = (isnothing(require_admin()) || return; set_status("rejected"))
needs_review() = (isnothing(require_admin()) || return; set_status("needs_review"))

# ── Update editable fields ────────────────────────────────────────────────────

function update_report()
  isnothing(require_admin()) || return

  id     = Genie.Router.@params(:id)
  report = SearchLight.findone(Report, id = id)
  isnothing(report) && return Genie.Renderer.Html.html("Not found", status = 404)

  params = Genie.Requests.postpayload()

  for (field, key) in [
    (:category,           :category),
    (:address,            :address),
    (:public_description, :public_description),
    (:internal_notes,     :internal_notes),
    (:evidence_url,       :evidence_url),
  ]
    val = get(params, key, nothing)
    isnothing(val) || setproperty!(report, field, isempty(strip(val)) ? nothing : strip(val))
  end

  lat_str = get(params, :latitude, "")
  lon_str = get(params, :longitude, "")
  !isempty(lat_str) && (report.latitude  = tryparse(Float64, lat_str))
  !isempty(lon_str) && (report.longitude = tryparse(Float64, lon_str))

  conf_str = get(params, :confidence, "")
  !isempty(conf_str) && (report.confidence = tryparse(Int, conf_str))

  event = ReportEvent(
    report_id  = report.id,
    user_id    = DbId(current_admin_id()),
    event_type = "edit",
    note       = get(params, :note, nothing),
  )

  SearchLight.save!(report)
  SearchLight.save!(event)
  redirect("/admin/reports/$(id)")
end

end
