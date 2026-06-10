<h1>Mapa de sinalacións / Mapa de señalizaciones</h1>
<p>
  Sinalacións aprobadas na comarca de Santiago de Compostela.<br/>
  Señalizaciones aprobadas en la comarca de Santiago de Compostela.
</p>

<div id="public-map-wrapper">
  <!-- uMap iframe — configure uMap to use /map/public.geojson as a remote data layer
       and set default viewport to ~42.878°N, -8.544°W, zoom 12 -->
  <iframe
    id="umap-frame"
    src="about:blank"
    data-src="UMAP_EMBED_URL_HERE"
    width="100%"
    height="600"
    frameborder="0"
    allowfullscreen
    loading="lazy">
  </iframe>
</div>

<p class="hint">
  <a href="/submit">Enviar sinalación / Enviar señalización</a>
</p>

<script>
  // Lazy-load the uMap iframe to avoid blocking page load
  const frame = document.getElementById('umap-frame');
  frame.src = frame.dataset.src;
</script>
