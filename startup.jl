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

Genie.config.app_env = get(ENV, "JULIA_ENV", "dev")
Genie.config.server_host = "0.0.0.0"
Genie.config.server_port = 8000
Genie.config.websockets_server = false
Genie.config.log_to_file = false
Genie.config.log_level = Logging.Info
Genie.Secrets.secret_token!(get(ENV, "SECRET_KEY", Genie.Secrets.secret()))

# ── LOAD_PATH ─────────────────────────────────────────────────────────────────

for dir in (joinpath(@__DIR__, "app", "controllers"), joinpath(@__DIR__, "app", "models"))
    isdir(dir) && dir ∉ LOAD_PATH && push!(LOAD_PATH, dir)
end

# ── Database ──────────────────────────────────────────────────────────────────

include(joinpath(@__DIR__, "config", "initializers", "database.jl"))
using .Database

let url = get(ENV, "DATABASE_URL", "postgresql://viviendas:viviendas_dev@localhost:5432/viviendas")
    SearchLight.connect(Database.parse_database_url(url))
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

include(joinpath(@__DIR__, "config", "initializers", "request_helpers.jl"))
using .RequestHelpers

include(joinpath(@__DIR__, "config", "initializers", "session.jl"))

include(joinpath(@__DIR__, "config", "initializers", "organization.jl"))
using .Organization

# ── Security headers ──────────────────────────────────────────────────────────

push!(
    Genie.Router.pre_response_hooks,
    (req, res, params) -> begin
        # X-Frame-Options cannot list several sites; when embedding is allowed,
        # the CSP frame-ancestors below is the (modern) control on its own.
        isempty(Organization.EMBED_ORIGINS) && push!(res.headers, "X-Frame-Options" => "DENY")
        push!(res.headers, "X-Content-Type-Options" => "nosniff")
        push!(res.headers, "Referrer-Policy" => "strict-origin-when-cross-origin")
        push!(
            res.headers,
            "Content-Security-Policy" =>
                "default-src 'self'; " *
                "script-src 'self' 'unsafe-inline' https://unpkg.com; " *
                "style-src 'self' 'unsafe-inline' https://unpkg.com; " *
                "img-src 'self' data: blob: https://*.tile.openstreetmap.org https://unpkg.com https://www.ign.es; " *
                # Public map: OpenFreeMap vector tiles (style, tiles, fonts, sprites)
                "connect-src 'self' https://nominatim.openstreetmap.org https://tiles.openfreemap.org; " *
                # MapLibre runs its tile parser in a worker created from a blob URL
                "worker-src 'self' blob:; child-src blob:; " *
                "frame-ancestors " * Organization.frame_ancestors(),
        )
        req, res, params
    end,
)

# ── Routes (loads controllers and models) ────────────────────────────────────

include(joinpath(@__DIR__, "routes.jl"))
using UserModel
using ReportModel  # views call Main.ReportModel helpers (category labels, addresses)

# ── Admin seed ────────────────────────────────────────────────────────────────

let email = get(ENV, "ADMIN_EMAIL", ""), password = get(ENV, "ADMIN_INITIAL_PASSWORD", "")
    if !isempty(email) && !isempty(password)
        existing = UserModel.find_by_email(email)
        if isnothing(existing)
            SearchLight.save!(
                UserModel.User(
                    name = get(ENV, "ADMIN_NAME", "Admin"),
                    email = email,
                    password_hash = UserModel.hash_password(password),
                    role = "admin",
                ),
            )
            @info "Admin user created: $email"
        end
    end
end

# ── Start ─────────────────────────────────────────────────────────────────────

up(8000, "0.0.0.0", async = isinteractive())
