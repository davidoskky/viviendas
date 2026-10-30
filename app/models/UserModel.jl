__precompile__(false)
module UserModel

    using SearchLight
    using SHA
    using Dates

    export User, ROLES, is_admin, find_by_email, find_by_id, list_all, hash_password, verify_password

    const PBKDF2_ITERATIONS = 120_000

    function _pbkdf2_sha256(password::String, salt::Vector{UInt8}, iterations::Int)::Vector{UInt8}
        pw = Vector{UInt8}(password)
        int1 = UInt8[0x00, 0x00, 0x00, 0x01]
        u = hmac_sha256(pw, vcat(salt, int1))
        f = copy(u)
        for _ in 2:iterations
            u = hmac_sha256(pw, u)
            f .⊻= u
        end
        return f
    end

    # "admin": everything, including users and site configuration;
    # "member": moderates reports and fixes registry positions.
    const ROLES = ("admin", "member")

    Base.@kwdef mutable struct User <: AbstractModel
        id::DbId = DbId()
        name::String = ""
        email::String = ""
        password_hash::String = ""
        role::String = "member"
        created_at::DateTime = now()
    end

    is_admin(u::User) = u.role == "admin"

    SearchLight.table(::Type{User}) = "users"

    function hash_password(password::String)::String
        salt = rand(UInt8, 32)
        dk = _pbkdf2_sha256(password, salt, PBKDF2_ITERATIONS)
        return "pbkdf2sha256:$(PBKDF2_ITERATIONS):$(bytes2hex(salt)):$(bytes2hex(dk))"
    end

    function verify_password(password::String, stored_hash::String)::Bool
        parts = split(stored_hash, ":")
        length(parts) == 4 && parts[1] == "pbkdf2sha256" || return false
        iterations = parse(Int, parts[2])
        salt = hex2bytes(parts[3])
        return bytes2hex(_pbkdf2_sha256(password, salt, iterations)) == parts[4]
    end

    function find_by_email(email::AbstractString)
        return SearchLight.findone(User, email = String(email))
    end
    function find_by_id(id::AbstractString)
        return SearchLight.findone(User, id = String(id))
    end
    list_all() = SearchLight.find(User; order = SearchLight.SQLOrder("created_at", "ASC"))

end
