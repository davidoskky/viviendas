using Genie
using Genie.Router
using Genie.Renderer.Html
using Logging
using SearchLight
using SearchLightPostgreSQL
using GenieAuthentication
using GenieSession
using GenieSessionFileSession
using Dates

# ── Config ────────────────────────────────────────────────────────────────────

Genie.config.app_env           = get(ENV, "JULIA_ENV", "dev")
Genie.config.server_host       = "0.0.0.0"
Genie.config.server_port       = 8000
Genie.config.websockets_server = false
Genie.config.log_to_file       = false
Genie.config.log_level         = Logging.Info
Genie.Secrets.secret_token!(get(ENV, "SECRET_KEY", Genie.Secrets.secret()))

# ── LOAD_PATH ─────────────────────────────────────────────────────────────────

for dir in (joinpath(@__DIR__, "app", "controllers"),
            joinpath(@__DIR__, "app", "models"))
  isdir(dir) && dir ∉ LOAD_PATH && push!(LOAD_PATH, dir)
end

# ── Database ──────────────────────────────────────────────────────────────────

let url = get(ENV, "DATABASE_URL",
              "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas")
  m = match(r"postgresql://([^:]+):([^@]+)@([^:]+):(\d+)/(.+)", url)
  isnothing(m) && error("Cannot parse DATABASE_URL: $url")
  SearchLight.connect(Dict{String,Any}(
    "adapter"  => "PostgreSQL",
    "username" => m[1], "password" => m[2],
    "host"     => m[3], "port"     => m[4],
    "database" => m[5],
  ))
end

# ── CSRF helper ───────────────────────────────────────────────────────────────

include(joinpath(@__DIR__, "config", "initializers", "csrf.jl"))
using .CsrfHelper

include(joinpath(@__DIR__, "config", "initializers", "view_helpers.jl"))
using .ViewHelpers

include(joinpath(@__DIR__, "config", "initializers", "i18n.jl"))
using .I18n

include(joinpath(@__DIR__, "config", "initializers", "logging.jl"))
using .LogFilter
LogFilter.install_log_filter()

include(joinpath(@__DIR__, "config", "initializers", "rate_limit.jl"))
using .RateLimiter

# ── Security headers ──────────────────────────────────────────────────────────

push!(Genie.Router.pre_response_hooks, (req, res, params) -> begin
    push!(res.headers, "X-Frame-Options"        => "DENY")
    push!(res.headers, "X-Content-Type-Options" => "nosniff")
    push!(res.headers, "Referrer-Policy"        => "strict-origin-when-cross-origin")
    push!(res.headers, "Content-Security-Policy" =>
        "default-src 'self'; " *
        "script-src 'self' 'unsafe-inline' https://unpkg.com; " *
        "style-src 'self' 'unsafe-inline' https://unpkg.com; " *
        "img-src 'self' data: https://*.tile.openstreetmap.org; " *
        "frame-ancestors 'none'")
    req, res, params
end)

# ── Routes (loads controllers and models) ────────────────────────────────────

include(joinpath(@__DIR__, "routes.jl"))
using UserModel

# ── Admin seed ────────────────────────────────────────────────────────────────

let email    = get(ENV, "ADMIN_EMAIL", ""),
    password = get(ENV, "ADMIN_INITIAL_PASSWORD", "")
  if !isempty(email) && !isempty(password)
    existing = UserModel.find_by_email(email)
    if isnothing(existing)
      SearchLight.save!(UserModel.User(
        name          = get(ENV, "ADMIN_NAME", "Admin"),
        email         = email,
        password_hash = UserModel.hash_password(password),
        role          = "admin",
      ))
      @info "Admin user created: $email"
    end
  end
end

# ── Start ─────────────────────────────────────────────────────────────────────

up(8000, "0.0.0.0", async = isinteractive())
