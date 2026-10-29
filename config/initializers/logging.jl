module LogFilter

using Logging

export install_log_filter

# SearchLight's hydration (to_model) tries `oftype(default, value)` for every
# field. For nullable fields whose default is `nothing`, a non-null column value
# makes that throw; SearchLight logs the exception with @error and then recovers
# via our Callbacks.on_exception (ReportModel.jl), producing the correct value.
# The recovery is sound, but the @error line is pure noise — and at one line per
# populated nullable field per row it would flood production logs. Drop just that
# message; delegate everything else to the wrapped logger.
struct ConversionNoiseFilter{L <: AbstractLogger} <: AbstractLogger
    parent::L
end

const _NOISE = "cannot convert a value to nothing for assignment"

function Logging.handle_message(
        l::ConversionNoiseFilter,
        level,
        message,
        _module,
        group,
        id,
        file,
        line;
        kwargs...,
    )
    occursin(_NOISE, string(message)) && return nothing
    return Logging.handle_message(l.parent, level, message, _module, group, id, file, line; kwargs...)
end

Logging.shouldlog(l::ConversionNoiseFilter, level, _module, group, id) =
    Logging.shouldlog(l.parent, level, _module, group, id)
Logging.min_enabled_level(l::ConversionNoiseFilter) = Logging.min_enabled_level(l.parent)
Logging.catch_exceptions(l::ConversionNoiseFilter) = Logging.catch_exceptions(l.parent)

install_log_filter() = global_logger(ConversionNoiseFilter(global_logger()))

end
