module ViewHelpers

using Genie.Renderer.Html  # reexports escapeHTML from HttpCommon

export h, safe_url, thousands

# Integer with Galician/Spanish digit grouping: 15000 → "15.000".
thousands(n::Integer)::String = replace(string(n), r"(?<=\d)(?=(\d{3})+$)" => ".")

# HTML-escape any user-controlled value for safe interpolation into templates.
# Genie .jl.html templates emit `$(...)` and `<% %>` output raw, so every dynamic
# value derived from user input must pass through here. Handles Nothing and
# SubString, which escapeHTML(::String) alone would reject.
h(::Nothing)::String = ""
h(x)::String = escapeHTML(string(x))

# Scheme allowlist for user-supplied URLs (e.g. evidence_url) rendered into an
# href. Only http/https survive; everything else (javascript:, data:, …) becomes
# empty so it cannot execute. The result should still be passed through h() for
# attribute-quote escaping.
function safe_url(x)::String
    isnothing(x) && return ""
    s = strip(string(x))
    isempty(s) && return ""
    return occursin(r"^https?://"i, s) ? s : ""
end

end
