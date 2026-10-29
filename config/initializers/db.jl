using SearchLight
using SearchLightPostgreSQL

if isempty(SearchLightPostgreSQL.CONNECTIONS)
    function _db_config()
        url = get(
            ENV,
            "DATABASE_URL",
            "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas",
        )
        m = match(r"postgresql://([^:]+):([^@]+)@([^:]+):(\d+)/(.+)", url)
        isnothing(m) && error("Cannot parse DATABASE_URL: $url")
        return Dict{String, Any}(
            "adapter" => "PostgreSQL",
            "username" => m[1],
            "password" => m[2],
            "host" => m[3],
            "port" => m[4],
            "database" => m[5],
        )
    end

    SearchLight.connect(_db_config())
end
