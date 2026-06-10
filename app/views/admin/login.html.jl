<!DOCTYPE html>
<html lang="gl">
<head>
  <meta charset="UTF-8" />
  <title>Admin · Vivendas Santiago</title>
  <link rel="stylesheet" href="/css/app.css" />
</head>
<body class="login-page">
  <form class="login-form" method="POST" action="/admin/login">
    <input type="hidden" name="_csrf_token" value="$(Genie.Tokens.csrf_token())" />
    <h1>Acceso admin</h1>

    $(isnothing(get(vars, :error, nothing)) ? "" :
      "<p class='error'>$(vars[:error])</p>")

    <label for="email">Email</label>
    <input type="email" name="email" id="email" required autofocus />

    <label for="password">Contrasinal / Contraseña</label>
    <input type="password" name="password" id="password" required />

    <button type="submit">Entrar</button>
  </form>
</body>
</html>
