module I18n

using Genie.Requests
using GenieSession
using GenieSessionFileSession

export t, current_locale

const DEFAULT_LOCALE = "gl"
const AVAILABLE      = ("gl", "es")

const TRANSLATIONS = include(joinpath(@__DIR__, "..", "locales.jl"))

# Resolve the active locale for the current request.
# Order: ?lang= query param (if valid, and persisted to the session) →
# session :locale → default. Wrapped so it is safe to call outside a request
# context (e.g. tests, GeoJSON serialization), where it returns the default.
function current_locale()::String
    try
        lang = getpayload(:lang, nothing)
        if !isnothing(lang) && string(lang) in AVAILABLE
            GenieSession.set!(:locale, string(lang))
            return string(lang)
        end
        sess = GenieSession.get(:locale)
        (!isnothing(sess) && string(sess) in AVAILABLE) && return string(sess)
    catch
        # no request/session in scope
    end
    DEFAULT_LOCALE
end

# Look up a translation key. Falls back to the default locale, then to the key
# itself so a missing translation is visible rather than blank.
function t(key::AbstractString, locale::AbstractString = current_locale())::String
    k = string(key)
    loc = locale in AVAILABLE ? locale : DEFAULT_LOCALE
    haskey(TRANSLATIONS[loc], k)            && return TRANSLATIONS[loc][k]
    haskey(TRANSLATIONS[DEFAULT_LOCALE], k) && return TRANSLATIONS[DEFAULT_LOCALE][k]
    k
end

end
