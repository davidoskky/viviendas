<h1>Sinalacións</h1>

<nav class="status-tabs">
  <a href="?status=pending"      class="$(vars[:filter]=="pending"      ? "active" : "")">Pendentes</a>
  <a href="?status=approved"     class="$(vars[:filter]=="approved"     ? "active" : "")">Aprobadas</a>
  <a href="?status=rejected"     class="$(vars[:filter]=="rejected"     ? "active" : "")">Rexeitadas</a>
  <a href="?status=needs_review" class="$(vars[:filter]=="needs_review" ? "active" : "")">Revisar</a>
</nav>

<table>
  <thead>
    <tr>
      <th>Estado</th>
      <th>Categoría</th>
      <th>Enderezo</th>
      <th>Data</th>
      <th>Confianza</th>
      <th>Orixe</th>
      <th>Accións</th>
    </tr>
  </thead>
  <tbody>
    $(join(map(vars[:reports]) do r
      """<tr>
        <td><span class="badge badge-$(r.status)">$(r.status)</span></td>
        <td>$(something(r.category, ""))</td>
        <td>$(something(r.address, "—"))</td>
        <td>$(Dates.format(r.created_at, "dd/mm/yyyy HH:MM"))</td>
        <td>$(isnothing(r.confidence) ? "—" : "$(r.confidence)%")</td>
        <td>$(something(r.source_type, "—"))</td>
        <td><a href="/admin/reports/$(r.id)">Ver</a></td>
      </tr>"""
    end, "\n"))
  </tbody>
</table>

$(isempty(vars[:reports]) ? "<p class='empty'>Non hai sinalacións neste estado.</p>" : "")
