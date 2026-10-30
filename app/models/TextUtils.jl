__precompile__(false)
module TextUtils

    # Small string helpers shared by the controllers and the importers.

    using Unicode

    export nonblank, squish, fold, split_fields

    "`x` as a stripped String, or `nothing` when it is `nothing` or blank (form fields)."
    nonblank(::Nothing) = nothing
    nonblank(x) = (s = strip(string(x)); isempty(s) ? nothing : String(s))

    "Whitespace runs collapsed to one space and trimmed; `nothing` when empty."
    squish(s::AbstractString) = nonblank(replace(s, r"\s+" => " "))

    "Lowercase without accents, for comparing names: \"Belvís\" → \"belvis\"."
    fold(s::AbstractString) = Unicode.normalize(s; stripmark = true, casefold = true)

    """
        split_fields(line; delim = ';') -> Vector{String}

    Split one delimited line (REAT: `;`, mapping sheets: `,`), honouring double
    quotes (`""` is a literal quote). Quoted fields cannot span lines; neither
    file needs that.
    """
    function split_fields(line::AbstractString; delim::Char = ';')::Vector{String}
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
            elseif c == delim
                push!(fields, String(take!(buf)))
            else
                write(buf, c)
            end
            i += 1
        end
        push!(fields, String(take!(buf)))
        return fields
    end

end
