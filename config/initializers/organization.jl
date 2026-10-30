module Organization

# Who runs this site, from the environment (.env), so the same code serves the
# Sindicato's deployment without edits. Empty values are simply not shown.
#
#   ORG_NAME           Full name, shown in the header, footer and texts
#   ORG_URL            Main website (the map is one part of it), https://…
#   ORG_EMAIL          Public contact address
#   ORG_PRIVACY_EMAIL  Address for data-protection requests (default: ORG_EMAIL)
#   ORG_LOGO           Logo path under public/, e.g. /img/logo.svg
#   EMBED_ORIGINS      Space-separated origins allowed to show the app in an
#                      iframe, e.g. "https://example.gal https://www.example.gal"

using Genie.Requests

export org, embedded, frame_ancestors

const NAME = strip(get(ENV, "ORG_NAME", "Sindicato de Vivenda de Compostela"))
# Only http(s) URLs and local paths: these are rendered into href/src.
const URL = let u = strip(get(ENV, "ORG_URL", ""))
    occursin(r"^https?://[^\s\"'<>]+$", u) ? u : ""
end
email(var) = let e = strip(get(ENV, var, ""))
    occursin(r"^[^\s@\"'<>]+@[^\s@\"'<>]+\.[^\s@\"'<>]+$", e) ? e : ""
end
const EMAIL = email("ORG_EMAIL")
const PRIVACY_EMAIL = let e = email("ORG_PRIVACY_EMAIL")
    isempty(e) ? EMAIL : e
end
const LOGO = let l = strip(get(ENV, "ORG_LOGO", ""))
    occursin(r"^/[A-Za-z0-9_./-]+$", l) ? l : ""
end
# Strict origin syntax: these go into a response header.
const EMBED_ORIGINS = filter(o -> occursin(r"^https://[a-z0-9.-]+(:[0-9]+)?$", o), split(get(ENV, "EMBED_ORIGINS", "")))

"""
    org(text) -> String

Fill the organisation placeholders in a translated text: {org}, {email},
{privacy_email}.
"""
org(text::AbstractString) = replace(text, "{org}" => NAME, "{email}" => EMAIL, "{privacy_email}" => PRIVACY_EMAIL)

"`?embed=1`: the page is shown inside the Sindicato's website (no header or footer)."
function embedded()::Bool
    return try
        getpayload(:embed, "") == "1"
    catch
        false
    end
end

"CSP frame-ancestors: nobody, unless EMBED_ORIGINS lists the Sindicato's site."
frame_ancestors() = isempty(EMBED_ORIGINS) ? "'none'" : "'self' " * join(EMBED_ORIGINS, " ")

end
