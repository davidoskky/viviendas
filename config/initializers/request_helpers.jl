module RequestHelpers

using Genie
using Genie.Requests
using SHA

export client_ip_hash

# Keyed hash of the client IP. Used both as the rate-limit key and as the only
# trace of the submitter we keep — the raw IP is never persisted. Keyed with
# SECRET_KEY (HMAC): a plain SHA-256 of an IPv4 address can be reversed by
# hashing all 2^32 of them. Prefers the first hop in X-Forwarded-For (the real
# client when behind a proxy) and falls back to REMOTE_ADDR.
const IP_HASH_KEY = Vector{UInt8}(get(ENV, "SECRET_KEY", "dev-only-key"))

ip_hash(ip::AbstractString)::String = bytes2hex(hmac_sha256(IP_HASH_KEY, String(strip(ip))))

function client_ip_hash()::String
    raw = get(
        Genie.Requests.getheaders(),
        "X-Forwarded-For",
        get(Genie.Requests.getheaders(), "REMOTE_ADDR", ""),
    )
    return isempty(raw) ? "" : ip_hash(split(raw, ",")[1])
end

end
