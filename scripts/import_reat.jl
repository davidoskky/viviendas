# Replace `registered_accommodations` with the current REAT snapshot.
#
#   julia --project scripts/import_reat.jl                 # download, Santiago only
#   julia --project scripts/import_reat.jl file.csv        # local copy instead
#   julia --project scripts/import_reat.jl --all [source]  # every municipality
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
    sources = filter(a -> a != "--all", args)
    length(sources) <= 1 || error("usage: import_reat.jl [--all] [file-or-url]")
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
    return @info "registered_accommodations replaced" snapshot rows = n
end

main(ARGS)
