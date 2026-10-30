@testset "TextUtils" begin
    using TextUtils: nonblank, squish, fold
    @test nonblank(nothing) === nothing
    @test nonblank("") === nothing
    @test nonblank("   ") === nothing
    @test nonblank("  hi  ") == "hi"
    @test nonblank("liña 1\n\nliña 2") == "liña 1\n\nliña 2"   # inner line breaks kept
    @test nonblank(42) == "42"
    @test squish("  6F  -   SANTIAGO ") == "6F - SANTIAGO"
    @test squish(" \t ") === nothing
    @test fold("Belvís") == fold("BELVIS") == "belvis"
end

@testset "validation enums" begin
    @test "zone" in ReportModel.VALID_SCOPES
    @test "approved" in ReportModel.VALID_STATUSES
    @test "neighbour_report" in ReportModel.VALID_SOURCES
    @test !("bogus" in ReportModel.VALID_SCOPES)
end

@testset "edit_report!" begin
    r = Report(
        category = "empty_flat", street = "Rúa Nova", latitude = 42.88, longitude = -8.54,
        units_affected = 3, observed_year = 2020,
    )
    edit_report!(
        r, Dict(
            :category => "  ", :report_scope => "building",   # required: blank leaves it alone
            :street => " Rúa Vella ", :floor => "",           # trimmed; emptied → cleared
            :units_affected => "x", :observed_year => "",      # bad number kept; emptied → cleared
            :latitude => "42.9",
        )
    )
    @test r.category == "empty_flat" && r.report_scope == "building"
    @test r.street == "Rúa Vella" && isnothing(r.floor)
    @test r.units_affected == 3 && isnothing(r.observed_year)
    @test r.latitude == 42.9 && r.longitude == -8.54             # absent from the form: unchanged
end
