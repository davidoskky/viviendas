# Harden the session cookie. Genie's defaults already set HttpOnly and
# SameSite=Lax, but we set them explicitly so the policy is independent of any
# framework default change. `Secure` is gated on COOKIE_SECURE: browsers drop a
# Secure cookie sent over plain HTTP, so it must stay off until the app runs
# behind TLS — flip COOKIE_SECURE=true at that point.
using GenieSession
using GenieSessionFileSession

GenieSession.session_options(
    Dict{String, Any}(
        "Path" => "/",
        "HttpOnly" => true,
        "SameSite" => "Lax",
        "Secure" => lowercase(get(ENV, "COOKIE_SECURE", "false")) in ("1", "true", "yes"),
        "MaxAge" => 2592000,  # 30 days
    ),
)
