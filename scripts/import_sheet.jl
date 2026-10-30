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
using SheetImport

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

    @info "Importing sheet" path dry_run approve
    # One line per row as it goes (geocoding takes ~1 s per address)
    function show_row(i, n, r)
        p, report = r.plan, r.report
        place = isnothing(report) ? "SKIPPED (no address found, no zone)" :
            report.report_scope == "zone" ? "zone $(something(report.zone, "?"))" :
            "$(round(report.latitude; digits = 5)), $(round(report.longitude; digits = 5))"
        println(
            rpad("L$(r.line)", 5), rpad(isnothing(report) ? p.scope : report.report_scope, 9), rpad(p.category, 25),
            rpad(something(p.row.street, "—") * " " * something(p.row.number, ""), 32), place,
        )
        r.accuracy == "approximate" && println("      · posición aproximada (rúa)")
        return foreach(n -> println("      · ", n), p.notes)
    end
    res = run_import(text; approve, source, dry_run, on_row = show_row)
    return @info(
        dry_run ? "Dry run: nothing written" : approve ? "Approved reports created" : "Pending reports created",
        res.created, res.skipped, left_pending_to_place = res.to_review,
    )
end

main(ARGS)
