using SearchLight

# Creates the initial admin user from env vars if not already present.
# Runs once at app startup; safe to call repeatedly.

email = get(ENV, "ADMIN_EMAIL", "")
password = get(ENV, "ADMIN_INITIAL_PASSWORD", "")

if !isempty(email) && !isempty(password)
    existing = SearchLight.findone(UserModel.User, email = email)
    if isnothing(existing)
        admin = UserModel.User(
            email = email,
            password_hash = UserModel.hash_password(password),
            role = "admin",
        )
        SearchLight.save!(admin)
        @info "Admin user created: $email"
    end
end
