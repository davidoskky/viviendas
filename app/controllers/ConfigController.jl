__precompile__(false)
module ConfigController

    # Site configuration (admin role): categories, zones, about/privacy texts.
    # Access rules are in routes.jl (see Auth).

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests

    using Auth: current_user_id
    using ConfigModel
    using ReportModel: VALID_SCOPES

    export categories_index, category_form, category_create, category_update, category_delete,
        zones_index, zone_create, zone_update, zone_delete,
        texts_index, text_save, text_reset

    t(k) = Main.I18n.t(k)
    not_found() = html("Not found"; status = 404)

    # ── Categories ───────────────────────────────────────────────────────────────

    categories_index() = html(:admin, "config/categories"; category_list = category_rows())

    # GET /admin/categories/new and /admin/categories/:slug
    function category_form()
        slug = Router.params(:slug, "")
        slug == "new" && (slug = "")   # whichever route matched /admin/categories/new
        row = isempty(slug) ? nothing : category_row(slug)
        !isempty(slug) && isnothing(row) && return not_found()
        return render_category(row, isnothing(row); errors = String[])
    end

    render_category(row, is_new; errors) = html(
        :admin, "config/category"; category = row, is_new, errors,
        icon_names = ICON_NAMES, scope_names = VALID_SCOPES,
    )

    # Separate handlers for create and update: Genie's Router.params also holds
    # the POSTed fields, so a :slug route param cannot tell the two apart (the
    # create form posts a "slug" field too).
    category_create() = category_save(is_new = true)
    category_update() = category_save(is_new = false)

    function category_save(; is_new::Bool)
        slug = is_new ? "" : Router.params(:slug)
        form = postpayload()
        is_new || (form[:slug] = slug)
        c, errors = validate_category(form; new = is_new)
        if !isempty(errors)
            # Re-show the form with what was typed
            row = Dict(
                :slug => c.slug, :label_gl => c.label_gl, :label_es => c.label_es, :color => c.color,
                :icon => c.icon, :scopes => join(c.scopes, " "), :sort_order => c.sort_order,
                :active => c.active, :reports => is_new ? 0 : something(category_row(slug), Dict(:reports => 0))[:reports],
            )
            return render_category(row, is_new; errors)
        end
        save_category!(c; new = is_new)
        return redirect("/admin/categories")
    end

    function category_delete()
        delete_category!(Router.params(:slug))  # refused (no-op) if the category is in use
        return redirect("/admin/categories")
    end

    # ── Zones ────────────────────────────────────────────────────────────────────

    zones_page(; error = nothing) = html(:admin, "config/zones"; zone_list = zone_rows(), error)

    zones_index() = zones_page()

    sort_order() = something(tryparse(Int, postpayload(:sort_order, "0")), 0)

    function zone_create()
        err = add_zone!(postpayload(:name, ""), sort_order())
        return isnothing(err) ? redirect("/admin/zones") : zones_page(error = t(err))
    end

    function zone_update()
        err = update_zone!(Router.params(:slug), postpayload(:name, ""), sort_order())
        return isnothing(err) ? redirect("/admin/zones") : zones_page(error = t(err))
    end

    function zone_delete()
        delete_zone!(Router.params(:slug))  # refused (no-op) if the zone is in use
        return redirect("/admin/zones")
    end

    # ── Texts ────────────────────────────────────────────────────────────────────

    """
        default_text(page, locale) -> String

    The built-in page text (config/locales.jl) in the editors' simple format,
    to start editing from. Placeholders like {org} are kept.
    """
    function default_text(page, locale)
        k(key) = Main.I18n.t(key, locale)
        if page == "about"
            return join(
                [
                    k("about.intro"),
                    "## " * k("about.how.title") * "\n" * join(("- " * k("about.how.$i") for i in 1:3), "\n"),
                    "## " * k("about.reat.title") * "\n" * k("about.reat.1"),
                    k("about.reat.2"),
                    "## " * k("about.join.title") * "\n" * k("about.join.contact") * " {email}",
                    "## " * k("about.sources.title") * "\n" *
                        join(("- " * k("about.sources.$s") for s in ("reat", "basemap", "geocoding", "icons")), "\n"),
                ], "\n\n",
            )
        else
            sections = [
                ("controller", ["body"]), ("data", ["report", "email", "ip", "third_parties"]),
                ("purpose", ["reports", "abuse"]), ("retention", ["body"]), ("sharing", ["body", "services"]),
                ("cookies", ["body"]), ("rights", ["body"]),
            ]
            parts = String[]
            for (s, keys) in sections
                body = s in ("data", "purpose") ?
                    join(("- " * k("privacy.$s.$x") for x in keys if x != "third_parties"), "\n") *
                    (s == "data" ? "\n\n" * k("privacy.data.third_parties") : "") :
                    join((k("privacy.$s.$x") for x in keys), "\n\n")
                s == "controller" && (body *= " " * k("privacy.contact.email") * " {privacy_email}")
                push!(parts, "## " * k("privacy.$s.title") * "\n" * body)
            end
            return join(parts, "\n\n")
        end
    end

    const LOCALES = ("gl", "es")

    function texts_index()
        page = Router.params(:page, "about")
        page in PAGES || return not_found()
        texts = Dict(
            l => (custom = page_text(page, l), default = default_text(page, l)) for l in LOCALES
        )
        return html(:admin, "config/texts"; text_page = page, texts, text_pages = collect(PAGES))
    end

    function text_save()
        page, locale = Router.params(:page), postpayload(:locale, "")
        (page in PAGES && locale in LOCALES) || return not_found()
        body = strip(postpayload(:body, ""))
        isempty(body) ? reset_page_text!(page, locale) : save_page_text!(page, locale, body, current_user_id())
        return redirect("/admin/texts/$page")
    end

    function text_reset()
        page, locale = Router.params(:page), postpayload(:locale, "")
        (page in PAGES && locale in LOCALES) || return not_found()
        reset_page_text!(page, locale)
        return redirect("/admin/texts/$page")
    end

end
