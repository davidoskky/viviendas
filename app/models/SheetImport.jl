__precompile__(false)
module SheetImport

    # Bulk import of field-mapping sheets (the association's spreadsheet:
    # Zona/Barrio · Rúa · Nº · Piso · Porta · Letra · Código Postal ·
    # Categoria 1 · Categoría 2 · Observacións), exported as CSV.
    #
    # Rows become *pending* reports (nothing public until approved in admin),
    # or approved ones when the sheet was already validated (`approve`).
    # Mapping:
    #   Categoria 1 → scope (Piso Concreto: flat, Edificio: building, Lugar
    #     Público: place); a row without a street is a zone observation.
    #   Categoría 2 → category; "Outro" is inferred from the observation text.
    #   Addresses are geocoded with Photon (see ReatImport).
    # Every adjustment is recorded in the report's internal notes.

    using Dates
    using Unicode
    using SearchLight
    using ReportModel
    using ReatImport: split_fields, photon_geocode

    export SheetRow, Plan, parse_sheet, plan_row, plan_sheet, run_import

    struct SheetRow
        line::Int
        zone::Union{String, Nothing}
        street::Union{String, Nothing}
        number::Union{String, Nothing}
        floor::Union{String, Nothing}
        door::Union{String, Nothing}
        postal_code::Union{String, Nothing}
        kind::Union{String, Nothing}       # Categoria 1
        category::Union{String, Nothing}   # Categoría 2
        observation::Union{String, Nothing}
    end

    "What a row will become, before geocoding."
    struct Plan
        row::SheetRow
        scope::String
        category::String
        zone::Union{String, Nothing}
        observed_year::Union{Int, Nothing}
        query::Union{String, Nothing}      # geocoding query; nothing for zone scope
        notes::Vector{String}
    end

    clean(s) = (t = replace(strip(s), r"\s+" => " "); isempty(t) || uppercase(t) in ("N/A", "-") ? nothing : String(t))
    fold(s) = Unicode.normalize(s; stripmark = true, casefold = true)

    """
        parse_sheet(text) -> Vector{SheetRow}

    Parse the CSV export. The header row may be anywhere (the sheet is often
    sorted with it); rows with nothing but a zone name are skipped.
    """
    function parse_sheet(text::AbstractString)
        rows = SheetRow[]
        text = chopprefix(text, "﻿")  # Excel's UTF-8 byte-order mark
        for (i, line) in enumerate(split(text, r"\r?\n"))
            isempty(strip(line)) && continue
            f = split_fields(line; delim = ',')
            length(f) < 10 && append!(f, fill("", 10 - length(f)))
            fold(strip(f[1])) == fold("Zona/Barrio") && continue
            v = clean.(f[1:10])
            all(isnothing, v[2:10]) && continue
            door = join(filter(!isnothing, v[5:6]), " ")
            push!(rows, SheetRow(i, v[1], v[2], v[3], v[4], isempty(door) ? nothing : door, v[7], v[8], v[9], v[10]))
        end
        return rows
    end

    const SCOPES = Dict("piso concreto" => "flat", "edificio" => "building", "lugar publico" => "place")
    const CATEGORIES = Dict(
        "piso turistico s/l" => "tourist_flat_unlicensed",
        "espazo comunitario" => "community_space",
        "espazo comunitario pechado" => "community_space_closed",
    )
    # For "Outro": first match on the observation wins.
    const KEYWORDS = [
        r"inmobiliari|imobiliari" => "real_estate_agency",
        r"infravivenda" => "substandard_housing",
        r"proteccion oficial" => "lost_social_housing",
        r"subid|subas|alug|alquil" => "rent_abuse",
        r"comercia|turistic|albergue|souvenir" => "touristification",
    ]

    function infer_category(observation)
        isnothing(observation) && return "other"
        text = fold(observation)
        for (re, slug) in KEYWORDS
            occursin(re, text) && return slug
        end
        return "other"
    end

    # "Parroq. Laraño", "Figueiras/ Pedroso", "Galeras " → a zone slug
    function match_zone(name, zones)
        isnothing(name) && return nothing
        key(s) = replace(fold(s), r"^parroq\.?\s*" => "", r"[^a-z0-9]+" => " ") |> strip
        k = key(name)
        i = findfirst(z -> key(z.name) == k, zones)
        return isnothing(i) ? nothing : zones[i].slug
    end

    """
        plan_row(row, categories, zones) -> Plan

    Decide scope, category, zone and geocoding query for one sheet row.
    """
    function plan_row(row::SheetRow, categories, zones)
        notes = String[]
        zone = match_zone(row.zone, zones)
        !isnothing(row.zone) && isnothing(zone) && push!(notes, "zona non recoñecida: $(row.zone)")

        kind = isnothing(row.kind) ? nothing : fold(row.kind)
        scope = get(SCOPES, kind, "place")
        isnothing(row.kind) && push!(notes, "sen Categoria 1: tratado como lugar")

        cat2 = isnothing(row.category) ? nothing : fold(row.category)
        category = get(CATEGORIES, cat2, nothing)
        if isnothing(category)
            category = infer_category(row.observation)
            category != "other" && push!(notes, "categoría deducida do texto ($(something(row.category, "sen categoría")))")
        end

        # No street: an observation about the zone
        if isnothing(row.street)
            scope = "zone"
        end
        cat = categories[findfirst(c -> c.slug == category, categories)]
        if !ReportModel.allows_scope(cat, scope)
            if scope == "zone"
                push!(notes, "categoría orixinal $(category) non admite zona: gardado como 'other'")
                category = "other"
            else
                alt = first(Base.filter(!=("zone"), cat.scopes))
                push!(notes, "alcance $(scope) → $(alt) (o que admite $(category))")
                scope = alt
            end
        end

        m = isnothing(row.observation) ? nothing : match(r"\((\d{4})\)", row.observation)
        year = isnothing(m) ? nothing : parse(Int, m[1])

        query = nothing
        if scope != "zone"
            number = isnothing(row.number) || occursin(r"^S/?N$"i, row.number) ? nothing : row.number
            head = join(Base.filter(!isnothing, [row.street, number]), " ")
            tail = join(Base.filter(!isnothing, [row.postal_code, "Santiago de Compostela"]), " ")
            query = "$head, $tail"
        end
        return Plan(row, scope, category, zone, year, query, notes)
    end

    """
        to_report(plan, hit) -> Report or nothing

    Build the pending report from a plan and its geocoding result
    (lat, lon, accuracy) or nothing. A point that cannot be placed falls back
    to a zone observation when the row has a zone; otherwise it is skipped.
    """
    function to_report(p::Plan, hit; source_file = "", approve = false)
        notes = copy(p.notes)
        scope, lat, lon = p.scope, nothing, nothing
        if scope != "zone"
            if isnothing(hit)
                # Kept as a zone observation so it is not lost, but left pending
                # (even with `approve`) for staff to place it in admin.
                isnothing(p.zone) && return nothing
                push!(notes, "REVISAR: enderezo non atopado ($(p.query)); gardado como zona, sitúao e corrixe o alcance")
                scope = "zone"
                approve = false
            else
                lat, lon, accuracy = hit
                accuracy == "approximate" && push!(notes, "posición aproximada (rúa): revisar o número")
            end
        end
        header = "Importado da folla de mapeo $(source_file) (liña $(p.row.line))." *
            (approve ? " Aprobado na importación: folla xa validada." : "")
        return ReportModel.Report(
            status = approve ? "approved" : "pending",
            reviewed_at = approve ? now() : nothing,
            report_scope = scope,
            category = p.category,
            zone = p.zone,
            street = p.row.street,
            street_number = p.row.number,
            floor = p.row.floor,
            door = p.row.door,
            postal_code = p.row.postal_code,
            latitude = lat,
            longitude = lon,
            observed_year = p.observed_year,
            public_description = p.row.observation,
            internal_notes = join([header; notes], "\n"),
            source_type = "field_observation",
        )
    end

    "Plans for every row of a sheet, with the current categories and zones (no geocoding)."
    plan_sheet(text) = let categories = load_categories(), zones = load_zones()
        [plan_row(r, categories, zones) for r in parse_sheet(text)]
    end

    """
        run_import(text; approve, source, dry_run, pause, geocode, on_row) -> NamedTuple

    Import a sheet: plan each row, geocode it (one request per `pause`
    seconds), save the report unless `dry_run`. `on_row(i, n, result)` is
    called after each row, for progress. Returns the per-row results and
    counts. Used by scripts/import_sheet.jl and Admin › Import.
    """
    function run_import(
            text::AbstractString; approve = false, source = "", dry_run = false, pause = 1.0,
            geocode = photon_geocode, on_row = (i, n, result) -> nothing,
        )
        plans = plan_sheet(text)
        results = []
        created = skipped = to_review = 0
        for (i, p) in enumerate(plans)
            hit = nothing
            if !isnothing(p.query)
                i > 1 && sleep(pause)  # Photon fair use
                hit = try
                    geocode(p.query, p.row.street, p.row.number)
                catch ex
                    @warn "Geocoding failed" p.query exception = ex
                    nothing
                end
            end
            report = to_report(p, hit; source_file = source, approve)
            if isnothing(report)
                skipped += 1
            else
                report.status == "pending" && approve && (to_review += 1)
                dry_run || (SearchLight.save!(report); created += 1)
            end
            result = (
                line = p.row.line, plan = p, report,
                accuracy = isnothing(hit) ? nothing : hit[3],
            )
            push!(results, result)
            on_row(i, length(plans), result)
        end
        return (; results, created, skipped, to_review)
    end

end
