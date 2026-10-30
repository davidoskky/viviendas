__precompile__(false)
module ConfigModel

    # Site configuration that admins edit in the browser: categories, zones and
    # the about/privacy texts. Validation lives here so the controller only
    # wires requests to it.

    using Unicode
    using Db: query
    using ReportModel: VALID_SCOPES

    export ICON_NAMES, category_rows, category_row, validate_category, save_category!,
        delete_category!, zone_rows, add_zone!, update_zone!, delete_zone!, slugify,
        PAGES, page_text, save_page_text!, reset_page_text!, render_simple

    # Must match the keys in public/js/map_icons.js (a test checks this).
    const ICON_NAMES = [
        "luggage", "door-closed", "building-2", "triangle-alert", "shield-off", "trending-up",
        "key-round", "shopping-bag", "users", "lock", "ellipsis", "house", "store", "hammer",
        "banknote", "ban", "megaphone", "info",
    ]

    # ── Categories ───────────────────────────────────────────────────────────────

    "All categories with how many reports use each (inactive ones included)."
    category_rows() = query(
        """
        SELECT c.slug, c.label_gl, c.label_es, array_to_string(c.scopes, ' ') AS scopes,
               c.color, c.icon, c.sort_order, c.active,
               (SELECT count(*) FROM reports r WHERE r.category = c.slug) AS reports
        FROM categories c ORDER BY c.sort_order, c.slug
        """
    )

    function category_row(slug)
        rows = category_rows()
        i = findfirst(r -> r[:slug] == slug, rows)
        return isnothing(i) ? nothing : rows[i]
    end

    """
        validate_category(form; new) -> (category, errors)

    `form` holds strings from the edit form. Returns the cleaned values and a
    list of error keys (empty when valid).
    """
    function validate_category(form::AbstractDict; new::Bool)
        get_s(k) = strip(string(get(form, k, "")))
        c = (
            slug = get_s(:slug),
            label_gl = get_s(:label_gl),
            label_es = get_s(:label_es),
            color = lowercase(get_s(:color)),
            icon = get_s(:icon),
            scopes = [s for s in VALID_SCOPES if get(form, Symbol("scope_" * s), "") == "1"],
            sort_order = something(tryparse(Int, get_s(:sort_order)), 0),
            active = get(form, :active, "") == "1",
        )
        errors = String[]
        if new
            occursin(r"^[a-z][a-z0-9_]{1,40}$", c.slug) || push!(errors, "admin.config.err_slug")
            isnothing(category_row(c.slug)) || push!(errors, "admin.config.err_slug_taken")
        end
        (isempty(c.label_gl) || isempty(c.label_es)) && push!(errors, "admin.config.err_labels")
        occursin(r"^#[0-9a-f]{6}$", c.color) || push!(errors, "admin.config.err_color")
        c.icon in ICON_NAMES || push!(errors, "admin.config.err_icon")
        isempty(c.scopes) && push!(errors, "admin.config.err_scopes")
        return c, errors
    end

    pg_array(xs) = "{" * join(xs, ",") * "}"

    function save_category!(c; new::Bool)
        params = Any[c.slug, c.label_gl, c.label_es, pg_array(c.scopes), c.color, c.icon, c.sort_order, c.active]
        if new
            query(
                """
                INSERT INTO categories (slug, label_gl, label_es, scopes, color, icon, sort_order, active)
                VALUES (\$1, \$2, \$3, \$4::report_scope[], \$5, \$6, \$7, \$8)
                """,
                params,
            )
        else
            query(
                """
                UPDATE categories SET label_gl = \$2, label_es = \$3, scopes = \$4::report_scope[],
                  color = \$5, icon = \$6, sort_order = \$7, active = \$8
                WHERE slug = \$1
                """,
                params,
            )
        end
        return nothing
    end

    "Delete an unused category; categories with reports can only be deactivated."
    function delete_category!(slug)
        row = category_row(slug)
        (isnothing(row) || row[:reports] > 0) && return false
        query("DELETE FROM categories WHERE slug = \$1", Any[slug])
        return true
    end

    # ── Zones ────────────────────────────────────────────────────────────────────

    zone_rows() = query(
        """
        SELECT z.slug, z.name, z.sort_order,
               (SELECT count(*) FROM reports r WHERE r.zone = z.slug) AS reports
        FROM zones z ORDER BY z.sort_order, z.name
        """
    )

    "\"San Pedro / Concheiros\" → \"san-pedro-concheiros\""
    slugify(name) = strip(replace(lowercase(Unicode.normalize(name; stripmark = true)), r"[^a-z0-9]+" => "-"), '-')

    "Add a zone; returns an error key, or nothing."
    function add_zone!(name, sort_order)
        name = strip(name)
        isempty(name) && return "admin.config.err_zone_name"
        slug = slugify(name)
        isempty(slug) && return "admin.config.err_zone_name"
        any(z -> z[:slug] == slug, zone_rows()) && return "admin.config.err_zone_taken"
        query("INSERT INTO zones (slug, name, sort_order) VALUES (\$1, \$2, \$3)", Any[slug, name, sort_order])
        return nothing
    end

    "Rename or reorder a zone. The slug stays, so reports keep their zone."
    function update_zone!(slug, name, sort_order)
        isempty(strip(name)) && return "admin.config.err_zone_name"
        query("UPDATE zones SET name = \$2, sort_order = \$3 WHERE slug = \$1", Any[slug, strip(name), sort_order])
        return nothing
    end

    function delete_zone!(slug)
        z = filter(r -> r[:slug] == slug, zone_rows())
        (isempty(z) || only(z)[:reports] > 0) && return false
        query("DELETE FROM zones WHERE slug = \$1", Any[slug])
        return true
    end

    # ── Page texts (about, privacy) ──────────────────────────────────────────────

    const PAGES = ("about", "privacy")

    "The admin-edited text of a page in a locale, or nothing (use the built-in one)."
    function page_text(page, locale)
        rows = query("SELECT body FROM page_texts WHERE page = \$1 AND locale = \$2", Any[page, locale])
        return isempty(rows) ? nothing : only(rows)[:body]
    end

    function save_page_text!(page, locale, body, user_id)
        query(
            """
            INSERT INTO page_texts (page, locale, body, updated_by) VALUES (\$1, \$2, \$3, \$4)
            ON CONFLICT (page, locale) DO UPDATE SET body = EXCLUDED.body,
              updated_by = EXCLUDED.updated_by, updated_at = now()
            """,
            Any[page, locale, body, user_id],
        )
        return nothing
    end

    reset_page_text!(page, locale) =
        (query("DELETE FROM page_texts WHERE page = \$1 AND locale = \$2", Any[page, locale]); nothing)

    """
        render_simple(text; escape) -> HTML string

    The editors' text format: blank lines separate paragraphs, `## ` starts a
    heading, `- ` lines form a list, and a bare http(s) URL or e-mail address
    becomes a link. Everything else is escaped, so the text cannot inject
    markup. `escape` is the HTML escaper (ViewHelpers.h).
    """
    function render_simple(text::AbstractString; escape)
        link(s) = replace(
            escape(s),
            r"https?://[^\s<>\"']+" => (u -> "<a href=\"$u\">$u</a>"),
            r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}" => (e -> "<a href=\"mailto:$e\">$e</a>"),
        )
        out = IOBuffer()
        for block in split(replace(strip(text), "\r\n" => "\n"), r"\n\s*\n")
            lines = [strip(l) for l in split(block, '\n') if !isempty(strip(l))]
            isempty(lines) && continue
            # A block may start with a heading, then a list or a paragraph
            if startswith(lines[1], "## ")
                print(out, "<h2>", link(lines[1][4:end]), "</h2>\n")
                lines = lines[2:end]
                isempty(lines) && continue
            end
            if all(l -> startswith(l, "- "), lines)
                print(out, "<ul>", join(("<li>" * link(l[3:end]) * "</li>" for l in lines)), "</ul>\n")
            else
                print(out, "<p>", join(link.(lines), "<br>"), "</p>\n")
            end
        end
        return String(take!(out))
    end

end
