# DB-backed tests. Self-skip unless DATABASE_URL is set (so local pure runs and
# environments without PostGIS still pass). CI sets DATABASE_URL to a PostGIS
# service container loaded with db/init/001_initial.sql.

if !haskey(ENV, "DATABASE_URL")
    @info "test_integration: DATABASE_URL not set — skipping DB tests"
else
    using SearchLight
    using SearchLightPostgreSQL
    using TimeZones, Dates

    # Same conversion shim startup.jl installs for SearchLight hydration.
    Base.convert(::Type{DateTime}, z::ZonedDateTime) = DateTime(z)

    SearchLight.connect(Database.parse_database_url(ENV["DATABASE_URL"]))

    @testset "report persistence + geom trigger" begin
        report = Report(
            category = "empty_flat",
            latitude = 42.8782,
            longitude = -8.5448,
            public_description = "integration test",
            submitter_ip_hash = "testhash",
        )
        saved = SearchLight.save!(report)
        @test !isnothing(saved.id)

        fetched = SearchLight.findone(Report; id = string(saved.id))
        @test !isnothing(fetched)
        @test fetched.category == "empty_flat"
        @test fetched.status == "pending"   # default

        # Status transition + audit event
        fetched.status = "approved"
        fetched.reviewed_at = now()
        SearchLight.save!(fetched)

        event = ReportEvent(
            report_id = fetched.id,
            event_type = "status_change",
            old_status = "pending",
            new_status = "approved",
        )
        SearchLight.save!(event)

        events = SearchLight.find(ReportEvent; report_id = string(fetched.id))
        @test length(events) >= 1

        # public_geojson includes approved reports with coordinates
        approved = SearchLight.find(Report, SQLWhereExpression("status = ?", "approved"))
        gj = ReportModel.public_geojson(approved)
        @test gj["type"] == "FeatureCollection"
        @test !isempty(gj["features"])

        # Cleanup
        SearchLight.delete(fetched)
    end

    @testset "categories, zones and location constraint" begin
        cats = load_categories()
        @test any(c -> c.slug == "other" && "zone" in c.scopes, cats)
        zones = load_zones()
        @test any(z -> z.slug == "zona-vella", zones)

        # Zone observation: zone, no point
        zr = SearchLight.save!(
            Report(category = "rent_abuse", report_scope = "zone", zone = "ensanche"),
        )
        fetched = SearchLight.findone(Report; id = string(zr.id))
        @test fetched.report_scope == "zone"
        @test fetched.zone == "ensanche"
        @test isnothing(fetched.latitude)
        SearchLight.delete(fetched)

        # Zone scope without a zone, point scope without coordinates, unknown
        # category: all rejected by the database
        @test_throws Exception SearchLight.save!(
            Report(category = "rent_abuse", report_scope = "zone"),
        )
        @test_throws Exception SearchLight.save!(
            Report(category = "empty_flat", report_scope = "flat"),
        )
        @test_throws Exception SearchLight.save!(
            Report(category = "bogus", report_scope = "flat", latitude = 42.0, longitude = -8.5),
        )
    end

    @testset "public GeoJSON endpoint" begin
        # Exercise the controller, not just the model: response construction is
        # where framework upgrades break (Genie 6 wants HTTP.Headers, not a Dict).
        using MapController
        r = SearchLight.save!(
            Report(
                category = "empty_flat", report_scope = "flat",
                latitude = 42.88, longitude = -8.54, status = "approved",
            ),
        )
        z = SearchLight.save!(
            Report(category = "rent_abuse", report_scope = "zone", zone = "ensanche", status = "approved"),
        )
        resp = MapController.public_geojson()
        @test resp.status == 200
        fc = JSON3.read(String(resp.body))
        ids = [f["properties"]["id"] for f in fc["features"]]
        @test string(r.id) in ids
        @test !(string(z.id) in ids)  # zone reports have no point: left out
        @test all(f -> !isnothing(f["geometry"]), fc["features"])
        SearchLight.delete(r)
        SearchLight.delete(z)
    end

    @testset "REAT load replaces the table" begin
        using ReatImport: parse_reat, load_accommodations!
        snapshot, rows, _ = parse_reat(REAT_SAMPLE)

        @test load_accommodations!(snapshot, rows) == 2
        @test load_accommodations!(snapshot, rows[1:1]) == 1  # second load replaces, not appends
        df = SearchLight.query(
            """
                SELECT license_number, snapshot::text AS snapshot, ST_Y(geom::geometry) AS lat
                FROM registered_accommodations
            """
        )
        @test size(df, 1) == 1
        @test df[1, :license_number] == "H-CO-002359"
        @test df[1, :snapshot] == "2026-10-01"
        @test df[1, :lat] ≈ 42.88121  # geom trigger fired

        SearchLight.query("DELETE FROM registered_accommodations")
    end
end
