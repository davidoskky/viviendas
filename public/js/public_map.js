window.addEventListener("load", function () {
  const CENTER = [42.8782, -8.5448];
  const ZOOM = 13;

  // Categories (and their labels/colours) come from the database: the filter
  // buttons are rendered server-side and each feature carries label + color.

  function esc(s) {
    return String(s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  const mapEl = document.getElementById("public-map");
  if (!mapEl) return;

  // maxZoom on the map itself: marker clustering requires it, and the
  // MapLibre base layer (unlike raster tile layers) does not set one.
  const map = L.map("public-map", { maxZoom: 19 }).setView(CENTER, ZOOM);

  // Base map: a quiet style, so markers stand out against it (the standard
  // OSM tiles are full of shop and church icons). OpenFreeMap's Positron
  // vector style needs WebGL; without it, use the IGN's grey street map.
  function hasWebGL() {
    try {
      const c = document.createElement("canvas");
      return !!(c.getContext("webgl2") || c.getContext("webgl"));
    } catch (e) {
      return false;
    }
  }
  function ignGrey() {
    return L.tileLayer(
      "https://www.ign.es/wmts/ign-base?service=WMTS&request=GetTile&version=1.0.0" +
        "&layer=IGNBase-gris&style=default&tilematrixset=GoogleMapsCompatible" +
        "&tilematrix={z}&tilerow={y}&tilecol={x}&format=image/jpeg",
      {
        attribution: 'CC BY 4.0 <a href="https://www.scne.es">scne.es</a> · © IGN España',
        maxZoom: 19,
      }
    );
  }
  if (hasWebGL() && L.maplibreGL) {
    try {
      L.maplibreGL({ style: "https://tiles.openfreemap.org/styles/positron" }).addTo(map);
    } catch (e) {
      ignGrey().addTo(map);
    }
  } else {
    ignGrey().addTo(map);
  }

  let allFeatures = [];
  const layerGroup = L.layerGroup().addTo(map);
  const activeCategories = new Set(
    Array.from(document.querySelectorAll(".map-filter-btn[data-category]"), (b) => b.dataset.category)
  );

  function renderMarkers() {
    layerGroup.clearLayers();
    const visible = allFeatures.filter(
      (f) => f.geometry && activeCategories.has(f.properties.category)
    );

    visible.forEach((f) => {
      const [lng, lat] = f.geometry.coordinates;
      const cat = { label: f.properties.label, color: f.properties.color || "#7f8c8d" };
      // Reports are pins (category colour + symbol); registry entries stay
      // small dots, so the two read differently even before the colour.
      const m = L.marker([lat, lng], {
        icon: L.divIcon({
          className: "report-pin",
          html:
            `<div class="report-pin-body" style="--c:${esc(cat.color)}"></div>` +
            window.mapIconSvg(f.properties.icon, "report-pin-glyph"),
          iconSize: [30, 40],
          iconAnchor: [15, 40],
          popupAnchor: [0, -36],
        }),
        title: cat.label,
        riseOnHover: true,
      });

      const p = f.properties;
      let popup =
        `<div style="min-width:160px;max-width:220px;line-height:1.5">` +
        `<span style="display:inline-block;width:10px;height:10px;border-radius:50%;background:${cat.color};margin-right:5px;vertical-align:middle"></span>` +
        `<strong style="font-size:.92rem">${esc(cat.label)}</strong>`;
      if (p.address)
        popup += `<div style="margin-top:5px;font-size:.85rem;color:#444">${esc(p.address)}</div>`;
      if (p.description)
        popup += `<div style="margin-top:4px;font-size:.82rem;color:#555;font-style:italic">${esc(p.description)}</div>`;
      const unit = [p.floor, p.door].filter(Boolean).join(" ");
      if (unit)
        popup += `<div style="margin-top:4px;font-size:.82rem;color:#555">${esc(unit)}</div>`;
      if (p.zone_name)
        popup += `<div style="margin-top:4px;font-size:.78rem;color:#888">${esc(p.zone_name)}</div>`;
      // Link to the REAT, set by staff: a current licence, or checked and not there
      if (p.reat === "listed")
        popup += `<div style="margin-top:4px;font-size:.78rem;color:#888">${esc(msg("msg_report_reat_listed"))}: <strong>${esc(p.license_number)}</strong></div>`;
      else if (p.reat === "unlisted") {
        const checked = new Date(p.reat_checked).toLocaleDateString("gl-ES");
        popup += `<div style="margin-top:4px;font-size:.78rem;color:#a12d2d;font-weight:600">${esc(msg("msg_report_reat_unlisted").replace("{date}", checked))}</div>`;
      }
      if (p.units_affected)
        popup += `<div style="margin-top:4px;font-size:.78rem;color:#888">Pisos afectados: <strong>${esc(p.units_affected)}</strong></div>`;
      if (p.months_vacant)
        popup += `<div style="margin-top:4px;font-size:.78rem;color:#888">Baleiro aprox.: <strong>${esc(p.months_vacant)} meses</strong></div>`;
      if (p.reviewed_at) {
        const d = new Date(p.reviewed_at).toLocaleDateString("gl-ES");
        popup += `<div style="font-size:.78rem;color:#aaa">${d}</div>`;
      }
      popup += `</div>`;
      m.bindPopup(popup, { maxWidth: 240 });
      layerGroup.addLayer(m);
    });

    const countEl = document.getElementById("map-count");
    if (countEl) {
      countEl.textContent =
        visible.length === 1 ? "1 sinalación" : `${visible.length} sinalacións`;
    }
  }

  fetch("/map/public.geojson")
    .then((r) => r.json())
    .then((data) => {
      allFeatures = data.features || [];
      renderMarkers();
    })
    .catch(() => {});

  document.querySelectorAll(".map-filter-btn[data-category]").forEach((btn) => {
    // The filter buttons double as the legend: same symbol as the pins
    btn.insertAdjacentHTML("afterbegin", window.mapIconSvg(btn.dataset.icon, "map-filter-glyph"));
    btn.addEventListener("click", function () {
      const cat = this.dataset.category;
      if (activeCategories.has(cat)) {
        activeCategories.delete(cat);
        this.classList.remove("active");
      } else {
        activeCategories.add(cat);
        this.classList.add("active");
      }
      renderMarkers();
    });
  });

  // ── REAT registry layer (registered tourist accommodation) ───────────────
  // Off by default; fetched on first use. Geocoded positions with only street
  // accuracy are drawn dashed and say so in the popup.
  const msg = (id) => (document.getElementById(id) || {}).textContent || "";
  const registryBtn = document.getElementById("registry-toggle");
  // ~800 points: cluster them when zoomed out (numbered bubbles that split
  // as you zoom in), so they show density without burying the reports.
  const registryLayer = L.markerClusterGroup
    ? L.markerClusterGroup({
        disableClusteringAtZoom: 16,
        maxClusterRadius: 45,
        showCoverageOnHover: false,
        spiderfyOnMaxZoom: false,
        iconCreateFunction: (cluster) => {
          const n = cluster.getChildCount();
          const size = n < 10 ? 28 : n < 100 ? 34 : 42;
          return L.divIcon({
            html: `<span>${n}</span>`,
            className: "registry-cluster",
            iconSize: [size, size],
          });
        },
      })
    : L.layerGroup();
  let registryLoaded = null; // the load promise, once started

  function registryPopup(p) {
    let html =
      `<div style="min-width:160px;max-width:240px;line-height:1.5">` +
      `<strong style="font-size:.92rem">${esc(p.type)}</strong>`;
    if (p.name) html += `<div style="font-size:.85rem">${esc(p.name)}</div>`;
    if (p.address) html += `<div style="margin-top:4px;font-size:.82rem;color:#444">${esc(p.address)}</div>`;
    html += `<div style="margin-top:4px;font-size:.78rem;color:#666">${esc(msg("msg_registry_license"))}: <strong>${esc(p.license_number)}</strong></div>`;
    if (p.rooms || p.beds)
      html += `<div style="font-size:.78rem;color:#666">${esc(msg("msg_registry_capacity"))}: ${esc(p.rooms ?? "—")} / ${esc(p.beds ?? "—")}</div>`;
    if (p.accuracy === "approximate")
      html += `<div style="margin-top:4px;font-size:.75rem;color:#a15c00">${esc(msg("msg_registry_approximate"))}</div>`;
    return html + `</div>`;
  }

  function loadRegistry() {
    return fetch("/map/registry.geojson")
      .then((r) => r.json())
      .then((data) => {
        (data.features || []).forEach((f) => {
          const [lng, lat] = f.geometry.coordinates;
          const approx = f.properties.accuracy === "approximate";
          // Small, quiet dots: background to the report pins
          L.circleMarker([lat, lng], {
            radius: 4.5,
            color: "#fff",
            weight: 1,
            fillColor: "#1f4e79",
            fillOpacity: approx ? 0.35 : 0.8,
          })
            .bindPopup(registryPopup(f.properties), { maxWidth: 260 })
            .addTo(registryLayer);
        });
      });
  }

  if (registryBtn) {
    registryBtn.addEventListener("click", function () {
      const on = registryBtn.getAttribute("aria-pressed") !== "true";
      registryBtn.setAttribute("aria-pressed", String(on));
      registryBtn.classList.toggle("active", on);
      if (on) {
        // Load once; a failed load is retried on the next click
        registryLoaded = registryLoaded || loadRegistry().catch((e) => { registryLoaded = null; throw e; });
        registryLoaded
          .then(() => {
            // Switched off again while loading: leave it hidden
            if (registryBtn.getAttribute("aria-pressed") !== "true") return;
            registryLayer.addTo(map);
            map.attributionControl.addAttribution(msg("msg_registry_attribution"));
          })
          .catch((e) => {
            console.error("Registry layer failed:", e);
            registryBtn.setAttribute("aria-pressed", "false");
            registryBtn.classList.remove("active");
          });
      } else if (map.hasLayer(registryLayer)) {
        map.removeLayer(registryLayer);
        map.attributionControl.removeAttribution(msg("msg_registry_attribution"));
      }
    });
  }
});
