module Database

export parse_database_url, database_url

"DATABASE_URL, defaulting to the local development database."
database_url() = get(ENV, "DATABASE_URL", "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas")

# Parse a `postgresql://user:pass@host:port/dbname` URL into a SearchLight
# connection config Dict. On malformed input it errors WITHOUT echoing the URL,
# which contains the password.
function parse_database_url(url::AbstractString)::Dict{String, Any}
    m = match(r"postgresql://([^:]+):([^@]+)@([^:]+):(\d+)/(.+)", url)
    isnothing(m) && error("Invalid DATABASE_URL format")
    return Dict{String, Any}(
        "adapter" => "PostgreSQL",
        "username" => m[1],
        "password" => m[2],
        "host" => m[3],
        "port" => m[4],
        "database" => m[5],
    )
end

end
