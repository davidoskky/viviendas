@testset "I18n.t explicit locale" begin
    # Galego (default) vs Castellano
    @test I18n.t("nav.submit", "gl") == "Enviar sinalación"
    @test I18n.t("nav.submit", "es") == "Enviar señalización"
    @test I18n.t("category.empty_flat", "gl") == "Piso baleiro"
    @test I18n.t("category.empty_flat", "es") == "Piso vacío"
end

@testset "I18n.t fallbacks" begin
    # Unknown locale falls back to default (gl)
    @test I18n.t("nav.map", "fr") == I18n.t("nav.map", "gl")
    # Missing key returns the key itself
    @test I18n.t("does.not.exist", "gl") == "does.not.exist"
end

@testset "I18n locale parity" begin
    gl = keys(I18n.TRANSLATIONS["gl"])
    es = keys(I18n.TRANSLATIONS["es"])
    @test Set(gl) == Set(es)
end

@testset "category_label delegates to i18n" begin
    @test ReportModel.category_label("empty_flat", "gl") == "Piso baleiro"
    @test ReportModel.category_label("empty_flat", "es") == "Piso vacío"
    # default locale is gl
    @test ReportModel.category_label("other") == "Outro"
end
