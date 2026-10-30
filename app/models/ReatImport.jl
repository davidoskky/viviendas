__precompile__(false)
module ReatImport

    # Import of Turismo de Galicia's monthly REAT accommodation directory into
    # `registered_accommodations`. Source (CC BY-SA 4.0), see
    # https://aei.turismo.gal/es/rexistro-de-empresas-e-actividades-turisticas
    #
    # File format: UTF-8, a few preamble lines (one holds "Fecha de referencia:
    # YYYY-MM-DD"), then a `;`-separated header and rows. Text fields are quoted,
    # numbers are not, coordinates use a decimal comma ("-8,54352").

    using Dates
    using Db: query, transaction
    using Geocoding: address_query, photon_geocode
    using TextUtils: squish, split_fields

    export REAT_URL, Accommodation, parse_reat, load_accommodations!, geocode_missing!

    const REAT_URL = "https://descargascdn.xunta.gal/interno/smarxa/reat_directorio-alojamientos_esp.csv"

    struct Accommodation
        license_number::String
        type::String
        category::Union{String, Nothing}
        name::Union{String, Nothing}
        rooms::Union{Int, Nothing}
        beds::Union{Int, Nothing}
        address::Union{String, Nothing}
        parish::Union{String, Nothing}
        locality::Union{String, Nothing}
        postal_code::Union{String, Nothing}
        municipality::String
        latitude::Union{Float64, Nothing}
        longitude::Union{Float64, Nothing}
    end

    # The source pads values with irregular whitespace ("6F  - SANTIAGO").
    parse_int(s) = (t = squish(s); isnothing(t) ? nothing : tryparse(Int, t))
    parse_coord(s) = (t = squish(s); isnothing(t) ? nothing : tryparse(Float64, replace(t, ',' => '.')))

    """
        parse_reat(text; municipality = "SANTIAGO DE COMPOSTELA") -> (snapshot, rows, skipped)

    Parse the REAT CSV. Keeps rows in `municipality` (case-insensitive; `nothing`
    keeps all). Rows without a licence number (public Xacobeo albergues) are
    counted in `skipped` and dropped, since the licence is the table's key.
    """
    function parse_reat(text::AbstractString; municipality = "SANTIAGO DE COMPOSTELA")
        lines = split(text, r"\r?\n")
        m = match(r"Fecha de referencia:\s*(\d{4}-\d{2}-\d{2})", text)
        isnothing(m) && error("REAT file has no \"Fecha de referencia\" line")
        snapshot = Date(m[1])

        hi = findfirst(l -> startswith(l, "\"signatura\""), lines)
        isnothing(hi) && error("REAT file has no header row")
        header = split_fields(lines[hi])
        col = Dict(name => i for (i, name) in enumerate(header))
        for name in ("signatura", "tipo", "municipio", "latitud", "longitud", "direccion")
            haskey(col, name) || error("REAT header is missing column \"$name\"")
        end

        want = isnothing(municipality) ? nothing : uppercase(municipality)
        rows = Accommodation[]
        skipped = 0
        for line in lines[(hi + 1):end]
            isempty(strip(line)) && continue
            f = split_fields(line)
            length(f) == length(header) ||
                error("REAT row has $(length(f)) fields, expected $(length(header)): $line")
            field(name) = squish(f[col[name]])
            muni = field("municipio")
            isnothing(muni) && continue
            !isnothing(want) && uppercase(muni) != want && continue
            license = field("signatura")
            if isnothing(license)
                skipped += 1
                continue
            end
            push!(
                rows,
                Accommodation(
                    license,
                    something(field("tipo"), ""),
                    field("categoria"),
                    field("denominacion"),
                    parse_int(f[col["habitaciones"]]),
                    parse_int(f[col["plazas"]]),
                    field("direccion"),
                    field("parroquia"),
                    field("lugar"),
                    field("codigo_postal"),
                    muni,
                    parse_coord(f[col["latitud"]]),
                    parse_coord(f[col["longitud"]]),
                ),
            )
        end
        return (snapshot, rows, skipped)
    end

    """
        load_accommodations!(snapshot, rows)

    Replace the contents of `registered_accommodations` with `rows`, in one
    transaction, so the table always mirrors a single REAT snapshot, and keep
    a copy in `reat_history` (re-importing a snapshot replaces its copy).
    """
    function load_accommodations!(snapshot::Date, rows::Vector{Accommodation})
        transaction() do
            query("DELETE FROM registered_accommodations")
            for r in rows
                query(
                    """
                    INSERT INTO registered_accommodations
                      (license_number, snapshot, type, category, name, rooms, beds, address,
                       parish, locality, postal_code, municipality, latitude, longitude)
                    VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7, \$8, \$9, \$10, \$11, \$12, \$13, \$14)
                    """,
                    Any[
                        r.license_number, string(snapshot), r.type, r.category, r.name,
                        r.rooms, r.beds, r.address, r.parish, r.locality, r.postal_code,
                        r.municipality, r.latitude, r.longitude,
                    ],
                )
            end
            query("DELETE FROM reat_history WHERE snapshot = \$1", [string(snapshot)])
            query(
                """
                INSERT INTO reat_history
                SELECT snapshot, license_number, type, category, name, rooms, beds, address,
                       parish, locality, postal_code, municipality, latitude, longitude
                FROM registered_accommodations
                """
            )
        end
        return length(rows)
    end

    # ── Geocoding ─────────────────────────────────────────────────────────────
    # The REAT has no coordinates for VUTs, so their addresses are geocoded
    # (see Geocoding). Results go to `accommodation_positions`, which imports
    # never replace: an address is geocoded again only when the REAT changes
    # it, and a position set by staff (source 'manual') is never touched.

    """
        parse_street(address) -> (street, number)

    Pull street and house number out of a REAT address, dropping floor, door
    and block: "CALLE PELAMIOS, Nº 16 -, PISO 1º LETRA F" → ("CALLE PELAMIOS", "16").
    Either part is `nothing` when missing (rural entries are often just "Nº 9").
    """
    function parse_street(address::Union{AbstractString, Nothing})
        isnothing(address) && return (nothing, nothing)
        s = replace(strip(address), r"\s+" => " ")
        s = first(split(s, r",?\s*\b(PISO|PLANTA|LETRA|PUERTA|ESC\.?|ESCALERA)\b"))
        s = replace(s, r"\bBLOQUE\s+\S+" => "", r"^R/\s*" => "RUA ")
        m = match(r"^(.*?)[,\s]*N[ºo°]\.?\s*([0-9]+)", s)
        if isnothing(m)
            m = match(r"^(.*?)[,\s]+([0-9]+)\b", s)
        end
        street, number = isnothing(m) ? (s, nothing) : (m[1], m[2])
        street = strip(street, [' ', ',', '-'])
        return (isempty(street) ? nothing : String(street), number)
    end

    # Parish names come as "SABUGUEIRA (SAN PAIO)": keep the place name.
    place_name(s) = isnothing(s) ? nothing : String(strip(first(split(s, '('))))

    """
        geocode_expect(a) -> String or nothing

    The street (or, for rural entries without one, the hamlet or parish) a
    geocoding result must be on.
    """
    function geocode_expect(a::Accommodation)
        street, _ = parse_street(a.address)
        return something(street, place_name(a.locality), place_name(a.parish), Some(nothing))
    end

    "Photon query for an accommodation: its street (or place) and number; nothing without either."
    function geocode_query(a::Accommodation)
        place = geocode_expect(a)
        isnothing(place) && return nothing
        return address_query(place, last(parse_street(a.address)), a.postal_code)
    end

    """
        needs_geocoding(a, existing; regeocode = false) -> Bool

    `existing` is the stored position as (source, geocoded_address), or
    `nothing`. Entries the REAT already places and manual positions are
    skipped; so are addresses geocoded before (hit or miss), unless
    `regeocode`.
    """
    function needs_geocoding(a::Accommodation, existing; regeocode = false)
        isnothing(a.latitude) || return false
        isnothing(existing) && return true
        source, geocoded_address = existing
        return source != "manual" && (regeocode || geocoded_address != a.address)
    end

    """
        geocode_missing!(rows; geocode = photon_geocode, pause = 1.0, regeocode = false) -> counts

    Geocode the entries that need it and store the results, at most one
    request per `pause` seconds (Photon's fair-use limit). `regeocode` redoes
    every geocoded position (e.g. after a fix to the matching rules); manual
    positions are still never touched. Returns a NamedTuple of counts for
    the import log.
    """
    function geocode_missing!(
            rows::Vector{Accommodation}; geocode = photon_geocode, pause = 1.0, regeocode = false,
        )
        existing = Dict(
            r[:license_number] => (r[:source], r[:geocoded_address])
                for r in query("SELECT license_number, source, geocoded_address FROM accommodation_positions")
        )
        todo = filter(a -> needs_geocoding(a, get(existing, a.license_number, nothing); regeocode), rows)
        counts = Dict("house" => 0, "approximate" => 0, "none" => 0, "failed" => 0)
        for (i, a) in enumerate(todo)
            i > 1 && sleep(pause)
            q = geocode_query(a)
            hit = try
                isnothing(q) ? nothing : geocode(q, geocode_expect(a), last(parse_street(a.address)))
            catch ex
                # A network error is not a miss: store nothing, retry next import.
                @warn "Geocoding failed" a.license_number query = q exception = ex
                counts["failed"] += 1
                continue
            end
            lat, lon, accuracy = something(hit, (nothing, nothing, "none"))
            counts[accuracy] += 1
            # The WHERE keeps a manual position even if staff set one mid-import.
            query(
                """
                INSERT INTO accommodation_positions
                  (license_number, source, accuracy, latitude, longitude, geocoded_address)
                VALUES (\$1, 'photon', \$2, \$3, \$4, \$5)
                ON CONFLICT (license_number) DO UPDATE SET
                  accuracy = EXCLUDED.accuracy, latitude = EXCLUDED.latitude,
                  longitude = EXCLUDED.longitude, geocoded_address = EXCLUDED.geocoded_address
                WHERE accommodation_positions.source <> 'manual'
                """,
                Any[a.license_number, accuracy, lat, lon, a.address],
            )
        end
        return (
            geocoded = length(todo), house = counts["house"], approximate = counts["approximate"],
            not_found = counts["none"], failed = counts["failed"],
        )
    end

end
