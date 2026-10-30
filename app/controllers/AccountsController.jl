__precompile__(false)
module AccountsController

    # Staff accounts: login and logout, each member's profile (own password),
    # and user management for admins. Access rules are in routes.jl (see Auth).

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using SearchLight
    using GenieAuthentication
    using GenieSession

    using Auth: current_user, current_user_id
    using UserModel

    export login_form, login, logout, profile_form, change_password,
        users_index, new_user_form, create_user, set_user_password, delete_user

    t(key) = Main.I18n.t(key)
    not_found() = html("Not found"; status = 404)

    const MIN_PASSWORD = 8

    # ── Login / logout ────────────────────────────────────────────────────────────

    login_form() = html(:admin, "login"; layout = nothing)

    function login()
        login_page(error) = html(:admin, "login"; layout = nothing, error)
        ip = Main.RequestHelpers.client_ip_hash()
        Main.RateLimiter.check_rate_limit(ip; bucket = "login", max_requests = 10, window_seconds = 600.0) ||
            return login_page(t("login.rate_limit"))

        user = UserModel.find_by_email(postpayload(:email, ""))
        if isnothing(user) || !verify_password(postpayload(:password, ""), user.password_hash)
            return login_page(t("login.error"))
        end
        GenieAuthentication.authenticate(string(user.id), GenieSession.session())
        return redirect("/admin/reports")
    end

    function logout()
        GenieAuthentication.deauthenticate()
        return redirect("/admin/login")
    end

    # ── Profile: own password ─────────────────────────────────────────────────────

    profile_form() = html(:admin, "profile/index")

    function change_password()
        u = current_user()
        isnothing(u) && return redirect("/admin/login")
        new_pw = postpayload(:new_password, "")

        errors = String[]
        verify_password(postpayload(:current_password, ""), u.password_hash) ||
            push!(errors, t("admin.profile.err_current_wrong"))
        length(new_pw) < MIN_PASSWORD && push!(errors, t("admin.profile.err_too_short"))
        new_pw == postpayload(:confirm_password, "") || push!(errors, t("admin.profile.err_mismatch"))
        isempty(errors) || return html(:admin, "profile/index"; errors)

        u.password_hash = hash_password(new_pw)
        try
            SearchLight.save!(u)
        catch ex
            @error "Failed to update password" user_id = u.id exception = (ex, catch_backtrace())
            return html(:admin, "profile/index"; errors = [t("admin.profile.err_save")])
        end
        return html(:admin, "profile/index"; success = t("admin.profile.success"))
    end

    # ── User management (admin role) ─────────────────────────────────────────────

    users_page(; kw...) = html(:admin, "users/index"; users = list_all(), kw...)

    users_index() = users_page()

    new_user_form() = html(:admin, "users/new")

    function create_user()
        name = strip(postpayload(:name, ""))
        email = strip(postpayload(:email, ""))
        password = postpayload(:password, "")
        role = postpayload(:role, "member")

        errors = String[]
        isempty(name) && push!(errors, t("admin.user.err_name_required"))
        isempty(email) && push!(errors, t("admin.user.err_email_required"))
        if isempty(password)
            push!(errors, t("admin.user.err_password_required"))
        elseif length(password) < MIN_PASSWORD
            push!(errors, t("admin.user.err_password_too_short"))
        end
        role in ROLES || push!(errors, t("admin.user.err_role_invalid"))
        isempty(errors) && !isnothing(find_by_email(email)) && push!(errors, t("admin.user.err_email_taken"))
        isempty(errors) || return html(:admin, "users/new"; errors)

        user = User(; name, email, password_hash = hash_password(password), role)
        try
            SearchLight.save!(user)
        catch ex
            @error "Failed to create user" exception = (ex, catch_backtrace())
            return html(:admin, "users/new"; errors = [t("admin.user.err_create")])
        end
        return redirect("/admin/users")
    end

    # An admin sets a temporary password for a member who lost theirs; the
    # member can then change it on their profile page.
    function set_user_password()
        target = find_by_id(Router.params(:id))
        isnothing(target) && return not_found()
        new_pw = postpayload(:new_password, "")
        length(new_pw) < MIN_PASSWORD && return users_page(error = t("admin.user.err_password_too_short"))
        target.password_hash = hash_password(new_pw)
        try
            SearchLight.save!(target)
        catch ex
            @error "Failed to set user password" user_id = target.id exception = (ex, catch_backtrace())
            return users_page(error = t("admin.profile.err_save"))
        end
        @info "Password reset by admin" user_id = target.id by = current_user_id()
        return users_page(success = replace(t("admin.user.password_set"), "{name}" => target.name))
    end

    function delete_user()
        target = find_by_id(Router.params(:id))
        isnothing(target) && return not_found()
        string(target.id) == current_user_id() && return users_page(error = t("admin.user.err_delete_self"))
        try
            SearchLight.delete(target)
        catch ex
            @error "Failed to delete user" user_id = target.id exception = (ex, catch_backtrace())
            return users_page(error = t("admin.user.err_delete"))
        end
        return redirect("/admin/users")
    end

end
