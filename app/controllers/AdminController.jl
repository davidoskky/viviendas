__precompile__(false)
module AdminController

    # Report moderation: the filtered list, bulk actions, CSV export, the
    # detail page (status, edits) and privacy requests. Access rules are in
    # routes.jl (see Auth).

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using SearchLight
    using Dates
    using HTTP

    using Auth: current_user, current_user_id
    using ReportModel
    using ReatLink
    using TextUtils: nonblank

    export reports, report_detail, approve, reject, needs_review, update_report, reat_action,
        bulk_status, erase_contact, delete_report, export_reports_csv

    t(key) = Main.I18n.t(key)
    not_found() = html("Not found"; status = 404)
    current_role() = (u = current_user(); isnothing(u) ? "" : u.role)

    # ── Report list ───────────────────────────────────────────────────────────────

    const PAGE_SIZE = 50

    """
        list_filters(; default_status) -> (; status, category, zone, q)

    The list filters from the query string. Unknown values are dropped rather
    than used as filters; an unknown status becomes `default_status`.
    """
    function list_filters(; default_status)
        status = getpayload(:status, default_status)
        status in ReportModel.VALID_STATUSES || (status = default_status)
        category = getpayload(:category, "")
        any(c -> c.slug == category, load_categories()) || (category = "")
        zone = getpayload(:zone, "")
        any(z -> z.slug == zone, load_zones()) || (zone = "")
        return (; status, category, zone, q = strip(getpayload(:q, "")))
    end

    function reports()
        f = list_filters(default_status = "pending")
        page = max(1, something(tryparse(Int, getpayload(:page, "1")), 1))
        report_list, has_next = search_reports(f.status; page, page_size = PAGE_SIZE, f.category, f.zone, f.q)
        # View variables are prefixed: Genie copies them into a shared module,
        # where names like `filter` would shadow Base functions.
        return html(
            :admin,
            "reports/index";
            reports = report_list,
            categories = load_categories(),
            zones = load_zones(),
            list_status = f.status,
            list_category = f.category,
            list_zone = f.zone,
            list_q = f.q,
            counts = status_counts(; f.category, f.zone, f.q),
            current_role = current_role(),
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

    # GET /admin/export.csv with the list's filters; status "all" (or any
    # unknown value) exports every status.
    function export_reports_csv()
        f = list_filters(default_status = "")
        csv = reports_csv(all_reports(; f.status, f.category, f.zone, f.q))
        filename = "sinalacions-$(isempty(f.status) ? "todas" : f.status)-$(Dates.format(now(), "yyyy-mm-dd")).csv"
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

    # ── Saving with an audit event ────────────────────────────────────────────────

    "Save a report and its audit event; log and return false if that fails."
    function save_with_event(report, event)::Bool
        try
            SearchLight.save!(report)
            SearchLight.save!(event)
        catch ex
            @error "Failed to save report" report_id = report.id event.event_type exception = (ex, catch_backtrace())
            return false
        end
        return true
    end

    # ── Bulk status change ────────────────────────────────────────────────────────

    const BULK_ACTIONS = Dict("approve" => "approved", "reject" => "rejected", "needs_review" => "needs_review")
    const UUID_RE = r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"

    function bulk_status()
        form = postpayload()
        field(k) = string(get(form, k, ""))
        back = "/admin/reports?" * list_query(
            status = something(nonblank(field(:status)), "pending"),
            category = field(:category), zone = field(:zone), q = field(:q),
        )
        new_status = get(BULK_ACTIONS, field(:action), nothing)
        isnothing(new_status) && return redirect(back)

        # Checkboxes are named id_<uuid>; a failed save is logged and skipped
        ids = (String(chopprefix(string(k), "id_")) for k in keys(form) if startswith(string(k), "id_"))
        for id in ids
            occursin(UUID_RE, id) || continue
            report = find_report(id)
            isnothing(report) && continue
            save_with_event(report, set_report_status!(report, new_status, current_user_id(), "bulk"))
        end
        return redirect(back)
    end

    # ── Report detail ─────────────────────────────────────────────────────────────

    find_report(id) = SearchLight.findone(Report; id)

    function render_detail(report; error = nothing)
        events = SearchLight.find(
            ReportEvent;
            report_id = string(report.id),
            order = SQLOrder("created_at", "ASC"),
        )
        return html(
            :admin,
            "reports/show";
            report,
            events,
            error,
            categories = load_categories(),
            zones = load_zones(),
            current_role = current_role(),
            reat_status = isnothing(report.license_number) ? nothing : license_status(report.license_number),
            reat_candidates = reat_suggestions(report),
        )
    end

    function report_detail()
        report = find_report(Router.params(:id))
        return isnothing(report) ? not_found() : render_detail(report)
    end

    # ── Status transitions ────────────────────────────────────────────────────────

    function set_status(new_status::String)
        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return not_found()
        event = set_report_status!(report, new_status, current_user_id(), postpayload(:note, nothing))
        save_with_event(report, event) || return render_detail(report; error = t("admin.detail.err_status"))
        return redirect("/admin/reports/$(id)")
    end

    approve() = set_status("approved")
    reject() = set_status("rejected")
    needs_review() = set_status("needs_review")

    # ── Edit ──────────────────────────────────────────────────────────────────────

    function update_report()
        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return not_found()
        form = postpayload()
        # Only http(s) links are kept
        haskey(form, :evidence_url) && (form[:evidence_url] = Main.ViewHelpers.safe_url(form[:evidence_url]))
        haskey(form, :license_number) && (form[:license_number] = normalize_license(form[:license_number]))
        edit_report!(report, form)
        isnothing(report.license_number) || (report.reat_unlisted_on = nothing)
        event = ReportEvent(
            report_id = report.id, user_id = current_user_id(), event_type = "edit",
            note = nonblank(postpayload(:note, nothing)),
        )
        save_with_event(report, event) || return render_detail(report; error = t("admin.detail.err_update"))
        return redirect("/admin/reports/$(id)")
    end

    # ── Link to the REAT registry ─────────────────────────────────────────────────

    """
    POST /admin/reports/:id/reat, `action`:
    - "link": the report is about REAT licence `license` (must be in the
      current REAT or a kept snapshot);
    - "unlink": remove the link or the "unlisted" mark;
    - "unlisted": staff checked today and the REAT has no licence for it.
    """
    function reat_action()
        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return not_found()
        action = postpayload(:action, "")
        note = if action == "link"
            license = normalize_license(postpayload(:license, ""))
            status = isnothing(license) ? nothing : license_status(license)
            if isnothing(status) || (isnothing(status.entry) && isnothing(status.last_seen))
                return render_detail(report; error = t("admin.reat.err_unknown"))
            end
            report.license_number, report.reat_unlisted_on = license, nothing
            license
        elseif action == "unlink"   # also undoes "unlisted"
            report.license_number, report.reat_unlisted_on = nothing, nothing
            ""
        elseif action == "unlisted"
            report.license_number, report.reat_unlisted_on = nothing, today()
            ""
        else
            return not_found()
        end
        event = ReportEvent(
            report_id = report.id, user_id = current_user_id(), event_type = "reat_" * action,
            note = nonblank(note),
        )
        save_with_event(report, event) || return render_detail(report; error = t("admin.detail.err_update"))
        return redirect("/admin/reports/$(id)#reat")
    end

    # ── Privacy: erase contact data, delete ───────────────────────────────────────

    function erase_contact()
        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return not_found()
        event = erase_contact!(report, current_user_id())
        save_with_event(report, event) || return render_detail(report; error = t("admin.detail.err_update"))
        return redirect("/admin/reports/$(id)")
    end

    function delete_report()
        id = Router.params(:id)
        report = find_report(id)
        isnothing(report) && return not_found()
        # Deliberate step: a checkbox in the form, not a browser confirm()
        postpayload(:confirm, "") == "1" || return render_detail(report; error = t("admin.detail.err_delete_confirm"))
        try
            delete_report!(report)
        catch ex
            @error "Failed to delete report" report_id = id exception = (ex, catch_backtrace())
            return render_detail(report; error = t("admin.detail.err_update"))
        end
        @info "Report deleted" report_id = id by = current_user_id()
        return redirect("/admin/reports?status=$(report.status)")
    end

end
