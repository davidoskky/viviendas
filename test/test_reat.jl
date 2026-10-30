# A trimmed copy of the real file's shape: preamble, quoted text, unquoted
# numbers, decimal-comma coordinates, irregular whitespace, a row without a
# licence (public Xacobeo albergue) and a row from another municipality.
const REAT_SAMPLE = """
Directorio de alojamientos del REAT
 Fecha de referencia: 2026-10-01
 Área de Estudos e Investigación


"signatura";"denominacion";"telefono";"tipo";"categoria";"modalidad";"especialidad";"habitaciones";"plazas";"longitud";"latitud";"correo_promocional";"direccion";"parroquia";"lugar";"codigo_postal";"municipio";"provincia"
"H-CO-002359";"ALBERGUE AZABACHE";"981071254";"ALBERGUES TURÍSTICOS";"SEGUNDA CATEGORÍA";"";"ALBERGUE TURÍSTICO";5;20;"-8,54352";"42,88121";"";"CALLE AZABACHERÍA Nº 15";"";"";"15704";"SANTIAGO DE COMPOSTELA";"A CORUÑA"
"VUT-CO-002116";"PISO \"\"PELAMIOS\"\"";"";"VIVIENDAS USO TURÍSTICO";"";"";"";2;4;"";"";"";"CALLE PELAMIOS, Nº 1-3 BLOQUE 2  -, PISO 2º LETRA M";"";"";"15703";"SANTIAGO DE COMPOSTELA";"A CORUÑA"
"";"ALBERGUE DE PEREGRINOS DE SAN LÁZARO";"";"ALBERGUES TURÍSTICOS";"ALBERGUE PÚBLICO XACOBEO";"";"XACOBEO";;66;"-8,52";"42,89";"";"";"";"";"15707";"SANTIAGO DE COMPOSTELA";"A CORUÑA"
"H-CO-001868";"ALBERGUE DO BARREIRO";"981459006";"ALBERGUES TURÍSTICOS";"SEGUNDA CATEGORÍA";"";"ALBERGUE TURÍSTICO";6;16;"-8,07089";"43,45525";"";"";"CABALAR (SANTA MARÍA)";"O BARREIRO";"15613";"A CAPELA";"A CORUÑA"
"""

@testset "REAT parsing" begin
    using Dates
    using ReatImport: parse_reat
    using TextUtils: split_fields

    @test split_fields("\"a;b\";1;;\"x \"\"y\"\"\"") == ["a;b", "1", "", "x \"y\""]

    snapshot, rows, skipped = parse_reat(REAT_SAMPLE)
    @test snapshot == Date(2026, 10, 1)
    @test length(rows) == 2          # other municipality filtered out
    @test skipped == 1               # Xacobeo albergue has no licence

    a = rows[1]
    @test a.license_number == "H-CO-002359"
    @test a.rooms == 5 && a.beds == 20
    @test a.latitude == 42.88121 && a.longitude == -8.54352  # decimal comma
    @test isnothing(a.parish)                               # "" → nothing

    v = rows[2]
    @test v.name == "PISO \"PELAMIOS\""
    @test v.address == "CALLE PELAMIOS, Nº 1-3 BLOQUE 2 -, PISO 2º LETRA M"  # whitespace collapsed
    @test isnothing(v.latitude) && isnothing(v.longitude)  # VUTs have no coordinates

    _, all_rows, _ = parse_reat(REAT_SAMPLE; municipality = nothing)
    @test length(all_rows) == 3

    @test_throws ErrorException parse_reat("no preamble here")
end

