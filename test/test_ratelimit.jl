@testset "rate limiter" begin
    # Empty key (no IP info) is always allowed
    @test RateLimiter.check_rate_limit("")
    @test RateLimiter.check_rate_limit("")

    # A fresh key allows exactly MAX_REQUESTS, then blocks
    key = "test-key-" * string(rand(UInt64))
    for _ in 1:RateLimiter.MAX_REQUESTS
        @test RateLimiter.check_rate_limit(key)
    end
    @test !RateLimiter.check_rate_limit(key)   # over the limit
    @test !RateLimiter.check_rate_limit(key)   # still blocked

    # Independent keys are tracked independently
    other = "test-key-" * string(rand(UInt64))
    @test RateLimiter.check_rate_limit(other)
end
