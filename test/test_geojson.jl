using JSON3

@testset "public_geojson serialization" begin
    r1 = Report(category = "suspected_tourist_flat", latitude = 42.88, longitude = -8.54,
                public_description = "desc", confidence = 70, address = "Rúa X")
    r2 = Report(category = "other", latitude = 42.0, longitude = -8.0)  # nulls elsewhere

    fc = JSON3.read(ReportModel.public_geojson([r1, r2]))

    @test fc["type"] == "FeatureCollection"
    @test length(fc["features"]) == 2

    f1 = fc["features"][1]
    @test f1["type"] == "Feature"
    @test f1["geometry"]["type"] == "Point"
    # GeoJSON coordinate order is [lon, lat]
    @test f1["geometry"]["coordinates"][1] == -8.54
    @test f1["geometry"]["coordinates"][2] == 42.88
    @test f1["properties"]["category"] == "suspected_tourist_flat"
    @test f1["properties"]["label"] == "Piso turístico sen licenza"  # gl default
    @test f1["properties"]["description"] == "desc"
    @test f1["properties"]["confidence"] == 70

    # Null-ish fields serialize to empty strings, not crashes
    f2 = fc["features"][2]
    @test f2["properties"]["address"] == ""
    @test f2["properties"]["description"] == ""
end
