@testset "organization settings and IP hash" begin
    using SHA

    # Defaults when .env sets nothing: the Sindicato's name, no embedding
    @test Organization.NAME == "Sindicato de Vivenda de Compostela"
    @test Organization.org("Unha ferramenta do {org}") == "Unha ferramenta do Sindicato de Vivenda de Compostela"
    @test Organization.frame_ancestors() == "'none'"
    @test !Organization.embedded()   # no request in scope

    # Keyed, stable, and not the plain (reversible) SHA-256 of the address
    h = RequestHelpers.ip_hash("203.0.113.7")
    @test h == RequestHelpers.ip_hash(" 203.0.113.7 ")
    @test h != bytes2hex(sha256("203.0.113.7"))
    @test length(h) == 64
end
