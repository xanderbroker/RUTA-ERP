/* Ruta: abre aunque no haya internet. Las páginas se piden primero a la red (para tener siempre la última versión)
   y, si no hay conexión, se usa la copia guardada. Los datos de Supabase nunca se guardan aquí.
   Las librerías de cdn.jsdelivr.net también van primero a la red: así una copia envenenada no se queda
   pegada en la caché (algunas, como @zxing, se importan sin control de integridad SRI).
   Ojo: lo que este archivo pide a la red se rige por connect-src de su propia CSP (vercel.json), no por script-src ni font-src.
   Por eso cdn.jsdelivr.net está ahí; si se quita, deja de cargar desde la segunda visita.
   La librería de la cuenta (supabase) y las tipografías se sirven desde este mismo sitio. Su nombre lleva la versión, así que
   nunca cambian: se usan siempre desde la caché. Al actualizar una, se le cambia el nombre.
   Si la red demora más de ESPERA en traer una página, se abre la copia guardada y la nueva queda para la próxima vez. */
const CACHE = 'ruta-v5', ESPERA = 2000;
/* cada archivo se guarda por separado: si uno falla, el resto igual queda para usar sin conexión */
const BASE = ['/', '/app', '/manifest.webmanifest', '/icon-192.png', '/icon-512.png', '/lib/supabase-2.120.0.js', '/fonts/archivo-v25.woff2', '/fonts/plexmono-400-v23.woff2', '/fonts/plexmono-500-v23.woff2', '/fonts/plexmono-600-v23.woff2'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => Promise.all(BASE.map(u => c.add(u).catch(() => {})))).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())); });
/* aviso de un pedido (supabase/functions/avisar). iPhone exige mostrar siempre algo por cada aviso que llega */
self.addEventListener('push', e => {
  let d = {}; try { d = e.data.json() || {}; } catch (x) {}
  e.waitUntil(self.registration.showNotification(String(d.t || 'Tienes un pedido nuevo'), { body: String(d.b || 'Abre Ruta para revisarlo.'), icon: '/icon-192.png', tag: String(d.id || 'pedido'), lang: 'es-CL' }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(async cs => {
    const c = cs.find(c => /^\/app(\.html)?$/.test(new URL(c.url).pathname));
    if (!c) return self.clients.openWindow('/app#pedidos');
    c.postMessage({ ir: 'pedidos' });
    return c.focus().catch(() => {});
  }));
});
self.addEventListener('fetch', e => {
  const r = e.request, u = new URL(r.url);
  /* mensaje compartido desde otra app (manifest: share_target): se guarda aquí y no se envía a ninguna parte */
  if (r.method === 'POST' && u.origin === self.location.origin && u.pathname === '/compartir') {
    e.respondWith(r.formData().then(async f => {
      const t = [f.get('titulo'), f.get('texto'), f.get('enlace')].filter(x => typeof x === 'string' && x.trim()).join('\n').slice(0, 3000);
      await (await caches.open(CACHE)).put('/_compartido', new Response(t));
      return Response.redirect('/app#compartido', 303);
    }).catch(() => Response.redirect('/app#nuevo-pedido', 303)));
    return;
  }
  if (r.method !== 'GET') return;
  if (u.hostname.endsWith('supabase.co')) return;
  const propio = u.origin === self.location.origin, recurso = u.hostname === 'cdn.jsdelivr.net';
  if (!propio && !recurso) return;
  if (u.hostname === 'cdn.jsdelivr.net') {
    e.respondWith(fetch(r).then(res => { if (res.ok || res.type === 'opaque') { const c = res.clone(); caches.open(CACHE).then(k => k.put(r, c)); } return res; }).catch(() => caches.match(r)));
    return;
  }
  const fijo = propio && /^\/(lib|fonts)\//.test(u.pathname);
  if (r.mode === 'navigate' || (propio && !fijo && /\.(html|webmanifest|js)$|\/$|\/app$/.test(u.pathname))) {
    const red = fetch(r).then(res => { if (res.ok) { const c = res.clone(); e.waitUntil(caches.open(CACHE).then(k => k.put(r, c))); } return res; });
    const copia = () => caches.match(r).then(x => x || (r.mode === 'navigate' ? caches.match(u.pathname.startsWith('/app') ? '/app' : u.pathname === '/pedir' ? '/pedir' : '/') : undefined));
    const lenta = new Promise(ok => setTimeout(ok, ESPERA)).then(copia).then(x => x || red);
    e.waitUntil(red.catch(() => {}));
    e.respondWith(Promise.race([red.catch(() => copia().then(x => x || Response.error())), lenta]));
    return;
  }
  e.respondWith(caches.match(r).then(x => x || fetch(r).then(res => { if (res.ok || res.type === 'opaque') { const c = res.clone(); caches.open(CACHE).then(k => k.put(r, c)); } return res; })));
});
