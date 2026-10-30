__precompile__(false)
module ReportModel

    using SearchLight
    using Dates
    using Db: query, positional
    using TextUtils: nonblank

    export Report,
        ReportEvent,
        Category,
        Zone,
        public_geojson,
        set_report_status!,
        edit_report!,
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
        rows = query(
            """
            SELECT slug, label_gl, label_es, array_to_string(scopes, ' ') AS scopes, color, icon
            FROM categories $(active_only ? "WHERE active" : "")
            ORDER BY sort_order, slug
            """
        )
        return [
            Category(r[:slug], r[:label_gl], r[:label_es], split(r[:scopes]), r[:color], r[:icon])
                for r in rows
        ]
    end

    load_zones()::Vector{Zone} =
        [Zone(r[:slug], r[:name]) for r in query("SELECT slug, name FROM zones ORDER BY sort_order, name")]

    # ── Reports ───────────────────────────────────────────────────────────────────

    # Keyword constructors with defaults (`Report(category = "empty_flat", …)`);
    # SearchLight builds empty instances with `Report()` before hydrating them.
    # UUIDs that may be NULL are kept as strings: Union{DbId, Nothing} breaks
    # SearchLight's hydration.
    Base.@kwdef mutable struct Report <: AbstractModel
        id::DbId = DbId()
        status::String = "pending"
        category::String = "other"
        zone::Union{String, Nothing} = nothing
        street::Union{String, Nothing} = nothing
        street_number::Union{String, Nothing} = nothing
        floor::Union{String, Nothing} = nothing
        door::Union{String, Nothing} = nothing
        postal_code::Union{String, Nothing} = nothing
        latitude::Union{Float64, Nothing} = nothing
        longitude::Union{Float64, Nothing} = nothing
        osm_building_id::Union{Int64, Nothing} = nothing
        public_description::Union{String, Nothing} = nothing
        internal_notes::Union{String, Nothing} = nothing
        source_type::Union{String, Nothing} = nothing
        evidence_url::Union{String, Nothing} = nothing
        submitter_email::Union{String, Nothing} = nothing
        submitter_ip_hash::Union{String, Nothing} = nothing
        report_scope::String = "flat"
        units_affected::Union{Int, Nothing} = nothing
        license_number::Union{String, Nothing} = nothing   # REAT licence (see ReatLink)
        reat_unlisted_on::Union{Date, Nothing} = nothing   # checked: not in the REAT
        months_vacant::Union{Int, Nothing} = nothing
        observed_year::Union{Int, Nothing} = nothing
        created_at::DateTime = now()
        updated_at::DateTime = now()
        reviewed_at::Union{DateTime, Nothing} = nothing
        reviewed_by::Union{String, Nothing} = nothing
    end

    SearchLight.table(::Type{Report}) = "reports"

    Base.@kwdef mutable struct ReportEvent <: AbstractModel
        id::DbId = DbId()
        report_id::DbId = DbId()
        user_id::Union{String, Nothing} = nothing
        event_type::String = ""
        old_status::Union{String, Nothing} = nothing
        new_status::Union{String, Nothing} = nothing
        note::Union{String, Nothing} = nothing
        created_at::DateTime = now()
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
        # Union{T, Nothing} → T, to convert numeric types (e.g. Int32 → Int64)
        inner = Base.nonnothingtype(fieldtype(typeof(m), ex.field))
        val = try
            convert(inner, ex.value)
        catch
            ex.value
        end
        setfield!(m, ex.field, val)
        return m
    end

    """
        set_report_status!(report, new_status, reviewer_id, note) -> ReportEvent

    Change the status in place and return the audit event; the caller saves
    both. `reviewer_id` is the staff user's id as a string, or `nothing`.
    """
    function set_report_status!(
            report::Report, new_status::String, reviewer_id::Union{String, Nothing}, note,
        )::ReportEvent
        event = ReportEvent(
            report_id = report.id,
            user_id = reviewer_id,
            event_type = "status_change",
            old_status = report.status,
            new_status = new_status,
            note = nonblank(note),
        )
        report.status = new_status
        report.reviewed_at = now()
        report.reviewed_by = reviewer_id
        return event
    end

    # Fields staff edit on the report page, with the type of the numeric ones.
    const TEXT_FIELDS = (
        :zone, :street, :street_number, :floor, :door, :postal_code, :license_number,
        :public_description, :internal_notes, :evidence_url,
    )
    const NUMBER_FIELDS = (
        :latitude => Float64, :longitude => Float64, :units_affected => Int,
        :months_vacant => Int, :observed_year => Int,
    )

    """
        edit_report!(report, form) -> report

    Apply the admin edit form (field name → submitted string). A field absent
    from `form` is left alone and an emptied one is cleared, except category
    and scope, which are required. A number that does not parse keeps the old
    value. Saving can still fail on the location constraint (e.g. a point
    report without coordinates).
    """
    function edit_report!(report::Report, form::AbstractDict)
        for key in (:category, :report_scope)
            v = nonblank(get(form, key, nothing))
            isnothing(v) || setproperty!(report, key, v)
        end
        for key in TEXT_FIELDS
            haskey(form, key) && setproperty!(report, key, nonblank(form[key]))
        end
        for (key, T) in NUMBER_FIELDS
            haskey(form, key) || continue
            s = nonblank(form[key])
            v = isnothing(s) ? nothing : tryparse(T, s)
            (isnothing(s) || !isnothing(v)) && setproperty!(report, key, v)
        end
        return report
    end

    "Street and number as one line, e.g. \"Rúa do Franco 42\"; empty when unknown."
    function format_address(r::Report)::String
        return join(filter(!isnothing, [r.street, r.street_number]), " ")
    end

    # Zone-scope reports have no point, so their geometry is null (valid GeoJSON);
    # consumers that only draw points skip them. Labels use the default locale (gl)
    # so the output is deterministic and cacheable.
    #
    # `reat` says how the report relates to the registry: "listed" (linked to a
    # licence in the current REAT, `listed`), "unlisted" (staff checked on
    # `reat_checked`: no licence) or "". A licence is only published when it
    # is current, never as typed by the person reporting.
    function public_geojson(
            reports::Vector{Report};
            categories::Vector{Category} = Category[],
            zones::Vector{Zone} = Zone[],
            listed::AbstractSet{String} = Set{String}(),
        )::Dict
        features = map(reports) do r
            has_point = !isnothing(r.latitude) && !isnothing(r.longitude)
            cat = findfirst(c -> c.slug == r.category, categories)
            is_listed = !isnothing(r.license_number) && r.license_number in listed
            reat = is_listed ? "listed" : !isnothing(r.reat_unlisted_on) ? "unlisted" : ""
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
                    "license_number" => is_listed ? r.license_number : "",
                    "reat" => reat,
                    "reat_checked" => reat == "unlisted" ? string(r.reat_unlisted_on) : "",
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
        "license_number", "reat_unlisted_on", "public_description", "internal_notes", "source_type",
        "evidence_url", "created_at", "reviewed_at",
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
                r.months_vacant, r.license_number, r.reat_unlisted_on, r.public_description, r.internal_notes,
                r.source_type, r.evidence_url, r.created_at, r.reviewed_at,
            ]
            println(io, join(csv_cell.(row), ","))
        end
        return String(take!(io))
    end

    "Number of reports per status with the same filters (for the list tabs)."
    function status_counts(; filters...)
        clauses, values = report_filters(; filters...)
        where = positional(join(clauses, " AND "))
        rows = query(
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
