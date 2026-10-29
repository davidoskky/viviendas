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
    using ReatImport: parse_reat, split_fields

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
