# Import a field-mapping sheet (CSV export) as reports.
#
#   julia --project scripts/import_sheet.jl --dry-run sheet.csv   # show the mapping, write nothing
#   julia --project scripts/import_sheet.jl sheet.csv             # create pending reports
#   julia --project scripts/import_sheet.jl --approve sheet.csv   # already validated: approved
#   ... import_sheet.jl --approve - < sheet.csv                   # read the CSV from stdin
#
# Addresses are geocoded with Photon (one request per second). Without
# --approve nothing is public until approved in admin. Each report's internal
# notes say what was adjusted. Connects through DATABASE_URL, like the app.
# In production: just import-sheet sheet.csv [--approve]

using SearchLight
using SearchLightPostgreSQL

const ROOT = dirname(@__DIR__)
push!(LOAD_PATH, joinpath(ROOT, "app", "models"))
include(joinpath(ROOT, "config", "initializers", "database.jl"))
using .Database
using ReportModel
using SheetImport
using ReatImport: photon_geocode

function main(args)
    dry_run = "--dry-run" in args
    approve = "--approve" in args
    # --name=… labels the source in the notes when reading from stdin
    name_arg = findfirst(a -> startswith(a, "--name="), args)
    files = filter(a -> !startswith(a, "--"), args)
    length(files) == 1 || error("usage: import_sheet.jl [--dry-run] [--approve] [--name=…] sheet.csv|-")
    path = only(files)
    text = path == "-" ? read(stdin, String) : read(path, String)
    source = isnothing(name_arg) ? basename(path) : split(args[name_arg], "="; limit = 2)[2]

    url = get(ENV, "DATABASE_URL", "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas")
    SearchLight.connect(Database.parse_database_url(url))
    categories, zones = load_categories(), load_zones()

    rows = parse_sheet(text)
    @info "Sheet parsed" path rows = length(rows) dry_run approve
    created = skipped = 0
    for (i, row) in enumerate(rows)
        p = plan_row(row, categories, zones)
        hit = nothing
        if !isnothing(p.query)
            i > 1 && sleep(1.0)  # Photon fair use
            hit = try
                photon_geocode(p.query, row.street, row.number)
            catch ex
                @warn "Geocoding failed" p.query exception = ex
                nothing
            end
        end
        report = SheetImport.to_report(p, hit; source_file = source, approve)
        place = isnothing(report) ? "SKIPPED (no address found, no zone)" :
            report.report_scope == "zone" ? "zone $(something(report.zone, "?"))" :
            "$(round(report.latitude; digits = 5)), $(round(report.longitude; digits = 5))"
        println(
            rpad("L$(row.line)", 5), rpad(something(report, p).report_scope, 9), rpad(p.category, 25),
            rpad(something(row.street, "—") * " " * something(row.number, ""), 32), place,
        )
        isnothing(hit) || hit[3] == "house" || println("      · posición aproximada (rúa)")
        foreach(n -> println("      · ", n), p.notes)
        if isnothing(report)
            skipped += 1
        elseif !dry_run
            SearchLight.save!(report)
            created += 1
        end
    end
    return @info(
        dry_run ? "Dry run: nothing written" : approve ? "Approved reports created" : "Pending reports created",
        created, skipped,
    )
end

main(ARGS)
