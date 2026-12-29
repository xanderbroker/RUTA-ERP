/* Ruta: abre aunque no haya internet. Las páginas se piden primero a la red (para tener siempre la última versión)
   y, si no hay conexión, se usa la copia guardada. Los datos de Supabase nunca se guardan aquí.
   Las librerías de cdn.jsdelivr.net también van primero a la red: así una copia envenenada no se queda
   pegada en la caché (algunas, como @zxing, se importan sin control de integridad SRI).
   Ojo: lo que este archivo pide a la red se rige por connect-src de su propia CSP (vercel.json), no por script-src ni font-src.
   Por eso cdn.jsdelivr.net y fonts.* están ahí; si se quitan, dejan de cargar desde la segunda visita.
   La librería de la cuenta (supabase) se sirve desde /lib para que entrar no dependa de otro servidor. */
const CACHE = 'ruta-v4';
/* cada archivo se guarda por separado: si uno falla, el resto igual queda para usar sin conexión */
const BASE = ['/', '/app', '/manifest.webmanifest', '/icon-192.png', '/icon-512.png', '/lib/supabase-2.120.0.js'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => Promise.all(BASE.map(u => c.add(u).catch(() => {})))).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const r = e.request, u = new URL(r.url);
  if (r.method !== 'GET') return;
  if (u.hostname.endsWith('supabase.co')) return;
  const propio = u.origin === self.location.origin, recurso = u.hostname === 'cdn.jsdelivr.net' || u.hostname.startsWith('fonts.');
  if (!propio && !recurso) return;
  if (u.hostname === 'cdn.jsdelivr.net') {
    e.respondWith(fetch(r).then(res => { if (res.ok || res.type === 'opaque') { const c = res.clone(); caches.open(CACHE).then(k => k.put(r, c)); } return res; }).catch(() => caches.match(r)));
    return;
  }
  if (r.mode === 'navigate' || (propio && /\.(html|webmanifest|js)$|\/$|\/app$/.test(u.pathname))) {
    e.respondWith(fetch(r).then(res => { const c = res.clone(); caches.open(CACHE).then(k => k.put(r, c)); return res; })
      .catch(() => caches.match(r).then(x => x || caches.match(u.pathname.startsWith('/app') ? '/app' : '/'))));
    return;
  }
  e.respondWith(caches.match(r).then(x => x || fetch(r).then(res => { if (res.ok || res.type === 'opaque') { const c = res.clone(); caches.open(CACHE).then(k => k.put(r, c)); } return res; })));
});
