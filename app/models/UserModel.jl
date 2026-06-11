__precompile__(false)
module UserModel

using SearchLight
using SHA
using Dates

export User, find_by_email, verify_password

# ── PBKDF2-HMAC-SHA256 ────────────────────────────────────────────────────────
# RFC 2898 §5.2, single 32-byte block (dk_len = 32 = one SHA-256 output)

const PBKDF2_ITERATIONS = 120_000

function _pbkdf2_sha256(password::String, salt::Vector{UInt8}, iterations::Int)::Vector{UInt8}
    pw = Vector{UInt8}(password)
    # U1 = HMAC-SHA256(pw, salt || INT(1))
    int1 = UInt8[0x00, 0x00, 0x00, 0x01]
    u = hmac_sha256(pw, vcat(salt, int1))
    f = copy(u)
    for _ in 2:iterations
        u = hmac_sha256(pw, u)
        f .⊻= u
    end
    f
end

mutable struct User <: AbstractModel
    id::DbId
    email::String
    password_hash::String
    role::String
    created_at::DateTime

    User(;
        id=DbId(),
        email="",
        password_hash="",
        role="admin",
        created_at=now(),
    ) = new(id, email, password_hash, role, created_at)
end

SearchLight.table(::Type{User}) = "users"

function hash_password(password::String)::String
    salt = rand(UInt8, 32)
    dk   = _pbkdf2_sha256(password, salt, PBKDF2_ITERATIONS)
    "pbkdf2sha256:$(PBKDF2_ITERATIONS):$(bytes2hex(salt)):$(bytes2hex(dk))"
end

function verify_password(password::String, stored_hash::String)::Bool
    parts = split(stored_hash, ":")
    if length(parts) == 4 && parts[1] == "pbkdf2sha256"
        iterations = parse(Int, parts[2])
        salt       = hex2bytes(parts[3])
        expected   = parts[4]
        bytes2hex(_pbkdf2_sha256(password, salt, iterations)) == expected
    elseif length(parts) == 3 && parts[1] == "sha256"
        # Legacy format — still accepted, but new passwords always use PBKDF2
        _, salt_hex, expected = parts
        bytes2hex(sha256(salt_hex * password)) == expected
    else
        false
    end
end

function find_by_email(email::String)
    SearchLight.findone(User, email=email)
end

end
