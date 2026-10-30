# Access rules: every POST goes through an Auth guard (which checks the CSRF
# token), and every admin page except the login form needs a login.
@testset "route guards" begin
    using Genie
    using Auth: Guarded
    include(joinpath(ROOT, "routes.jl"))

    all_routes = Genie.Router.routes()
    @test !isempty(all_routes)
    for r in all_routes
        if r.method == "POST"
            @test r.action isa Guarded
        end
        if startswith(r.path, "/admin/") && r.path != "/admin/login"
            @test r.action isa Guarded && r.action.role in (:staff, :admin)
        end
    end
    role(path, method = "GET") = only(filter(r -> r.path == path && r.method == method, all_routes)).action.role
    @test role("/admin/users") == :admin
    @test role("/admin/categories/:slug", "POST") == :admin
    @test role("/admin/import/:token/run", "POST") == :admin
    @test role("/admin/reports/:id/approve", "POST") == :staff
    @test role("/submit", "POST") == :anyone
    @test_throws ArgumentError Guarded(() -> nothing, :everyone)
end
