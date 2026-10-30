__precompile__(false)
module PagesController

    # Static information pages: what the map is, and the privacy notice
    # (GDPR art. 13: the Sindicato is the data controller). Built-in texts
    # live in config/locales.jl; admins can replace them per language in
    # Admin › Texts (page_texts table). {org}/{email} come from .env (ORG_*).

    using Genie.Renderer.Html
    using ConfigModel
    using ReportModel: load_categories, load_zones, category_label
    using StatsModel

    export about, privacy, stats

    function page(name::String)
        custom = page_text(name, Main.I18n.current_locale())
        isnothing(custom) && return html(:pages, Symbol(name))
        # render_simple escapes everything it does not turn into markup itself
        body = render_simple(Main.Organization.org(custom); escape = Main.ViewHelpers.h)
        return html(:pages, :custom; page_title = Main.I18n.t(name * ".title"), page_body = body)
    end

    about() = page("about")
    privacy() = page("privacy")

    # Public figures (/stats): REAT registry and approved reports. Report
    # counts of 1–4 are published as "fewer than 5" (StatsModel.shown_count).
    function stats()
        locale = Main.I18n.current_locale()
        categories, zones = load_categories(), load_zones()
        zone_name(slug) = (i = findfirst(z -> z.slug == slug, zones); isnothing(i) ? slug : zones[i].name)
        counts = report_counts()
        # Postal codes with few tourist flats (rural ones) folded into one row
        codes = reat_by_postal_code()
        main_codes = filter(c -> c.vut >= 5, codes)
        rest = filter(c -> c.vut < 5, codes)
        return html(
            :pages, :stats;
            reat = reat_summary(),
            postal_codes = main_codes,
            other_postal_codes = (
                count = length(rest), vut = sum(c.vut for c in rest; init = 0),
                places = sum(c.places for c in rest; init = 0),
            ),
            change = reat_change(),
            report_total = counts.total,   # 0 → "none yet"; shown as below otherwise
            report_total_shown = shown_count(counts.total),
            report_unlisted = counts.unlisted,   # 0 → tile hidden
            report_unlisted_shown = shown_count(counts.unlisted),
            report_categories = [
                (label = category_label(categories, c.key, locale), n = shown_count(c.n)) for c in counts.by_category
            ],
            report_zones = [(label = zone_name(z.key), n = shown_count(z.n)) for z in counts.by_zone],
        )
    end

end
