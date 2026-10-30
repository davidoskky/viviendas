__precompile__(false)
module ImportController

    # Admin › Import: upload a mapping sheet (CSV), preview how each row maps,
    # then import in the background (geocoding takes ~1 s per address) with a
    # self-refreshing status page. Admin role only.

    using Genie
    using Genie.Router
    using Genie.Renderer.Html
    using Genie.Requests
    using GenieAuthentication
    using Dates
    using Random

    using SheetImport

    export import_form, import_preview, import_run, import_status

    const MAX_BYTES = 2_000_000

    # Uploaded sheets waiting for confirmation, and running/finished imports,
    # keyed by a random token. In memory: a restart drops them (re-upload).
    const STAGED = Dict{String, NamedTuple}()
    const JOBS = Dict{String, Dict{Symbol, Any}}()
    const LOCK = ReentrantLock()

    guard(; post = false) = let r = Main.AdminController.require_admin()
        isnothing(r) || return r
        post ? Main.AdminController.check_csrf() : nothing
    end
    t(k) = Main.I18n.t(k)
    valid_token(s) = occursin(r"^[0-9a-f]{32}$", s)
    running() = lock(() -> any(j -> !j[:finished], values(JOBS)), LOCK)

    form_page(; error = nothing) = html(:admin, "import/form"; error, busy = running())

    function import_form()
        r = guard()
        isnothing(r) || return r
        return form_page()
    end

    # POST /admin/import (multipart): stage the file, show the mapping
    function import_preview()
        r = guard(post = true)
        isnothing(r) || return r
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
        lock(LOCK) do
            # Drop stagings older than an hour
            filter!(kv -> now() - kv.second.at < Hour(1), STAGED)
            STAGED[token] = (; text, approve, source = basename(file.name), at = now())
        end
        return html(:admin, "import/preview"; token, plans, approve, source = basename(file.name), busy = running())
    end

    # POST /admin/import/:token/run: start the import in the background
    function import_run()
        r = guard(post = true)
        isnothing(r) || return r
        token = Router.params(:token)
        valid_token(token) || return html("Not found"; status = 404)
        running() && return form_page(error = t("admin.import.err_busy"))
        staged = lock(() -> pop!(STAGED, token, nothing), LOCK)
        isnothing(staged) && return form_page(error = t("admin.import.err_expired"))

        job = Dict{Symbol, Any}(
            :total => 0, :done => 0, :finished => false, :error => nothing, :result => nothing,
            :source => staged.source, :approve => staged.approve, :started => now(),
        )
        lock(() -> (JOBS[token] = job), LOCK)
        by = GenieAuthentication.get_authentication()
        @info "Sheet import started" source = staged.source approve = staged.approve by
        @async try
            res = run_import(
                staged.text; approve = staged.approve, source = staged.source,
                on_row = (i, n, _) -> lock(() -> (job[:done] = i; job[:total] = n), LOCK),
            )
            lock(() -> (job[:result] = (; res.created, res.skipped, res.to_review)), LOCK)
            @info "Sheet import finished" source = staged.source res.created res.skipped res.to_review
        catch ex
            @error "Sheet import failed" source = staged.source exception = (ex, catch_backtrace())
            lock(() -> (job[:error] = sprint(showerror, ex)), LOCK)
        finally
            lock(() -> (job[:finished] = true), LOCK)
        end
        return redirect("/admin/import/$token")
    end

    # GET /admin/import/:token: progress, refreshing until done
    function import_status()
        r = guard()
        isnothing(r) || return r
        token = Router.params(:token)
        job = valid_token(token) ? lock(() -> get(JOBS, token, nothing), LOCK) : nothing
        isnothing(job) && return html("Not found"; status = 404)
        return html(:admin, "import/status"; job = lock(() -> copy(job), LOCK))
    end

end
