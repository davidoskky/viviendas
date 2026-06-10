<h1>Enviar sinalación / Enviar señalización</h1>

$(if !isempty(get(vars, :errors, String[]))
  "<ul class='errors'>" * join(["<li>$e</li>" for e in vars[:errors]], "") * "</ul>"
else "" end)

<form method="POST" action="/submit">
  <input type="hidden" name="_csrf_token" value="$(Genie.Tokens.csrf_token())" />

  <fieldset>
    <legend>Tipo de sinalación / Tipo de señalización</legend>
    <label for="category">Categoría *</label>
    <select name="category" id="category" required>
      <option value="">-- Selecciona --</option>
      <option value="suspected_tourist_flat">Piso turístico sen licenza / Piso turístico sin licencia</option>
      <option value="licensed_tourist_flat">Piso turístico con licenza / Piso turístico con licencia</option>
      <option value="empty_flat">Piso baleiro / Piso vacío</option>
      <option value="empty_building">Edificio baleiro / Edificio vacío</option>
      <option value="other">Outro / Otro</option>
    </select>
  </fieldset>

  <fieldset>
    <legend>Localización / Localización</legend>

    <label for="address_search">Buscar enderezo / Buscar dirección</label>
    <input type="text" id="address_search" placeholder="Ex: Rúa do Franco 10, Santiago" autocomplete="off" />
    <button type="button" id="btn_search">Buscar</button>

    <div id="map_picker" style="height:400px; margin-top:0.5rem;"></div>

    <label for="address">Enderezo / Dirección</label>
    <input type="text" name="address" id="address" placeholder="Rúa, número, piso" />

    <input type="hidden" name="latitude"  id="latitude" />
    <input type="hidden" name="longitude" id="longitude" />
    <input type="hidden" name="osm_building_id" id="osm_building_id" />

    <p id="coords_display" class="hint"></p>
    <p id="outside_warning" class="warning" style="display:none">
      ⚠️ Esta localización está fóra da comarca de Santiago / Esta ubicación está fuera de la comarca de Santiago.
    </p>
  </fieldset>

  <fieldset>
    <legend>Información adicional</legend>

    <label for="description">Descrición pública / Descripción pública</label>
    <textarea name="description" id="description" rows="4"
      placeholder="Describe o que observaches, sen datos persoais / Describe lo que observaste, sin datos personales"></textarea>

    <label for="source_type">Orixe da información / Origen de la información</label>
    <select name="source_type" id="source_type">
      <option value="">-- Opcional --</option>
      <option value="neighbour_report">Informe veciñal / Informe vecinal</option>
      <option value="platform_listing">Anuncio en plataforma</option>
      <option value="field_observation">Observación directa</option>
      <option value="public_register">Rexistro público / Registro público</option>
      <option value="other">Outro / Otro</option>
    </select>

    <label for="evidence_url">URL de evidencia (opcional)</label>
    <input type="url" name="evidence_url" id="evidence_url"
      placeholder="https://..." />

    <label for="submitter_email">O teu email (opcional, só para seguimento)</label>
    <input type="email" name="submitter_email" id="submitter_email"
      placeholder="non se publicará nunca / nunca se publicará" />
  </fieldset>

  <fieldset>
    <legend>Declaración de boa fe / Declaración de buena fe</legend>
    <label>
      <input type="checkbox" name="consent_checkbox" value="1" required />
      Declaro que envío esta información de boa fe e que non contén datos persoais identificables
      sen consentimento. /
      Declaro que envío esta información de buena fe y que no contiene datos personales identificables
      sin consentimiento.
    </label>
  </fieldset>

  <button type="submit">Enviar sinalación / Enviar señalización</button>
</form>

<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
<script src="/js/map_picker.js"></script>
