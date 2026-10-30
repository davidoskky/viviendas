__precompile__(false)
module Db

    # Parameterised SQL on SearchLight's connection, for the queries SearchLight's
    # model API does not cover (aggregates, views). Values are bound as $1, $2, …,
    # never spliced into the SQL.

    using SearchLight
    using SearchLightPostgreSQL: LibPQ

    export query

    "Run `sql` with `params`; rows come back as Dicts with `nothing` for NULL."
    function query(sql::AbstractString, params = Any[])
        res = LibPQ.execute(SearchLight.connection(), sql, params)
        cols = Symbol.(LibPQ.column_names(res))
        return [
            Dict(c => coalesce(res[i, j], nothing) for (j, c) in enumerate(cols))
                for i in 1:LibPQ.num_rows(res)
        ]
    end

end
