__precompile__(false)
module UserModel

using SearchLight
using SHA
using Dates

export User, find_by_email, verify_password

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
    # Use SHA-256 with a random salt embedded in the hash string.
    # Format: "sha256:<hex_salt>:<hex_hash>"
    salt = bytes2hex(rand(UInt8, 16))
    hash = bytes2hex(sha256(salt * password))
    "sha256:$(salt):$(hash)"
end

function verify_password(password::String, stored_hash::String)::Bool
    parts = split(stored_hash, ":")
    length(parts) == 3 || return false
    _, salt, expected = parts
    actual = bytes2hex(sha256(salt * password))
    actual == expected
end

function find_by_email(email::String)
    SearchLight.findone(User, email=email)
end

end
