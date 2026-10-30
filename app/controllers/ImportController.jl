__precompile__(false)
module ImportController

    # Admin › Import: upload a mapping sheet (CSV), preview how each row maps,
    # then import in the background (geocoding takes ~1 s per address) with a
    # self-refreshing status page. Admin role; access rules are in routes.jl.

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using Dates
    using Random

    using Auth: current_user_id
    using SheetImport

    export import_form, import_preview, import_run, import_status

    const MAX_BYTES = 2_000_000

    "An uploaded sheet waiting for the admin to confirm the import."
    struct Staged
        text::String
        approve::Bool
        source::String   # file name, recorded in the reports' notes
        at::DateTime
    end

    "A running or finished import, polled by the status page."
    Base.@kwdef mutable struct ImportJob
        source::String
        approve::Bool
        started::DateTime = now()
        total::Int = 0        # rows; known once the sheet is planned
        done::Int = 0
        finished::Bool = false
        error::Union{String, Nothing} = nothing
        result::Union{NamedTuple, Nothing} = nothing   # (; created, skipped, to_review)
    end

    # Both keyed by a random token. In memory: a restart drops them (re-upload).
    const STAGED = Dict{String, Staged}()
    const JOBS = Dict{String, ImportJob}()
    const LOCK = ReentrantLock()

    t(k) = Main.I18n.t(k)
    not_found() = html("Not found"; status = 404)
    valid_token(s) = occursin(r"^[0-9a-f]{32}$", s)
    running() = lock(() -> any(j -> !j.finished, values(JOBS)), LOCK)

    form_page(; error = nothing) = html(:admin, "import/form"; error, busy = running())

    import_form() = form_page()

    # POST /admin/import (multipart): stage the file, show the mapping
    function import_preview()
        infilespayload(:sheet) || return form_page(error = t("admin.import.err_file"))
        file = filespayload(:sheet)
        length(file.data) > MAX_BYTES && return form_page(error = t("admin.import.err_size"))
        text = String(copy(file.data))
        isvalid(text) || return form_page(error = t("admin.import.err_encoding"))
        plans = try
            plan_sheet(text)
        catch ex
            @warn "Sheet could not be read" exception = ex
            return form_page(error = t("admin.import.err_parse"))
        end
        isempty(plans) && return form_page(error = t("admin.import.err_empty"))

        token = bytes2hex(rand(RandomDevice(), UInt8, 16))
        approve = postpayload(:approve, "") == "1"
        source = basename(file.name)
        lock(LOCK) do
            # Drop stagings older than an hour
            filter!(kv -> now() - kv.second.at < Hour(1), STAGED)
            STAGED[token] = Staged(text, approve, source, now())
        end
        return html(:admin, "import/preview"; token, plans, approve, source, busy = running())
    end

    # POST /admin/import/:token/run: start the import in the background
    function import_run()
        token = Router.params(:token)
        valid_token(token) || return not_found()
        running() && return form_page(error = t("admin.import.err_busy"))
        staged = lock(() -> pop!(STAGED, token, nothing), LOCK)
        isnothing(staged) && return form_page(error = t("admin.import.err_expired"))

        job = ImportJob(source = staged.source, approve = staged.approve)
        lock(() -> (JOBS[token] = job), LOCK)
        @info "Sheet import started" staged.source staged.approve by = current_user_id()
        @async try
            res = run_import(
                staged.text; staged.approve, staged.source,
                on_row = (i, n, _) -> lock(() -> (job.done = i; job.total = n), LOCK),
            )
            lock(() -> (job.result = (; res.created, res.skipped, res.to_review)), LOCK)
            @info "Sheet import finished" staged.source res.created res.skipped res.to_review
        catch ex
            @error "Sheet import failed" staged.source exception = (ex, catch_backtrace())
            lock(() -> (job.error = sprint(showerror, ex)), LOCK)
        finally
            lock(() -> (job.finished = true), LOCK)
        end
        return redirect("/admin/import/$token")
    end

    # GET /admin/import/:token: progress, refreshing until done
    function import_status()
        token = Router.params(:token)
        job = valid_token(token) ? lock(() -> get(JOBS, token, nothing), LOCK) : nothing
        isnothing(job) && return not_found()
        # A snapshot, so the page does not read fields the import is writing
        return html(:admin, "import/status"; job = lock(() -> deepcopy(job), LOCK))
    end

end
