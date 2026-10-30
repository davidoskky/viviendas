__precompile__(false)
module ReportModel

    using SearchLight
    using Dates
    using Db

    export Report,
        ReportEvent,
        Category,
        Zone,
        public_geojson,
        set_report_status!,
        load_categories,
        load_zones,
        category_label,
        format_address,
        search_reports,
        all_reports,
        reports_csv,
        status_counts,
        erase_contact!,
        delete_report!

    const VALID_STATUSES = ["pending", "approved", "rejected", "needs_review"]
    const VALID_SCOPES = ["flat", "building", "place", "zone"]
    const VALID_SOURCES =
        ["neighbour_report", "platform_listing", "field_observation", "public_register", "other"]

    # ── Categories and zones ──────────────────────────────────────────────────────
    # Both are rows in the database (see db/init/001_initial.sql) so the
    # association can change them without a code change. Tiny tables: they are
    # simply re-read on every request that needs them.

    struct Category
        slug::String
        label_gl::String
        label_es::String
        scopes::Vector{String}
        color::String
        icon::String  # map symbol, a name from public/js/map_icons.js
    end
    Category(slug, label_gl, label_es, scopes, color) =
        Category(slug, label_gl, label_es, scopes, color, "ellipsis")

    category_label(c::Category, locale::AbstractString = "gl")::String =
        locale == "es" ? c.label_es : c.label_gl

    # Label for a category slug, falling back to the slug itself when the category
    # is unknown (e.g. deleted from the table).
    function category_label(
            categories::Vector{Category},
            slug::AbstractString,
            locale::AbstractString = "gl",
        )::String
        i = findfirst(c -> c.slug == slug, categories)
        return isnothing(i) ? string(slug) : category_label(categories[i], locale)
    end

    allows_scope(c::Category, scope::AbstractString) = scope in c.scopes

    struct Zone
        slug::String
        name::String
    end

    function zone_name(zones::Vector{Zone}, slug)::String
        isnothing(slug) && return ""
        i = findfirst(z -> z.slug == slug, zones)
        return isnothing(i) ? string(slug) : zones[i].name
    end

    # Inactive categories are kept so existing reports still resolve their label;
    # pass `active_only = true` for anything a user picks from.
    function load_categories(; active_only::Bool = false)::Vector{Category}
        df = SearchLight.query(
            """
                SELECT slug, label_gl, label_es, array_to_string(scopes, ' ') AS scopes, color, icon
                FROM categories $(active_only ? "WHERE active" : "")
                ORDER BY sort_order, slug
            """
        )
        return [
            Category(
                string(df[i, :slug]),
                string(df[i, :label_gl]),
                string(df[i, :label_es]),
                split(string(df[i, :scopes])),
                string(df[i, :color]),
                string(df[i, :icon]),
            ) for i in 1:size(df, 1)
        ]
    end

    function load_zones()::Vector{Zone}
        df = SearchLight.query("SELECT slug, name FROM zones ORDER BY sort_order, name")
        return [Zone(string(df[i, :slug]), string(df[i, :name])) for i in 1:size(df, 1)]
    end

    # ── Reports ───────────────────────────────────────────────────────────────────

    mutable struct Report <: AbstractModel
        id::DbId
        status::String
        category::String
        zone::Union{String, Nothing}
        street::Union{String, Nothing}
        street_number::Union{String, Nothing}
        floor::Union{String, Nothing}
        door::Union{String, Nothing}
        postal_code::Union{String, Nothing}
        latitude::Union{Float64, Nothing}
        longitude::Union{Float64, Nothing}
        osm_building_id::Union{Int64, Nothing}
        public_description::Union{String, Nothing}
        internal_notes::Union{String, Nothing}
        source_type::Union{String, Nothing}
        evidence_url::Union{String, Nothing}
        submitter_email::Union{String, Nothing}
        submitter_ip_hash::Union{String, Nothing}
        report_scope::String
        units_affected::Union{Int, Nothing}
        license_number::Union{String, Nothing}
        months_vacant::Union{Int, Nothing}
        observed_year::Union{Int, Nothing}
        created_at::DateTime
        updated_at::DateTime
        reviewed_at::Union{DateTime, Nothing}
        reviewed_by::Union{String, Nothing}  # UUID stored as string; Union{DbId,Nothing} breaks SearchLight hydration

        Report(;
            id = DbId(),
            status = "pending",
            category = "other",
            zone = nothing,
            street = nothing,
            street_number = nothing,
            floor = nothing,
            door = nothing,
            postal_code = nothing,
            latitude = nothing,
            longitude = nothing,
            osm_building_id = nothing,
            public_description = nothing,
            internal_notes = nothing,
            source_type = nothing,
            evidence_url = nothing,
            submitter_email = nothing,
            submitter_ip_hash = nothing,
            report_scope = "flat",
            units_affected = nothing,
            license_number = nothing,
            months_vacant = nothing,
            observed_year = nothing,
            created_at = now(),
            updated_at = now(),
            reviewed_at = nothing,
            reviewed_by = nothing,
        ) = new(
            id,
            status,
            category,
            zone,
            street,
            street_number,
            floor,
            door,
            postal_code,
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
            units_affected,
            license_number,
            months_vacant,
            observed_year,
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

    "Street and number as one line, e.g. \"Rúa do Franco 42\"; empty when unknown."
    function format_address(r::Report)::String
        return join(filter(!isnothing, [r.street, r.street_number]), " ")
    end

    # Zone-scope reports have no point, so their geometry is null (valid GeoJSON);
    # consumers that only draw points skip them. Labels use the default locale (gl)
    # so the output is deterministic and cacheable.
    function public_geojson(
            reports::Vector{Report};
            categories::Vector{Category} = Category[],
            zones::Vector{Zone} = Zone[],
        )::Dict
        features = map(reports) do r
            has_point = !isnothing(r.latitude) && !isnothing(r.longitude)
            cat = findfirst(c -> c.slug == r.category, categories)
            Dict(
                "type" => "Feature",
                "geometry" =>
                    has_point ?
                    Dict("type" => "Point", "coordinates" => [r.longitude, r.latitude]) : nothing,
                "properties" => Dict(
                    "id" => string(r.id),
                    "scope" => r.report_scope,
                    "category" => r.category,
                    "label" => category_label(categories, r.category),
                    "color" => isnothing(cat) ? "#7f8c8d" : categories[cat].color,
                    "icon" => isnothing(cat) ? "ellipsis" : categories[cat].icon,
                    "zone" => something(r.zone, ""),
                    "zone_name" => zone_name(zones, r.zone),
                    "address" => format_address(r),
                    "floor" => something(r.floor, ""),
                    "door" => something(r.door, ""),
                    "postal_code" => something(r.postal_code, ""),
                    "units_affected" => r.units_affected,
                    "license_number" => something(r.license_number, ""),
                    "months_vacant" => r.months_vacant,
                    "observed_year" => r.observed_year,
                    "description" => something(r.public_description, ""),
                    "reviewed_at" => isnothing(r.reviewed_at) ? nothing : string(r.reviewed_at),
                ),
            )
        end
        return Dict("type" => "FeatureCollection", "features" => features)
    end

    # ── Admin list: filters, counts ──────────────────────────────────────────────

    """
        report_filters(; category, zone, q) -> (clauses, values)

    WHERE clauses (with `?` placeholders) for the admin list filters. `q`
    searches address, texts, licence and the submitter's email (to find a
    person's reports for a privacy request). Empty values mean no filter.
    """
    function report_filters(; category = "", zone = "", q = "")
        clauses, values = String[], Any[]
        if !isempty(category)
            push!(clauses, "category = ?")
            push!(values, category)
        end
        if !isempty(zone)
            push!(clauses, "zone = ?")
            push!(values, zone)
        end
        if !isempty(strip(q))
            push!(
                clauses,
                "(street ILIKE ? OR public_description ILIKE ? OR internal_notes ILIKE ? " *
                    "OR license_number ILIKE ? OR submitter_email ILIKE ?)",
            )
            append!(values, fill("%" * strip(q) * "%", 5))
        end
        return clauses, values
    end

    """
        search_reports(status; page = 1, page_size = 50, filters...) -> (reports, has_next)

    One page of reports in `status`, newest first, with the `report_filters`.
    """
    function search_reports(status::AbstractString; page = 1, page_size = 50, filters...)
        clauses, values = report_filters(; filters...)
        where = SQLWhereExpression(join(["status = ?"; clauses], " AND "), Any[status; values])
        rows = SearchLight.find(
            Report,
            SQLQuery(
                where = [where], order = [SQLOrder("created_at", "DESC")],
                limit = SQLLimit(page_size + 1), offset = (max(page, 1) - 1) * page_size,
            ),
        )
        has_next = length(rows) > page_size
        return (has_next ? rows[1:page_size] : rows, has_next)
    end

    """
        all_reports(; status = "", filters...) -> Vector{Report}

    Every report matching the list filters (any status when `status` is
    empty), newest first. For exports.
    """
    function all_reports(; status = "", filters...)
        clauses, values = report_filters(; filters...)
        if !isempty(status)
            pushfirst!(clauses, "status = ?")
            pushfirst!(values, status)
        end
        q = isempty(clauses) ?
            SQLQuery(order = [SQLOrder("created_at", "DESC")]) :
            SQLQuery(where = [SQLWhereExpression(join(clauses, " AND "), values)], order = [SQLOrder("created_at", "DESC")])
        return SearchLight.find(Report, q)
    end

    # Columns of the CSV export. No submitter email or IP hash: exports get
    # shared, and the privacy notice says contact data is never published.
    const EXPORT_COLUMNS = [
        "id", "status", "scope", "category", "zone", "street", "street_number", "floor", "door",
        "postal_code", "latitude", "longitude", "observed_year", "units_affected", "months_vacant",
        "license_number", "public_description", "internal_notes", "source_type", "evidence_url",
        "created_at", "reviewed_at",
    ]

    # Quote for CSV; neutralise leading =+-@ so a spreadsheet does not run the
    # cell as a formula (CSV injection).
    function csv_cell(x)::String
        s = isnothing(x) ? "" : string(x)
        occursin(r"^[=+\-@\t\r]", s) && (s = "'" * s)
        return occursin(r"[\",\n\r]", s) ? "\"" * replace(s, "\"" => "\"\"") * "\"" : s
    end

    "CSV text (UTF-8, with header) of `reports`."
    function reports_csv(reports::Vector{Report})::String
        io = IOBuffer()
        println(io, join(EXPORT_COLUMNS, ","))
        for r in reports
            row = [
                r.id, r.status, r.report_scope, r.category, r.zone, r.street, r.street_number, r.floor,
                r.door, r.postal_code, r.latitude, r.longitude, r.observed_year, r.units_affected,
                r.months_vacant, r.license_number, r.public_description, r.internal_notes,
                r.source_type, r.evidence_url, r.created_at, r.reviewed_at,
            ]
            println(io, join(csv_cell.(row), ","))
        end
        return String(take!(io))
    end

    "Number of reports per status with the same filters (for the list tabs)."
    function status_counts(; filters...)
        clauses, values = report_filters(; filters...)
        # `?` → $1, $2, … for the parameterised query
        n = Ref(0)
        where = replace(join(clauses, " AND "), "?" => _ -> "\$$(n[] += 1)")
        rows = Db.query(
            "SELECT status::text AS status, count(*) AS n FROM reports " *
                (isempty(where) ? "" : "WHERE " * where) * " GROUP BY status",
            values,
        )
        counts = Dict(s => 0 for s in VALID_STATUSES)
        foreach(r -> counts[r[:status]] = r[:n], rows)
        return counts
    end

    # ── Privacy requests ─────────────────────────────────────────────────────────

    """
        erase_contact!(report, user_id) -> ReportEvent

    Remove what identifies the submitter (email, IP hash) and keep the report.
    Returns the audit event to save; it records that the erasure happened, not
    what was erased.
    """
    function erase_contact!(report::Report, user_id)::ReportEvent
        report.submitter_email = nothing
        report.submitter_ip_hash = nothing
        return ReportEvent(report_id = report.id, user_id = user_id, event_type = "contact_erased")
    end

    "Delete a report and its history (events cascade), e.g. spam or an erasure request."
    delete_report!(report::Report) = SearchLight.delete(report)

end
