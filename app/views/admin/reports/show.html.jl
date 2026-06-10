<div class="report-detail">
  <h1>Sinalación <code>$(vars[:report].id)</code></h1>
  <p><strong>Estado:</strong> <span class="badge badge-$(vars[:report].status)">$(vars[:report].status)</span></p>

  <!-- Quick actions -->
  <div class="actions">
    <form method="POST" action="/admin/reports/$(vars[:report].id)/approve" style="display:inline">
      <input type="hidden" name="_csrf_token" value="$(Genie.Tokens.csrf_token())" />
      <button type="submit" class="btn-approve">Aprobar</button>
    </form>
    <form method="POST" action="/admin/reports/$(vars[:report].id)/reject" style="display:inline">
      <input type="hidden" name="_csrf_token" value="$(Genie.Tokens.csrf_token())" />
      <button type="submit" class="btn-reject">Rexeitar</button>
    </form>
    <form method="POST" action="/admin/reports/$(vars[:report].id)/needs-review" style="display:inline">
      <input type="hidden" name="_csrf_token" value="$(Genie.Tokens.csrf_token())" />
      <button type="submit" class="btn-review">Revisar</button>
    </form>
  </div>

  <!-- Edit form -->
  <form method="POST" action="/admin/reports/$(vars[:report].id)/update" class="edit-form">
    <input type="hidden" name="_csrf_token" value="$(Genie.Tokens.csrf_token())" />

    <h2>Editar campos</h2>

    <label>Categoría
      <select name="category">
        $(join(map(["suspected_tourist_flat","licensed_tourist_flat","empty_flat","empty_building","other"]) do c
          selected = vars[:report].category == c ? " selected" : ""
          "<option value=\"$c\"$selected>$c</option>"
        end, ""))
      </select>
    </label>

    <label>Enderezo
      <input type="text" name="address" value="$(something(vars[:report].address, ""))" />
    </label>

    <label>Latitude
      <input type="number" step="any" name="latitude"
        value="$(isnothing(vars[:report].latitude) ? "" : vars[:report].latitude)" />
    </label>
    <label>Lonxitude
      <input type="number" step="any" name="longitude"
        value="$(isnothing(vars[:report].longitude) ? "" : vars[:report].longitude)" />
    </label>

    <label>Descrición pública
      <textarea name="public_description" rows="4">$(something(vars[:report].public_description, ""))</textarea>
    </label>

    <label>Notas internas (non públicas)
      <textarea name="internal_notes" rows="4">$(something(vars[:report].internal_notes, ""))</textarea>
    </label>

    <label>URL de evidencia
      <input type="url" name="evidence_url" value="$(something(vars[:report].evidence_url, ""))" />
    </label>

    <label>Confianza (0–100)
      <input type="number" min="0" max="100" name="confidence"
        value="$(isnothing(vars[:report].confidence) ? "" : vars[:report].confidence)" />
    </label>

    <label>Nota de cambio (historial)
      <input type="text" name="note" placeholder="Opcional" />
    </label>

    <button type="submit">Gardar cambios</button>
  </form>

  <!-- Private info -->
  <h2>Información privada</h2>
  <dl>
    <dt>Email do informante</dt><dd>$(something(vars[:report].submitter_email, "—"))</dd>
    <dt>Fonte</dt><dd>$(something(vars[:report].source_type, "—"))</dd>
    <dt>Creado</dt><dd>$(Dates.format(vars[:report].created_at, "dd/mm/yyyy HH:MM"))</dd>
    <dt>Revisado</dt><dd>$(isnothing(vars[:report].reviewed_at) ? "—" : Dates.format(vars[:report].reviewed_at, "dd/mm/yyyy HH:MM"))</dd>
    <dt>OSM building id</dt><dd>$(something(vars[:report].osm_building_id, "—"))</dd>
  </dl>

  <!-- History -->
  <h2>Historial</h2>
  $(if isempty(vars[:events])
    "<p class='empty'>Sen eventos rexistrados.</p>"
  else
    "<table><thead><tr><th>Data</th><th>Tipo</th><th>Estado anterior</th><th>Estado novo</th><th>Nota</th></tr></thead><tbody>" *
    join(map(vars[:events]) do ev
      """<tr>
        <td>$(Dates.format(ev.created_at, "dd/mm/yyyy HH:MM"))</td>
        <td>$(ev.event_type)</td>
        <td>$(something(ev.old_status, "—"))</td>
        <td>$(something(ev.new_status, "—"))</td>
        <td>$(something(ev.note, "—"))</td>
      </tr>"""
    end, "\n") * "</tbody></table>"
  end)

  <p><a href="/admin/reports?status=$(vars[:report].status)">← Volver á lista</a></p>
</div>
