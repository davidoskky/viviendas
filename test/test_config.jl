@testset "configuration helpers" begin
    using ConfigModel: render_simple, slugify, ICON_NAMES
    esc = ViewHelpers.h

    # The editors' text format
    html = render_simple(
        """
        Intro con <b>marcado</b> & máis.
        Segunda liña.

        ## Título
        - un
        - dous

        Escribe a info@example.org ou mira https://example.org/a?b=1.
        """; escape = esc,
    )
    @test occursin("<p>Intro con &lt;b&gt;marcado&lt;/b&gt; &amp; máis.<br>Segunda liña.</p>", html)  # escaped
    @test occursin("<h2>Título</h2>", html) && occursin("<ul><li>un</li><li>dous</li></ul>", html)
    @test occursin("<a href=\"mailto:info@example.org\">info@example.org</a>", html)
    @test occursin("<a href=\"https://example.org/a?b=1.\">", html)
    @test !occursin("<script", render_simple("<script>alert(1)</script>"; escape = esc))
    @test !occursin("href=\"javascript", render_simple("javascript:alert(1)"; escape = esc))  # only http(s) links

    @test slugify("San Pedro / Concheiros") == "san-pedro-concheiros"
    @test slugify("Parroquia de Laraño") == "parroquia-de-larano"

    # Server-side icon list must match the icons shipped to the browser
    js = read(joinpath(ROOT, "public", "js", "map_icons.js"), String)
    js_names = [m[1] for m in eachmatch(r"^\s+\"?([a-z0-9-]+)\"?: '"m, js)]
    @test Set(js_names) == Set(ICON_NAMES)
end