@testset "REAT geocoding helpers" begin
    using ReatImport: Accommodation, parse_street, geocode_query, needs_geocoding
    using Geocoding: parse_photon, same_street, distance_m

    @test parse_street("CALLE PELAMIOS, Nº 16 -, PISO 1º LETRA F") == ("CALLE PELAMIOS", "16")
    @test parse_street("CALLE PELAMIOS, Nº 1-3 BLOQUE 2 -, PISO 2º LETRA M") == ("CALLE PELAMIOS", "1")
    @test parse_street("R/ ENTREMURALLAS, 9") == ("RUA ENTREMURALLAS", "9")
    @test parse_street("CALLE CRUCEIRO DA CORUÑA") == ("CALLE CRUCEIRO DA CORUÑA", nothing)
    @test parse_street("Nº 9") == (nothing, "9")
    @test parse_street(nothing) == (nothing, nothing)

    vut(; address, locality = nothing, parish = nothing, lat = nothing) = Accommodation(
        "VUT-CO-1", "VIVIENDAS USO TURÍSTICO", nothing, nothing, 2, 4, address,
        parish, locality, "15703", "SANTIAGO DE COMPOSTELA", lat, isnothing(lat) ? nothing : -8.5,
    )
    @test geocode_query(vut(address = "CALLE PELAMIOS, Nº 16 -, PISO 1º")) ==
        "CALLE PELAMIOS 16, 15703 Santiago de Compostela"
    # Rural: no street, fall back to the hamlet, then the parish name
    @test geocode_query(vut(address = "Nº 9", locality = "A LAVACOLLA")) ==
        "A LAVACOLLA 9, 15703 Santiago de Compostela"
    @test geocode_query(vut(address = "Nº 9", parish = "SABUGUEIRA (SAN PAIO)")) ==
        "SABUGUEIRA 9, 15703 Santiago de Compostela"

    feature(lon, lat; house = true) = """{"features":[{"geometry":{"coordinates":[$lon,$lat]},
    "properties":{"street":"Rúa X"$(house ? ",\"housenumber\":\"9\"" : "")}}]}"""
    @test parse_photon(feature(-8.54, 42.88)) == (42.88, -8.54, "house")
    @test parse_photon(feature(-8.54, 42.88; house = false)) == (42.88, -8.54, "approximate")
    @test isnothing(parse_photon(feature(-4.09, 38.68)))      # outside Santiago = wrong match
    @test isnothing(parse_photon("""{"features":[]}"""))

    # Real answer shape for "Rúa do Franco 42, 15702 Santiago de Compostela":
    # the top hit is the railway station (named "Santiago de Compostela", on
    # Rúa do Hórreo); the right street comes further down.
    franco = """{"features":[
    {"geometry":{"coordinates":[-8.544763,42.8707339]},"properties":{"name":"Santiago de Compostela","street":"Rúa do Hórreo"}},
    {"geometry":{"coordinates":[-8.54529,42.87808]},"properties":{"name":"A Taberna do Bispo","street":"Rúa do Franco","housenumber":"37"}},
    {"geometry":{"coordinates":[-8.54567,42.87796]},"properties":{"street":"Rúa do Franco","housenumber":"42"}}]}"""
    @test parse_photon(franco; expect = "Rúa do Franco", number = "42") == (42.87796, -8.54567, "house")
    @test parse_photon(franco; expect = "RUA DO FRANCO", number = "99") == (42.87808, -8.54529, "approximate")
    @test isnothing(parse_photon(franco; expect = "Plaza Pena", number = "1"))  # station is not Plaza Pena

    @test same_street("CALLE HORREO", "Rúa do Hórreo")                  # type words and accents ignored
    @test same_street("República Argentina", "Rúa da República Arxentina")  # gl/es spelling
    @test same_street("CALLE CALDERERIA", "Rúa da Caldeirería")
    @test !same_street("Rúa do Franco", "Rúa do Hórreo")
    @test !same_street("San Pedro de Mezonzo", "Rúa de San Lázaro")       # one shared word is not enough
    @test !same_street("A Rosa", "Rúa da República Arxentina")

    a = vut(address = "CALLE X Nº 1")
    @test needs_geocoding(a, nothing)                          # never geocoded
    @test !needs_geocoding(a, ("photon", "CALLE X Nº 1"))      # same address: reuse (hit or miss)
    @test needs_geocoding(a, ("photon", "CALLE Y Nº 2"))       # address changed
    @test !needs_geocoding(a, ("manual", "CALLE Y Nº 2"))      # staff correction always wins
    @test !needs_geocoding(vut(address = "CALLE X Nº 1", lat = 42.88), nothing)  # REAT has coordinates
    @test distance_m(42.88, -8.54, 42.881, -8.54) ≈ 111.2 atol = 0.5   # 0.001° of latitude

    # --regeocode: redo geocoded positions, still never manual ones
    @test needs_geocoding(a, ("photon", "CALLE X Nº 1"); regeocode = true)
    @test !needs_geocoding(a, ("manual", "CALLE X Nº 1"); regeocode = true)
end

@testset "REAT links: licences and flat units" begin
    using ReatLink: normalize_license, parse_unit, norm_unit
    @test normalize_license("vut co 11222") == "VUT-CO-011222"
    @test normalize_license(" VUT-CO-011222 ") == "VUT-CO-011222"
    @test normalize_license("h-co-2359") == "H-CO-002359"
    @test normalize_license("non sei") == "NON SEI"            # not a licence: kept, uppercased
    @test normalize_license("  ") === nothing
    @test parse_unit("CALLE PELAMIOS, Nº 1-3 BLOQUE 2  -, PISO 2º LETRA M") == ("2º", "M")
    @test parse_unit("CALLE ALTAMIRA Nº 2,, PISO 2º") == ("2º", nothing)
    @test parse_unit("LUGAR MOURENTAN Nº 75") == (nothing, nothing)
    @test norm_unit("2º") == norm_unit("2") == "2"
    @test norm_unit("BAIXO") == norm_unit("Bajo") == "0"
    @test norm_unit("IZDA.") == norm_unit("esquerda") == "i"
end
