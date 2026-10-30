using JSON3
using Dates

@testset "public_geojson serialization" begin
    categories = [
        Category(
            "tourist_flat_unlicensed",
            "Piso turístico sen licenza",
            "Piso turístico sin licencia",
            ["flat", "building"],
            "#e74c3c",
            "luggage",
        ),
        Category("empty_building", "Edificio baleiro", "Edificio vacío", ["building"], "#8e44ad"),
        Category("rent_abuse", "Abuso no aluguer", "Abuso en el alquiler", ["zone"], "#e67e22"),
    ]
    zones = [Zone("zona-vella", "Zona Vella"), Zone("ensanche", "Ensanche")]

    r1 = Report(
        category = "tourist_flat_unlicensed",
        latitude = 42.88,
        longitude = -8.54,
        public_description = "desc",
        street = "Rúa do Franco",
        street_number = "42",
        floor = "2º",
        door = "B",
        postal_code = "15702",
        zone = "zona-vella",
        report_scope = "flat",
        license_number = "VUT-CO-011222",
    )
    r2 = Report(
        category = "empty_building",
        latitude = 42.0,
        longitude = -8.0,
        report_scope = "building",
        units_affected = 4,
        months_vacant = 18,
        observed_year = 2021,
    )
    r3 = Report(
        category = "rent_abuse",
        report_scope = "zone",
        zone = "ensanche",
        public_description = "Subidas de aluguer",
    )

    r2.license_number = "VUT-CO-999999"   # typed, but not in the REAT: never published
    r3.reat_unlisted_on = Date(2026, 10, 30)
    fc = JSON3.read(
        JSON3.write(ReportModel.public_geojson([r1, r2, r3]; categories, zones, listed = Set(["VUT-CO-011222"])))
    )

    @test fc["type"] == "FeatureCollection"
    @test length(fc["features"]) == 3

    f1 = fc["features"][1]
    @test f1["type"] == "Feature"
    @test f1["geometry"]["type"] == "Point"
    # GeoJSON coordinate order is [lon, lat]
    @test f1["geometry"]["coordinates"][1] == -8.54
    @test f1["geometry"]["coordinates"][2] == 42.88
    @test f1["properties"]["category"] == "tourist_flat_unlicensed"
    @test f1["properties"]["label"] == "Piso turístico sen licenza"  # gl default
    @test f1["properties"]["color"] == "#e74c3c"
    @test f1["properties"]["icon"] == "luggage"
    @test f1["properties"]["description"] == "desc"
    @test f1["properties"]["scope"] == "flat"
    @test f1["properties"]["address"] == "Rúa do Franco 42"
    @test f1["properties"]["floor"] == "2º"
    @test f1["properties"]["door"] == "B"
    @test f1["properties"]["zone_name"] == "Zona Vella"
    @test f1["properties"]["license_number"] == "VUT-CO-011222"
    @test f1["properties"]["reat"] == "listed"

    f2 = fc["features"][2]
    @test f2["properties"]["scope"] == "building"
    @test f2["properties"]["units_affected"] == 4
    @test f2["properties"]["months_vacant"] == 18
    @test f2["properties"]["observed_year"] == 2021
    # Null-ish fields serialize to empty strings, not crashes
    @test f2["properties"]["address"] == ""
    @test f2["properties"]["zone"] == ""
    @test f2["properties"]["license_number"] == "" && f2["properties"]["reat"] == ""

    # Zone observations have no point: null geometry
    f3 = fc["features"][3]
    @test isnothing(f3["geometry"])
    @test f3["properties"]["scope"] == "zone"
    @test f3["properties"]["zone_name"] == "Ensanche"
    @test f3["properties"]["reat"] == "unlisted" && f3["properties"]["reat_checked"] == "2026-10-30"

    # Unknown category falls back to its slug and the default colour
    fx = ReportModel.public_geojson([Report(category = "gone", latitude = 1.0, longitude = 1.0)])
    @test fx["features"][1]["properties"]["label"] == "gone"
    @test fx["features"][1]["properties"]["color"] == "#7f8c8d"
    @test fx["features"][1]["properties"]["icon"] == "ellipsis"
end

@testset "category labels and scopes" begin
    c = Category("empty_flat", "Piso baleiro", "Piso vacío", ["flat"], "#3498db")
    @test category_label(c, "gl") == "Piso baleiro"
    @test category_label(c, "es") == "Piso vacío"
    @test category_label(c) == "Piso baleiro"  # default locale is gl
    @test category_label([c], "empty_flat", "es") == "Piso vacío"
    @test category_label([c], "missing") == "missing"
    @test ReportModel.allows_scope(c, "flat")
    @test !ReportModel.allows_scope(c, "zone")
end

@testset "CSV export" begin
    using ReportModel: csv_cell, reports_csv, EXPORT_COLUMNS
    @test csv_cell(nothing) == ""
    @test csv_cell("plain") == "plain"
    @test csv_cell("a, \"b\"") == "\"a, \"\"b\"\"\""          # quoted, quotes doubled
    @test csv_cell("liña 1\nliña 2") == "\"liña 1\nliña 2\""
    @test csv_cell("=HYPERLINK(\"x\")") == "\"'=HYPERLINK(\"\"x\"\")\""  # formula neutralised
    @test csv_cell("+34 600") == "'+34 600"
    @test csv_cell(-8.54) == "'-8.54"                       # numbers too: harmless, consistent

    # Never exports the submitter's contact data
    @test !("submitter_email" in EXPORT_COLUMNS) && !("submitter_ip_hash" in EXPORT_COLUMNS)
    r = Report(
        category = "empty_flat", latitude = 42.88, longitude = -8.54, street = "Rúa Nova",
        submitter_email = "persoa@example.org"
    )
    csv = reports_csv([r])
    @test startswith(csv, join(EXPORT_COLUMNS, ",") * "\n")
    @test occursin("Rúa Nova", csv) && !occursin("persoa@example.org", csv)
end
