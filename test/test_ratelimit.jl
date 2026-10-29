@testset "rate limiter" begin
    # Empty key (no IP info) is always allowed
    @test RateLimiter.check_rate_limit("")
    @test RateLimiter.check_rate_limit("")

    # Default bucket: 5 requests per hour
    key = "test-submit-" * string(rand(UInt64))
    for _ in 1:5
        @test RateLimiter.check_rate_limit(key)
    end
    @test !RateLimiter.check_rate_limit(key)   # over the limit
    @test !RateLimiter.check_rate_limit(key)   # still blocked

    # Independent keys are tracked independently
    other = "test-submit-" * string(rand(UInt64))
    @test RateLimiter.check_rate_limit(other)

    # Named buckets are independent from each other
    login_key = "test-login-" * string(rand(UInt64))
    for _ in 1:10
        @test RateLimiter.check_rate_limit(
            login_key;
            bucket = "login",
            max_requests = 10,
            window_seconds = 600.0,
        )
    end
    @test !RateLimiter.check_rate_limit(
        login_key;
        bucket = "login",
        max_requests = 10,
        window_seconds = 600.0,
    )
    # The same IP on a different bucket is unaffected
    @test RateLimiter.check_rate_limit(login_key)
end
