# Replace `registered_accommodations` with the current REAT snapshot, then
# geocode the entries without coordinates (VUTs) that have no position yet.
#
#   julia --project scripts/import_reat.jl                 # download, Santiago only
#   julia --project scripts/import_reat.jl file.csv        # local copy instead
#   julia --project scripts/import_reat.jl --all [source]  # every municipality
#   julia --project scripts/import_reat.jl --no-geocode    # skip geocoding
#   julia --project scripts/import_reat.jl --regeocode     # redo all geocoded positions
#                                                          # (manual ones are kept)
#
# Geocoding runs at one request per second; the first run takes ~10 minutes,
# later ones only geocode new or changed addresses.
#
# Connects through DATABASE_URL, like the app. In production: `just import-reat`.

using HTTP
using SearchLight
using SearchLightPostgreSQL

const ROOT = dirname(@__DIR__)
push!(LOAD_PATH, joinpath(ROOT, "app", "models"))
include(joinpath(ROOT, "config", "initializers", "database.jl"))
using .Database
using ReatImport

function main(args)
    all_municipalities = "--all" in args
    geocode = !("--no-geocode" in args)
    sources = filter(a -> !startswith(a, "--"), args)
    length(sources) <= 1 || error("usage: import_reat.jl [--all] [--no-geocode] [file-or-url]")
    source = isempty(sources) ? REAT_URL : only(sources)

    text = if startswith(source, r"https?://")
        @info "Downloading REAT directory" source
        String(HTTP.get(source; connect_timeout = 30, read_idle_timeout = 60).body)
    else
        read(source, String)
    end

    municipality = all_municipalities ? nothing : "SANTIAGO DE COMPOSTELA"
    snapshot, rows, skipped = parse_reat(text; municipality)
    @info "Parsed REAT" snapshot municipality = something(municipality, "all") rows = length(rows) skipped_without_license = skipped

    url = get(ENV, "DATABASE_URL", "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas")
    SearchLight.connect(Database.parse_database_url(url))
    n = load_accommodations!(snapshot, rows)
    @info "registered_accommodations replaced" snapshot rows = n
    geocode || return nothing
    @info "Geocoding entries without coordinates (1 request/second)"
    counts = geocode_missing!(rows; regeocode = "--regeocode" in args)
    return @info "Geocoding done" counts...
end

main(ARGS)
