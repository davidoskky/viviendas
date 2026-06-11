(function () {
  const CENTER = [42.8782, -8.5448];
  const ZOOM = 13;

  const CATEGORIES = {
    suspected_tourist_flat: { label: "Piso turístico sen licenza", color: "#e74c3c" },
    licensed_tourist_flat:  { label: "Piso turístico con licenza", color: "#e67e22" },
    empty_flat:             { label: "Piso baleiro",               color: "#3498db" },
    empty_building:         { label: "Edificio baleiro",           color: "#8e44ad" },
    other:                  { label: "Outro",                      color: "#7f8c8d" },
  };

  const mapEl = document.getElementById("public-map");
  if (!mapEl) return;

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
      let popup = `<strong>${cat.label}</strong>`;
      if (p.address)     popup += `<br><span style="font-size:.9em">${p.address}</span>`;
      if (p.description) popup += `<br><em style="font-size:.85em">${p.description}</em>`;
      if (p.confidence)  popup += `<br><small>Confianza: ${p.confidence}%</small>`;
      if (p.reviewed_at) {
        const d = new Date(p.reviewed_at).toLocaleDateString("gl-ES");
        popup += `<br><small>${d}</small>`;
      }
      m.bindPopup(popup);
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
})();
