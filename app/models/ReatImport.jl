__precompile__(false)
module ReatImport

    # Import of Turismo de Galicia's monthly REAT accommodation directory into
    # `registered_accommodations`. Source (CC BY-SA 4.0), see
    # https://aei.turismo.gal/es/rexistro-de-empresas-e-actividades-turisticas
    #
    # File format: UTF-8, a few preamble lines (one holds "Fecha de referencia:
    # YYYY-MM-DD"), then a `;`-separated header and rows. Text fields are quoted,
    # numbers are not, coordinates use a decimal comma ("-8,54352").

    using Dates
    using SearchLight
    using SearchLightPostgreSQL: LibPQ

    export REAT_URL, Accommodation, parse_reat, load_accommodations!

    const REAT_URL = "https://descargascdn.xunta.gal/interno/smarxa/reat_directorio-alojamientos_esp.csv"

    struct Accommodation
        license_number::String
        type::String
        category::Union{String, Nothing}
        name::Union{String, Nothing}
        rooms::Union{Int, Nothing}
        beds::Union{Int, Nothing}
        address::Union{String, Nothing}
        parish::Union{String, Nothing}
        locality::Union{String, Nothing}
        postal_code::Union{String, Nothing}
        municipality::String
        latitude::Union{Float64, Nothing}
        longitude::Union{Float64, Nothing}
    end

    # Split one `;`-separated line, honouring double quotes ("" is a literal quote).
    function split_fields(line::AbstractString)::Vector{String}
        fields = String[]
        buf = IOBuffer()
        inquotes = false
        chars = collect(line)
        i = 1
        while i <= length(chars)
            c = chars[i]
            if inquotes
                if c == '"'
                    if i < length(chars) && chars[i + 1] == '"'
                        write(buf, '"')
                        i += 1
                    else
                        inquotes = false
                    end
                else
                    write(buf, c)
                end
            elseif c == '"'
                inquotes = true
            elseif c == ';'
                push!(fields, String(take!(buf)))
            else
                write(buf, c)
            end
            i += 1
        end
        push!(fields, String(take!(buf)))
        return fields
    end

    # The source pads values with irregular whitespace ("6F  - SANTIAGO").
    clean(s::AbstractString) = (t = replace(strip(s), r"\s+" => " "); isempty(t) ? nothing : t)

    parse_int(s) = (t = clean(s); isnothing(t) ? nothing : tryparse(Int, t))
    parse_coord(s) = (t = clean(s); isnothing(t) ? nothing : tryparse(Float64, replace(t, ',' => '.')))

    """
        parse_reat(text; municipality = "SANTIAGO DE COMPOSTELA") -> (snapshot, rows, skipped)

    Parse the REAT CSV. Keeps rows in `municipality` (case-insensitive; `nothing`
    keeps all). Rows without a licence number (public Xacobeo albergues) are
    counted in `skipped` and dropped, since the licence is the table's key.
    """
    function parse_reat(text::AbstractString; municipality = "SANTIAGO DE COMPOSTELA")
        lines = split(text, r"\r?\n")
        m = match(r"Fecha de referencia:\s*(\d{4}-\d{2}-\d{2})", text)
        isnothing(m) && error("REAT file has no \"Fecha de referencia\" line")
        snapshot = Date(m[1])

        hi = findfirst(l -> startswith(l, "\"signatura\""), lines)
        isnothing(hi) && error("REAT file has no header row")
        header = split_fields(lines[hi])
        col = Dict(name => i for (i, name) in enumerate(header))
        for name in ("signatura", "tipo", "municipio", "latitud", "longitud", "direccion")
            haskey(col, name) || error("REAT header is missing column \"$name\"")
        end

        want = isnothing(municipality) ? nothing : uppercase(municipality)
        rows = Accommodation[]
        skipped = 0
        for line in lines[(hi + 1):end]
            isempty(strip(line)) && continue
            f = split_fields(line)
            length(f) == length(header) ||
                error("REAT row has $(length(f)) fields, expected $(length(header)): $line")
            field(name) = f[col[name]]
            muni = clean(field("municipio"))
            isnothing(muni) && continue
            !isnothing(want) && uppercase(muni) != want && continue
            license = clean(field("signatura"))
            if isnothing(license)
                skipped += 1
                continue
            end
            push!(
                rows,
                Accommodation(
                    license,
                    something(clean(field("tipo")), ""),
                    clean(field("categoria")),
                    clean(field("denominacion")),
                    parse_int(field("habitaciones")),
                    parse_int(field("plazas")),
                    clean(field("direccion")),
                    clean(field("parroquia")),
                    clean(field("lugar")),
                    clean(field("codigo_postal")),
                    muni,
                    parse_coord(field("latitud")),
                    parse_coord(field("longitud")),
                ),
            )
        end
        return (snapshot, rows, skipped)
    end

    """
        load_accommodations!(snapshot, rows)

    Replace the contents of `registered_accommodations` with `rows`, in one
    transaction, so the table always mirrors a single REAT snapshot.
    """
    function load_accommodations!(snapshot::Date, rows::Vector{Accommodation})
        conn = SearchLight.connection()
        LibPQ.execute(conn, "BEGIN")
        try
            LibPQ.execute(conn, "DELETE FROM registered_accommodations")
            sql = """
            INSERT INTO registered_accommodations
              (license_number, snapshot, type, category, name, rooms, beds, address,
               parish, locality, postal_code, municipality, latitude, longitude)
            VALUES (\$1, \$2, \$3, \$4, \$5, \$6, \$7, \$8, \$9, \$10, \$11, \$12, \$13, \$14)
            """
            stmt = LibPQ.prepare(conn, sql)
            for r in rows
                params = Any[
                    r.license_number, string(snapshot), r.type, r.category, r.name,
                    r.rooms, r.beds, r.address, r.parish, r.locality, r.postal_code,
                    r.municipality, r.latitude, r.longitude,
                ]
                # LibPQ binds `missing` as SQL NULL
                LibPQ.execute(stmt, map(x -> something(x, missing), params))
            end
            LibPQ.execute(conn, "COMMIT")
        catch
            LibPQ.execute(conn, "ROLLBACK")
            rethrow()
        end
        return length(rows)
    end

end
