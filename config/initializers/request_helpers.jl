module RequestHelpers

using Genie
using Genie.Requests
using SHA

export client_ip_hash

# Hash of the client IP. Used both as the rate-limit key and as the only trace
# of the submitter we keep — the raw IP is never persisted. Prefers the first
# hop in X-Forwarded-For (the real client when behind a proxy) and falls back
# to REMOTE_ADDR.
function client_ip_hash()::String
    raw = get(
        Genie.Requests.getheaders(),
        "X-Forwarded-For",
        get(Genie.Requests.getheaders(), "REMOTE_ADDR", ""),
    )
    return isempty(raw) ? "" : bytes2hex(sha256(split(raw, ",")[1] |> strip))
end

end
