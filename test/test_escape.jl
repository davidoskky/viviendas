@testset "ViewHelpers.h" begin
    @test ViewHelpers.h("<script>alert(1)</script>") == "&lt;script&gt;alert(1)&lt;/script&gt;"
    @test ViewHelpers.h(nothing) == ""
    @test ViewHelpers.h("a & b") == "a &amp; b"
    @test occursin("&quot;", ViewHelpers.h("say \"hi\""))
    @test ViewHelpers.h(42) == "42"            # non-strings stringified
    @test ViewHelpers.h(SubString("xy<", 1)) == "xy&lt;"  # SubString accepted
end

@testset "ViewHelpers.safe_url" begin
    @test ViewHelpers.safe_url("https://example.com/x") == "https://example.com/x"
    @test ViewHelpers.safe_url("http://example.com") == "http://example.com"
    @test ViewHelpers.safe_url("HTTP://EXAMPLE.COM") == "HTTP://EXAMPLE.COM"  # case-insensitive
    @test ViewHelpers.safe_url("javascript:alert(1)") == ""
    @test ViewHelpers.safe_url("data:text/html,<script>") == ""
    @test ViewHelpers.safe_url(nothing) == ""
    @test ViewHelpers.safe_url("   ") == ""
end

@testset "ViewHelpers.thousands" begin
    @test ViewHelpers.thousands(0) == "0"
    @test ViewHelpers.thousands(999) == "999"
    @test ViewHelpers.thousands(3231) == "3.231"
    @test ViewHelpers.thousands(1234567) == "1.234.567"
end
