__precompile__(false)
module RegistryModel

    # Read side of the REAT registry (`accommodation_map` view, see
    # db/init/001_initial.sql) and staff corrections to map positions.

    using SearchLight
    using SearchLightPostgreSQL: LibPQ

    export registry_entries, registry_entry, registry_features, registry_geojson,
        set_manual_position!, clear_manual_position!

    const PAGE_SIZE = 50
    # Admin list filters
    const FILTERS = ("unplaced", "approximate", "manual", "all")

    # Run a parameterised query; rows come back as Dicts with `nothing` for NULL.
    function query(sql::AbstractString, params = Any[])
        res = LibPQ.execute(SearchLight.connection(), sql, params)
        cols = Symbol.(LibPQ.column_names(res))
        return [
            Dict(c => coalesce(res[i, j], nothing) for (j, c) in enumerate(cols))
                for i in 1:LibPQ.num_rows(res)
        ]
    end

    """
        registry_entries(; filter = "all", search = "", page = 1) -> (rows, has_next)

    Admin list. `filter`: "unplaced" (no position), "approximate" (geocoded to
    street level only), "manual" (corrected by staff) or "all". `search`
    matches licence number, name or address.
    """
    function registry_entries(; filter = "all", search = "", page = 1)
        where = String[]
        params = Any[]
        filter == "unplaced" && push!(where, "latitude IS NULL")
        filter == "approximate" && push!(where, "position_accuracy = 'approximate'")
        filter == "manual" && push!(where, "position_source = 'manual'")
        if !isempty(strip(search))
            push!(params, "%" * strip(search) * "%")
            n = length(params)
            push!(where, "(license_number ILIKE \$$n OR name ILIKE \$$n OR address ILIKE \$$n)")
        end
        push!(params, PAGE_SIZE + 1, (max(page, 1) - 1) * PAGE_SIZE)
        sql = """
        SELECT * FROM accommodation_map
        $(isempty(where) ? "" : "WHERE " * join(where, " AND "))
        ORDER BY type, license_number
        LIMIT \$$(length(params) - 1) OFFSET \$$(length(params))
        """
        rows = query(sql, params)
        has_next = length(rows) > PAGE_SIZE
        return (has_next ? rows[1:PAGE_SIZE] : rows, has_next)
    end

    function registry_entry(license::AbstractString)
        rows = query("SELECT * FROM accommodation_map WHERE license_number = \$1", [license])
        return isempty(rows) ? nothing : only(rows)
    end

    "Entries with a position, for the public map."
    registry_features() = query("SELECT * FROM accommodation_map WHERE latitude IS NOT NULL ORDER BY license_number")

    """
        registry_geojson(entries) -> Dict

    GeoJSON FeatureCollection of registry entries (the REAT is public data).
    `position` says where the point comes from: "reat" (official), "photon"
    (geocoded; `accuracy` "house" or "approximate") or "manual" (staff).
    """
    function registry_geojson(entries)
        features = map(entries) do e
            Dict(
                "type" => "Feature",
                "geometry" => Dict("type" => "Point", "coordinates" => [e[:longitude], e[:latitude]]),
                "properties" => Dict(
                    "license_number" => e[:license_number],
                    "type" => e[:type],
                    "category" => something(e[:category], ""),
                    "name" => something(e[:name], ""),
                    "address" => something(e[:address], ""),
                    "postal_code" => something(e[:postal_code], ""),
                    "rooms" => e[:rooms],
                    "beds" => e[:beds],
                    "position" => e[:position_source],
                    "accuracy" => e[:position_accuracy],
                    "snapshot" => string(e[:snapshot]),
                ),
            )
        end
        return Dict("type" => "FeatureCollection", "features" => features)
    end

    """
        set_manual_position!(license, lat, lon, user_id)

    Pin an entry's position. Manual positions win over the REAT's own
    coordinates and are never overwritten by imports.
    """
    function set_manual_position!(license, lat::Float64, lon::Float64, user_id)
        query(
            """
            INSERT INTO accommodation_positions
              (license_number, source, accuracy, latitude, longitude, updated_by)
            VALUES (\$1, 'manual', 'house', \$2, \$3, \$4)
            ON CONFLICT (license_number) DO UPDATE SET
              source = 'manual', accuracy = 'house', latitude = EXCLUDED.latitude,
              longitude = EXCLUDED.longitude, geocoded_address = NULL,
              updated_by = EXCLUDED.updated_by
            """,
            Any[license, lat, lon, something(user_id, missing)],
        )
        return nothing
    end

    """
        clear_manual_position!(license)

    Drop a staff correction. The entry falls back to the REAT's coordinates,
    or is geocoded again by the next import.
    """
    function clear_manual_position!(license)
        query("DELETE FROM accommodation_positions WHERE license_number = \$1 AND source = 'manual'", [license])
        return nothing
    end

end
