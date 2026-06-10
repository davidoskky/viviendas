<!DOCTYPE html>
<html lang="gl">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Vivendas Santiago</title>
  <link rel="stylesheet" href="/css/app.css" />
  $(Genie.Renderer.Html.yield(:head_extra))
</head>
<body>
  <header>
    <nav>
      <a href="/" class="brand">Vivendas Santiago</a>
      <a href="/submit">Enviar sinalación</a>
      <a href="/map">Mapa</a>
    </nav>
  </header>
  <main>
    $(Genie.Renderer.Html.yield())
  </main>
  <footer>
    <p>Proxecto de sinalación de vivendas · Santiago de Compostela</p>
  </footer>
</body>
</html>
