# DB-backed tests. Self-skip unless DATABASE_URL is set (so local pure runs and
# environments without PostGIS still pass). CI sets DATABASE_URL to a PostGIS
# service container loaded with db/init/001_initial.sql.

if !haskey(ENV, "DATABASE_URL")
    @info "test_integration: DATABASE_URL not set — skipping DB tests"
else
    using SearchLight
    using SearchLightPostgreSQL
    using Dates

    SearchLight.connect(parse_database_url(database_url()))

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

    @testset "configuration: categories, zones, texts" begin
        using ConfigModel
        form(; kw...) = Dict{Symbol, Any}(
            :slug => "eviction", :label_gl => "Desaloxo", :label_es => "Desahucio", :color => "#AA3300",
            :icon => "house", :scope_flat => "1", :scope_building => "1", :sort_order => "5", :active => "1", kw...,
        )
        c, errs = validate_category(form(); new = true)
        @test isempty(errs) && c.color == "#aa3300" && c.scopes == ["flat", "building"]
        save_category!(c; new = true)
        @test any(x -> x.slug == "eviction" && x.icon == "house", ReportModel.load_categories())
        @test "admin.config.err_slug_taken" in last(validate_category(form(); new = true))
        @test "admin.config.err_slug" in last(validate_category(form(slug = "Bad Slug"); new = true))
        @test "admin.config.err_icon" in last(validate_category(form(slug = "x2", icon = "rocket"); new = true))
        @test "admin.config.err_scopes" in last(validate_category(form(slug = "x3", scope_flat = "", scope_building = ""); new = true))

        # Edit: deactivate; it leaves the form's list but keeps resolving labels
        c2, _ = validate_category(form(active = ""); new = false)
        save_category!(c2; new = false)
        @test !any(x -> x.slug == "eviction", ReportModel.load_categories(active_only = true))
        # In use: cannot delete; unused: can
        r = SearchLight.save!(Report(category = "eviction", report_scope = "flat", latitude = 42.88, longitude = -8.54))
        @test !delete_category!("eviction")
        SearchLight.delete(r)
        @test delete_category!("eviction")

        # Zones
        @test isnothing(add_zone!("Barrio de Proba", 50))
        @test add_zone!("Barrio de Proba", 50) == "admin.config.err_zone_taken"
        @test isnothing(update_zone!("barrio-de-proba", "Barrio Proba", 51))
        @test any(z -> z.slug == "barrio-de-proba" && z.name == "Barrio Proba", ReportModel.load_zones())
        @test delete_zone!("barrio-de-proba")

        # Texts: custom per language, reset to default
        @test isnothing(page_text("about", "gl"))
        save_page_text!("about", "gl", "## Ola\nTexto propio", nothing)
        @test page_text("about", "gl") == "## Ola\nTexto propio"
        @test isnothing(page_text("about", "es"))
        reset_page_text!("about", "gl")
        @test isnothing(page_text("about", "gl"))
    end

    @testset "sheet import (shared by the script and Admin › Import)" begin
        using SheetImport: run_import
        SearchLight.query("DELETE FROM reports")
        sheet = """
        Ensanche,Horreo,60,,,,15701,Piso Concreto,Outro,Inmobiliaria Amor
        Ensanche,Rúa Inexistente,1,,,,15701,Piso Concreto,Outro,Inmobiliaria Perdida
        Zona Vella,,,,,,,Lugar Público,Outro,Falta de servizos.
        """
        stub(q, street, number) = occursin("Inexistente", q) ? nothing : (42.875, -8.5445, "house")
        seen = Int[]
        res = run_import(
            sheet; approve = true, source = "proba.csv", pause = 0, geocode = stub,
            on_row = (i, n, _) -> push!(seen, i)
        )
        @test seen == [1, 2, 3] && res.created == 3 && res.skipped == 0 && res.to_review == 1
        @test status_counts()["approved"] == 2 && status_counts()["pending"] == 1  # not found → pending
        lost = only(first(search_reports("pending"; q = "REVISAR")))
        @test lost.report_scope == "zone" && contains(lost.internal_notes, "proba.csv")
        dry = run_import(sheet; dry_run = true, pause = 0, geocode = stub)
        @test dry.created == 0 && status_counts()["approved"] == 2                 # dry run writes nothing
        SearchLight.query("DELETE FROM reports")
    end

    @testset "admin list filters, counts, privacy actions" begin
        SearchLight.query("DELETE FROM reports")
        mk(; kw...) = SearchLight.save!(Report(; report_scope = "flat", latitude = 42.88, longitude = -8.54, kw...))
        a = mk(
            category = "empty_flat", zone = "ensanche", street = "Rúa do Hórreo", status = "pending",
            submitter_email = "persoa@example.org", submitter_ip_hash = "abc"
        )
        mk(category = "empty_flat", zone = "zona-vella", status = "pending")
        mk(category = "rent_abuse", zone = "ensanche", status = "approved", public_description = "subida do aluguer")

        rows, has_next = search_reports("pending")
        @test length(rows) == 2 && !has_next
        @test length(first(search_reports("pending"; zone = "ensanche"))) == 1
        @test length(first(search_reports("approved"; q = "ALUGUER"))) == 1     # case-insensitive text
        @test only(first(search_reports("pending"; q = "persoa@example"))).id == a.id  # privacy lookup by email
        @test length(first(search_reports("pending"; page_size = 1))) == 1
        @test last(search_reports("pending"; page_size = 1))                    # has_next

        c = status_counts()
        @test c["pending"] == 2 && c["approved"] == 1 && c["rejected"] == 0
        @test status_counts(; category = "empty_flat")["approved"] == 0
        @test status_counts(; q = "o' OR 1=1 --")["pending"] == 0                # bound as a value, not SQL

        # Erase contact data: report kept, submitter traces gone, event recorded
        r = SearchLight.findone(Report; id = string(a.id))
        ev = erase_contact!(r, nothing)
        SearchLight.save!(r)
        SearchLight.save!(ev)
        r = SearchLight.findone(Report; id = string(a.id))
        @test isnothing(r.submitter_email) && isnothing(r.submitter_ip_hash)
        @test any(e -> e.event_type == "contact_erased", SearchLight.find(ReportEvent; report_id = string(a.id)))

        # Delete: report and its history gone
        delete_report!(r)
        @test isnothing(SearchLight.findone(Report; id = string(a.id)))
        @test isempty(SearchLight.find(ReportEvent; report_id = string(a.id)))
        SearchLight.query("DELETE FROM reports")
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
        SearchLight.query("DELETE FROM reat_history")
    end

    @testset "REAT positions survive imports; manual wins" begin
        using ReatImport: parse_reat, load_accommodations!, geocode_missing!
        using RegistryModel
        snapshot, rows, _ = parse_reat(REAT_SAMPLE)  # H-CO-002359 has coordinates, VUT-CO-002116 not
        load_accommodations!(snapshot, rows)

        calls = String[]
        stub(q, expect, number) = (push!(calls, q); (42.8801, -8.5401, "house"))
        c = geocode_missing!(rows; geocode = stub, pause = 0)
        @test c.geocoded == 1 && c.house == 1          # only the VUT, which has no coordinates
        @test calls == ["CALLE PELAMIOS 1, 15703 Santiago de Compostela"]

        # Next month's import: table replaced, position kept, nothing re-geocoded
        load_accommodations!(snapshot, rows)
        @test geocode_missing!(rows; geocode = stub, pause = 0).geocoded == 0
        vut = registry_entry("VUT-CO-002116")
        @test vut[:position_source] == "photon" && vut[:latitude] ≈ 42.8801

        # A miss is remembered too, so it is not retried every month
        SearchLight.query("DELETE FROM accommodation_positions")
        @test geocode_missing!(rows; geocode = (q, e, n) -> nothing, pause = 0).not_found == 1
        # --regeocode redoes geocoded positions (here: the remembered miss)
        @test geocode_missing!(rows; geocode = stub, pause = 0, regeocode = true).geocoded == 1
        SearchLight.query("DELETE FROM accommodation_positions")
        @test geocode_missing!(rows; geocode = (q, e, n) -> nothing, pause = 0).not_found == 1
        @test geocode_missing!(rows; geocode = stub, pause = 0).geocoded == 0
        @test isnothing(registry_entry("VUT-CO-002116")[:latitude])

        # Staff correction: wins over geocoding and over official REAT coordinates
        set_manual_position!("VUT-CO-002116", 42.881, -8.542, nothing)
        set_manual_position!("H-CO-002359", 42.8813, -8.5436, nothing)
        load_accommodations!(snapshot, rows)
        @test geocode_missing!(rows; geocode = stub, pause = 0).geocoded == 0
        @test registry_entry("VUT-CO-002116")[:latitude] ≈ 42.881
        h = registry_entry("H-CO-002359")
        @test h[:position_source] == "manual" && h[:latitude] ≈ 42.8813

        # Undo: the hotel falls back to the REAT's own coordinates
        clear_manual_position!("H-CO-002359")
        h = registry_entry("H-CO-002359")
        @test h[:position_source] == "reat" && h[:latitude] ≈ 42.88121

        # Admin filters and the public layer
        @test length(first(registry_entries(filter = "manual"))) == 1
        @test length(first(registry_entries(search = "pelamios"))) == 1
        using MapController
        resp = MapController.registry_geojson()
        @test resp.status == 200
        fc = JSON3.read(String(resp.body))
        @test length(fc["features"]) == 2
        @test Set(f["properties"]["position"] for f in fc["features"]) == Set(["manual", "reat"])

        SearchLight.query("DELETE FROM accommodation_positions")
        SearchLight.query("DELETE FROM registered_accommodations")
        SearchLight.query("DELETE FROM reat_history")
    end

    @testset "REAT history and public figures" begin
        using Dates
        using ReatImport: parse_reat, load_accommodations!
        using StatsModel
        SearchLight.query("DELETE FROM reat_history")
        snapshot, rows, _ = parse_reat(REAT_SAMPLE)   # a hotel and a VUT (PELAMIOS)
        @test reat_change().since === nothing

        # September: the hotel only; October: the hotel and a new VUT
        load_accommodations!(snapshot - Month(1), rows[1:1])
        @test reat_change() == (since = snapshot - Month(1), latest = snapshot - Month(1), previous = nothing, opened = 0, closed = 0)
        load_accommodations!(snapshot, rows)
        load_accommodations!(snapshot, rows)              # re-import: replaces its copy
        c = reat_change()
        @test c.latest == snapshot && c.previous == snapshot - Month(1) && c.opened == 1 && c.closed == 0
        @test only(SearchLight.query("SELECT count(*) AS n FROM reat_history")[!, :n]) == 3

        s = reat_summary()
        @test s.snapshot == snapshot && s.places == 2 && s.beds == 24
        @test s.vut_places == 1 && s.vut_beds == 4
        @test first(s.types).type == "ALBERGUES TURÍSTICOS"   # most beds first
        codes = reat_by_postal_code()
        @test (postal_code = "15703", vut = 1, places = 1) in codes

        # Reports: only approved ones count; small numbers are suppressed when shown
        SearchLight.query("DELETE FROM reports")
        for status in ("approved", "approved", "pending")
            SearchLight.save!(Report(; status, category = "rent_abuse", report_scope = "zone", zone = "ensanche"))
        end
        rc = report_counts()
        @test rc.total == 2 && rc.unlisted == 0 && rc.by_category == [(key = "rent_abuse", n = 2)] && rc.by_zone == [(key = "ensanche", n = 2)]
        @test shown_count(2) === nothing && shown_count(0) == 0 && shown_count(5) == 5

        SearchLight.query("DELETE FROM reports")
        SearchLight.query("DELETE FROM registered_accommodations")
        SearchLight.query("DELETE FROM reat_history")
    end

    @testset "report ↔ REAT links" begin
        using Dates
        using ReatImport: parse_reat, load_accommodations!
        using ReatLink
        using RegistryModel: set_manual_position!
        snapshot, rows, _ = parse_reat(REAT_SAMPLE)
        load_accommodations!(snapshot, rows)   # VUT-CO-002116: "CALLE PELAMIOS, Nº 1-3 BLOQUE 2 -, PISO 2º LETRA M"
        set_manual_position!("VUT-CO-002116", 42.883, -8.53, nothing)

        flat = Report(
            category = "tourist_flat_unlicensed", street = "Rúa Pelamios", street_number = "1",
            floor = "2º", door = "m", latitude = 42.8831, longitude = -8.5301,
        )
        s = reat_suggestions(flat)
        @test first(s).license == "VUT-CO-002116" && first(s).match == :flat
        @test 0 < first(s).distance < 20
        flat.floor = "3º"
        @test first(reat_suggestions(flat)).match == :building           # same portal, other floor
        far = Report(category = "other", street = "Rúa do Franco", street_number = "1", latitude = 42.0, longitude = -8.0)
        @test isempty(reat_suggestions(far))
        near = Report(category = "other", latitude = 42.8832, longitude = -8.5302)  # no address, 25 m away
        @test only(reat_suggestions(near)).match == :nearby
        flat.license_number = "VUT-CO-002116"
        @test isempty(reat_suggestions(flat))                            # the linked one is not suggested again

        @test license_status("VUT-CO-002116").entry[:name] == "PISO \"PELAMIOS\""
        st = license_status("VUT-CO-999999")
        @test isnothing(st.entry) && isnothing(st.last_seen)
        # A licence that left the REAT is still known from the kept snapshots
        load_accommodations!(snapshot + Month(1), rows[1:1])
        st = license_status("VUT-CO-002116")
        @test isnothing(st.entry) && st.last_seen == snapshot
        @test !("VUT-CO-002116" in listed_licenses())

        saved = SearchLight.save!(flat)
        @test only(linked_reports("VUT-CO-002116"))[:id] == string(saved.id)

        SearchLight.query("DELETE FROM reports")
        SearchLight.query("DELETE FROM accommodation_positions")
        SearchLight.query("DELETE FROM registered_accommodations")
        SearchLight.query("DELETE FROM reat_history")
    end
end
