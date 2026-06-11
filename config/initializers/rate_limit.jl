module RateLimiter

export check_rate_limit

# Sliding-window rate limiter keyed on IP hash.
# State lives in-process; resets on server restart (acceptable for anti-spam).

const MAX_REQUESTS    = 5       # submissions allowed …
const WINDOW_SECONDS  = 3600.0  # … per rolling hour

const _store = Dict{String, Vector{Float64}}()
const _lock  = ReentrantLock()

function check_rate_limit(ip_hash::String)::Bool
    isempty(ip_hash) && return true   # no IP info → allow (shouldn't happen in practice)

    now_ts = time()
    cutoff = now_ts - WINDOW_SECONDS

    lock(_lock) do
        times = get!(_store, ip_hash, Float64[])
        filter!(t -> t > cutoff, times)          # evict expired timestamps
        length(times) >= MAX_REQUESTS && return false
        push!(times, now_ts)
        true
    end
end

end
