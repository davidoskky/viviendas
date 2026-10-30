using Test

const ROOT = dirname(@__DIR__)

# Make the app's models/controllers importable, exactly as startup.jl does.
for dir in (joinpath(ROOT, "app", "controllers"), joinpath(ROOT, "app", "models"))
    isdir(dir) && dir ∉ LOAD_PATH && push!(LOAD_PATH, dir)
end

# Load the pure initializer modules under test (no DB connection happens here).
include(joinpath(ROOT, "config", "initializers", "view_helpers.jl"))
include(joinpath(ROOT, "config", "initializers", "i18n.jl"))
include(joinpath(ROOT, "config", "initializers", "rate_limit.jl"))
include(joinpath(ROOT, "config", "initializers", "logging.jl"))
include(joinpath(ROOT, "config", "initializers", "database.jl"))
include(joinpath(ROOT, "config", "initializers", "request_helpers.jl"))
include(joinpath(ROOT, "config", "initializers", "organization.jl"))

using .ViewHelpers
using .I18n
using .RateLimiter
using .LogFilter
using .Database

# Silence SearchLight's nullable-hydration @error noise (see config/initializers/logging.jl).
LogFilter.install_log_filter()

using UserModel
using ReportModel

@testset "viviendas" begin
    include("test_escape.jl")
    include("test_i18n.jl")
    include("test_password.jl")
    include("test_ratelimit.jl")
    include("test_geojson.jl")
    include("test_validation.jl")
    include("test_reat.jl")
    include("test_sheet.jl")
    include("test_organization.jl")
    include("test_config.jl")
    include("test_integration.jl")  # self-skips without DATABASE_URL
    include("test_routes.jl")       # last: loads the controllers into Main, as the app does
end
