__precompile__(false)
module Db

    # Parameterised SQL on SearchLight's connection, for the queries SearchLight's
    # model API does not cover (aggregates, views, bulk loads). Values are bound
    # as $1, $2, …, never spliced into the SQL.

    using SearchLight
    using SearchLightPostgreSQL: LibPQ

    export query, transaction, positional

    "Run `sql` with `params`; rows come back as Dicts with `nothing` for NULL."
    function query(sql::AbstractString, params = Any[])
        # LibPQ binds `missing` as SQL NULL
        res = LibPQ.execute(SearchLight.connection(), sql, [something(p, missing) for p in params])
        cols = Symbol.(LibPQ.column_names(res))
        return [
            Dict(c => coalesce(res[i, j], nothing) for (j, c) in enumerate(cols))
                for i in 1:LibPQ.num_rows(res)
        ]
    end

    """
        transaction(f)

    Run `f()` inside BEGIN/COMMIT on SearchLight's connection (the one `query`
    uses), rolling back if it throws.
    """
    function transaction(f)
        conn = SearchLight.connection()
        LibPQ.execute(conn, "BEGIN")
        try
            result = f()
            LibPQ.execute(conn, "COMMIT")
            return result
        catch
            LibPQ.execute(conn, "ROLLBACK")
            rethrow()
        end
    end

    """
        positional(sql) -> String

    SearchLight's `?` placeholders as LibPQ's `\$1, \$2, …`, so a WHERE clause
    built for SearchLight's model API also works with `query`.
    """
    function positional(sql::AbstractString)
        n = 0
        return replace(sql, "?" => _ -> "\$$(n += 1)")
    end

end
