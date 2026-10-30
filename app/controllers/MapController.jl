__precompile__(false)
module MapController

    using Genie
    using Genie.Renderer.Html
    using Genie.Renderer.Json
    using Genie.Requests
    using HTTP
    using SearchLight

    using ReportModel
    using RegistryModel
    using ReatLink: listed_licenses

    export index, public_geojson, registry_geojson, buildings

    function index()
        return html(:map, :index, layout = :map, categories = load_categories(active_only = true))
    end

    # Bounding box of the Santiago comarca. Requests are clamped to this and capped
    # in span so the proxy below can't be used for arbitrary/global Overpass queries.
    const COMARCA_S, COMARCA_W, COMARCA_N, COMARCA_E = 42.6, -8.9, 43.1, -8.2
    const MAX_SPAN = 0.2

    _json_error(status, msg) =
        HTTP.Response(status, ["Content-Type" => "application/json"], "{\"error\":\"$msg\"}")

    # Server-side proxy for OSM building footprints. The browser calls this
    # same-origin endpoint instead of Overpass directly, which avoids the CORS
    # failures that overpass-api.de returns to browsers (it omits CORS headers on
    # rate-limited/error responses). The server reaches Overpass reliably.
    function buildings()
        s = tryparse(Float64, getpayload(:s, ""))
        w = tryparse(Float64, getpayload(:w, ""))
        n = tryparse(Float64, getpayload(:n, ""))
        e = tryparse(Float64, getpayload(:e, ""))
        any(isnothing, (s, w, n, e)) && return _json_error(400, "bad bbox")

        s = clamp(s, COMARCA_S, COMARCA_N)
        n = clamp(n, COMARCA_S, COMARCA_N)
        w = clamp(w, COMARCA_W, COMARCA_E)
        e = clamp(e, COMARCA_W, COMARCA_E)
        (s < n && w < e && (n - s) <= MAX_SPAN && (e - w) <= MAX_SPAN) ||
            return _json_error(400, "bbox out of range")

        query = "[out:json][timeout:20];way[\"building\"]($s,$w,$n,$e);(._;>;);out body;"
        return try
            resp = HTTP.post(
                "https://overpass-api.de/api/interpreter",
                ["Content-Type" => "application/x-www-form-urlencoded"],
                "data=" * HTTP.escapeuri(query);
                connect_timeout = 10,
                request_timeout = 25,
                retry = false,
            )
            HTTP.Response(
                200,
                ["Content-Type" => "application/json", "Cache-Control" => "public, max-age=300"],
                resp.body,
            )
        catch ex
            @warn "Overpass proxy failed" exception = (ex, catch_backtrace())
            _json_error(502, "upstream unavailable")
        end
    end

    function public_geojson()
        # Point features only. Zone-scope reports have no point yet, and uMap
        # (tested with 3.8.1) drops null-geometry features with an error popup
        # for map editors. They can return as polygons once zones have outlines.
        reports = filter(
            r -> !isnothing(r.latitude) && !isnothing(r.longitude),
            SearchLight.find(Report, SQLWhereExpression("status = ?", "approved")),
        )
        return Genie.Renderer.Json.json(
            ReportModel.public_geojson(
                reports; categories = load_categories(), zones = load_zones(), listed = listed_licenses(),
            );
            headers = Genie.Renderer.HTTPHeaders(["Cache-Control" => "public, max-age=300"]),
        )
    end

    # Registered tourist accommodation (REAT, Turismo de Galicia, CC BY-SA 4.0).
    # Public data; changes monthly, plus occasional position corrections.
    function registry_geojson()
        return Genie.Renderer.Json.json(
            RegistryModel.registry_geojson(registry_features());
            headers = Genie.Renderer.HTTPHeaders(["Cache-Control" => "public, max-age=300"]),
        )
    end

end
