__precompile__(false)
module PagesController

    # Static information pages: what the map is, and the privacy notice
    # (GDPR art. 13: the Sindicato is the data controller). Texts live in
    # config/locales.jl; {org}/{email} placeholders come from .env (ORG_*).

    using Genie.Renderer.Html

    export about, privacy

    about() = html(:pages, :about)
    privacy() = html(:pages, :privacy)

end
