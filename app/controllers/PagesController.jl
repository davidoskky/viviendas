__precompile__(false)
module PagesController

    # Static information pages: what the map is, and the privacy notice
    # (GDPR art. 13: the Sindicato is the data controller). Built-in texts
    # live in config/locales.jl; admins can replace them per language in
    # Admin › Texts (page_texts table). {org}/{email} come from .env (ORG_*).

    using Genie.Renderer.Html
    using ConfigModel

    export about, privacy

    function page(name::String)
        custom = page_text(name, Main.I18n.current_locale())
        isnothing(custom) && return html(:pages, Symbol(name))
        # render_simple escapes everything it does not turn into markup itself
        body = render_simple(Main.Organization.org(custom); escape = Main.ViewHelpers.h)
        return html(:pages, :custom; page_title = Main.I18n.t(name * ".title"), page_body = body)
    end

    about() = page("about")
    privacy() = page("privacy")

end
