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
    using Unicode
    using HTTP
    using JSON3
    using SearchLight
    using SearchLightPostgreSQL: LibPQ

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

    # Split one delimited line (REAT: `;`), honouring double quotes ("" is a
    # literal quote). Quoted fields cannot span lines; neither file needs that.
    function split_fields(line::AbstractString; delim::Char = ';')::Vector{String}
        fields = String[]
        buf = IOBuffer()
        inquotes = false
        chars = collect(line)
        i = 1
        while i <= length(chars)
            c = chars[i]
            if inquotes
                if c == '"'
                    if i < length(chars) && chars[i + 1] == '"'
                        write(buf, '"')
                        i += 1
                    else
                        inquotes = false
                    end
                else
                    write(buf, c)
                end
            elseif c == '"'
                inquotes = true
            elseif c == delim
                push!(fields, String(take!(buf)))
            else
                write(buf, c)
            end
            i += 1
        end
        push!(fields, String(take!(buf)))
        return fields
    end

    # The source pads values with irregular whitespace ("6F  - SANTIAGO").
    clean(s::AbstractString) = (t = replace(strip(s), r"\s+" => " "); isempty(t) ? nothing : t)

    parse_int(s) = (t = clean(s); isnothing(t) ? nothing : tryparse(Int, t))
    parse_coord(s) = (t = clean(s); isnothing(t) ? nothing : tryparse(Float64, replace(t, ',' => '.')))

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
            field(name) = f[col[name]]
            muni = clean(field("municipio"))
            isnothing(muni) && continue
            !isnothing(want) && uppercase(muni) != want && continue
            license = clean(field("signatura"))
            if isnothing(license)
                skipped += 1
                continue
            end
            push!(
                rows,
                Accommodation(
                    license,
                    something(clean(field("tipo")), ""),
                    clean(field("categoria")),
                    clean(field("denominacion")),
                    parse_int(field("habitaciones")),
                    parse_int(field("plazas")),
                    clean(field("direccion")),
                    clean(field("parroquia")),
                    clean(field("lugar")),
                    clean(field("codigo_postal")),
                    muni,
                    parse_coord(field("latitud")),
                    parse_coord(field("longitud")),
                ),
            )
        end
        return (snapshot, rows, skipped)
    end

    """
        load_accommodations!(snapshot, rows)

    Replace the contents of `registered_accommodations` with `rows`, in one
    transaction, so the table always mirrors a single REAT snapshot.
    """
    function load_accommodations!(snapshot::Date, rows::Vector{Accommodation})
        conn = SearchLight.connection()
        LibPQ.execute(conn, "BEGIN")
        try
            LibPQ.execute(conn, "DELETE FROM registered_accommodations")
            sql = """
            INSERT INTO registered_accommodations
              (license_number, snapshot, type, category, name, rooms, beds, address,
               parish, locality, postal_code, municipality, latitude, longitude)
            VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7, \$8, \$9, \$10, \$11, \$12, \$13, \$14)
            """
            stmt = LibPQ.prepare(conn, sql)
            for r in rows
                params = Any[
                    r.license_number, string(snapshot), r.type, r.category, r.name,
                    r.rooms, r.beds, r.address, r.parish, r.locality, r.postal_code,
                    r.municipality, r.latitude, r.longitude,
                ]
                # LibPQ binds `missing` as SQL NULL
                LibPQ.execute(stmt, map(x -> something(x, missing), params))
            end
            LibPQ.execute(conn, "COMMIT")
        catch
            LibPQ.execute(conn, "ROLLBACK")
            rethrow()
        end
        return length(rows)
    end

    # ── Geocoding ─────────────────────────────────────────────────────────────
    # The REAT has no coordinates for VUTs, so their addresses are geocoded
    # with Photon (OpenStreetMap data), the best of the geocoders compared on
    # these addresses. Results go to `accommodation_positions`, which imports
    # never replace: an address is geocoded again only when the REAT changes
    # it, and a position set by staff (source 'manual') is never touched.

    const PHOTON_URL = "https://photon.komoot.io/api/"
    const USER_AGENT = "viviendas (+https://github.com/davide-grheco/viviendas)"
    # Generous box around the municipality; a result outside it is a wrong match.
    const SANTIAGO_BBOX = (lat = (42.78, 42.98), lon = (-8.68, -8.4))

    in_santiago(lat, lon) =
        SANTIAGO_BBOX.lat[1] <= lat <= SANTIAGO_BBOX.lat[2] &&
        SANTIAGO_BBOX.lon[1] <= lon <= SANTIAGO_BBOX.lon[2]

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
        geocode_query(a) -> String or nothing

    Free-text Photon query for an accommodation: street and number if the
    address has a street, otherwise the hamlet or parish with the number.
    """
    function geocode_query(a::Accommodation)
        street, number = parse_street(a.address)
        place = something(street, place_name(a.locality), place_name(a.parish), Some(nothing))
        isnothing(place) && return nothing
        head = join(filter(!isnothing, [place, number]), " ")
        tail = join(filter(!isnothing, [a.postal_code, "Santiago de Compostela"]), " ")
        return "$head, $tail"
    end

    "The street (or, for rural entries, place) a geocoding result must be on."
    function geocode_expect(a::Accommodation)
        street, _ = parse_street(a.address)
        return something(street, place_name(a.locality), place_name(a.parish), Some(nothing))
    end

    # Street types and small words, ignored when comparing street names.
    const STREET_WORDS = Set(
        split(
            "rua r calle c avenida avda av praza plaza prz pza travesia trav lugar camino " *
                "carretera estrada ruela rolda ronda paseo pasaxe pasaje costa " *
                "do da dos das de del la el los las o a os as e y"
        )
    )

    fold(s) = Unicode.normalize(s; stripmark = true, casefold = true)
    street_words(s) = [t for t in split(replace(fold(s), r"[^a-z0-9]+" => " ")) if !(t in STREET_WORDS)]

    function edit_distance(a::AbstractString, b::AbstractString)
        a, b = collect(a), collect(b)
        d = collect(0:length(b))
        for i in 1:length(a)
            prev, d[1] = d[1], i
            for j in 1:length(b)
                prev, d[j + 1] = d[j + 1], min(d[j + 1] + 1, d[j] + 1, prev + (a[i] == b[j] ? 0 : 1))
            end
        end
        return d[end]
    end

    # Equal, or (for longer words) one letter apart per five, which absorbs
    # Galician/Spanish spellings: "argentina" ~ "arxentina", "caldereria" ~ "caldeireria".
    same_word(a, b) = a == b ||
        (min(length(a), length(b)) >= 5 && edit_distance(a, b) <= max(1, min(length(a), length(b)) ÷ 5))

    """
        same_street(asked, found) -> Bool

    Whether a geocoder result's street or name `found` is the street that was
    `asked` for: it must contain the asked street's significant words (two of
    them, if there are two or more). Guards against matches on other parts of
    the query, e.g. "Santiago de Compostela" matching the railway station.
    """
    function same_street(asked, found)
        (isnothing(asked) || isnothing(found)) && return false
        a, f = street_words(asked), street_words(found)
        isempty(a) && return true
        shared = count(w -> any(g -> same_word(w, g), f), a)
        return shared >= min(2, length(a))
    end

    # "41 A" / "41A" / "41" → "41a" / "41"
    norm_number(s) = isnothing(s) ? nothing : lowercase(replace(string(s), r"\s+" => ""))

    """
        parse_photon(body; expect = nothing, number = nothing) -> (lat, lon, accuracy) or nothing

    Pick a result from Photon's GeoJSON answer (several candidates). Results
    outside Santiago, or (with `expect`) on a different street than the one
    asked for, are skipped. A candidate on the right street with the asked
    house `number` is a 'house' hit; otherwise the first candidate on the right
    street is 'approximate'. Without `expect`, the first result in Santiago.
    """
    function parse_photon(body::AbstractString; expect = nothing, number = nothing)
        matches = []
        for f in get(JSON3.read(body), :features, [])
            lon, lat = Float64.(f.geometry.coordinates)
            in_santiago(lat, lon) || continue
            p = f.properties
            if !isnothing(expect)
                names = [string(p[k]) for k in (:street, :name, :locality) if haskey(p, k)]
                any(n -> same_street(expect, n), names) || continue
            end
            housenumber = haskey(p, :housenumber) ? norm_number(p.housenumber) : nothing
            push!(matches, (lat, lon, housenumber))
        end
        isempty(matches) && return nothing
        want = norm_number(number)
        exact = findfirst(m -> !isnothing(want) && m[3] == want, matches)
        !isnothing(exact) && return (matches[exact][1], matches[exact][2], "house")
        lat, lon, housenumber = first(matches)
        # No number asked (expect-less queries): trust Photon's own precision
        accuracy = isnothing(want) && isnothing(expect) && !isnothing(housenumber) ? "house" : "approximate"
        return (lat, lon, accuracy)
    end

    function photon_geocode(query::AbstractString, expect = nothing, number = nothing)
        url = PHOTON_URL * "?" * HTTP.escapeuri(["q" => query, "limit" => "5", "lat" => "42.878", "lon" => "-8.544"])
        resp = HTTP.get(url, ["User-Agent" => USER_AGENT]; connect_timeout = 15, request_timeout = 30)
        return parse_photon(String(resp.body); expect, number)
    end

    """
        needs_geocoding(a, existing) -> Bool

    `existing` is the stored position as (source, geocoded_address), or
    `nothing`. Entries the REAT already places, manual positions, and addresses
    geocoded before (hit or miss) are skipped.
    """
    function needs_geocoding(a::Accommodation, existing)
        isnothing(a.latitude) || return false
        isnothing(existing) && return true
        source, geocoded_address = existing
        return source != "manual" && geocoded_address != a.address
    end

    """
        geocode_missing!(rows; geocode = photon_geocode, pause = 1.0) -> counts

    Geocode the entries that need it and store the results, at most one
    request per `pause` seconds (Photon's fair-use limit). Returns a
    NamedTuple of counts for the import log.
    """
    function geocode_missing!(
            rows::Vector{Accommodation}; geocode = photon_geocode, pause = 1.0, regeocode = false,
        )
        conn = SearchLight.connection()
        res = LibPQ.execute(conn, "SELECT license_number, source, geocoded_address FROM accommodation_positions")
        existing = Dict(
            res[i, 1] => (res[i, 2], coalesce(res[i, 3], nothing)) for i in 1:LibPQ.num_rows(res)
        )
        # The WHERE keeps a manual position even if staff set one mid-import.
        stmt = LibPQ.prepare(
            conn, """
            INSERT INTO accommodation_positions
              (license_number, source, accuracy, latitude, longitude, geocoded_address)
            VALUES (\$1, 'photon', \$2, \$3, \$4, \$5)
            ON CONFLICT (license_number) DO UPDATE SET
              accuracy = EXCLUDED.accuracy, latitude = EXCLUDED.latitude,
              longitude = EXCLUDED.longitude, geocoded_address = EXCLUDED.geocoded_address
            WHERE accommodation_positions.source <> 'manual'
            """
        )
        # `regeocode`: redo every geocoded position (e.g. after a fix to the
        # matching rules). Manual positions are still never touched.
        todo = filter(rows) do a
            e = get(existing, a.license_number, nothing)
            regeocode && isnothing(a.latitude) && !isnothing(e) && e[1] != "manual" ? true : needs_geocoding(a, e)
        end
        counts = Dict("house" => 0, "approximate" => 0, "none" => 0, "failed" => 0)
        for (i, a) in enumerate(todo)
            i > 1 && sleep(pause)
            query = geocode_query(a)
            hit = try
                isnothing(query) ? nothing : geocode(query, geocode_expect(a), last(parse_street(a.address)))
            catch ex
                # A network error is not a miss: store nothing, retry next import.
                @warn "Geocoding failed" a.license_number query exception = ex
                counts["failed"] += 1
                continue
            end
            lat, lon, accuracy = something(hit, (missing, missing, "none"))
            counts[accuracy] += 1
            LibPQ.execute(stmt, [a.license_number, accuracy, lat, lon, something(a.address, missing)])
        end
        return (
            geocoded = length(todo), house = counts["house"], approximate = counts["approximate"],
            not_found = counts["none"], failed = counts["failed"],
        )
    end

end
