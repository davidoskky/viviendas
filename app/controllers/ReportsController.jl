__precompile__(false)
module ReportsController

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using SearchLight
    using Dates

    using ReportModel

    export submit_form, submit_report, thanks

    function submit_form()
        return html(:submit, :index)
    end

    function submit_report()
        Main.CsrfHelper.validate_csrf(postpayload(:_csrf_token, "")) ||
            return html("Forbidden"; status = 403)

        # Compute IP hash early so it doubles as the rate-limit key
        ip_hash = Main.RequestHelpers.client_ip_hash()

        Main.RateLimiter.check_rate_limit(ip_hash) ||
            return html(:submit, :index; errors = [Main.I18n.t("error.rate_limit")])

        scope = postpayload(:report_scope, "")
        category = postpayload(:category, "")
        lat_str = postpayload(:latitude, "")
        lon_str = postpayload(:longitude, "")
        consent = postpayload(:consent_checkbox, "")

        errors = String[]
        scope in ReportModel.VALID_SCOPES || push!(errors, Main.I18n.t("error.scope_invalid"))
        category in ReportModel.VALID_CATEGORIES || push!(errors, Main.I18n.t("error.category_invalid"))
        (isempty(lat_str) || isempty(lon_str)) && push!(errors, Main.I18n.t("error.location_missing"))
        isempty(consent) && push!(errors, Main.I18n.t("error.consent_required"))

        if !isempty(errors)
            return html(:submit, :index; errors = errors)
        end

        lat = tryparse(Float64, lat_str)
        lon = tryparse(Float64, lon_str)
        (isnothing(lat) || isnothing(lon)) &&
            return html(:submit, :index; errors = [Main.I18n.t("error.coords_invalid")])

        osm_id_str = postpayload(:osm_building_id, "")
        source = postpayload(:source_type, "")

        report = Report(
            category = category,
            address = postpayload(:address, nothing) |> strip_or_nothing,
            latitude = lat,
            longitude = lon,
            osm_building_id = isempty(osm_id_str) ? nothing : tryparse(Int64, osm_id_str),
            public_description = postpayload(:description, nothing) |> strip_or_nothing,
            source_type = source in ReportModel.VALID_SOURCES ? source : nothing,
            evidence_url = let u = Main.ViewHelpers.safe_url(postpayload(:evidence_url, nothing))
                isempty(u) ? nothing : u
            end,
            submitter_email = postpayload(:submitter_email, nothing) |> strip_or_nothing,
            submitter_ip_hash = ip_hash,
            report_scope = scope in ReportModel.VALID_SCOPES ? scope : nothing,
            floor_unit = postpayload(:floor_unit, nothing) |> strip_or_nothing,
            units_affected = tryparse(Int, postpayload(:units_affected, "")),
            license_number = postpayload(:license_number, nothing) |> strip_or_nothing,
            months_vacant = tryparse(Int, postpayload(:months_vacant, "")),
        )

        try
            SearchLight.save!(report)
        catch ex
            @error "Failed to save report submission" exception = (ex, catch_backtrace())
            return html(:submit, :index; errors = [Main.I18n.t("error.save_failed")])
        end
        return redirect("/thanks")
    end

    function thanks()
        return html(:submit, :thanks)
    end

    strip_or_nothing(s) = (isnothing(s) || isempty(strip(string(s)))) ? nothing : strip(string(s))

end
