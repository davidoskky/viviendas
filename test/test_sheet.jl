# Field-mapping sheet import: parsing and the row → report mapping, with the
# category and zone lists as in db/init/001_initial.sql (no database needed).
@testset "mapping sheet import" begin
    using SheetImport: parse_sheet, plan_row, to_report

    # Header row anywhere (this sheet is sorted with it at the bottom), stub
    # rows with only a zone, quoted text with commas and "".
    csv = """
    Basquiños,,34,,,,,Piso Concreto,Outro,"A xestora inmobiliaria defínese como ""picheleira"", di."
    Belvís,Praza do Matadoiro,4,,,,15703,Lugar Público,Espazo Comunitario Pechado,Centro Social O Matadoiro(2021)
    San Lázaro,,,,,,,,,
    Ensanche,Horreo,60,1º,,B,15701,Piso Concreto,Outro,Inmobiliaria Amor
    Zona Vella,,,,,,,Edificio,Espazo Comunitario Pechado,CSOA Escarnio e Maldizer(2026)
    Parroq. Laraño,,,,,,,Edificio,Outro,Infravivenda. Alugueres sen licenza.
    Zona/Barrio,Rúa,Nº,Piso,Porta,Letra,Código Postal,Categoria 1,Categoría 2,Observacións
    """
    rows = parse_sheet(csv)
    @test length(rows) == 5                       # header and zone-only stub skipped
    @test parse_sheet("﻿" * csv)[1].zone == "Basquiños"   # Excel's byte-order mark
    @test rows[1].observation == "A xestora inmobiliaria defínese como \"picheleira\", di."
    @test rows[3].floor == "1º" && rows[3].door == "B"

    cats = [
        Category("real_estate_agency", "", "", ["place"], "", "key-round"),
        Category("community_space_closed", "", "", ["building", "place"], "", "lock"),
        Category("substandard_housing", "", "", ["flat", "building", "zone"], "", "triangle-alert"),
        Category("other", "", "", ["flat", "building", "place", "zone"], "", "ellipsis"),
    ]
    zones = [
        Zone("basquinos", "Basquiños"), Zone("belvis", "Belvís"), Zone("ensanche", "Ensanche"),
        Zone("zona-vella", "Zona Vella"), Zone("larano", "Laraño"),
    ]
    plans = [plan_row(r, cats, zones) for r in rows]

    # No street: a zone observation; an agency cannot be a zone, so "other"
    @test plans[1].scope == "zone" && plans[1].category == "other" && plans[1].zone == "basquinos"
    # Direct category, year from "(2021)", geocoding query with postcode
    p = plans[2]
    @test p.scope == "place" && p.category == "community_space_closed" && p.observed_year == 2021
    @test p.query == "Praza do Matadoiro 4, 15703 Santiago de Compostela"
    # "Outro" inferred from the text; a flat that is an agency becomes a place
    @test plans[3].category == "real_estate_agency" && plans[3].scope == "place" && plans[3].zone == "ensanche"
    @test any(contains("alcance flat → place"), plans[3].notes)
    # "Parroq. Laraño" → zone larano, category from "Infravivenda"
    @test plans[5].zone == "larano" && plans[5].category == "substandard_housing" && plans[5].scope == "zone"

    # Reports: placed + approve → approved; zone rows need no point
    r = to_report(plans[3], (42.875, -8.5445, "house"); approve = true)
    @test r.status == "approved" && r.latitude == 42.875 && r.report_scope == "place"
    @test !isnothing(r.reviewed_at) && contains(r.internal_notes, "liña 4")
    @test to_report(plans[5], nothing; approve = true).status == "approved"
    # Address not found: kept as a pending zone report to place by hand
    lost = to_report(plans[3], nothing; approve = true)
    @test lost.status == "pending" && lost.report_scope == "zone" && contains(lost.internal_notes, "REVISAR")
    @test to_report(plans[3], (42.875, -8.5445, "house")).status == "pending"   # default: pending
end
