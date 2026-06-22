@testset "password hashing" begin
    h = UserModel.hash_password("correct horse battery staple")
    parts = split(h, ":")
    @test length(parts) == 4
    @test parts[1] == "pbkdf2sha256"
    @test parse(Int, parts[2]) == UserModel.PBKDF2_ITERATIONS
    @test length(hex2bytes(parts[3])) == 32   # salt
    @test length(hex2bytes(parts[4])) == 32   # derived key

    @test UserModel.verify_password("correct horse battery staple", h)
    @test !UserModel.verify_password("wrong password", h)

    # Distinct salts → distinct hashes for the same password
    @test UserModel.hash_password("same") != UserModel.hash_password("same")

    # Malformed hashes are rejected, never crash
    @test !UserModel.verify_password("x", "garbage")
    @test !UserModel.verify_password("x", "")
end
