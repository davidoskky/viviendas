using JSON3

@testset "public_geojson serialization" begin
    r1 = Report(
        category = "suspected_tourist_flat",
        latitude = 42.88,
        longitude = -8.54,
        public_description = "desc",
        address = "Rúa X",
        report_scope = "flat",
        floor_unit = "2º B",
        license_number = "VT-2023-GA-15030",
    )
    r2 = Report(
        category = "empty_building",
        latitude = 42.0,
        longitude = -8.0,
        report_scope = "building",
        units_affected = 4,
        months_vacant = 18,
    )
    r3 = Report(
        category = "community_space",
        latitude = 42.87,
        longitude = -8.55,
        report_scope = "place",
        public_description = "Festa do barrio",
    )

    fc = JSON3.read(JSON3.write(ReportModel.public_geojson([r1, r2, r3])))

    @test fc["type"] == "FeatureCollection"
    @test length(fc["features"]) == 3

    f1 = fc["features"][1]
    @test f1["type"] == "Feature"
    @test f1["geometry"]["type"] == "Point"
    # GeoJSON coordinate order is [lon, lat]
    @test f1["geometry"]["coordinates"][1] == -8.54
    @test f1["geometry"]["coordinates"][2] == 42.88
    @test f1["properties"]["category"] == "suspected_tourist_flat"
    @test f1["properties"]["label"] == "Piso turístico sen licenza"  # gl default
    @test f1["properties"]["description"] == "desc"
    @test f1["properties"]["scope"] == "flat"
    @test f1["properties"]["floor_unit"] == "2º B"
    @test f1["properties"]["license_number"] == "VT-2023-GA-15030"
    @test !haskey(f1["properties"], "confidence")

    f2 = fc["features"][2]
    @test f2["properties"]["scope"] == "building"
    @test f2["properties"]["units_affected"] == 4
    @test f2["properties"]["months_vacant"] == 18

    # Null-ish fields serialize to empty strings, not crashes
    f3 = fc["features"][3]
    @test f3["properties"]["address"] == ""
    @test f3["properties"]["floor_unit"] == ""
    @test f3["properties"]["category"] == "community_space"
    @test f3["properties"]["scope"] == "place"
end
