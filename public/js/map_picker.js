// Building picker for the submission form.
// Uses Leaflet + OSM tiles for display and Overpass API for building footprints.
// Nominatim for address search.

(function () {
  // Comarca of Santiago de Compostela — approximate bounding box
  const COMARCA_CENTER = [42.8782, -8.5448];
  const COMARCA_ZOOM = 13;
  const COMARCA_BOUNDS = [
    [42.7, -8.8],
    [43.05, -8.25],
  ]; // rough bbox

  const latInput = document.getElementById("latitude");
  const lonInput = document.getElementById("longitude");
  const osmInput = document.getElementById("osm_building_id");
  const addrInput = document.getElementById("address");
  const coordsHint = document.getElementById("coords_display");
  const warning = document.getElementById("outside_warning");

  if (!document.getElementById("map_picker")) return;

  // ── Map init ──────────────────────────────────────────────────────────────

  const map = L.map("map_picker").setView(COMARCA_CENTER, COMARCA_ZOOM);

  L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution:
      '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    maxZoom: 19,
  }).addTo(map);

  let marker = null;
  let buildingLayer = null;
  let selectedLayer = null;

  const BUILDING_MIN_ZOOM = 15;
  const BUILDING_STYLE = { color: "#1d4220", weight: 2, fillColor: "#2c5f2e", fillOpacity: 0.18 };
  const BUILDING_SELECTED_STYLE = { color: "#1d4220", weight: 3, fillColor: "#2c5f2e", fillOpacity: 0.45 };

  // ── Building footprints via Overpass ──────────────────────────────────────

  function loadBuildings() {
    if (map.getZoom() < BUILDING_MIN_ZOOM) {
      if (buildingLayer) {
        map.removeLayer(buildingLayer);
        buildingLayer = null;
      }
      return;
    }

    const b = map.getBounds();
    const bbox = `${b.getSouth()},${b.getWest()},${b.getNorth()},${b.getEast()}`;
    const query = `[out:json][timeout:10];
      way["building"](${bbox});
      (._;>;);
      out body;`;

    // Content-Type matters: without it the browser sends text/plain and
    // Overpass treats the literal "data=…" as the query and rejects it.
    fetch("https://overpass-api.de/api/interpreter", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: "data=" + encodeURIComponent(query),
    })
      .then((r) => r.json())
      .then((data) => {
        if (buildingLayer) map.removeLayer(buildingLayer);
        selectedLayer = null;

        buildingLayer = L.geoJSON(osmToGeojson(data), {
          style: BUILDING_STYLE,
          // Don't let a building click bubble to the map's click handler,
          // which would re-place the pin as a plain point (osm id lost).
          bubblingMouseEvents: false,
          onEachFeature(feature, layer) {
            layer.on("click", function (e) {
              L.DomEvent.stopPropagation(e.originalEvent);
              // Highlight the chosen building
              if (selectedLayer) selectedLayer.setStyle(BUILDING_STYLE);
              layer.setStyle(BUILDING_SELECTED_STYLE);
              selectedLayer = layer;

              const center = layer.getBounds().getCenter();
              placePin(center.lat, center.lng, feature.properties.id);
              // Auto-fill address from OSM tags if available
              const tags = feature.properties.tags || {};
              const parts = [
                tags["addr:street"],
                tags["addr:housenumber"],
                tags["addr:city"] || tags["addr:place"],
              ].filter(Boolean);
              if (parts.length > 0 && !addrInput.value) {
                addrInput.value = parts.join(", ");
              }
            });
          },
        }).addTo(map);
      })
      .catch((err) => console.warn("Overpass building load failed:", err));
  }

  map.on("moveend zoomend", loadBuildings);
  loadBuildings();

  // ── Pin placement ─────────────────────────────────────────────────────────

  function placePin(lat, lng, osmId) {
    if (marker) map.removeLayer(marker);
    marker = L.marker([lat, lng], { draggable: true }).addTo(map);
    marker.on("dragend", function () {
      const p = marker.getLatLng();
      updateInputs(p.lat, p.lng, null);
    });
    updateInputs(lat, lng, osmId);
  }

  function updateInputs(lat, lng, osmId) {
    latInput.value = lat.toFixed(6);
    lonInput.value = lng.toFixed(6);
    osmInput.value = osmId || "";
    coordsHint.textContent = `📍 ${lat.toFixed(5)}, ${lng.toFixed(5)}`;

    // Warn if well outside comarca
    const inBounds =
      lat >= COMARCA_BOUNDS[0][0] &&
      lat <= COMARCA_BOUNDS[1][0] &&
      lng >= COMARCA_BOUNDS[0][1] &&
      lng <= COMARCA_BOUNDS[1][1];
    warning.style.display = inBounds ? "none" : "";
  }

  // Free click on map (outside building layer)
  map.on("click", function (e) {
    placePin(e.latlng.lat, e.latlng.lng, null);
  });

  // ── Nominatim address search ──────────────────────────────────────────────

  const searchInput = document.getElementById("address_search");
  const searchBtn = document.getElementById("btn_search");
  const searchStatus = document.getElementById("search_status");

  // Localized messages are rendered as hidden spans by the view (this file is
  // static and can't call the server-side i18n).
  function statusMsg(id) {
    const el = document.getElementById(id);
    return el ? el.textContent.trim() : "";
  }

  function setStatus(text, isError) {
    if (!searchStatus) return;
    searchStatus.textContent = text;
    searchStatus.classList.toggle("is-error", !!isError);
  }

  function doSearch() {
    const q = searchInput.value.trim();
    if (!q) return;

    // Bias search to Santiago de Compostela comarca
    const url =
      `https://nominatim.openstreetmap.org/search?format=json&limit=1` +
      `&viewbox=${COMARCA_BOUNDS[0][1]},${COMARCA_BOUNDS[1][0]},${COMARCA_BOUNDS[1][1]},${COMARCA_BOUNDS[0][0]}` +
      `&bounded=0&q=${encodeURIComponent(q)}`;

    setStatus(statusMsg("msg_searching"), false);
    searchBtn.disabled = true;

    fetch(url, { headers: { "Accept-Language": "gl,es" } })
      .then((r) => r.json())
      .then((results) => {
        if (!results.length) {
          setStatus(statusMsg("msg_notfound"), true);
          return;
        }
        const r = results[0];
        const lat = parseFloat(r.lat);
        const lng = parseFloat(r.lon);
        map.setView([lat, lng], 18);
        placePin(lat, lng, null);
        if (!addrInput.value)
          addrInput.value = r.display_name.split(",").slice(0, 3).join(",");
        setStatus("", false);
      })
      .catch(() => setStatus(statusMsg("msg_error"), true))
      .finally(() => {
        searchBtn.disabled = false;
      });
  }

  searchBtn.addEventListener("click", doSearch);
  searchInput.addEventListener(
    "keydown",
    (e) => e.key === "Enter" && (e.preventDefault(), doSearch()),
  );

  // ── OSM → GeoJSON conversion (minimal) ───────────────────────────────────

  function osmToGeojson(osmData) {
    const nodes = {};
    osmData.elements.forEach((e) => {
      if (e.type === "node") nodes[e.id] = [e.lon, e.lat];
    });

    const features = osmData.elements
      .filter((e) => e.type === "way" && e.nodes)
      .map((way) => {
        const coords = way.nodes.map((id) => nodes[id]).filter(Boolean);
        if (coords.length < 3) return null;
        if (coords[0][0] !== coords[coords.length - 1][0])
          coords.push(coords[0]); // close ring
        return {
          type: "Feature",
          properties: { id: way.id, tags: way.tags || {} },
          geometry: { type: "Polygon", coordinates: [coords] },
        };
      })
      .filter(Boolean);

    return { type: "FeatureCollection", features };
  }
})();
