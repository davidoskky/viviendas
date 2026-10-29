module CsrfHelper

using GenieSession
using GenieSessionFileSession
using Random

export csrf_token, validate_csrf

function csrf_token()::String
    tok = GenieSession.get(:csrf_token)
    if isnothing(tok) || isempty(string(tok))
        tok = bytes2hex(rand(UInt8, 32))
        GenieSession.set!(:csrf_token, tok)
    end
    return string(tok)
end

function validate_csrf(submitted::String)::Bool
    isempty(submitted) && return false
    expected = GenieSession.get(:csrf_token)
    isnothing(expected) && return false
    return submitted == string(expected)
end

end
