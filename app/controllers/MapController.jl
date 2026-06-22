__precompile__(false)
module MapController

using Genie
using Genie.Renderer.Html
using Genie.Renderer.Json
using SearchLight

using ReportModel

export index, public_geojson

function index()
    html(:map, :index, layout = :map)
end

function public_geojson()
    all_approved = SearchLight.find(Report, SQLWhereExpression("status = ?", "approved"))
    reports = filter(r -> !isnothing(r.latitude) && !isnothing(r.longitude), all_approved)
    Genie.Renderer.Json.json(
        ReportModel.public_geojson(reports);
        headers = Dict("Cache-Control" => "public, max-age=300"),
    )
end

end
