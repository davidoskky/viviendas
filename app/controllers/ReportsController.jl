__precompile__(false)
module ReportsController

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using SearchLight
    using Dates

    using ReportModel
    using TextUtils: nonblank

    export submit_form, submit_report, thanks

    render_form(; errors = String[]) = html(
        :submit,
        :index;
        errors,
        categories = load_categories(active_only = true),
        zones = load_zones(),
    )

    submit_form() = render_form()

    # CSRF is checked by the route's guard (routes.jl)
    function submit_report()
        # Compute IP hash early so it doubles as the rate-limit key
        ip_hash = Main.RequestHelpers.client_ip_hash()

        Main.RateLimiter.check_rate_limit(ip_hash) ||
            return render_form(errors = [Main.I18n.t("error.rate_limit")])

        scope = postpayload(:report_scope, "")
        category = postpayload(:category, "")
        zone = postpayload(:zone, "")
        lat_str = postpayload(:latitude, "")
        lon_str = postpayload(:longitude, "")
        year_str = postpayload(:observed_year, "")
        consent = postpayload(:consent_checkbox, "")

        categories = load_categories(active_only = true)
        cat = findfirst(c -> c.slug == category, categories)
        zone_ok = isempty(zone) || any(z -> z.slug == zone, load_zones())

        errors = String[]
        scope in ReportModel.VALID_SCOPES || push!(errors, Main.I18n.t("error.scope_invalid"))
        (isnothing(cat) || !ReportModel.allows_scope(categories[cat], scope)) &&
            push!(errors, Main.I18n.t("error.category_invalid"))
        zone_ok || push!(errors, Main.I18n.t("error.zone_invalid"))
        if scope == "zone"
            isempty(zone) && push!(errors, Main.I18n.t("error.zone_missing"))
        elseif isempty(lat_str) || isempty(lon_str)
            push!(errors, Main.I18n.t("error.location_missing"))
        end
        isempty(consent) && push!(errors, Main.I18n.t("error.consent_required"))

        !isempty(errors) && return render_form(; errors)

        lat = tryparse(Float64, lat_str)
        lon = tryparse(Float64, lon_str)
        scope != "zone" &&
            (isnothing(lat) || isnothing(lon)) &&
            return render_form(errors = [Main.I18n.t("error.coords_invalid")])

        year = tryparse(Int, year_str)
        !isempty(year_str) &&
            (isnothing(year) || !(1900 <= year <= Dates.year(now()))) &&
            return render_form(errors = [Main.I18n.t("error.year_invalid")])

        osm_id_str = postpayload(:osm_building_id, "")
        source = postpayload(:source_type, "")

        report = Report(
            category = category,
            zone = isempty(zone) ? nothing : zone,
            street = nonblank(postpayload(:street, nothing)),
            street_number = nonblank(postpayload(:street_number, nothing)),
            floor = nonblank(postpayload(:floor, nothing)),
            door = nonblank(postpayload(:door, nothing)),
            postal_code = nonblank(postpayload(:postal_code, nothing)),
            latitude = lat,
            longitude = lon,
            osm_building_id = isempty(osm_id_str) ? nothing : tryparse(Int64, osm_id_str),
            public_description = nonblank(postpayload(:description, nothing)),
            source_type = source in ReportModel.VALID_SOURCES ? source : nothing,
            evidence_url = nonblank(Main.ViewHelpers.safe_url(postpayload(:evidence_url, nothing))),
            submitter_email = nonblank(postpayload(:submitter_email, nothing)),
            submitter_ip_hash = ip_hash,
            report_scope = scope,
            units_affected = tryparse(Int, postpayload(:units_affected, "")),
            license_number = nonblank(postpayload(:license_number, nothing)),
            months_vacant = tryparse(Int, postpayload(:months_vacant, "")),
            observed_year = year,
        )

        try
            SearchLight.save!(report)
        catch ex
            @error "Failed to save report submission" exception = (ex, catch_backtrace())
            return render_form(errors = [Main.I18n.t("error.save_failed")])
        end
        return redirect("/thanks")
    end

    thanks() = html(:submit, :thanks)

end
