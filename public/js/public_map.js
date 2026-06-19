window.addEventListener("load", function () {
  const CENTER = [42.8782, -8.5448];
  const ZOOM = 13;

  const CATEGORIES = {
    suspected_tourist_flat: { label: "Piso turístico sen licenza", color: "#e74c3c" },
    licensed_tourist_flat:  { label: "Piso turístico con licenza", color: "#e67e22" },
    empty_flat:             { label: "Piso baleiro",               color: "#3498db" },
    empty_building:         { label: "Edificio baleiro",           color: "#8e44ad" },
    community_space:        { label: "Espazo comunitario",         color: "#27ae60" },
    cultural_point:         { label: "Punto cultural ou festivo",  color: "#16a085" },
    other:                  { label: "Outro",                      color: "#7f8c8d" },
  };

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

  // Set an explicit pixel height so Leaflet can measure the container correctly.
  mapEl.style.height = Math.max(Math.round(window.innerHeight * 0.72), 400) + "px";

  const map = L.map("public-map").setView(CENTER, ZOOM);
  L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution: '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    maxZoom: 19,
  }).addTo(map);

  let allFeatures = [];
  const layerGroup = L.layerGroup().addTo(map);
  const activeCategories = new Set(Object.keys(CATEGORIES));

  function renderMarkers() {
    layerGroup.clearLayers();
    const visible = allFeatures.filter(
      (f) => f.geometry && activeCategories.has(f.properties.category)
    );

    visible.forEach((f) => {
      const [lng, lat] = f.geometry.coordinates;
      const cat = CATEGORIES[f.properties.category] || CATEGORIES.other;
      const m = L.circleMarker([lat, lng], {
        radius: 8,
        fillColor: cat.color,
        color: "#fff",
        weight: 2,
        fillOpacity: 0.85,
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
      if (p.floor_unit)
        popup += `<div style="margin-top:4px;font-size:.82rem;color:#555">${esc(p.floor_unit)}</div>`;
      if (p.license_number)
        popup += `<div style="margin-top:4px;font-size:.78rem;color:#888">Licenza: <strong>${esc(p.license_number)}</strong></div>`;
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

  document.querySelectorAll(".map-filter-btn").forEach((btn) => {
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
});
