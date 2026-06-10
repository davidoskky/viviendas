module ReportsController

using Genie
using Genie.Router
using Genie.Renderer.Html
using Genie.Requests
using SearchLight
using SHA
using Dates

using ReportModel

export submit_form, submit_report, thanks

function submit_form()
  html(:submit, :index)
end

function submit_report()
  params = Genie.Requests.postpayload()

  # Basic required field validation
  category = get(params, :category, "")
  lat_str  = get(params, :latitude, "")
  lon_str  = get(params, :longitude, "")
  consent  = get(params, :consent_checkbox, "")

  errors = String[]
  category in ReportModel.VALID_CATEGORIES || push!(errors, "Categoría non válida.")
  isempty(lat_str) || isempty(lon_str) && push!(errors, "Indica a localización no mapa.")
  isempty(consent) && push!(errors, "Debes aceptar a declaración de boa fe.")

  if !isempty(errors)
    return html(:submit, :index; errors = errors, params = params)
  end

  lat = tryparse(Float64, lat_str)
  lon = tryparse(Float64, lon_str)
  (isnothing(lat) || isnothing(lon)) && return html(:submit, :index;
    errors = ["Coordenadas non válidas."], params = params)

  ip_raw  = Genie.Requests.getheaders()["X-Forwarded-For"] |>
            x -> split(x, ",")[1] |> strip
  ip_hash = bytes2hex(sha256(ip_raw))

  osm_id_str = get(params, :osm_building_id, "")
  osm_id = isempty(osm_id_str) ? nothing : tryparse(Int64, osm_id_str)

  source = get(params, :source_type, "")
  source_type = source in ReportModel.VALID_SOURCES ? source : nothing

  report = Report(
    category          = category,
    address           = get(params, :address, nothing) |> strip_or_nothing,
    latitude          = lat,
    longitude         = lon,
    osm_building_id   = osm_id,
    public_description = get(params, :description, nothing) |> strip_or_nothing,
    source_type       = source_type,
    evidence_url      = get(params, :evidence_url, nothing) |> strip_or_nothing,
    submitter_email   = get(params, :submitter_email, nothing) |> strip_or_nothing,
    submitter_ip_hash = ip_hash,
  )

  SearchLight.save!(report)
  redirect("/thanks")
end

function thanks()
  html(:submit, :thanks)
end

strip_or_nothing(s) = (isnothing(s) || isempty(strip(s))) ? nothing : strip(s)

end
