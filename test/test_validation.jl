@testset "strip_or_nothing" begin
    using ReportsController: strip_or_nothing
    @test strip_or_nothing(nothing) === nothing
    @test strip_or_nothing("") === nothing
    @test strip_or_nothing("   ") === nothing
    @test strip_or_nothing("  hi  ") == "hi"
    @test strip_or_nothing("value") == "value"
end

@testset "validation enums" begin
    @test "suspected_tourist_flat" in ReportModel.VALID_CATEGORIES
    @test "approved" in ReportModel.VALID_STATUSES
    @test "neighbour_report" in ReportModel.VALID_SOURCES
    @test !("bogus" in ReportModel.VALID_CATEGORIES)
end
