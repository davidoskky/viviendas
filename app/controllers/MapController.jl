module MapController

using Genie
using Genie.Renderer.Html
using Genie.Renderer.Json
using SearchLight

using ReportModel

export index, public_geojson

function index()
  html(:map, :index)
end

function public_geojson()
  reports = SearchLight.find(Report, SQLWhereExpression("status = 'approved'
    AND latitude IS NOT NULL AND longitude IS NOT NULL"))
  Genie.Renderer.Json.json(ReportModel.public_geojson(reports))
end

end
