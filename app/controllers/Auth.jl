__precompile__(false)
module Auth

    # Who may call a route, declared next to the route in routes.jl:
    #
    #   route("/admin/zones", admin(ConfigController.zone_create), method = POST)
    #
    # `anyone`, `staff` and `admin` wrap a handler in a `Guarded`, which checks
    # the login and role before the handler runs, and the CSRF token on every
    # POST. Handlers themselves contain no access checks.

    using Genie.Renderer: redirect
    using Genie.Renderer.Html: html
    using Genie.Requests: postpayload
    using Genie.Router: request
    using GenieAuthentication

    using UserModel

    export Guarded, anyone, staff, admin, current_user, current_user_id

    "The logged-in user, or `nothing`."
    function current_user()
        uid = GenieAuthentication.get_authentication()
        return isnothing(uid) ? nothing : UserModel.find_by_id(string(uid))
    end

    "The logged-in user's id as a string (for audit columns), or `nothing`."
    current_user_id() = (uid = GenieAuthentication.get_authentication(); isnothing(uid) ? nothing : string(uid))

    csrf_ok() = Main.CsrfHelper.validate_csrf(postpayload(:_csrf_token, ""))

    """
        Guarded(handler, role)

    A route handler that only runs for `role`: `:anyone`, `:staff` (any
    logged-in member) or `:admin`. Visitors who are not logged in are sent to
    the login page, members without the admin role to the report list, and a
    POST without the session's CSRF token gets 403.
    """
    struct Guarded{F} <: Function
        handler::F
        role::Symbol
        function Guarded(handler::F, role::Symbol) where {F}
            role in (:anyone, :staff, :admin) || throw(ArgumentError("unknown role $role"))
            return new{F}(handler, role)
        end
    end

    function (g::Guarded)()
        if g.role != :anyone
            GenieAuthentication.is_authenticated() || return redirect("/admin/login")
            if g.role == :admin
                u = current_user()
                (isnothing(u) || !is_admin(u)) && return redirect("/admin/reports")
            end
        end
        request().method == "POST" && !csrf_ok() && return html("Forbidden"; status = 403)
        return g.handler()
    end

    anyone(handler) = Guarded(handler, :anyone)
    staff(handler) = Guarded(handler, :staff)
    admin(handler) = Guarded(handler, :admin)

end
