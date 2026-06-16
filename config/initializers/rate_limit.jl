module RateLimiter

export check_rate_limit

# Sliding-window rate limiter keyed on bucket + IP hash.
# State lives in-process; resets on server restart (acceptable for anti-spam).
# Use the `bucket` kwarg to apply independent limits to different operations
# (e.g. bucket="submit" vs bucket="login").

const _store = Dict{String, Vector{Float64}}()
const _lock  = ReentrantLock()

function check_rate_limit(ip_hash::String;
                          bucket::String       = "submit",
                          max_requests::Int    = 5,
                          window_seconds::Float64 = 3600.0)::Bool
    isempty(ip_hash) && return true   # no IP info → allow (shouldn't happen in practice)

    key    = "$(bucket):$(ip_hash)"
    now_ts = time()
    cutoff = now_ts - window_seconds

    lock(_lock) do
        times = get!(_store, key, Float64[])
        filter!(t -> t > cutoff, times)          # evict expired timestamps
        length(times) >= max_requests && return false
        push!(times, now_ts)
        true
    end
end

end
