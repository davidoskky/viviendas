using SearchLight
using SearchLightPostgreSQL

function db_config_from_env()
  url = get(ENV, "DATABASE_URL",
    "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas")
  # Parse postgresql://user:pass@host:port/dbname
  m = match(r"postgresql://([^:]+):([^@]+)@([^:]+):(\d+)/(.+)", url)
  if !isnothing(m)
    Dict{String,Any}(
      "adapter"  => "PostgreSQL",
      "username" => m[1],
      "password" => m[2],
      "host"     => m[3],
      "port"     => m[4],
      "database" => m[5],
    )
  else
    # Fallback: try to use as a libpq connection string directly
    Dict{String,Any}("adapter" => "PostgreSQL", "dsn" => url)
  end
end

SearchLight.connect(db_config_from_env())
