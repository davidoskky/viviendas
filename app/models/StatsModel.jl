__precompile__(false)
module StatsModel

    # Figures for the public "Cifras" page: the REAT registry (official,
    # complete) and the Sindicato's approved reports (documented cases, not
    # a census).

    using Dates
    using Db: query

    export VUT_TYPE, MIN_COUNT, reat_summary, reat_by_postal_code, reat_change, report_counts, shown_count

    # The REAT type of tourist flats (vivendas de uso turístico)
    const VUT_TYPE = "VIVIENDAS USO TURÍSTICO"

    # Report counts below this are shown as "fewer than 5": a zone with one or
    # two reports can point at a building or a person, and tiny counts mislead.
    const MIN_COUNT = 5

    "A report count as published: the number, or `nothing` when it is 1–$(MIN_COUNT - 1)."
    shown_count(n::Integer) = 0 < n < MIN_COUNT ? nothing : n

    """
        reat_summary() -> NamedTuple or nothing

    The latest snapshot: its date, totals, tourist-flat totals and places and
    beds per type (most beds first). `nothing` before the first import.
    """
    function reat_summary()
        types = query(
            """
            SELECT type, count(*) AS places, coalesce(sum(beds), 0) AS beds
            FROM registered_accommodations GROUP BY type ORDER BY beds DESC, type
            """
        )
        isempty(types) && return nothing
        snapshot = only(query("SELECT max(snapshot) AS d FROM registered_accommodations"))[:d]
        vut = something(findfirst(t -> t[:type] == VUT_TYPE, types), 0)
        return (
            snapshot = snapshot,
            places = sum(t[:places] for t in types),
            beds = sum(t[:beds] for t in types),
            vut_places = vut == 0 ? 0 : types[vut][:places],
            vut_beds = vut == 0 ? 0 : types[vut][:beds],
            types = [(type = t[:type], places = t[:places], beds = t[:beds]) for t in types],
        )
    end

    """
        reat_by_postal_code() -> Vector

    Tourist flats and all registered places per postal code, most flats
    first. Entries without a postal code are grouped under `nothing`.
    """
    function reat_by_postal_code()
        rows = query(
            """
            SELECT postal_code, count(*) FILTER (WHERE type = \$1) AS vut, count(*) AS places
            FROM registered_accommodations GROUP BY postal_code ORDER BY vut DESC, postal_code
            """,
            [VUT_TYPE],
        )
        return [(postal_code = r[:postal_code], vut = r[:vut], places = r[:places]) for r in rows]
    end

    """
        reat_change() -> NamedTuple

    Tourist flats in the latest snapshot compared with the previous one:
    licences that appeared and that disappeared. `previous` is `nothing`
    while only one snapshot has been kept; `since` is the first one kept.
    """
    function reat_change()
        dates = [r[:snapshot] for r in query("SELECT DISTINCT snapshot FROM reat_history ORDER BY snapshot DESC")]
        isempty(dates) && return (since = nothing, latest = nothing, previous = nothing, opened = 0, closed = 0)
        length(dates) == 1 && return (since = dates[1], latest = dates[1], previous = nothing, opened = 0, closed = 0)
        latest, previous = dates[1], dates[2]
        # Tourist-flat licences in snapshot `a` that are not in snapshot `b`
        only_in(a, b) = only(
            query(
                """
                SELECT count(*) AS n FROM reat_history x
                WHERE x.type = \$1 AND x.snapshot = \$2 AND NOT EXISTS (
                  SELECT 1 FROM reat_history y
                  WHERE y.snapshot = \$3 AND y.license_number = x.license_number AND y.type = \$1)
                """,
                [VUT_TYPE, string(a), string(b)],
            )
        )[:n]
        return (
            since = last(dates), latest, previous,
            opened = only_in(latest, previous), closed = only_in(previous, latest),
        )
    end

    """
        report_counts() -> (; total, unlisted, by_category, by_zone)

    Approved reports, overall and per category slug and zone slug (most first,
    zero counts left out); `unlisted`: those staff checked against the REAT
    and found no licence for. Counts are raw; publish them through `shown_count`.
    """
    function report_counts()
        n(sql) = only(query(sql))[:n]
        total = n("SELECT count(*) AS n FROM reports WHERE status = 'approved'")
        unlisted = n("SELECT count(*) AS n FROM reports WHERE status = 'approved' AND reat_unlisted_on IS NOT NULL")
        by(col) = [
            (key = r[:key], n = r[:n]) for r in query(
                    """
                    SELECT $col AS key, count(*) AS n FROM reports
                    WHERE status = 'approved' AND $col IS NOT NULL
                    GROUP BY $col ORDER BY n DESC, key
                    """
                )
        ]
        return (; total, unlisted, by_category = by("category"), by_zone = by("zone"))
    end

end
