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
end
