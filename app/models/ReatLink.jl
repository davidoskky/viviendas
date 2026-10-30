__precompile__(false)
module ReatLink

    # Links between the Sindicato's reports and the REAT registry. A report
    # either names the licence it is about (`reports.license_number`) or
    # records that staff checked and found none (`reports.reat_unlisted_on`),
    # which is what lets the map say a tourist flat is not registered.
    #
    # Staff confirm every link: suggestions come from the address (street and
    # number, down to floor and door when both sides have them) and from
    # distance, but REAT positions of tourist flats are often approximate.

    using Dates
    using Db: query
    using Geocoding: same_street, distance_m
    using ReatImport: parse_street
    using TextUtils: fold, nonblank

    export normalize_license, license_status, reat_suggestions, linked_reports, listed_licenses

    """
        normalize_license(s) -> String or nothing

    A licence as the REAT writes it: "vut co 11222" → "VUT-CO-011222". Text
    that does not look like a licence is only uppercased.
    """
    function normalize_license(s)
        t = nonblank(s)
        isnothing(t) && return nothing
        m = match(r"^([A-Z]{1,3})[\s-]*([A-Z]{2})[\s-]*0*(\d{1,6})$", uppercase(t))
        return isnothing(m) ? uppercase(t) : "$(m[1])-$(m[2])-$(lpad(m[3], 6, '0'))"
    end

    """
        license_status(license) -> (; entry, last_seen)

    `entry`: the licence's row in the current REAT (accommodation_map), or
    `nothing`. `last_seen`: when it is not current, the last kept snapshot
    that had it (`nothing` if none did).
    """
    function license_status(license::AbstractString)
        rows = query("SELECT * FROM accommodation_map WHERE license_number = \$1", [license])
        !isempty(rows) && return (entry = only(rows), last_seen = nothing)
        seen = only(query("SELECT max(snapshot) AS d FROM reat_history WHERE license_number = \$1", [license]))[:d]
        return (entry = nothing, last_seen = seen)
    end

    "Licences in the current REAT, to tell the public map which links are current."
    listed_licenses() = Set{String}(r[:license_number] for r in query("SELECT license_number FROM registered_accommodations"))

    "Reports linked to a licence (any status), newest first."
    linked_reports(license::AbstractString) = query(
        """
        SELECT id::text AS id, status::text AS status, category, street, street_number, floor, door
        FROM reports WHERE license_number = \$1 ORDER BY created_at DESC
        """,
        [license],
    )

    # ── Suggestions ──────────────────────────────────────────────────────────

    # Floor and door ("PISO 2º LETRA C", "PISO BAIXO LETRA IZDA.")
    function parse_unit(address)
        isnothing(address) && return (nothing, nothing)
        floor = match(r"\bPISO\s+(.+?)(?=\s+LETRA\b|,|$)", address)
        door = match(r"\bLETRA\s+(.+?)\s*$", address)
        return (isnothing(floor) ? nothing : floor[1], isnothing(door) ? nothing : door[1])
    end

    # Comparable form of a floor or door: "2º" → "2", "Baixo" → "0", "Dta." → "d"
    const UNIT_WORDS = Dict(
        "baixo" => "0", "bajo" => "0", "bj" => "0", "dta" => "d", "dcha" => "d", "dereita" => "d",
        "derecha" => "d", "izda" => "i", "esquerda" => "i", "izquierda" => "i",
    )
    function norm_unit(s)
        isnothing(s) && return nothing
        t = replace(fold(s), r"[^a-z0-9]" => "")
        return isempty(t) ? nothing : get(UNIT_WORDS, t, t)
    end

    # House numbers compared by their digits: "1-3" ~ "1", "2-A" ~ "2"
    leading_number(s) = (m = isnothing(s) ? nothing : match(r"\d+", s); isnothing(m) ? nothing : m.match)

    # Within this distance a REAT entry is suggested even without an address match.
    const NEARBY_M = 40.0

    """
        reat_suggestions(report; limit = 8) -> Vector

    REAT entries that may be what `report` is about, best first. `match` is
    `:flat` (same street, number, floor and door), `:building` (same street
    and number) or `:nearby` (within $(Int(NEARBY_M)) m). `distance` is in
    metres, or `nothing` without positions; `approximate` when the REAT
    entry's position is only its street. The licence already linked is left out.
    """
    function reat_suggestions(report; limit = 8)
        has_point = !isnothing(report.latitude) && !isnothing(report.longitude)
        isnothing(report.street) && !has_point && return []
        number = leading_number(report.street_number)
        floor, door = norm_unit(report.floor), norm_unit(report.door)
        found = []
        for e in query("SELECT * FROM accommodation_map")
            e[:license_number] == report.license_number && continue
            distance = has_point && !isnothing(e[:latitude]) ?
                distance_m(report.latitude, report.longitude, e[:latitude], e[:longitude]) : nothing
            kind = nothing
            street, e_number = parse_street(e[:address])
            if !isnothing(report.street) && !isnothing(number) && leading_number(e_number) == number &&
                    same_street(report.street, street)
                e_floor, e_door = norm_unit.(parse_unit(e[:address]))
                same_unit = !isnothing(floor) && floor == e_floor && (isnothing(door) || door == e_door)
                kind = same_unit ? :flat : :building
            elseif !isnothing(distance) && distance <= NEARBY_M
                kind = :nearby
            end
            isnothing(kind) && continue
            push!(
                found, (
                    license = e[:license_number], type = e[:type], name = e[:name], address = e[:address],
                    match = kind, distance, approximate = e[:position_accuracy] == "approximate",
                ),
            )
        end
        rank = Dict(:flat => 1, :building => 2, :nearby => 3)
        sort!(found; by = s -> (rank[s.match], something(s.distance, Inf)))
        return first(found, limit)
    end

end
