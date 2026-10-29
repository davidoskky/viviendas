__precompile__(false)
module ReportModel

    using SearchLight
    using Dates

    export Report, ReportEvent, public_geojson, set_report_status!

    const VALID_STATUSES = ["pending", "approved", "rejected", "needs_review"]
    const VALID_CATEGORIES = [
        "suspected_tourist_flat",
        "licensed_tourist_flat",
        "empty_flat",
        "empty_building",
        "community_space",
        "cultural_point",
        "other",
    ]
    const VALID_SCOPES = ["flat", "building", "place"]
    const VALID_SOURCES =
        ["neighbour_report", "platform_listing", "field_observation", "public_register", "other"]

    mutable struct Report <: AbstractModel
        id::DbId
        status::String
        category::String
        address::Union{String, Nothing}
        latitude::Union{Float64, Nothing}
        longitude::Union{Float64, Nothing}
        osm_building_id::Union{Int64, Nothing}
        public_description::Union{String, Nothing}
        internal_notes::Union{String, Nothing}
        source_type::Union{String, Nothing}
        evidence_url::Union{String, Nothing}
        submitter_email::Union{String, Nothing}
        submitter_ip_hash::Union{String, Nothing}
        report_scope::Union{String, Nothing}
        floor_unit::Union{String, Nothing}
        units_affected::Union{Int, Nothing}
        license_number::Union{String, Nothing}
        months_vacant::Union{Int, Nothing}
        created_at::DateTime
        updated_at::DateTime
        reviewed_at::Union{DateTime, Nothing}
        reviewed_by::Union{String, Nothing}  # UUID stored as string; Union{DbId,Nothing} breaks SearchLight hydration

        Report(;
            id = DbId(),
            status = "pending",
            category = "other",
            address = nothing,
            latitude = nothing,
            longitude = nothing,
            osm_building_id = nothing,
            public_description = nothing,
            internal_notes = nothing,
            source_type = nothing,
            evidence_url = nothing,
            submitter_email = nothing,
            submitter_ip_hash = nothing,
            report_scope = nothing,
            floor_unit = nothing,
            units_affected = nothing,
            license_number = nothing,
            months_vacant = nothing,
            created_at = now(),
            updated_at = now(),
            reviewed_at = nothing,
            reviewed_by = nothing,
        ) = new(
            id,
            status,
            category,
            address,
            latitude,
            longitude,
            osm_building_id,
            public_description,
            internal_notes,
            source_type,
            evidence_url,
            submitter_email,
            submitter_ip_hash,
            report_scope,
            floor_unit,
            units_affected,
            license_number,
            months_vacant,
            created_at,
            updated_at,
            reviewed_at,
            reviewed_by,
        )
    end

    SearchLight.table(::Type{Report}) = "reports"

    mutable struct ReportEvent <: AbstractModel
        id::DbId
        report_id::DbId
        user_id::Union{String, Nothing}  # UUID stored as string; Union{DbId,Nothing} breaks SearchLight hydration
        event_type::String
        old_status::Union{String, Nothing}
        new_status::Union{String, Nothing}
        note::Union{String, Nothing}
        created_at::DateTime

        ReportEvent(;
            id = DbId(),
            report_id = DbId(),
            user_id = nothing,
            event_type = "",
            old_status = nothing,
            new_status = nothing,
            note = nothing,
            created_at = now(),
        ) = new(id, report_id, user_id, event_type, old_status, new_status, note, created_at)
    end

    SearchLight.table(::Type{ReportEvent}) = "report_events"

    # SearchLight hydrates each field with `oftype(default_value, db_value)`. For a
    # nullable field whose default is `nothing` that becomes `convert(Nothing, value)`,
    # which throws whenever the column actually holds a value. On that failure
    # SearchLight calls this callback: set the raw DB value directly — `setfield!`
    # converts it to the field's *declared* type (e.g. Union{Float64,Nothing}), which
    # succeeds. Without this, reading back any report with coordinates fails.
    function SearchLight.Callbacks.on_exception(
            m::Union{Report, ReportEvent},
            ex::SearchLight.TypeConversionException,
        )
        ft = fieldtype(typeof(m), ex.field)
        # Unwrap Union{T, Nothing} → T so we can convert numeric types (e.g. Int32 → Int64)
        inner = ft isa Union ? (ft.a === Nothing ? ft.b : ft.a) : ft
        val = try
            convert(inner, ex.value)
        catch

            ex.value
        end
        setfield!(m, ex.field, val)
        return m
    end

    # Update a report's status in-place and return a corresponding audit event ready to save.
    # Caller must persist both the report and the returned event.
    function set_report_status!(report::Report, new_status::String, reviewer_id, note)::ReportEvent
        event = ReportEvent(
            report_id = report.id,
            user_id = isnothing(reviewer_id) ? nothing : string(reviewer_id),
            event_type = "status_change",
            old_status = report.status,
            new_status = new_status,
            note = isnothing(note) ? nothing :
                (isempty(strip(string(note))) ? nothing : strip(string(note))),
        )
        report.status = new_status
        report.reviewed_at = now()
        report.reviewed_by = isnothing(reviewer_id) ? nothing : string(reviewer_id)
        return event
    end

    function public_geojson(reports::Vector{Report})::Dict
        features = map(reports) do r
            Dict(
                "type" => "Feature",
                "geometry" => Dict("type" => "Point", "coordinates" => [r.longitude, r.latitude]),
                "properties" => Dict(
                    "id" => string(r.id),
                    "scope" => something(r.report_scope, ""),
                    "category" => r.category,
                    "label" => category_label(r.category),
                    "address" => something(r.address, ""),
                    "floor_unit" => something(r.floor_unit, ""),
                    "units_affected" => r.units_affected,
                    "license_number" => something(r.license_number, ""),
                    "months_vacant" => r.months_vacant,
                    "description" => something(r.public_description, ""),
                    "reviewed_at" => isnothing(r.reviewed_at) ? nothing : string(r.reviewed_at),
                ),
            )
        end
        return Dict("type" => "FeatureCollection", "features" => features)
    end

    # Category labels are sourced from the i18n translations (config/locales.jl) so they
    # stay in sync with the rest of the UI. public_geojson has no request context, so it
    # uses the default locale (gl) for a deterministic, cacheable output.
    function category_label(cat::String, locale::AbstractString = "gl")::String
        return isdefined(Main, :I18n) ? Main.I18n.t("category." * cat, locale) : cat
    end

end
