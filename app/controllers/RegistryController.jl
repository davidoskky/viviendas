__precompile__(false)
module RegistryController

    # Admin › Registry: browse the REAT entries and fix their map positions
    # (any staff member). Access rules are in routes.jl (see Auth).

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests

    using Auth: current_user_id
    using RegistryModel
    using ReatLink: linked_reports
    using ReportModel: load_categories

    export registry_index, registry_detail, registry_set_position, registry_reset_position

    not_found() = html("Not found"; status = 404)

    function registry_index()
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

    render_detail(entry; error = nothing) = html(
        :admin, "registry/show";
        entry, error, linked = linked_reports(entry[:license_number]), categories = load_categories(),
    )

    function registry_detail()
        entry = registry_entry(Router.params(:license))
        return isnothing(entry) ? not_found() : render_detail(entry)
    end

    # Same bounds as the submit map: the Santiago comarca.
    in_comarca(lat, lon) = 42.6 <= lat <= 43.1 && -8.9 <= lon <= -8.2

    function registry_set_position()
        license = Router.params(:license)
        entry = registry_entry(license)
        isnothing(entry) && return not_found()
        lat = tryparse(Float64, postpayload(:latitude, ""))
        lon = tryparse(Float64, postpayload(:longitude, ""))
        if isnothing(lat) || isnothing(lon) || !in_comarca(lat, lon)
            return render_detail(entry; error = Main.I18n.t("admin.registry.err_position"))
        end
        try
            set_manual_position!(license, lat, lon, current_user_id())
        catch ex
            @error "Failed to save registry position" license exception = (ex, catch_backtrace())
            return render_detail(entry; error = Main.I18n.t("admin.registry.err_save"))
        end
        return redirect("/admin/registry/$(license)")
    end

    function registry_reset_position()
        license = Router.params(:license)
        isnothing(registry_entry(license)) && return not_found()
        clear_manual_position!(license)
        return redirect("/admin/registry/$(license)")
    end

end
