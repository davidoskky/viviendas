// Admin map for placing a point: click the map or drag the marker; optionally
// search an address (Nominatim). Reads and writes two lat/lon inputs, so the
// position can also be typed. Used by the report and registry edit pages.
//
//   initPositionPicker({
//     map: "element-id", lat: "lat-input-id", lon: "lon-input-id",
//     search: "search-input-id", searchButton: "button-id", status: "status-el-id",  // optional
//     onPick: function (latlng) {},   // optional; on clicks, drags and searches, not on load
//   });
window.initPositionPicker = function (opts) {
  const CENTER = [42.8782, -8.5448];
  const el = document.getElementById(opts.map);
  const latIn = document.getElementById(opts.lat);
  const lonIn = document.getElementById(opts.lon);
  if (!el || !latIn || !lonIn) return;

  const lat0 = parseFloat(latIn.value), lon0 = parseFloat(lonIn.value);
  const known = !isNaN(lat0) && !isNaN(lon0);
  const map = L.map(el).setView(known ? [lat0, lon0] : CENTER, known ? 18 : 13);
  // Detailed OSM tiles on purpose: shop and doorway detail helps pick the building
  L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution: '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    maxZoom: 19,
  }).addTo(map);

  let marker = null;
  function place(latlng, fromInputs) {
    if (!marker) {
      marker = L.marker(latlng, { draggable: true }).addTo(map);
      marker.on("dragend", () => place(marker.getLatLng(), false));
    } else {
      marker.setLatLng(latlng);
    }
    if (!fromInputs) {
      latIn.value = latlng.lat.toFixed(6);
      lonIn.value = latlng.lng.toFixed(6);
      if (opts.onPick) opts.onPick(latlng); // only for the user's own picks
    }
  }
  if (known) place(L.latLng(lat0, lon0), true);
  map.on("click", (e) => place(e.latlng, false));

  // Typed coordinates move the marker
  function fromInputs() {
    const la = parseFloat(latIn.value), lo = parseFloat(lonIn.value);
    if (!isNaN(la) && !isNaN(lo)) {
      place(L.latLng(la, lo), true);
      map.panTo([la, lo]);
    }
  }
  latIn.addEventListener("change", fromInputs);
  lonIn.addEventListener("change", fromInputs);

  // Optional address search
  const q = opts.search && document.getElementById(opts.search);
  const btn = opts.searchButton && document.getElementById(opts.searchButton);
  const status = opts.status && document.getElementById(opts.status);
  function search() {
    const text = q.value.trim();
    if (!text) return;
    if (status) status.textContent = "…";
    const url =
      "https://nominatim.openstreetmap.org/search?format=json&limit=1&countrycodes=es" +
      "&viewbox=-8.8,43.05,-8.25,42.7&q=" + encodeURIComponent(text);
    fetch(url, { headers: { "Accept-Language": "gl,es" } })
      .then((r) => r.json())
      .then((res) => {
        if (!res.length) {
          if (status) status.textContent = "✗";
          return;
        }
        const ll = L.latLng(parseFloat(res[0].lat), parseFloat(res[0].lon));
        map.setView(ll, 18);
        place(ll, false);
        if (status) status.textContent = "";
      })
      .catch(() => {
        if (status) status.textContent = "✗";
      });
  }
  if (q && btn) {
    btn.addEventListener("click", search);
    q.addEventListener("keydown", (e) => e.key === "Enter" && (e.preventDefault(), search()));
  }
  return map;
};
