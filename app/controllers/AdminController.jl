__precompile__(false)
module AdminController

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using SearchLight
    using Dates
    using GenieAuthentication
    using GenieSession
    using GenieSessionFileSession
    using HTTP

    using UserModel
    using ReportModel
    using RegistryModel

    export login_form,
        login,
        logout,
        reports,
        report_detail,
        approve,
        reject,
        needs_review,
        update_report,
        users_index,
        new_user_form,
        create_user,
        delete_user,
        profile_form,
        change_password,
        registry_index,
        registry_detail,
        registry_set_position,
        registry_reset_position,
        bulk_status,
        erase_contact,
        delete_report,
        set_user_password,
        export_reports_csv

    # ── Auth helpers ──────────────────────────────────────────────────────────────

    function current_user()
        uid = GenieAuthentication.get_authentication()
        return isnothing(uid) ? nothing : UserModel.find_by_id(string(uid))
    end

    # Any authenticated association member
    function require_staff()
        return GenieAuthentication.is_authenticated() ? nothing : redirect("/admin/login")
    end

    # Must be authenticated AND have the admin role
    function require_admin()
        r = require_staff()
        isnothing(r) || return r
        u = current_user()
        return (isnothing(u) || u.role != "admin") ? redirect("/admin/reports") : nothing
    end

    function check_csrf()
        return Main.CsrfHelper.validate_csrf(postpayload(:_csrf_token, "")) ? nothing :
            html("Forbidden"; status = 403)
    end

    # ── Login / logout ────────────────────────────────────────────────────────────

    function login_form()
        return html(:admin, "login"; layout = nothing)
    end

    function login()
        r = check_csrf()
        isnothing(r) || return r

        ip = Main.RequestHelpers.client_ip_hash()
        Main.RateLimiter.check_rate_limit(
            ip;
            bucket = "login",
            max_requests = 10,
            window_seconds = 600.0,
        ) || return html(:admin, "login"; layout = nothing, error = Main.I18n.t("login.rate_limit"))

        email = postpayload(:email, "")
        password = postpayload(:password, "")

        user = UserModel.find_by_email(email)

        return if !isnothing(user) && UserModel.verify_password(password, user.password_hash)
            GenieAuthentication.authenticate(string(user.id), GenieSession.session())
            redirect("/admin/reports")
        else
            html(:admin, "login"; layout = nothing, error = Main.I18n.t("login.error"))
        end
    end

    function logout()
        r = check_csrf()
        isnothing(r) || return r
        GenieAuthentication.deauthenticate()
        return redirect("/admin/login")
    end

    # ── Report list ───────────────────────────────────────────────────────────────

    const PAGE_SIZE = 50

    function reports()
        r = require_staff()
        isnothing(r) || return r

        status_filter = getpayload(:status, "pending")
        status_filter in ReportModel.VALID_STATUSES || (status_filter = "pending")
        page = max(1, something(tryparse(Int, getpayload(:page, "1")), 1))

        categories, zones = load_categories(), load_zones()
        # Unknown values are dropped rather than used as filters
        category = getpayload(:category, "")
        any(c -> c.slug == category, categories) || (category = "")
        zone = getpayload(:zone, "")
        any(z -> z.slug == zone, zones) || (zone = "")
        q = strip(getpayload(:q, ""))

        report_list, has_next = search_reports(status_filter; page, page_size = PAGE_SIZE, category, zone, q)
        counts = status_counts(; category, zone, q)

        u = current_user()
        # View variables are prefixed: Genie copies them into a shared module,
        # where names like `filter` would shadow Base functions.
        return html(
            :admin,
            "reports/index";
            reports = report_list,
            categories,
            zones,
            list_status = status_filter,
            list_category = category,
            list_zone = zone,
            list_q = q,
            counts,
            current_role = isnothing(u) ? "" : u.role,
            page,
            has_next,
        )
    end

    # Query string that keeps the list's filters, for links and redirects.
    function list_query(; status, category = "", zone = "", q = "")
        parts = ["status=" * HTTP.escapeuri(status)]
        isempty(category) || push!(parts, "category=" * HTTP.escapeuri(category))
        isempty(zone) || push!(parts, "zone=" * HTTP.escapeuri(zone))
        isempty(q) || push!(parts, "q=" * HTTP.escapeuri(q))
        return join(parts, "&")
    end

    # ── CSV export ────────────────────────────────────────────────────────────────

    # GET /admin/export.csv with the list's filters; status "all" (or empty)
    # exports every status.
    function export_reports_csv()
        r = require_staff()
        isnothing(r) || return r
        categories, zones = load_categories(), load_zones()
        status = getpayload(:status, "all")
        status in ReportModel.VALID_STATUSES || (status = "")
        category = getpayload(:category, "")
        any(c -> c.slug == category, categories) || (category = "")
        zone = getpayload(:zone, "")
        any(z -> z.slug == zone, zones) || (zone = "")
        csv = reports_csv(all_reports(; status, category, zone, q = strip(getpayload(:q, ""))))
        filename = "sinalacions-$(isempty(status) ? "todas" : status)-$(Dates.format(now(), "yyyy-mm-dd")).csv"
        return HTTP.Response(
            200,
            [
                "Content-Type" => "text/csv; charset=utf-8",
                "Content-Disposition" => "attachment; filename=\"$filename\"",
                "Cache-Control" => "no-store",
            ],
            # BOM so spreadsheet programs read the accents as UTF-8
            "﻿" * csv,
        )
    end

    # ── Bulk status change ────────────────────────────────────────────────────────

    const BULK_ACTIONS = Dict("approve" => "approved", "reject" => "rejected", "needs_review" => "needs_review")
    const UUID_RE = r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"

    function bulk_status()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        payload = postpayload()
        back = list_query(
            status = string(get(payload, :status, "pending")), category = string(get(payload, :category, "")),
            zone = string(get(payload, :zone, "")), q = string(get(payload, :q, "")),
        )
        new_status = get(BULK_ACTIONS, string(get(payload, :action, "")), nothing)
        isnothing(new_status) && return redirect("/admin/reports?" * back)

        # Checkboxes are named id_<uuid>
        ids = [
            String(chop(string(k); head = 3, tail = 0)) for (k, v) in payload
                if startswith(string(k), "id_") && occursin(UUID_RE, string(k)[4:end])
        ]
        uid = str_or_nothing(GenieAuthentication.get_authentication())
        for id in ids
            report = find_report(id)
            isnothing(report) && continue
            event = ReportModel.set_report_status!(report, new_status, uid, "bulk")
            try
                SearchLight.save!(report)
                SearchLight.save!(event)
            catch ex
                @error "Bulk status change failed" report_id = id exception = (ex, catch_backtrace())
            end
        end
        return redirect("/admin/reports?" * back)
    end

    # ── Privacy: erase contact data, delete ───────────────────────────────────────

    function erase_contact()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return html("Not found"; status = 404)
        event = erase_contact!(report, str_or_nothing(GenieAuthentication.get_authentication()))
        try
            SearchLight.save!(report)
            SearchLight.save!(event)
        catch ex
            @error "Failed to erase contact data" report_id = id exception = (ex, catch_backtrace())
            return render_detail(report; error = Main.I18n.t("admin.detail.err_update"))
        end
        return redirect("/admin/reports/$(id)")
    end

    function delete_report()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return html("Not found"; status = 404)
        # Deliberate step: a checkbox in the form, not a browser confirm()
        postpayload(:confirm, "") == "1" ||
            return render_detail(report; error = Main.I18n.t("admin.detail.err_delete_confirm"))
        status = report.status
        try
            delete_report!(report)
        catch ex
            @error "Failed to delete report" report_id = id exception = (ex, catch_backtrace())
            return render_detail(report; error = Main.I18n.t("admin.detail.err_update"))
        end
        @info "Report deleted" report_id = id by = GenieAuthentication.get_authentication()
        return redirect("/admin/reports?status=$(status)")
    end

    # ── Report detail ─────────────────────────────────────────────────────────────

    find_report(id) = SearchLight.findone(Report; id)

    function render_detail(report; error = nothing)
        events = SearchLight.find(
            ReportEvent;
            report_id = string(report.id),
            order = SQLOrder("created_at", "ASC"),
        )

        u = current_user()
        return html(
            :admin,
            "reports/show";
            report,
            events,
            error,
            categories = load_categories(),
            zones = load_zones(),
            current_role = isnothing(u) ? "" : u.role,
        )
    end

    function report_detail()
        r = require_staff()
        isnothing(r) || return r

        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return html("Not found"; status = 404)

        return render_detail(report)
    end

    # ── Status transitions ────────────────────────────────────────────────────────

    str_or_nothing(x) = isnothing(x) ? nothing : string(x)

    function set_status(new_status::String)
        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return html("Not found"; status = 404)

        uid = str_or_nothing(GenieAuthentication.get_authentication())
        event = ReportModel.set_report_status!(report, new_status, uid, postpayload(:note, nothing))

        try
            SearchLight.save!(report)
            SearchLight.save!(event)
        catch ex
            @error "Failed to change report status" report_id = id status = new_status exception = (
                ex,
                catch_backtrace(),
            )
            return render_detail(report; error = Main.I18n.t("admin.detail.err_status"))
        end
        return redirect("/admin/reports/$(id)")
    end

    function approve()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r
        return set_status("approved")
    end

    function reject()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r
        return set_status("rejected")
    end

    function needs_review()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r
        return set_status("needs_review")
    end

    # ── Update editable fields ────────────────────────────────────────────────────

    function update_report()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return html("Not found"; status = 404)

        # category and scope are NOT NULL: an empty value leaves them unchanged.
        for key in (:category, :report_scope)
            val = strip(postpayload(key, ""))
            isempty(val) || setproperty!(report, key, String(val))
        end

        for (field, key) in [
                (:zone, :zone),
                (:street, :street),
                (:street_number, :street_number),
                (:floor, :floor),
                (:door, :door),
                (:postal_code, :postal_code),
                (:license_number, :license_number),
                (:public_description, :public_description),
                (:internal_notes, :internal_notes),
            ]
            val = postpayload(key, nothing)
            isnothing(val) || setproperty!(report, field, isempty(strip(val)) ? nothing : strip(val))
        end

        ev = postpayload(:evidence_url, nothing)
        if !isnothing(ev)
            u = Main.ViewHelpers.safe_url(ev)
            report.evidence_url = isempty(u) ? nothing : u
        end

        lat_str = postpayload(:latitude, "")
        lon_str = postpayload(:longitude, "")
        ua_str = postpayload(:units_affected, "")
        mv_str = postpayload(:months_vacant, "")
        oy_str = postpayload(:observed_year, nothing)
        if !isnothing(oy_str)
            # Clearing the field clears the year; an unparseable value is ignored.
            if isempty(strip(oy_str))
                report.observed_year = nothing
            else
                oy = tryparse(Int, oy_str)
                isnothing(oy) || (report.observed_year = oy)
            end
        end
        if !isempty(lat_str)
            lat = tryparse(Float64, lat_str)
            isnothing(lat) || (report.latitude = lat)
        end
        if !isempty(lon_str)
            lon = tryparse(Float64, lon_str)
            isnothing(lon) || (report.longitude = lon)
        end
        if !isempty(ua_str)
            ua = tryparse(Int, ua_str)
            isnothing(ua) || (report.units_affected = ua)
        end
        if !isempty(mv_str)
            mv = tryparse(Int, mv_str)
            isnothing(mv) || (report.months_vacant = mv)
        end

        uid = str_or_nothing(GenieAuthentication.get_authentication())
        event = ReportEvent(
            report_id = report.id,
            user_id = uid,
            event_type = "edit",
            note = postpayload(:note, nothing),
        )

        try
            SearchLight.save!(report)
            SearchLight.save!(event)
        catch ex
            @error "Failed to update report" report_id = id exception = (ex, catch_backtrace())
            return render_detail(report; error = Main.I18n.t("admin.detail.err_update"))
        end
        return redirect("/admin/reports/$(id)")
    end

    # ── REAT registry: positions (any staff) ──────────────────────────────────────

    function registry_index()
        r = require_staff()
        isnothing(r) || return r

        filter = getpayload(:filter, "unplaced")
        filter in RegistryModel.FILTERS || (filter = "unplaced")
        search = getpayload(:q, "")
        page = max(1, something(tryparse(Int, getpayload(:page, "1")), 1))
        entries, has_next = registry_entries(; filter, search, page)
        # Genie copies view variables into a shared module, so names like `filter`
        # would shadow Base functions in every later template: prefix them.
        return html(
            :admin, "registry/index";
            entries, list_filter = filter, list_search = search, page, has_next,
        )
    end

    function render_registry_detail(entry; error = nothing)
        return html(:admin, "registry/show"; entry, error)
    end

    function registry_detail()
        r = require_staff()
        isnothing(r) || return r
        entry = registry_entry(Router.params(:license))
        isnothing(entry) && return html("Not found"; status = 404)
        return render_registry_detail(entry)
    end

    function registry_set_position()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        license = Router.params(:license)
        entry = registry_entry(license)
        isnothing(entry) && return html("Not found"; status = 404)

        lat = tryparse(Float64, postpayload(:latitude, ""))
        lon = tryparse(Float64, postpayload(:longitude, ""))
        # Same bounds as the submit map: the Santiago comarca.
        if isnothing(lat) || isnothing(lon) || !(42.6 <= lat <= 43.1 && -8.9 <= lon <= -8.2)
            return render_registry_detail(entry; error = Main.I18n.t("admin.registry.err_position"))
        end
        try
            set_manual_position!(license, lat, lon, str_or_nothing(GenieAuthentication.get_authentication()))
        catch ex
            @error "Failed to save registry position" license exception = (ex, catch_backtrace())
            return render_registry_detail(entry; error = Main.I18n.t("admin.registry.err_save"))
        end
        return redirect("/admin/registry/$(license)")
    end

    function registry_reset_position()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        license = Router.params(:license)
        isnothing(registry_entry(license)) && return html("Not found"; status = 404)
        clear_manual_position!(license)
        return redirect("/admin/registry/$(license)")
    end

    # ── Profile / password change (any staff) ────────────────────────────────────

    function profile_form()
        r = require_staff()
        isnothing(r) || return r
        return html(:admin, "profile/index")
    end

    function change_password()
        r = require_staff()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        u = current_user()
        isnothing(u) && return redirect("/admin/login")

        current_pw = postpayload(:current_password, "")
        new_pw = postpayload(:new_password, "")
        confirm_pw = postpayload(:confirm_password, "")

        errors = String[]
        !UserModel.verify_password(current_pw, u.password_hash) &&
            push!(errors, Main.I18n.t("admin.profile.err_current_wrong"))
        length(new_pw) < 8 && push!(errors, Main.I18n.t("admin.profile.err_too_short"))
        new_pw != confirm_pw && push!(errors, Main.I18n.t("admin.profile.err_mismatch"))

        !isempty(errors) && return html(:admin, "profile/index"; errors)

        u.password_hash = UserModel.hash_password(new_pw)
        try
            SearchLight.save!(u)
        catch ex
            @error "Failed to update password" user_id = u.id exception = (ex, catch_backtrace())
            return html(:admin, "profile/index"; errors = [Main.I18n.t("admin.profile.err_save")])
        end

        return html(:admin, "profile/index"; success = Main.I18n.t("admin.profile.success"))
    end

    # ── User management (admin only) ──────────────────────────────────────────────

    function users_index()
        r = require_admin()
        isnothing(r) || return r
        return html(:admin, "users/index"; users = UserModel.list_all())
    end

    function new_user_form()
        r = require_admin()
        isnothing(r) || return r
        return html(:admin, "users/new")
    end

    function create_user()
        r = require_admin()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        name = strip(postpayload(:name, ""))
        email = strip(postpayload(:email, ""))
        password = postpayload(:password, "")
        role = postpayload(:role, "member")

        errors = String[]
        isempty(name) && push!(errors, Main.I18n.t("admin.user.err_name_required"))
        isempty(email) && push!(errors, Main.I18n.t("admin.user.err_email_required"))
        isempty(password) && push!(errors, Main.I18n.t("admin.user.err_password_required"))
        (!isempty(password) && length(password) < 8) &&
            push!(errors, Main.I18n.t("admin.user.err_password_too_short"))
        role ∉ ("admin", "member") && push!(errors, Main.I18n.t("admin.user.err_role_invalid"))

        if isempty(errors) && !isnothing(UserModel.find_by_email(email))
            push!(errors, Main.I18n.t("admin.user.err_email_taken"))
        end

        if !isempty(errors)
            return html(:admin, "users/new"; errors)
        end

        user = UserModel.User(
            name = name,
            email = email,
            password_hash = UserModel.hash_password(password),
            role = role,
        )

        try
            SearchLight.save!(user)
        catch ex
            @error "Failed to create user" exception = (ex, catch_backtrace())
            return html(:admin, "users/new"; errors = [Main.I18n.t("admin.user.err_create")])
        end
        return redirect("/admin/users")
    end

    # An admin sets a temporary password for a member who lost theirs; the
    # member can then change it on their profile page.
    function set_user_password()
        r = require_admin()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        target = UserModel.find_by_id(Router.params(:id))
        isnothing(target) && return html("Not found"; status = 404)
        new_pw = postpayload(:new_password, "")
        users_page(; kw...) = html(:admin, "users/index"; users = UserModel.list_all(), kw...)
        length(new_pw) < 8 && return users_page(error = Main.I18n.t("admin.user.err_password_too_short"))
        target.password_hash = UserModel.hash_password(new_pw)
        try
            SearchLight.save!(target)
        catch ex
            @error "Failed to set user password" user_id = target.id exception = (ex, catch_backtrace())
            return users_page(error = Main.I18n.t("admin.profile.err_save"))
        end
        @info "Password reset by admin" user_id = target.id by = GenieAuthentication.get_authentication()
        return users_page(success = replace(Main.I18n.t("admin.user.password_set"), "{name}" => target.name))
    end

    function delete_user()
        r = require_admin()
        isnothing(r) || return r
        r = check_csrf()
        isnothing(r) || return r

        id = Router.params(:id)
        me = GenieAuthentication.get_authentication()
        target = UserModel.find_by_id(id)

        isnothing(target) && return html("Not found"; status = 404)

        if string(me) == string(target.id)
            return html(
                :admin,
                "users/index";
                users = UserModel.list_all(),
                error = Main.I18n.t("admin.user.err_delete_self"),
            )
        end

        try
            SearchLight.delete(target)
        catch ex
            @error "Failed to delete user" user_id = id exception = (ex, catch_backtrace())
            return html(
                :admin,
                "users/index";
                users = UserModel.list_all(),
                error = Main.I18n.t("admin.user.err_delete"),
            )
        end
        return redirect("/admin/users")
    end

end
