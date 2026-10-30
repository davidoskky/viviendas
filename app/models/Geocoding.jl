__precompile__(false)
module Geocoding

    # Addresses → map positions with Photon (OpenStreetMap data), the best of
    # the geocoders compared on Santiago's addresses. Used by both importers:
    # the REAT (VUTs have no coordinates) and the field-mapping sheets.
    #
    # Photon returns a few candidates for a free-text query; a candidate only
    # counts if it is in Santiago and on the street that was asked for, which
    # guards against matches on other parts of the query (e.g. "Santiago de
    # Compostela" matching the railway station).

    using HTTP
    using JSON3
    using TextUtils: fold

    export address_query, photon_geocode, parse_photon, same_street, distance_m

    const PHOTON_URL = "https://photon.komoot.io/api/"
    const USER_AGENT = "viviendas (+https://github.com/davide-grheco/viviendas)"
    # Generous box around the municipality; a result outside it is a wrong match.
    const SANTIAGO_BBOX = (lat = (42.78, 42.98), lon = (-8.68, -8.4))

    in_santiago(lat, lon) =
        SANTIAGO_BBOX.lat[1] <= lat <= SANTIAGO_BBOX.lat[2] &&
        SANTIAGO_BBOX.lon[1] <= lon <= SANTIAGO_BBOX.lon[2]

    """
        address_query(place, number, postal_code) -> String

    Free-text query: "Rúa do Franco 42, 15702 Santiago de Compostela". `number`
    and `postal_code` may be `nothing`.
    """
    function address_query(place::AbstractString, number, postal_code)
        head = join(filter(!isnothing, [place, number]), " ")
        tail = join(filter(!isnothing, [postal_code, "Santiago de Compostela"]), " ")
        return "$head, $tail"
    end

    # Street types and small words, ignored when comparing street names.
    const STREET_WORDS = Set(
        split(
            "rua r calle c avenida avda av praza plaza prz pza travesia trav lugar camino " *
                "carretera estrada ruela rolda ronda paseo pasaxe pasaje costa " *
                "do da dos das de del la el los las o a os as e y"
        )
    )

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
    them, if there are two or more).
    """
    function same_street(asked, found)
        (isnothing(asked) || isnothing(found)) && return false
        a, f = street_words(asked), street_words(found)
        isempty(a) && return true
        shared = count(w -> any(g -> same_word(w, g), f), a)
        return shared >= min(2, length(a))
    end

    "Distance in metres between two points (haversine; plenty for a city)."
    function distance_m(lat1, lon1, lat2, lon2)
        φ1, φ2 = deg2rad(lat1), deg2rad(lat2)
        a = sin((φ2 - φ1) / 2)^2 + cos(φ1) * cos(φ2) * sin(deg2rad(lon2 - lon1) / 2)^2
        return 2 * 6_371_000 * asin(sqrt(a))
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

    """
        photon_geocode(query, expect = nothing, number = nothing) -> (lat, lon, accuracy) or nothing

    Ask Photon for `query` (see `address_query`), biased towards Santiago, and
    pick a result with `parse_photon`. Throws on network errors, which callers
    treat differently from "not found".
    """
    function photon_geocode(query::AbstractString, expect = nothing, number = nothing)
        url = PHOTON_URL * "?" * HTTP.escapeuri(["q" => query, "limit" => "5", "lat" => "42.878", "lon" => "-8.544"])
        resp = HTTP.get(url, ["User-Agent" => USER_AGENT]; connect_timeout = 15, request_timeout = 30)
        return parse_photon(String(resp.body); expect, number)
    end

end
