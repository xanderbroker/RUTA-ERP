#!/usr/bin/env node
/* Pruebas de navegador de Ruta ERP (Playwright, sin dependencias nuevas).
   Uso:  node tests/run.js            → todas
         node tests/run.js humo       → solo las de un grupo (humo | tactil | sitio | remuneraciones | archivos | folios | proveedores | importar | numeros | precios | metas | permisos | criticas | nube | dospasos | errores | portal | avisos | mensajes | remitente)
   Todos los grupos a la vez: tests/navegador.sh
   Sirve una copia de app.html con un gancho de prueba (window.__t) desde una carpeta temporal:
   el app.html del repositorio no se modifica. Sale con código 1 si alguna prueba falla. */
const fs = require('fs'), os = require('os'), path = require('path'), http = require('http');
const { chromium } = require('playwright');

const RAIZ = path.join(__dirname, '..');
const GRUPO = process.argv[2] || '';
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'ruta-test-'));

/* copia con gancho: todo el código vive en un bloque { ... } dentro de <script>, así que se expone lo necesario */
function copiaConGancho() {
  const s = fs.readFileSync(path.join(RAIZ, 'app.html'), 'utf8');
  const i = s.lastIndexOf('}\n\n</script>');
  if (i < 0) throw new Error('No encontré el cierre del script principal en app.html');
  const gancho = 'window.__t={get S(){return S},set S(v){S=v},liqCalc,go,render,ui,R,remArch,remT,remGenMes,TREM,dteTimbrar,DTE,setSii:f=>{siiFn=f},setSubir:f=>{subirYa=f},setCert:c=>{CERT=c},setTok:t=>{TOKEN=t},recSubir,ACT_SII,rutN,finCalc,licMes,remDias,habiles,ferSin,afc11,recACxp,f29Mes,f29Rem,licBase,afIngreso,polE,POL_DEF,afTr,dj1887,ACT,SCAN,EQ,vRemun,vLiq,SUS,setNemp:v=>{NEMP=v},hoy:()=>HOY,dteNuevo,dteEnviar,CONF,CERTK,asientos,prep,cert:()=>CERT,save:()=>save(),anotar,errLimpio,errDonde,penPed,disp,precio,leerPedido,lmAprende,lmSobre,lmQuien};\n';
  fs.writeFileSync(path.join(TMP, 'app.html'), s.slice(0, i) + gancho + s.slice(i));
  fs.copyFileSync(path.join(RAIZ, 'pedir.html'), path.join(TMP, 'pedir.html'));
}

function servir() {
  return new Promise(ok => {
    const srv = http.createServer((req, res) => {
      const u = decodeURIComponent(req.url.split('?')[0].split('#')[0]).replace(/^\/+/, '') || 'app.html', lib = /^(lib|fonts)\/[\w.-]+$/.test(u);
      const f = path.join(lib ? RAIZ : TMP, u);
      fs.readFile(f, (e, d) => { if (e) { res.writeHead(404); res.end(); return } res.writeHead(200, { 'Content-Type': lib ? TIPOS[path.extname(u)] : 'text/html; charset=utf-8' }); res.end(d) });
    });
    srv.listen(0, '127.0.0.1', () => ok(srv));
  });
}

/* servidor del repositorio tal cual, como Vercel con cleanUrls (/app → app.html), para probar el sitio público */
const TIPOS = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.png': 'image/png', '.webmanifest': 'application/manifest+json', '.woff2': 'font/woff2', '.json': 'application/json' };
function servirRepo(cabeceras) {
  return new Promise(ok => {
    const srv = http.createServer((req, res) => {
      let u = decodeURIComponent(req.url.split('?')[0].split('#')[0]).replace(/^\/+/, '') || 'index.html';
      if (srv.caida) return req.socket.destroy();
      if (!path.extname(u)) u += '.html';
      const f = path.join(RAIZ, u);
      if (!f.startsWith(RAIZ)) { res.writeHead(403); res.end(); return }
      fs.readFile(f, (e, d) => { if (e) { res.writeHead(404); res.end(); return } setTimeout(() => { if (res.destroyed) return; res.writeHead(200, { ...cabeceras, 'Content-Type': TIPOS[path.extname(f)] || 'application/octet-stream' }); res.end(d) }, srv.demora || 0) });
    });
    srv.listen(0, '127.0.0.1', () => ok(srv));
  });
}

const res = [];
const prueba = (n, c, d = '') => res.push({ n, c: !!c, d });

async function abrir(b, base, W, descargas, tactil) {
  const ctx = await b.newContext({ viewport: { width: W, height: 900 }, acceptDownloads: !!descargas, hasTouch: !!tactil });
  // la demo arma sus datos para «el mes pasado» y las tasas de prueba son de noviembre 2026: se fija la fecha
  await ctx.clock.setFixedTime(new Date('2026-12-02T12:00:00'));
  const p = await ctx.newPage(), errs = [];
  p.on('pageerror', e => errs.push(e.message));
  p.on('console', m => { if (m.type() === 'error') errs.push(m.text()) });
  await p.goto(base + '/app.html#demo');
  await p.waitForLoadState('networkidle');
  await p.evaluate(() => { const t = document.getElementById('tourv'); if (t) t.remove() }); // recorrido de bienvenida
  await p.evaluate(() => window.__t.go('planes'));
  await p.locator('[data-a=setPlan]', { hasText: 'Corporativo' }).click(); // enciende todos los módulos de la demo
  return { p, ctx, errs };
}

/* ---------- humo: todas las pantallas, anchos, balance ---------- */
async function humo(b, base) {
  for (const W of [1280, 390]) {
    const { p, ctx, errs } = await abrir(b, base, W);
    const R = await p.evaluate(() => Object.keys(window.__t.R)), vac = [], anch = [];
    for (const r of R) {
      await p.evaluate(r => window.__t.go(r), r);
      await p.waitForTimeout(40);
      const st = await p.evaluate(() => ({ h: (document.querySelector('main') || document.body).innerText.length, sw: document.documentElement.scrollWidth, cw: document.documentElement.clientWidth }));
      if (st.h < 30) vac.push(r);
      if (st.sw > st.cw + 1) anch.push(r);
    }
    prueba(`${W}px: las ${R.length} pantallas cargan`, !vac.length, vac.join(','));
    prueba(`${W}px: sin desborde horizontal`, !anch.length, anch.join(','));
    await p.evaluate(() => window.__t.go('contabilidad'));
    await p.locator('[data-a=cntTab][data-v=balance]').click();
    prueba(`${W}px: el Balance dice «Cuadra»`, await p.evaluate(() => /Cuadra/.test(document.body.innerText) && !/No cuadra/.test(document.body.innerText)));
    await p.locator('[data-a=cntTab][data-v=f29]').click();
    prueba(`${W}px: la propuesta de F29 muestra el remanente del mes anterior`, await p.evaluate(() => /Remanente de crédito del mes anterior/.test(document.body.innerText)));
    prueba(`${W}px: sin errores de JavaScript`, !errs.length, errs.join(' | '));
    await ctx.close();
  }
  // escaneo: el mismo producto en dos líneas se suma en la primera línea que falta
  const { p, ctx } = await abrir(b, base, 1280);
  const sc = await p.evaluate(() => {
    const T = window.__t, S = T.S, ui = T.ui, m = S.mats[0].m;
    S.en.push({ n: 'PRUEBA', va: '', a: '0001', pos: [{ p: 1, m, q: 2 }, { p: 2, m, q: 1 }] });
    ui.sel.en = 'PRUEBA'; ui.pick.PRUEBA = { 1: 2, 2: 1 }; ui.pickS = ui.pickS || {};
    for (let i = 0; i < 4; i++) T.SCAN.pick({ m, mult: 1 });
    const o = [ui.pick.PRUEBA[1], ui.pick.PRUEBA[2], !!ui.pickS['PRUEBA|2']]; S.en.pop(); return o;
  });
  prueba('Escaneo: el mismo producto en dos líneas completa la primera y sigue con la segunda (el 4.º se rechaza)', sc.join() === '2,1,true', sc.join(' / '));
  // recepción con lotes: unidades ya escaneadas sin lote no reciben de golpe el lote del escaneo siguiente
  const lo = await p.evaluate(() => {
    const T = window.__t, S = T.S, ui = T.ui, mt = S.mats[0], m = mt.m, lot0 = mt.lot;
    mt.lot = true; S.pc.push({ n: 'PCLOTE', pos: [{ p: 1, m, q: 5, r: 0 }] });
    ui.rec = { pc: 'PCLOTE', guia: '', rows: [{ pp: 1, q: 5, fin: false, lote: '', venc: '' }] };
    T.SCAN.rec({ m, mult: 1 }); T.SCAN.rec({ m, mult: 1 }); T.SCAN.rec({ m, mult: 1, lote: 'L1' });
    const o = [ui.rec.rows[0].q, ui.rec.rows[0].lote || '-'];
    ui.rec.rows[0] = { pp: 1, q: 5, fin: false, lote: '', venc: '' }; T.SCAN.rec({ m, mult: 1, lote: 'L1' }); T.SCAN.rec({ m, mult: 1, lote: 'L1' });
    o.push(ui.rec.rows[0].q, ui.rec.rows[0].lote);
    S.pc.pop(); ui.rec = null; mt.lot = lot0; return o;
  });
  prueba('Recepción: un lote no se asigna a unidades escaneadas antes sin lote', lo.join() === '2,-,2,L1', lo.join(' / '));
  await ctx.close();
}

/* ---------- sitio: página pública, íconos, vista previa al compartir y modo sin conexión ---------- */
/* con las cabeceras reales de vercel.json: desde la segunda visita todo pasa por el service worker, que se rige por connect-src */
/* contraseña con botón «Mostrar», en un celular */
async function clave(b) {
  const srv = await servirRepo(), base = 'http://127.0.0.1:' + srv.address().port, ctx = await b.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true }), p = await ctx.newPage(), errs = [];
  p.on('pageerror', e => errs.push(e.message)); await ctx.route(/supabase\.co/, r => r.abort());
  await p.goto(base + '/app'); await p.waitForSelector('#nubev #nbp');
  const est = () => p.evaluate(() => { const i = document.getElementById('nbp'), b = document.querySelector('#nubev .pwv'), r = b.getBoundingClientRect(); return { t: i.type, v: i.value, foco: document.activeElement === i, cur: i.selectionStart, txt: b.innerText, al: b.getAttribute('aria-label'), alto: r.height, ancho: r.width } });
  for (const modo of ['entrar', 'crear']) {
    if (modo === 'crear') { await p.click('#nubev [data-m=crear]'); await p.waitForSelector('#nubev #nbp') }
    const a0 = await est(); await p.tap('#nbp'); await p.keyboard.type('abc123de'); for (let i = 0; i < 3; i++) await p.keyboard.press('ArrowLeft');
    await p.tap('#nubev .pwv'); const a1 = await est(); await p.keyboard.type('X'); await p.tap('#nubev .pwv'); const a2 = await est();
    prueba(`Contraseña (${modo}): «Mostrar» la deja ver y «Ocultar» la tapa, sin perder el foco ni el lugar del cursor`, a0.t === 'password' && a0.txt === 'Mostrar' && a1.t === 'text' && a1.txt === 'Ocultar' && a1.al === 'Ocultar contraseña' && a1.foco && a1.cur === 5 && a2.t === 'password' && a2.v === 'abc12X3de' && a2.foco && a1.alto >= 42 && a1.ancho >= 44, JSON.stringify([a0, a1, a2]));
  }
  await p.fill('#nubev [name=e]', 'a@b.cl'); await p.tap('#nubev .pwv'); await p.click('#nubev [type=submit]'); const a3 = await est();
  prueba('Contraseña: al enviar se vuelve a ocultar', a3.t === 'password' && !errs.length, JSON.stringify([a3, errs]));
  await ctx.close(); srv.close();
}
async function segundaVisita(b) {
  const cab = Object.fromEntries(JSON.parse(fs.readFileSync(path.join(RAIZ, 'vercel.json'), 'utf8')).headers.find(h => h.source === '/(.*)').headers.filter(h => h.key === 'Content-Security-Policy').map(h => [h.key, h.value]));
  const srv = await servirRepo(cab), base = 'http://127.0.0.1:' + srv.address().port, ctx = await b.newContext(), p = await ctx.newPage();
  await p.goto(base + '/app');
  await p.evaluate(async () => { await navigator.serviceWorker.register('/sw.js'); await navigator.serviceWorker.ready; if (!navigator.serviceWorker.controller) await new Promise(r => navigator.serviceWorker.addEventListener('controllerchange', r, { once: true })) });
  await p.reload(); await p.waitForLoadState('load');
  const v = await p.evaluate(() => ({ sw: !!navigator.serviceWorker.controller, lib: typeof (window.supabase || {}).createClient }));
  prueba('Segunda visita: con el service worker activo se puede entrar a la cuenta', v.sw && v.lib === 'function', JSON.stringify(v));
  const mal = await ctx.serviceWorkers()[0].evaluate(async () => {
    const x = []; self.addEventListener('securitypolicyviolation', e => x.push(e.blockedURI));
    for (const u of ['https://cdn.jsdelivr.net/npm/x', 'https://cdn.jsdelivr.net/npm/y']) await fetch(u, { mode: 'no-cors' }).catch(() => {});
    await new Promise(r => setTimeout(r, 200)); return x;
  });
  prueba('Segunda visita: la política de seguridad no bloquea las librerías', !mal.length, mal.join(', '));
  const letra = await p.evaluate(async () => { await document.fonts.ready; return { ok: [...document.fonts].some(f => f.family.includes('Archivo') && f.status === 'loaded'), fuera: performance.getEntriesByType('resource').map(r => r.name).filter(u => !u.startsWith(location.origin)) } });
  prueba('Segunda visita: las tipografías salen del propio sitio y abrir la app no pide nada a otros servidores', letra.ok && !letra.fuera.length, JSON.stringify(letra));
  // red muy lenta: se abre la copia guardada en vez de dejar la pantalla en blanco; la versión nueva queda para la próxima
  srv.demora = 6000; const t0 = Date.now(); await p.goto(base + '/app', { waitUntil: 'commit' }); await p.waitForSelector('#abajo', { state: 'attached' }); const t = Date.now() - t0;
  prueba('Red lenta: la app abre con la copia guardada sin esperar a la red', t > 1500 && t < 4500, t + ' ms');
  srv.demora = 0; srv.caida = true; await p.goto(base + '/app'); const sinRed = await p.evaluate(() => !!document.getElementById('abajo'));
  prueba('Sin conexión: la app abre igual', sinRed);
  await ctx.close(); srv.closeAllConnections(); srv.close();
}
async function sitio(b) {
  await Promise.all([segundaVisita(b), clave(b)]);
  const srv = await servirRepo(), base = 'http://127.0.0.1:' + srv.address().port;
  const ctx = await b.newContext({ viewport: { width: 390, height: 900 } }), p = await ctx.newPage(), faltan = [], errs = [];
  p.on('response', r => { if (r.status() === 404) faltan.push(new URL(r.url()).pathname) });
  p.on('pageerror', e => errs.push(e.message));
  await p.goto(base + '/');
  await p.waitForLoadState('load');
  const m = await p.evaluate(async () => {
    const meta = k => (document.querySelector(`meta[property="${k}"],meta[name="${k}"]`) || {}).content || '';
    const man = await (await fetch('/manifest.webmanifest')).json();
    const iconos = [...man.icons.map(i => i.src), ...[...document.querySelectorAll('link[rel*=icon]')].map(l => l.getAttribute('href')), ...(meta('og:image') ? [new URL(meta('og:image'), location.href).pathname] : [])];
    const est = await Promise.all(iconos.map(async u => [u, (await fetch(u)).status]));
    return { titulo: meta('og:title'), img: meta('og:image'), card: meta('twitter:card'), est };
  });
  prueba('Sitio: etiquetas para compartir (título, imagen, tarjeta grande)', m.titulo && m.img.startsWith('https://') && m.card === 'summary_large_image', m.img);
  const malos = m.est.filter(([, st]) => st !== 200).map(([u, st]) => u + ' ' + st);
  prueba('Sitio: íconos del manifiesto, de la pestaña y la imagen para compartir existen', !malos.length, malos.join(', '));
  prueba('Sitio: la portada no pide archivos inexistentes', !faltan.length, faltan.join(', '));
  const sw = await p.evaluate(async () => {
    const r = await navigator.serviceWorker.register('/sw.js'), w = r.installing || r.waiting || r.active;
    const estado = w.state === 'activated' ? 'activated' : await new Promise(ok => { w.addEventListener('statechange', () => { if (w.state === 'activated' || w.state === 'redundant') ok(w.state) }); setTimeout(() => ok(w.state), 8000) });
    const k = await caches.keys(), c = k.length ? await caches.open(k[0]) : null;
    return { estado, guardados: c ? (await c.keys()).length : 0 };
  });
  prueba('Sitio: el service worker se instala y guarda las páginas para usar sin conexión', sw.estado === 'activated' && sw.guardados >= 4, sw.estado + ', ' + sw.guardados + ' archivos');
  prueba('Sitio sin errores de JavaScript', !errs.length, errs.join(' | '));
  // con «reducir movimiento» activado la línea naranja de la ruta igual debe verse (sin animación)
  const ctx2 = await b.newContext({ viewport: { width: 1280, height: 900 }, reducedMotion: 'reduce' }), p2 = await ctx2.newPage();
  await p2.goto(base + '/');
  const off = await p2.evaluate(() => getComputedStyle(document.querySelector('.ruta .dash')).strokeDashoffset);
  prueba('Sitio: la línea de la ruta se dibuja con movimiento reducido', off === '0px', off);
  await ctx2.close(); await ctx.close(); srv.close();
}

/* ---------- táctil: en celular los controles miden al menos 24 px y los botones desactivados dicen qué falta ---------- */
async function tactil(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 390, false, true);
  const R = await p.evaluate(() => Object.keys(window.__t.R)), chicos = [], mudos = [];
  for (const r of R) {
    await p.evaluate(r => window.__t.go(r), r);
    await p.waitForTimeout(30);
    const m = await p.evaluate(() => {
      const vis = e => { const x = e.getBoundingClientRect(); return x.width > 0 && x.height > 0 };
      const ch = [...document.querySelectorAll('main input[type=checkbox], main a, main button')].filter(e => { const x = e.getBoundingClientRect(); return vis(e) && (x.height < 24 || x.width < 24) }).map(e => (e.innerText || e.type || '').trim().slice(0, 20));
      const mu = [...document.querySelectorAll('main button.p[disabled]')].filter(vis).filter(e => /^(Registrar pago|Activar emisión electrónica)$/.test(e.innerText.trim())).map(e => e.innerText.trim());
      return { ch, mu };
    });
    if (m.ch.length) chicos.push(r + ': ' + m.ch.join(', '));
    if (m.mu.length) mudos.push(r + ': ' + m.mu.join(', '));
  }
  prueba('Celular: controles de al menos 24 px en todas las pantallas', !chicos.length, chicos.slice(0, 4).join(' | '));
  prueba('Botones principales desactivados dicen qué falta', !mudos.length, mudos.join(' | '));
  // barra inferior del celular
  await p.evaluate(() => window.__t.go('inicio')); await p.waitForTimeout(50);
  const ab = await p.evaluate(() => { const e = document.getElementById('abajo'), x = e.getBoundingClientRect(); return { vis: getComputedStyle(e).display !== 'none' && x.height > 40, fondo: Math.round(x.bottom) === innerHeight, t: [...e.children].map(c => c.innerText.trim().replace(/\s+/g, ' ')), ancho: document.documentElement.scrollWidth <= innerWidth } });
  prueba('Celular: barra inferior con Hoy, Ventas, Nuevo, Bodega y Más', ab.vis && ab.fondo && ['Hoy', 'Ventas', 'Nuevo', 'Bodega', 'Más'].every((t, i) => (ab.t[i] || '').startsWith(t)) && ab.ancho, JSON.stringify(ab));
  await p.locator('#abajo a', { hasText: 'Ventas' }).click(); await p.waitForTimeout(50);
  prueba('Barra inferior: Ventas abre Pedidos y se marca', await p.evaluate(() => location.hash === '#pedidos' && !!document.querySelector('#abajo a[aria-current]')));
  await p.locator('#abajo button').click(); await p.waitForTimeout(250);
  prueba('Barra inferior: «Más» abre el menú completo', await p.evaluate(() => document.getElementById('nav').classList.contains('open')));
  // el menú cabe en la pantalla y se desplaza con el dedo hasta el final, sin mover la página de atrás
  const cdp = await ctx.newCDPSession(p), pos = () => p.evaluate(() => { const n = document.getElementById('nav'), r = n.getBoundingClientRect(); return { arriba: r.top, abajo: Math.round(r.bottom), barra: Math.round(document.getElementById('abajo').getBoundingClientRect().top) + 1, corre: n.scrollTop, falta: Math.round(n.scrollHeight - n.clientHeight - n.scrollTop), pagina: scrollY } });
  const toque = (type, y) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: y === undefined ? [] : [{ x: 120, y }] });
  const dedo = async (d, veces = 1) => { for (let v = 0; v < veces; v++) { await toque('touchStart', 700); for (let i = 1; i <= 10; i++) { await toque('touchMove', 700 - d * i / 10); await p.waitForTimeout(16) } await toque('touchEnd'); await p.waitForTimeout(400) } };
  const m0 = await pos(); await dedo(300); const m1 = await pos(); await dedo(500, 5); const m2 = await pos();
  prueba('Celular: el menú baja con el dedo hasta el final y la página de atrás no se mueve', m0.arriba > 0 && m0.abajo <= m0.barra && m1.corre > 200 && Math.abs(m2.falta) <= 1 && m2.pagina === m0.pagina, JSON.stringify([m0, m1, m2]));
  const men = () => p.evaluate(() => { const n = document.getElementById('nav'), m = document.getElementById('mas'); return { ab: n.classList.contains('open'), exp: m.getAttribute('aria-expanded'), t: m.innerText.trim(), inerte: n.inert } });
  const abierto = await men(); await p.locator('#mas').click(); await p.waitForTimeout(300); const cerrado = await men();
  prueba('Celular: un solo botón de menú, que pasa a «Cerrar» y lo cierra', abierto.ab && abierto.exp === 'true' && abierto.t === 'Cerrar' && !cerrado.ab && cerrado.exp === 'false' && cerrado.t === 'Más' && cerrado.inerte && await p.evaluate(() => !document.querySelector('.top button[aria-label*="menú"]')), JSON.stringify([abierto, cerrado]));
  await p.locator('#mas').click(); await p.waitForTimeout(300); await p.mouse.click(195, 30); await p.waitForTimeout(300);
  prueba('Celular: tocar fuera cierra el menú', !(await men()).ab);
  await p.evaluate(() => window.__t.go('inicio'));
  prueba('Táctil sin errores de JavaScript', !errs.length, errs.join(' | '));
  await ctx.close();
}

/* ---------- remuneraciones: pestañas y casos borde del cálculo y la validación ---------- */
async function remuneraciones(b, base) {
  for (const W of [1280, 390]) {
    const { p, ctx, errs } = await abrir(b, base, W);
    await p.evaluate(() => window.__t.go('remuneraciones'));
    const cort = [];
    for (const t of ['liq', 'libro', 'cot', 'trab', 'fin', 'anual', 'tasas']) {
      await p.locator(`[data-a=remTab][data-v=${t}]`).click();
      if (['liq', 'libro', 'cot'].includes(t)) await p.selectOption('select[data-b="rem.mes"]', '2026-11');
      await p.waitForTimeout(80);
      const c = await p.evaluate(() => [...document.querySelectorAll('.tbw')].filter(x => x.scrollWidth > x.clientWidth + 1).map(x => x.querySelector('table').id)
        .concat(document.documentElement.scrollWidth > document.documentElement.clientWidth + 1 ? ['página'] : []));
      if (c.length) cort.push(t + ':' + c);
    }
    prueba(`${W}px: Remuneraciones, 7 pestañas sin tablas cortadas`, !cort.length, cort.join(' '));
    prueba(`${W}px: Remuneraciones sin errores de JavaScript`, !errs.length, errs.join(' | '));
    await ctx.close();
  }
  const { p, ctx, errs } = await abrir(b, base, 1280);
  const r = await p.evaluate(() => {
    const T = window.__t, S = T.S, o = {}, W = id => S.trab.find(w => w.id === id);
    const t0 = JSON.parse(JSON.stringify(T.TREM)); delete t0.ss; delete t0.afProp; delete t0.ccaf; S.remT = t0;
    o.remT = !!T.remT().ss && T.remT().afProp === true && T.remT().ccaf === 4.2; delete S.remT;
    const q = S.liq['2026-11'], tt = JSON.parse(JSON.stringify(q.t)); delete q.t.ss;
    const A2 = T.remArch('2026-11'); o.sinSs = A2.W.every(w => !w.e.length && w.p.some(x => /antes de separar/.test(x))) && A2.P.length === 3; q.t = tt;
    W(1).aus = [...(W(1).aus || []), { t: 'lic', d: '2026-11-10', h: '2026-11-12', n: 0, f: '' }];
    o.lic = T.remArch('2026-11').W[0].e.some(x => /no coinciden|no está descontad/.test(x)); W(1).aus.pop();
    T.remGenMes('2026-12'); const nov = S.liq['2026-11']; delete S.liq['2026-11'];
    o.rimaFalta = T.remArch('2026-12').W[1].e.some(x => /mes anterior/.test(x)); S.liq['2026-11'] = nov;
    o.rima = T.remArch('2026-12').P[1].split(';')[91]; delete S.liq['2026-12'];
    const ap = W(1).ap1; W(1).ap1 = "O'Ryan-Pérez"; const A5 = T.remArch('2026-11'); o.nombre = A5.W[0].e.length === 0 && A5.P[0].split(';')[2]; W(1).ap1 = ap;
    W(1).com = '1301'; o.comuna = T.remArch('2026-11').W[0].e.some(x => /no corresponde a la región/.test(x)); W(1).com = '13124';
    S.remE.ccaf = '01'; const f = T.remArch('2026-11').P[0].split(';'); o.ccaf = [f[69], f[89], +f[69] + +f[89]]; S.remE.ccaf = '00';
    const l = { cargas: 2, aft: 'A', dias: 10, base: 500000, afp: 'uno', sal: 'fonasa', con: 'ind', gra: true }, t = JSON.parse(JSON.stringify(S.liq['2026-11'].t));
    o.af = [T.liqCalc(l, t, '2026-11').af]; delete t.afProp; o.af.push(T.liqCalc(l, t, '2026-11').af);
    return o;
  });
  prueba('Tasas guardadas antes del reparto se completan solas', r.remT);
  prueba('Mes calculado sin reparto genera archivo con aviso', r.sinSs);
  prueba('Licencia registrada después de generar el mes se bloquea', r.lic);
  prueba('Licencia sin el mes anterior exacto: pide ese mes', r.rimaFalta);
  prueba('Campo 92 (renta previa a la licencia) = 962.500/30×5', r.rima === '160417', r.rima);
  prueba("Apellido «O'Ryan-Pérez» se acepta y va como letras", r.nombre === 'ORyan Pérez', r.nombre);
  prueba('Comuna de otra región se bloquea', r.comuna);
  prueba('Con caja: Fonasa 2,8 % + caja 4,2 % = 7 %', r.ccaf[1] === '70103' && r.ccaf[2] === 116838, r.ccaf.join(' / '));
  prueba('Asignación proporcional solo en meses nuevos', r.af[0] === Math.round(45202 / 3) && r.af[1] === 45202, r.af.join(' vs '));
  await p.evaluate(() => { const T = window.__t; T.ui.rem = T.ui.rem || { tab: 'liq', mes: '' }; T.ui.rem.tab = 'tasas'; T.go('remuneraciones') });
  await p.waitForTimeout(150);
  await p.evaluate(() => { const g = window.__t.ui.rt; g.ss.cta = '-1'; g.ss.sis = '2,69' });
  await p.click('[data-a=rtSave]');
  await p.waitForTimeout(150);
  prueba('Tasas legales rechazan una parte negativa del aporte', await p.evaluate(() => !window.__t.S.remT && /negativa/.test(document.body.innerText)));
  const k = await p.evaluate(() => {
    const T = window.__t, S = T.S, o = {}, w = (aus, x = {}) => ({ fi: '2020-01-01', con: 'ind', base: 600000, gra: false, aus, ...x });
    o.feb = [T.licMes(w([{ t: 'lic', d: '2026-02-01', h: '2026-02-28' }]), '2026-02'), T.remDias(w([{ t: 'lic', d: '2026-02-01', h: '2026-02-28' }]), '2026-02')];
    o.feb2 = T.licMes(w([{ t: 'lic', d: '2026-02-15', h: '2026-03-03' }]), '2026-02');
    o.mar = T.licMes(w([{ t: 'lic', d: '2026-02-15', h: '2026-03-03' }]), '2026-03');
    o.permisos = [T.remDias(w([{ t: 'psg', d: '2026-11-10', h: '2026-11-12' }]), '2026-11'), T.remDias(w([{ t: 'pcg', d: '2026-11-10', h: '2026-11-12' }]), '2026-11')];
    o.hab = [T.habiles('2026-09-14', '2026-09-20'), T.habiles('2026-12-21', '2026-12-27'), T.ferSin('2026-12-28', '2027-01-04'), T.ferSin('2028-12-28', '2029-01-04'), T.habiles('2028-10-23', '2028-10-29')];
    const a = { con: 'ind', fi: '2015-03-10' }; o.a11 = [T.afc11(a, '2026-03'), T.afc11(a, '2026-04'), T.afc11({ ...a, con: 'pf' }, '2026-04')];
    const t = JSON.parse(JSON.stringify(S.liq['2026-11'].t)), l = { cargas: 0, aft: 'A', dias: 30, base: 800000, afp: 'uno', sal: 'fonasa', con: 'ind', gra: false, fi: '2015-03-10' };
    const c0 = T.liqCalc(l, t, '2026-11'), c1 = T.liqCalc({ ...l, a11: 1 }, t, '2026-11'); o.afc = [c0.afc, c0.afcE, c1.afc, c1.afcE];
    const f = T.finCalc(w([], { fi: '2025-01-01' }), { ft: '2026-01-15', causal: '161', aviso: true }); o.fin = [f.v.saldo, f.dFr, f.frac, f.hab, f.cor, f.fer];
    const f2 = T.finCalc(w([], { fi: '2025-01-01' }), { ft: '2026-09-11', causal: '161', aviso: true }); o.fin2 = [f2.v.saldo, f2.frac, f2.cor];
    const b0 = T.f29Mes('2026-11').cred, n0 = S.fp.length, x = T.recACxp({ td: 61, f: 5, re: '77654321-7', rs: 'Proveedor', fe: '2026-11-05', neto: 1000, exe: 0, iva: 190, mnt: 1190 });
    o.nc = [x.m, x.iva, T.f29Mes('2026-11').cred - b0]; S.fp.length = n0;
    // licencia: el SIS y el seguro de cesantía del empleador cubren también los días de licencia
    const cl = T.liqCalc({ ...l, dias: 20, rlic: { d: 10, b: 800000, m: '2026-10' } }, t, '2026-11'), cs = t.ss && t.ss.sis;
    o.licSs = [cl.bCl, cl.bAl, cl.afcE, cs ? cl.sis - Math.round(cl.bA * cs / 100) : 'sin'];
    // finiquito: art. 13 opcional (solo 161) y referencia del art. 168
    const l0 = S.liq['2026-11'].L[0], wf = { ...S.trab.find(x => x.id === l0.id), con: 'ind', fi: '2020-01-01', ft: '' };
    const g0 = T.finCalc(wf, { ft: '2026-12-15', causal: '161', aviso: true }), g1 = T.finCalc(wf, { ft: '2026-12-15', causal: '161', aviso: true, d13: true }), g2 = T.finCalc(wf, { ft: '2026-12-15', causal: '160', aviso: true, d13: true });
    o.d13 = [g1.ap13 > 0, g1.d13 === Math.min(g1.ap13, g1.mIas), g0.tot - g1.tot === g1.d13, g0.d13, g2.d13, g1.rec168.p, g2.rec168.p, g2.tot];
    // F29: el remanente se reajusta por la UTM
    const u = T.remT().utm, nf = S.fp.length; u['2027-01'] = 70000; u['2027-02'] = 70700;
    S.fp.push({ n: 999, td: 33, f: '2027-01-10', neto: 100000, exe: 0, iva: 19000, m: 119000 });
    const r2 = T.f29Rem(['2027-01', '2027-02'], '2027-02'), r3 = T.f29Rem(['2027-01', '2027-03'], '2027-03');
    o.f29 = [r2.remNom, r2.remAnt, !!r2.utmFalta, r3.utmFalta && r3.utmFalta.join()];
    delete u['2027-01']; delete u['2027-02']; S.fp.length = nf;
    // asignación familiar: tramo por el ingreso promedio de enero a junio
    const la = { id: 777, cargas: 2, aft: 'auto', base: 900000, gra: true, afp: 'habitat', sal: 'fonasa', con: 'ind', fi: '2022-03-01', dias: 30 };
    for (const m of ['2026-01', '2026-02', '2026-03']) S.liq[m] = { t, L: [m === '2026-03' ? { ...la, dias: 15 } : la] };
    const ai = T.afIngreso(la, '2026-11'), ai2 = T.afIngreso(la, '2027-03'), ai0 = T.afIngreso(la, '2026-05');
    const ca = T.liqCalc({ ...la, afIng: ai }, t, '2026-11'), cb = T.liqCalc(la, t, '2026-11');
    o.afIng = [ai && ai.v, ai && ai.n, ai2 && ai2.y, ai0, ca.afi, ca.af, cb.afi, cb.af];
    for (const m of ['2026-01', '2026-02', '2026-03']) delete S.liq[m];
    return o;
  });
  prueba('Licencia por todo febrero = 30 días (mes comercial), sueldo 0', k.feb[0] === 30 && k.feb[1] === 0, k.feb.join(' / '));
  prueba('Licencia del 15 de febrero al 3 de marzo: 16 días en febrero y 3 en marzo', k.feb2 === 16 && k.mar === 3, k.feb2 + ' / ' + k.mar);
  prueba('Permiso sin goce descuenta días; con goce no', k.permisos[0] === 27 && k.permisos[1] === 30, k.permisos.join(' / '));
  prueba('Días hábiles sin feriados (18 de septiembre y 25 de diciembre)', k.hab[0] === 4 && k.hab[1] === 4 && !k.hab[2] && k.hab[3] && k.hab[4] === 4, k.hab.join(' / '));
  prueba('Seguro de cesantía: más de 11 años desde el mes siguiente al aniversario', !k.a11[0] && k.a11[1] && !k.a11[2], k.a11.join(' / '));
  prueba('Seguro de cesantía con 11 años: trabajador 0 %, empleador 0,8 %', k.afc[0] === 4800 && k.afc[1] === 19200 && k.afc[2] === 0 && k.afc[3] === 6400, k.afc.join(' / '));
  prueba('Finiquito: 15 días + fracción del último mes, sin fines de semana', k.fin.join() === '15,15,0.63,15.63,21.63,432600', k.fin.join(' / '));
  prueba('Finiquito: 18 de septiembre y 12 de octubre no cuentan como hábiles', k.fin2.join() === '25,0.46,39.46', k.fin2.join(' / '));
  prueba('Licencia: SIS y cesantía del empleador suman los días de licencia sobre la renta del último mes completo', k.licSs[0] === 266667 && k.licSs[1] === 266667 && k.licSs[2] === Math.round(533333 * 0.024) + Math.round(266667 * 0.024) && (k.licSs[3] === 'sin' || k.licSs[3] > 0), k.licSs.join(' / '));
  prueba('Finiquito: descuento art. 13 opcional, solo con causal 161 y tope en la indemnización', k.d13.slice(0, 5).join() === 'true,true,true,0,0', k.d13.join(' / '));
  prueba('Finiquito: referencia art. 168 (30 % por 161, 80 % por 160) fuera del total', k.d13[5] === 30 && k.d13[6] === 80 && k.d13[7] >= 0, k.d13.join(' / '));
  prueba('Asignación familiar: tramo por el ingreso promedio de enero a junio (un mes con licencia se lleva a 30 días)', k.afIng.join() === '1121077,3,2026,,2,8764,1,27740', k.afIng.join(' / '));
  prueba('F29: remanente 19.000 reajustado por UTM 70.000 → 70.700 = 19.190; sin UTM del mes, avisa', k.f29[0] === 19000 && k.f29[1] === 19190 && !k.f29[2] && k.f29[3] === '2027-03', k.f29.join(' / '));
  prueba('Nota de crédito de proveedor resta en cuentas por pagar y en el IVA crédito', k.nc[0] === -1190 && k.nc[1] === -190 && k.nc[2] === -190, k.nc.join(' / '));
  // criterios de la empresa (S.remE.pol): finiquito, licencias, asignación familiar, feriados adicionales, Previred tipo 01 y DJ 1887
  const po = await p.evaluate(() => {
    const T = window.__t, S = T.S, o = {}, remE0 = JSON.parse(JSON.stringify(S.remE || {}));
    try {
      const l0 = S.liq['2026-11'].L[0], wf = S.trab.find(x => x.id === l0.id), bak = JSON.parse(JSON.stringify(wf));
      Object.assign(wf, { con: 'ind', fi: '2021-03-15', ft: '', base: 1200000, col: 50000, mov: 40000, fins: [] });
      const fc = (causal, pol) => T.finCalc(wf, { ft: '2026-11-30', causal, aviso: true, pol: { ...T.POL_DEF, ...pol } });
      const ex = fc('161', { colmov: 'excluir' }), inc = fc('161', { colmov: 'incluir' }), s161 = fc('161', { colmov: 'solo_161' }), s160 = fc('160', { colmov: 'solo_161' }), vg = fc('161', { vacGrat: 'excluir' });
      o.colmov = [ex.cm, inc.cm, s161.cm, s160.cm, inc.tot > ex.tot, s161.tot === inc.tot, ex.rem === inc.rem - 90000];
      o.vacGrat = [vg.remV === ex.remV - ex.grat, vg.fer < ex.fer, vg.pol.vacGrat];
      // instantánea: el finiquito guardado no cambia si después cambian los criterios
      S.remE = { ...S.remE, pol: { ...T.POL_DEF, colmov: 'excluir' } };
      T.ui.fin = { id: wf.id, ft: '2026-11-30', causal: '161', aviso: true };
      T.ACT.finGuardar(); const g = wf.fins[wf.fins.length - 1], tot0 = g && g.c.tot;
      S.remE = { ...S.remE, pol: { ...T.POL_DEF, colmov: 'incluir' } };
      o.snap = [!!g, g && g.c.pol.colmov, g && g.c.tot === ex.tot, T.finCalc(wf, T.ui.fin).tot > tot0, wf.fins[wf.fins.length - 1].c.tot === tot0];
      Object.keys(wf).forEach(k => delete wf[k]); Object.assign(wf, bak); T.ui.fin = null;
      // criterios inválidos no se guardan; los datos de la empresa no borran los criterios
      S.remE = { ...S.remE, pol: { ...T.POL_DEF } }; T.ui.pol = { ...T.POL_DEF, colmov: 'otro' }; T.ACT.polSave();
      o.polBad = S.remE.pol.colmov === 'excluir';
      T.ui.pol = { ...T.POL_DEF, topeLic: 'proporcional' }; T.ACT.polSave(); o.polOk = T.polE().topeLic === 'proporcional';
      T.ui.remE = { mut: '00', ccaf: '00', suc: '' }; T.ACT.remESave(); o.remESave = T.polE().topeLic === 'proporcional';
      S.remE = { ...S.remE, pol: { colmov: 'raro' } }; o.polDef = T.polE().colmov === T.POL_DEF.colmov;
      // liquidación: gratificación, topes y Ley 21.735 en meses con licencia
      const t = JSON.parse(JSON.stringify(S.liq['2026-11'].t)), tp = pol => ({ ...t, pol: { ...T.POL_DEF, ...pol } });
      const l = { cargas: 0, aft: 'A', dias: 15, base: 2000000, afp: 'habitat', sal: 'fonasa', con: 'ind', gra: true, fi: '2015-03-10' };
      const g1 = T.liqCalc(l, tp({}), '2026-11'), g2 = T.liqCalc(l, tp({ gratLic: 'proporcional' }), '2026-11');
      o.gratLic = [g1.imp - g2.imp, g1.topeG0 - Math.round(g1.topeG0 * 15 / 30)];
      const hi = { ...l, base: 12000000, gra: false }, h1 = T.liqCalc(hi, tp({}), '2026-11'), h2 = T.liqCalc(hi, tp({ topeLic: 'proporcional' }), '2026-11');
      o.topeLic = [h1.tp, h2.tp, h2.bA < h1.bA, Math.abs(h2.bA - h1.bA / 2) <= 1];
      const ll = { ...l, base: 900000, gra: false, dias: 20, rlic: { d: 10, b: 900000, m: '2026-10' } };
      const s1 = T.liqCalc(ll, tp({}), '2026-11'), s2 = T.liqCalc(ll, tp({ lic21735: 'todo' }), '2026-11');
      o.lic21735 = [s2.cta > s1.cta, s2.rp >= s1.rp, s2.ev >= s1.ev, s2.sis === s1.sis];
      // asignación familiar: «sueldo base» ignora el promedio guardado en la línea
      const wa = { aft: 'auto', base: 900000, afIng: { v: 1121077, n: 6, y: 2026 } };
      o.afModo = [T.afTr(tp({}), wa), T.afTr(tp({ afModo: 'base' }), wa), T.afTr(tp({ afModo: 'base' }), { ...wa, aft: 'C' })];
      // feriados adicionales de la empresa
      const h0 = T.habiles('2026-11-16', '2026-11-20'); S.remE = { ...S.remE, ferX: [{ d: '2026-11-16', n: 'Elección' }] };
      o.ferX = [h0, T.habiles('2026-11-16', '2026-11-20')]; S.remE = { ...S.remE, ferX: [] };
      // Previred: dos licencias en el mes → línea 01 adicional solo si la empresa lo elige
      const w1 = S.trab.find(x => x.id === 1), aus0 = w1.aus, ln = S.liq['2026-11'].L.find(x => x.id === 1), ln0 = JSON.parse(JSON.stringify(ln));
      const dos = [{ d: '2026-11-03', h: '2026-11-04' }, { d: '2026-11-17', h: '2026-11-18' }];
      w1.aus = [...(aus0 || []).filter(x => x.t !== 'lic'), ...dos.map(x => ({ t: 'lic', ...x, n: 0, f: '' }))]; ln.lic = dos; ln.psg = []; ln.dias = 26;
      S.remE = { ...S.remE, pol: { ...T.POL_DEF, prev01: 'aviso' } }; const A1 = T.remArch('2026-11');
      S.remE = { ...S.remE, pol: { ...T.POL_DEF, prev01: 'generar' } }; const A2 = T.remArch('2026-11'); w1.aus = aus0; Object.keys(ln).forEach(k => delete ln[k]); Object.assign(ln, ln0);
      const extra = A2.P.filter(x => x.split(';')[13] === '01');
      o.prev01 = [A2.P.length - A1.P.length, extra.length, extra[0] && extra[0].split(';')[14], extra[0] && extra[0].split(';').length, A1.W.some(w => w.p.some(x => /línea adicional/.test(x))), A2.W.some(w => w.p.some(x => /tipo 01/.test(x)))];
      // DJ 1887: sin factores avisa; con factor, actualiza
      const d0 = T.dj1887('2026'); T.TREM.fact1887['2026'] = { '11': 1.02 }; const d1 = T.dj1887('2026'), m1 = d1.W[0] && d1.W[0].M.find(x => x.m === '2026-11');
      delete T.TREM.fact1887['2026'];
      o.dj = [d0.W.length > 0, d0.fOk, d0.falta > 0, m1 && m1.fOk, m1 && m1.tribA === Math.round(m1.trib * 1.02)];
    } finally { S.remE = remE0 }
    return o;
  });
  prueba('Criterio colación y movilización: excluir, incluir y solo con causal 161', po.colmov.join() === 'false,true,true,false,true,true,true', po.colmov.join(' / '));
  prueba('Criterio gratificación en el valor del feriado (art. 71)', po.vacGrat.join() === 'true,true,excluir', po.vacGrat.join(' / '));
  prueba('Finiquito guardado: guarda los criterios y no cambia si después cambian', po.snap.join() === 'true,excluir,true,true,true', po.snap.join(' / '));
  prueba('Criterios: rechaza opciones inválidas, usa la opción por defecto y «Datos de la empresa» no los borra', po.polBad && po.polOk && po.remESave && po.polDef, [po.polBad, po.polOk, po.remESave, po.polDef].join(' / '));
  prueba('Licencia: tope de gratificación proporcional a los días trabajados', po.gratLic[0] === po.gratLic[1] && po.gratLic[0] > 0, po.gratLic.join(' / '));
  prueba('Licencia: tope imponible proporcional (15 días = medio tope)', po.topeLic.join() === '1,0.5,true,true', po.topeLic.join(' / '));
  prueba('Licencia: Ley 21.735 «todo» extiende cuenta individual, rentabilidad y expectativa de vida; el SIS no cambia', po.lic21735.every(Boolean), po.lic21735.join(' / '));
  prueba('Asignación familiar: «sueldo base» ignora el promedio; el tramo fijo en la ficha manda', po.afModo.join() === '2,1,2', po.afModo.join(' / '));
  prueba('Feriado adicional de la empresa resta un día hábil', po.ferX.join() === '5,4', po.ferX.join(' / '));
  prueba('Previred: dos licencias en el mes generan una línea 01 de 105 campos solo si la empresa lo elige', po.prev01.join() === '1,1,3,105,true,true', po.prev01.join(' / '));
  prueba('DJ 1887: sin factores avisa; con factor 1,02 la renta se actualiza', po.dj.join() === 'true,false,true,true,true', po.dj.join(' / '));
  // cuenta en línea: solo los administradores entran a remuneraciones y los sueldos nunca van en el JSON compartido
  const cu = await p.evaluate(() => {
    const T = window.__t, EQ = T.EQ, yo = EQ.yo, o = {}, piloto = v => /solo para administradores/.test(v.b || '');
    localStorage.setItem('ruta-v4-auth', '1');
    try {
      EQ.yo = { rol: 'admin' }; o.adm = !piloto(T.vRemun());
      EQ.yo = { rol: 'ventas' }; o.ven = piloto(T.vRemun()) && piloto(T.vLiq());
      EQ.yo = { rol: 'admin' }; T.ui.sel.liq = '2026-11|0'; const v = T.vLiq(); o.liq = /^Liquidación de /.test(v.t);
    } finally { localStorage.removeItem('ruta-v4-auth'); EQ.yo = yo }
    return o;
  });
  prueba('Cuenta en línea: el administrador entra a Remuneraciones', cu.adm);
  prueba('Cuenta en línea: ventas o bodega ve «solo para administradores»', cu.ven);
  prueba('Cuenta en línea: el administrador abre una liquidación', cu.liq);
  prueba('Casos borde sin errores de JavaScript', !errs.length, errs.join(' | '));
  await ctx.close();
}

/* ---------- archivos: Previred y Libro de Remuneraciones Electrónico de noviembre 2026 (demo) ---------- */
async function archivos(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 1280, true);
  await p.evaluate(() => window.__t.go('remuneraciones'));
  await p.locator('[data-a=remTab][data-v=cot]').click();
  await p.selectOption('select[data-b="rem.mes"]', '2026-11');
  const tot = (await p.locator('#t-cot tr.tot').innerText()).trim().split('\t').pop();
  prueba('Cotizaciones de noviembre: total $946.224', tot === '$946.224', tot);
  prueba('La tarjeta de archivos dice «Cuadra»', /Cuadra.*\$931\.175.*\$15\.049.*\$946\.224/s.test(await p.locator('section.card', { hasText: 'Archivo para Previred' }).innerText()));
  const bajar = async a => { const [d] = await Promise.all([p.waitForEvent('download'), p.click(`[data-a=${a}]`)]); const f = path.join(TMP, a); await d.saveAs(f); return { f, n: d.suggestedFilename() } };
  const pv = await bajar('remPrev'), lr = await bajar('remLre');
  const P = fs.readFileSync(pv.f, 'latin1').split('\r\n').filter(Boolean).map(l => l.split(';')), v = (f, k) => +f[k - 1] || 0;
  const suma = P.reduce((s, f) => s + [28, 29, 70, 71, 80, 81, 90, 94, 95, 98, 101, 102].reduce((a, k) => a + v(f, k), 0) - v(f, 73) - v(f, 91), 0);
  prueba('Previred: 3 líneas de 105 campos', P.length === 3 && P.every(f => f.length === 105));
  prueba('Previred: cotizaciones suman $931.175', suma === 931175, String(suma));
  prueba('Previred: AFP 05/34/08 y salud 07/04/07', P.map(f => f[25] + '/' + f[74]).join() === '05/07,34/04,08/07');
  prueba('Previred: cotización AFP = renta × tasa total (Habitat 11,37 %)', P[0][27] === String(Math.round(1669115 * 0.1137)), P[0][27]);
  const L = fs.readFileSync(lr.f, 'latin1').split('\r\n').filter(Boolean);
  prueba('Libro: encabezado + 3 filas de 147 columnas', L.length === 4 && L.every(l => l.split(';').length === 147));
  prueba('Libro: nombre RUTempresa_aaaamm.csv', lr.n === '76000000-0_202611.csv', lr.n);
  await p.evaluate(() => { window.__t.S.trab[1].fun = '12;34'; window.__t.render() });
  prueba('Un FUN con «;» bloquea la descarga', await p.locator('[data-a=remPrev]').isDisabled());
  prueba('Archivos sin errores de JavaScript', !errs.length, errs.join(' | '));
  await ctx.close();
}

/* ---------- proveedores: documentos recibidos, aceptación y reclamo en el registro del SII (simulado) ---------- */
async function proveedores(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 1280);
  const r = await p.evaluate(async () => {
    const T = window.__t, S = T.S, o = {};
    S.cfg.rut = '76.000.000-0'; S.recv = []; S.sii = S.sii || {}; S.sii.amb = 'cert';
    const doc = (f, x = {}) => `<DTE version="1.0"><Documento ID="F${f}"><Encabezado><IdDoc><TipoDTE>${x.td || 33}</TipoDTE><Folio>${f}</Folio><FchEmis>${x.fe || '2026-12-01'}</FchEmis></IdDoc><Emisor><RUTEmisor>${x.re || '77654321-7'}</RUTEmisor><RznSoc>Proveedor</RznSoc></Emisor><Receptor><RUTRecep>${x.rr || '76000000-0'}</RUTRecep></Receptor><Totales><MntNeto>${x.neto ?? 1000}</MntNeto><TasaIVA>19</TasaIVA><IVA>${x.iva ?? 190}</IVA><MntTotal>${x.mnt ?? 1190}</MntTotal></Totales></Encabezado><Detalle><NroLinDet>1</NroLinDet><NmbItem>P</NmbItem></Detalle></Documento></DTE>`;
    const env = (...d) => `<?xml version="1.0"?><EnvioDTE xmlns="http://www.sii.cl/SiiDte" version="1.0"><SetDTE ID="SetDoc"><Caratula version="1.0"><RutEmisor>77654321-7</RutEmisor><RutReceptor>76000000-0</RutReceptor></Caratula>${d.join('')}</SetDTE></EnvioDTE>`;
    // sin RUT propio no se carga nada
    S.cfg.rut = ''; await T.recSubir(env(doc(1)), 'a.xml'); o.sinRut = S.recv.length; S.cfg.rut = '76.000.000-0';
    // 1: bien; 1 repetido en el mismo archivo; 2: a otro RUT con ceros y sin guion distinto; 3: totales malos; 4: RUT de proveedor malo; 5: guía (sin registro SII)
    await T.recSubir(env(doc(1), doc(1), doc(2, { rr: '11111111-1' }), doc(3, { iva: 100, mnt: 1300 }), doc(4, { re: '77654321-5' }), doc(5, { td: 52 }), doc(6, { rr: '076000000-0' })), 'b.xml');
    const D = f => S.recv[0].docs.find(d => d.f === f);
    o.n = S.recv[0].docs.length; o.e2 = D(2).est; o.e6 = D(6).est; o.obs3 = (D(3).obs || []).join(';'); o.obs4 = (D(4).obs || []).join(';'); o.obs1 = D(1).obs ? 1 : 0;
    o.sinCampos = !('simple' in D(1)) && !('tasa' in D(1));
    // subir de nuevo el mismo archivo no duplica
    await T.recSubir(env(doc(1)), 'c.xml'); o.recvs = S.recv.length;
    // servidor simulado
    const pedidos = []; let resp = { ACD: 0, ERM: 0, RCD: 8 };
    T.setTok({ t: 'TOKEN123', amb: 'cert', exp: Date.now() + 6e5 }); T.setCert({ rut: '11111111-1' }); localStorage.setItem('ruta-v4-auth', '1');
    T.setSii(async x => {
      pedidos.push(x.accion + ':' + (x.accion_doc || '') + ':' + x.folio);
      if (x.accion === 'recepcion') return { fecha: '2026-11-20T10:00:00' };
      if (x.accion === 'reclamo') return { cod: resp[x.accion_doc], glosa: resp[x.accion_doc] === 8 ? 'Pasados 8 dias despues de la recepcion no es posible registrar reclamos o eventos' : 'Accion Completada OK' };
      throw new Error('accion');
    });
    const id = S.recv[0].id, i = f => S.recv[0].docs.findIndex(d => d.f === f), btn = v => ({ dataset: { v } });
    // reclamo fuera de plazo: el SII lo rechaza y el documento sigue por revisar
    await T.ACT_SII.recDec(btn(`${id}|${i(1)}|rech`)); o.r1 = D(1).est;
    // token vencido: el SII lo rechaza, se pide uno nuevo y se reintenta una vez
    let vencido = true; T.DTE.token = () => '<getToken/>'; // firma de la semilla simulada
    T.setSii(async x => {
      pedidos.push(x.accion + ':' + (x.accion_doc || '') + ':' + x.folio);
      if (x.accion === 'semilla') return { semilla: '1' };
      if (x.accion === 'token') return { token: 'NUEVO123' };
      if (x.accion === 'reclamo' && vencido && x.token === 'TOKEN123') { vencido = false; const e = new Error('El SII respondió: Error de Autenticacion: TOKEN invalido.'); e.code = 'reclamo'; e.j = { glosa: 'Error de Autenticacion: TOKEN invalido' }; throw e }
      if (x.accion === 'recepcion') return { fecha: '2026-11-20T10:00:00' };
      if (x.accion === 'reclamo') return { cod: resp[x.accion_doc], glosa: resp[x.accion_doc] === 8 ? 'Pasados 8 dias despues de la recepcion no es posible registrar reclamos o eventos' : 'Accion Completada OK' };
      throw new Error('accion');
    });
    // aceptar: ACD + ERM y queda registrado
    await T.ACT_SII.recDec(btn(`${id}|${i(1)}|acep`)); o.a1 = D(1).est; o.sii1 = JSON.stringify(D(1).sii || {});
    // guía: no pasa por el registro
    await T.ACT_SII.recDec(btn(`${id}|${i(5)}|acep`)); o.a5 = D(5).est; o.sii5 = D(5).sii ? 1 : 0;
    // fecha de recepción en el SII
    S.recv.push({ id: 'R2', f: '2026-12-01', nm: 'x', docs: [{ td: 33, f: 9, re: '77654321-7', rr: '76000000-0', fe: '2026-11-15', est: 'pend', mnt: 1 }] });
    await T.recSubir(env(doc(7)), 'd.xml'); o.frec7 = S.recv[S.recv.length - 1].docs[0].frec || '';
    // sin certificado: se decide igual, queda pendiente el registro
    T.setCert(null); resp = { RCD: 0 };
    await T.ACT_SII.recDec(btn(`${id}|${i(3)}|rech`)); o.r3 = D(3).est; o.sii3 = D(3).sii ? 1 : 0;
    T.setCert({ rut: '11111111-1' });
    await T.ACT_SII.recSii(btn(`${id}|${i(3)}`)); o.sii3b = JSON.stringify(D(3).sii || {});
    o.pedidos = pedidos.join(','); o.log = JSON.stringify(S.log.slice(-6).map(l => l.t));
    // respuesta de recepción a un envío que no es para esta empresa
    o.rutN = [T.rutN('076.000.000-0'), T.rutN('76000000-1')].join('|');
    localStorage.removeItem('ruta-v4-auth'); T.setCert(null);
    return o;
  });
  prueba('Sin RUT de la empresa no se cargan documentos', r.sinRut === 0);
  prueba('El mismo documento repetido en un archivo se carga una vez', r.n === 6, String(r.n));
  prueba('Documento a otro RUT queda como «no es para tu empresa»', r.e2 === 'ajeno');
  prueba('RUT con cero a la izquierda se reconoce como propio', r.e6 === 'pend', r.e6);
  prueba('Totales que no cuadran quedan para revisar', /no da el total/.test(r.obs3) && /19%/.test(r.obs3), r.obs3);
  prueba('RUT de proveedor inválido queda para revisar', /RUT del proveedor/.test(r.obs4), r.obs4);
  prueba('Documento correcto sin observaciones', r.obs1 === 0 && r.sinCampos);
  prueba('Subir de nuevo lo mismo no duplica', r.recvs === 1);
  prueba('Reclamo fuera de plazo: el SII lo rechaza y no cambia', r.r1 === 'pend', r.r1);
  prueba('Token vencido: se pide uno nuevo y se reintenta una vez', /reclamo:ACD:1,semilla::undefined,token::undefined,reclamo:ACD:1,reclamo:ERM:1/.test(r.pedidos), r.pedidos);
  prueba('Aceptar registra ACD y recibo de mercaderías en el SII', r.a1 === 'acep' && /"a":\["ACD","ERM"\]/.test(r.sii1), r.sii1);
  prueba('Guía de despacho no pasa por el registro del SII', r.a5 === 'acep' && r.sii5 === 0);
  prueba('Se guarda la fecha de recepción en el SII', r.frec7 === '2026-11-20', r.frec7 + ' · ' + r.pedidos);
  prueba('Sin certificado se decide y queda pendiente registrarlo', r.r3 === 'rech' && r.sii3 === 0);
  prueba('«Registrar en el SII» completa el reclamo pendiente', /"a":\["RCD"\]/.test(r.sii3b), r.sii3b + ' · ' + r.pedidos);
  prueba('Las decisiones quedan en el historial', /aceptado y registrado en el SII/.test(r.log) && /reclamo registrado en el SII/.test(r.log), r.log);
  prueba('RUT normalizado y con dígito verificador', r.rutN === '76000000-0|76000000-1', r.rutN);
  const js = errs.filter(e => !/Failed to load resource/.test(e));
  prueba('Proveedores sin errores de JavaScript', !js.length, js.join(' | '));
  await ctx.close();
}

/* ---------- folios: con cuenta en línea el timbre lo firma el servidor (aquí, uno simulado) ---------- */
async function folios(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 1280);
  const r = await p.evaluate(async () => {
    const T = window.__t, S = T.S;
    localStorage.setItem('ruta-v4-auth', '1'); // cuenta en línea (la conexión real no se abre en las pruebas)
    const caf = (d, h) => `<CAF version="1.0"><DA><RE>76000000-0</RE><RS>EMPRESA</RS><TD>33</TD><RNG><D>${d}</D><H>${h}</H></RNG><FA>2026-12-01</FA><RSAPK><M>TU9E</M><E>Aw==</E></RSAPK><IDK>100</IDK></DA><FRMA algoritmo="SHA1withRSA">eA==</FRMA></CAF>`;
    S.sii = { on: true, amb: 'cert', caf: [{ td: 33, re: '76000000-0', d: 1, h: 50, caf: caf(1, 50) }] };
    // servidor simulado: el folio 5 ya lo timbró otra persona con otro documento; el 20 no tiene llave en el servidor
    const usados = new Map([[5, 'otro documento']]), pedidos = [], docs = [];
    let guardado = true; T.setSubir(async () => guardado);
    T.setSii(async x => {
      pedidos.push(x.accion + ':' + x.folio);
      const MSG = { sin_caf: 'la llave de esos folios no está guardada en línea.', folio_usado: 'ese folio ya se usó.' };
      const err = (code, j) => { const e = new Error(MSG[code] || code); e.code = code; e.j = j || {}; return e }; // como siiFn
      if (x.accion !== 'timbrar') throw err('accion');
      if (x.folio === 20) throw err('sin_caf');
      docs.push(x.k + ':' + x.n);
      if (x.n === 'T4' && x.folio !== 30) throw err('folio_usado', { propio: 30 });
      const h = usados.get(x.folio);
      if (h && h !== x.dd) { let l = x.folio; while (usados.has(l)) l++; throw err('folio_usado', { libre: l }) }
      usados.set(x.folio, x.dd); return { frmt: 'RklSTUE=' };
    });
    const doc = (f, n, refs) => ({ td: 33, f, k: 'fac', n, fe: '2026-12-02', cli: 'x', rs: 'Cliente', mnt: 1190, est: 'borrador', tsT: '2026-12-02T10:00:00',
      d: { td: 33, folio: f, fecha: '2026-12-02', emisor: { rut: '76000000-0', rs: 'E', giro: 'G', acteco: ['463020'], dir: 'D', cmna: 'C' },
        receptor: { rut: '11111111-1', rs: 'R', giro: 'G', dir: 'D', cmna: 'C' }, items: [{ nom: 'P', qty: 1, prc: 1000 }], refs: refs || [] } });
    const a = doc(5, 'T1'), nc = doc(9, 'T2', [{ tpo: '33', folio: '5', fch: '2026-12-02', cod: 1, razon: 'Anula' }]);
    S.dte = [a, nc];
    await T.dteTimbrar();
    const o = { aF: a.f, aDF: a.d.folio, aEst: a.est, aTed: a.ted || '', ncEst: nc.est, ncRef: nc.d.refs[0].folio, ncF: nc.f, log: JSON.stringify(S.log || []), srv10: usados.get(10) || '', pedidos: pedidos.join(',') };
    // reintento del mismo documento (por ejemplo, se cortó internet antes de guardar): el servidor reconoce el mismo timbre
    a.est = 'borrador'; delete a.ted; await T.dteTimbrar(); o.reF = a.f; o.reEst = a.est;
    const c = doc(20, 'T3'); S.dte.push(c); await T.dteTimbrar(); o.cEst = c.est; o.cErr = c.err || '';
    S.dte.pop();
    // sin poder guardar en línea no se pide el timbre; y si el documento ya tenía un folio, vuelve a ese
    const e4 = doc(22, 'T4'), antes = pedidos.length; S.dte.push(e4); guardado = false; await T.dteTimbrar(); o.sinGuardar = pedidos.length === antes && e4.est === 'borrador' && !e4.err;
    guardado = true; await T.dteTimbrar(); o.propio = e4.f + ' ' + e4.est; o.docs = docs.join(',');
    o.sinLlave = !JSON.stringify(S.sii).includes('RSASK') && !JSON.stringify(S.sii).includes('pem');
    localStorage.removeItem('ruta-v4-auth');
    return o;
  });
  prueba('Folio usado por otra persona: el documento pasa al siguiente libre', r.aF === 10 && r.aDF === 10 && r.aEst === 'timbrado', `folio ${r.aF}, ${r.aEst} · pedidos ${r.pedidos}`);
  prueba('El siguiente libre no choca con folios ya usados en este navegador', r.ncF === 9 && r.ncEst === 'timbrado', `${r.ncF} ${r.ncEst}`);
  prueba('El timbre trae el folio nuevo y la firma del servidor', /<F>10<\/F>/.test(r.aTed) && /<FRMT algoritmo="SHA1withRSA">RklSTUE=<\/FRMT>/.test(r.aTed));
  prueba('El servidor guardó el folio 10 con el DD de este documento', /<F>10<\/F>/.test(r.srv10));
  prueba('La nota de crédito en borrador apunta al folio nuevo', r.ncRef === '10', r.ncRef);
  prueba('El cambio de folio queda en el historial', /pasó a ser N° 10/.test(r.log));
  prueba('Reintentar el mismo documento conserva su folio', r.reF === 10 && r.reEst === 'timbrado', `${r.reF} ${r.reEst}`);
  prueba('Sin la llave en el servidor: queda en borrador y avisa', r.cEst === 'borrador' && /llave/.test(r.cErr), r.cErr);
  prueba('Si el documento aún no se guarda en línea, no se pide el timbre', r.sinGuardar);
  prueba('Un documento que ya tenía folio reservado vuelve a ese folio', r.propio === '30 timbrado', r.propio);
  prueba('Al timbrar se manda qué documento es', /^fac:T1,fac:T1,fac:T2/.test(r.docs), r.docs);
  prueba('La llave del CAF no está en los datos de la empresa', r.sinLlave);
  const js = errs.filter(e => !/Failed to load resource/.test(e));
  prueba('Folios sin errores de JavaScript', !js.length, js.join(' | '));
  await ctx.close();
}

/* ---------- importar: planilla propia, columnas por sinónimo, valores no reconocidos y correcciones en pantalla ---------- */
async function importar(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 1280, true);
  await p.evaluate(() => window.__t.go('importar'));
  const subir = async (nombre, txt) => { await p.setInputFiles('#impIn', { name: nombre, mimeType: 'text/csv', buffer: Buffer.from(txt, 'utf8') }); await p.waitForTimeout(300) };
  const titulo = async () => (await p.locator('h2.ch', { hasText: 'Revisión' }).innerText().catch(() => '')).trim();
  // planilla con título arriba y nombres de columna propios
  await subir('precios.csv', 'Lista de precios diciembre;;;;;;\nDescripción;Código;Formato;Categoría;P. Venta;Precio compra;Cantidad\n' +
    'Fideos corbata 400 g;;caja;Abarrotes;$12.900;9.600;30\nGalletas soda;;bolsa;Snacks;5.900;4.100;12\nJabón líquido 1 L;;bolsa;Limpieza;7.900;;10\nAceite maravilla 1 L;;caja;Abarrotes;24500;19800;5\n');
  const mapa = await p.locator('details[data-impd=map] summary').innerText();
  prueba('Importar: reconoce una planilla propia (otros nombres de columna y título arriba)', /7 campos reconocidos/.test(mapa) && /fila 2/.test(mapa), mapa);
  const t1 = await titulo();
  prueba('Importar: la revisión separa nuevas, con problemas y sin cambios', /1 nueva · 2 con problemas · 1 sin cambios/.test(t1), t1);
  const filas = await p.locator('#t-impbad tbody tr').allInnerTexts();
  prueba('Importar: los números de fila son los de Excel', /Fila 4/.test(filas[0] || '') && /Fila 5/.test(filas[1] || ''), filas.join(' | '));
  // valores no reconocidos: se eligen una vez y se aplican a sus filas
  await p.selectOption('[data-imal="um|BOLSA"]', 'UN'); await p.waitForTimeout(150);
  await p.selectOption('[data-imal="gr|SNACKS"]', 'ABARR'); await p.waitForTimeout(150);
  const t2 = await titulo();
  prueba('Importar: elegir la unidad y el grupo no reconocidos arregla todas sus filas', /2 nuevas · 1 con problemas/.test(t2), t2);
  // corrección en la misma pantalla
  const fx = p.locator('[data-imfix="5|costo"]');
  await fx.fill('5.500'); await fx.press('Enter'); await p.waitForTimeout(200);
  const t3 = await titulo(), bot = (await p.locator('[data-a=impGo]').innerText()).trim();
  prueba('Importar: corregir el costo en pantalla deja la fila lista', /3 nuevas/.test(t3) && !/problemas/.test(t3) && bot === 'Importar 3 filas', t3 + ' · ' + bot);
  await p.locator('[data-a=impGo]').click(); await p.waitForTimeout(300);
  const r = await p.evaluate(() => {
    const S = window.__t.S, m = n => S.mats.find(x => x.d === n) || {}, a = Object.keys(S.st[m('Fideos corbata 400 g').m] || {})[0];
    const fm = m('Fideos corbata 400 g').m, doc = S.docs.slice().reverse().find(d => /Carga inicial desde Excel/.test(JSON.stringify(d)));
    return { mov: !!doc && JSON.stringify(doc).includes('"561"') && JSON.stringify(doc).includes('"' + fm + '"'), f: m('Fideos corbata 400 g'), g: m('Galletas soda'), j: m('Jabón líquido 1 L'), st: (S.st[m('Fideos corbata 400 g').m] || {})[a], aceites: S.mats.filter(x => x.d === 'Aceite maravilla 1 L').length };
  });
  prueba('Importar: guarda lo corregido (unidad, grupo, costo y precio con formato chileno)', r.f.pr === 12900 && r.f.cost === 9600 && r.g.um === 'UN' && r.g.gr === 'ABARR' && r.j.cost === 5500 && r.aceites === 1, JSON.stringify([r.f.pr, r.f.cost, r.g.um, r.g.gr, r.j.cost, r.aceites]));
  prueba('Importar: el stock inicial entra por movimiento', r.st === 30 && r.mov, r.st + ' · movimiento: ' + r.mov);
  // .xlsx real (hecho con Excel/openpyxl): título, fila vacía y encabezados en la fila 3
  const XLSX = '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';
  await p.setInputFiles('#impIn', { name: 'inventario.xlsx', mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', buffer: Buffer.from(XLSX, 'base64') }); await p.waitForTimeout(400);
  const mx = await p.locator('details[data-impd=map] summary').innerText().catch(() => ''), ox = await p.locator('#t-impok').innerText().catch(() => '');
  prueba('Importar: un .xlsx con filas vacías arriba conserva los números de fila de Excel', /fila 3/.test(mx) && /Fila 4/.test(ox) && /Fila 5/.test(ox) && /2 nuevas/.test(await titulo()), mx + ' · ' + ox.replace(/\n/g, ' '));
  // producto que ya existe: se actualiza el precio; el stock solo si se marca la casilla, y con confirmación
  const ant = await p.evaluate(() => { const S = window.__t.S, x = S.mats.find(m => m.d === 'Aceite maravilla 1 L'), a = Object.keys(S.st[x.m])[0]; return { m: x.m, pr: x.pr, cost: x.cost, st: S.st[x.m][a], a, docs: S.docs.length } });
  const meta = Math.max(0, ant.st - 3);
  await subir('precios-nuevos.csv', `Nombre;Precio venta neto;Costo;Stock inicial\nAceite maravilla 1 L;25.900;;${meta}\n`);
  const u1 = await titulo(), cu1 = await p.locator('#t-impupd').innerText().catch(() => '');
  prueba('Importar: un producto que ya existe aparece para actualizar con lo que cambia', /1 para actualizar/.test(u1) && /Precio: \$24\.500 → \$25\.900/.test(cu1) && !/Stock/.test(cu1) && !/Costo/.test(cu1), u1 + ' · ' + cu1.replace(/\n/g, ' '));
  await p.locator('[data-imstk]').check(); await p.waitForTimeout(200);
  const cu2 = await p.locator('#t-impupd').innerText().catch(() => '');
  prueba('Importar: con la casilla, también propone ajustar el stock', /Stock en .*→/.test(cu2), cu2.replace(/\n/g, ' '));
  await p.locator('[data-a=impGo]').click(); await p.waitForTimeout(200);
  const dlg = await p.locator('#cfm').innerText().catch(() => '');
  prueba('Importar: actualizar pide confirmación con el resumen', /Actualizar 1 producto que ya está en Ruta/.test(dlg) && /precio en 1/.test(dlg) && /stock en 1/.test(dlg), dlg.replace(/\n/g, ' | '));
  await p.locator('[data-a=cfmOk]').click(); await p.waitForTimeout(300);
  const des = await p.evaluate(a0 => { const S = window.__t.S, x = S.mats.find(m => m.d === 'Aceite maravilla 1 L'), d = S.docs[S.docs.length - 1];
    return { pr: x.pr, cost: x.cost, st: S.st[x.m][a0.a], n: S.mats.filter(m => m.d === 'Aceite maravilla 1 L').length, doc: JSON.stringify(d), log: S.log.some(l => /Productos actualizados desde Excel.*Aceite maravilla 1 L: precio \$24\.500 → \$25\.900/.test(l.t)) } }, ant);
  prueba('Importar: actualiza el precio sin tocar el costo ni duplicar el producto', des.pr === 25900 && des.cost === ant.cost && des.n === 1, JSON.stringify([des.pr, des.cost, des.n]));
  prueba('Importar: el ajuste de stock queda como movimiento y el cambio de precio en el historial', des.st === meta && (meta === ant.st || (/"702"/.test(des.doc) && /Ajuste desde Excel/.test(des.doc))) && des.log, des.st + ' · ' + des.doc.slice(0, 120) + ' · log ' + des.log);
  // mora: 10 días de gracia después del vencimiento del pago (fecha fija del reloj de prueba: 2026-12-02)
  const mora = await p.evaluate(() => {
    const T = window.__t, d = x => new Date(Date.parse('2026-12-02T12:00:00') + x * 864e5).toISOString(), o = {};
    localStorage.setItem('ruta-v4-auth', '1'); T.setNemp('E1'); const prev = T.EQ.empresas;
    const caso = (pa, pr) => { T.EQ.empresas = [{ id: 'E1', nombre: 'X', rol: 'admin', plan: 'pro', prueba_hasta: pr, pagado_hasta: pa }]; const s = T.SUS(); return [s.pago, s.gracia, s.activa, s.diasGracia].join(',') };
    o.pagado = caso(d(5), d(-30)); o.gracia = caso(d(-3), d(-30)); o.fin = caso(d(-11), d(-30)); o.prueba = caso(null, d(-1));
    T.EQ.empresas = [{ id: 'E1', nombre: 'X', rol: 'admin', plan: 'pro', prueba_hasta: d(-30), pagado_hasta: d(-3) }]; T.render();
    o.aviso = (document.querySelector('#main .alert.warn') || {}).textContent || '';
    T.EQ.empresas = prev; localStorage.removeItem('ruta-v4-auth'); T.setNemp(''); T.render(); return o;
  });
  prueba('Mora: pago vigente, en gracia (10 días), vencido y prueba terminada', mora.pagado === 'true,false,true,0' && mora.gracia === 'false,true,true,7' && mora.fin === 'false,false,false,0' && mora.prueba === 'false,false,false,0', JSON.stringify(mora));
  prueba('Mora: en gracia se avisa hasta cuándo se puede guardar', /venció el .*hasta el .*quedan 7 días/.test(mora.aviso), mora.aviso);
  // falta una obligatoria: se elige la columna en vez de rechazar el archivo
  await subir('lista.csv', 'Producto;Valor;Costo\nTallarines 5 kg;15.000;11.000\n');
  const al = await p.locator('.alert').first().innerText().catch(() => '');
  prueba('Importar: si falta una columna obligatoria, pide elegirla', /Precio venta neto/.test(al), al);
  await p.selectOption('[data-immap=precio]', '1'); await p.waitForTimeout(150);
  prueba('Importar: al elegir la columna, la fila queda lista', /1 nueva/.test(await titulo()), await titulo());
  // el mismo archivo sirve al cambiar de tipo
  await subir('clientes.csv', 'Razón social;RUT;Comuna;Teléfono\nAlmacén Don Pato;76.123.456-0;Maipú;9 1234 5678\nKiosco Sin RUT;;Pudahuel;\n');
  await p.locator('[data-a=impTipo][data-v=clientes]').click(); await p.waitForTimeout(200);
  const t4 = await titulo();
  prueba('Importar: cambiar a Clientes vuelve a leer el mismo archivo', /1 nueva · 1 con problemas/.test(t4), t4);
  const [dl] = await Promise.all([p.waitForEvent('download'), p.locator('[data-a=impProb]').click()]);
  const csv = fs.readFileSync(await dl.path(), 'utf8');
  prueba('Importar: descarga las filas con problemas y su motivo', /Problema/.test(csv.split('\n')[0]) && /Kiosco Sin RUT.*Falta el RUT/.test(csv) && !/Don Pato/.test(csv), csv.slice(0, 160));
  const js = errs.filter(e => !/Failed to load resource|ERR_TUNNEL|supabase/i.test(e));
  prueba('Importar sin errores de JavaScript', !js.length, js.join(' | '));
  await ctx.close();
}

/* ---------- campos numéricos: la rueda del mouse no cambia lo anotado ---------- */
async function numeros(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 1280);
  // con el cursor sobre el campo enfocado, girar la rueda no debe sumar ni restar: debe mover la página
  const rueda = async (sel, txt) => {
    await p.locator(sel).click(); await p.keyboard.type(txt);
    const r = await p.locator(sel).boundingBox(), y0 = await p.evaluate(() => scrollY);
    await p.mouse.move(r.x + r.width / 2, r.y + r.height / 2);
    for (let i = 0; i < 2; i++) { await p.mouse.wheel(0, 120); await p.waitForTimeout(80) } await p.waitForTimeout(250);
    return { v: await p.locator(sel).inputValue(), mueve: (await p.evaluate(() => scrollY)) !== y0 };
  };
  await p.evaluate(() => window.__t.go('inventario')); await p.waitForTimeout(60);
  const inv = await rueda('#f-inv-c-100003', '20');
  const dato = await p.evaluate(() => { const t = [...document.querySelectorAll('main tr')].find(x => /Harina sin polvos/.test(x.innerText)); return t ? t.innerText.replace(/\s+/g, ' ') : '' });
  prueba('Contar inventario: la rueda del mouse no cambia el número anotado y la página se mueve', inv.v === '20' && inv.mueve && /\s-2$/.test(dato), JSON.stringify(inv) + ' · ' + dato);
  await p.evaluate(() => window.__t.go('nuevo-pedido')); await p.waitForTimeout(60);
  await p.locator('#f-np-rows-0-q').fill('');
  const ped = await rueda('#f-np-rows-0-q', '7');
  prueba('Nuevo pedido: la rueda del mouse no cambia la cantidad', ped.v === '7', JSON.stringify(ped));
  prueba('Campos numéricos sin errores de JavaScript', !errs.filter(e => !/Failed to load resource|ERR_TUNNEL|supabase/i.test(e)).length, errs.join(' | '));
  await ctx.close();
}

/* ---------- errores críticos corregidos en diciembre de 2026 (con datos de ejemplo) ---------- */
/* ---------- listas de precios por cliente ---------- */
async function precios(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 390, false, true);
  const S = f => p.evaluate(f), txt = () => p.evaluate(() => document.querySelector('main').innerText);
  const ir = async (r, sel) => { await p.evaluate(([r, sel]) => window.__t.go(r, sel), [r, sel]); await p.waitForTimeout(60); return txt() };
  const pedido = async (cli, m) => { await p.evaluate(([cli, m]) => { window.__t.ui.np = { ...window.__t.ui.np, cli, a: '0001', fe: '2026-12-05', ref: '', rows: [{ m, q: 1 }] } }, [cli, m]); return ir('nuevo-pedido') };
  // el reloj está fijo: el aviso de cambio evita que la app tome el siguiente clic como doble toque
  const guarda = async (cli, m) => { await pedido(cli, m); await p.evaluate(() => document.dispatchEvent(new Event('change'))).catch(() => 0); await p.locator('[data-a=npSave]').click(); return S(() => window.__t.S.va[window.__t.S.va.length - 1].pos[0].pr) };
  // crear con porcentaje, desde la pantalla
  await p.evaluate(() => window.__t.go('precios')); await p.fill('[data-b="nlp.n"]', 'Restaurantes'); await p.fill('[data-b="nlp.pct"]', '10'); await p.locator('[data-a=lisAdd]').click();
  const l2 = await S(() => { const T = window.__t; return { r: location.hash, l: T.S.cfg.listas.L2, n: T.S.mats.length } });
  prueba('Listas de precios: crear una con 10 % menos llena todos los productos', l2.l && l2.l.n === 'Restaurantes' && Object.keys(l2.l.p).length === l2.n && l2.l.p['100001'] === 22050, JSON.stringify(l2.l));
  // asignar cliente (El Fogón tiene además 3 % de descuento) y cambiar un precio a mano
  await p.selectOption('[data-b="lp.cli"]', '1000103'); await p.locator('[data-a=lisCliAdd]').click();
  await p.fill('[data-x="cfg.listas.L2.p.100001"]', '20000'); await p.locator('[data-x="cfg.listas.L2.p.100001"]').blur();
  await p.fill('[data-x="cfg.listas.L2.p.100004"]', ''); await p.locator('[data-x="cfg.listas.L2.p.100004"]').blur();
  const t1 = await pedido('1000103', '100001'), pr1 = await guarda('1000103', '100001');
  prueba('El pedido usa el precio de la lista, sin sumar el descuento', pr1 === 20000 && /lista Restaurantes, normal \$24\.500/.test(t1), pr1 + ' ' + (t1.match(/.{0,20}IVA por.{0,60}/) || ''));
  prueba('Un producto sin precio en la lista usa el normal menos el descuento', await guarda('1000103', '100004') === Math.round(12900 * .97));
  prueba('Un cliente sin lista sigue igual', await guarda('1000100', '100001') === 24500 && await guarda('1000102', '100001') === 23275);
  await p.evaluate(() => { window.__t.ui.nc = null }); await ir('nueva-cotizacion'); await p.selectOption('[data-b="nc.cli"]', '1000103');
  const cot = await p.evaluate(() => { const T = window.__t; return { pr: T.ui.nc.rows[0].pr, m: T.ui.nc.rows[0].m, t: document.querySelector('main').innerText } });
  prueba('La cotización parte con el precio de la lista', cot.m === '100001' && cot.pr === 20000 && /Lista Restaurantes: \$20\.000/.test(cot.t), JSON.stringify(cot.pr));
  await p.evaluate(() => { window.__t.ui.portal.cli = '1000103' }); const por = await ir('portal');
  prueba('El portal muestra al cliente su precio', /20\.000/.test(por));
  await ir('clientes'); await p.locator('#t-cl [data-go=lista-precios]', { hasText: 'Restaurantes' }).click(); await p.waitForTimeout(60);
  prueba('Clientes muestra la lista de cada uno y lleva a ella', /^Restaurantes/m.test(await txt()));
  // precio bajo el costo, y nombre con caracteres de HTML
  await p.evaluate(() => { const T = window.__t; T.S.cfg.listas.L2.p['100001'] = 100; T.S.cfg.listas.L2.n = '<img src=x onerror=window.__xss=1>' });
  const bajo = await ir('lista-precios', { lis: 'L2' }); for (const r of ['precios', 'clientes', 'nueva-cotizacion']) await ir(r); await pedido('1000103', '100001'); await p.waitForTimeout(80);
  prueba('Avisa si el precio queda bajo el costo', /precio menor que su costo/.test(bajo)); prueba('El nombre de la lista se muestra como texto', !(await S(() => window.__xss)));
  // guardar los datos de la empresa no borra las listas
  await p.evaluate(() => { window.__t.ui.cfg = null }); await ir('empresa'); await p.locator('[data-a=cfgSave]').first().click();
  prueba('Guardar los datos de la empresa conserva las listas', await S(() => Object.keys(window.__t.S.cfg.listas).join() === 'L1,L2'));
  // un vendedor las ve y no las cambia; bodega no las ve
  const como = async r => { await p.evaluate(r => { const s = document.querySelector('[data-g=who]'); s.value = window.__t.S.users.find(u => u.r === r).u; s.dispatchEvent(new Event('change', { bubbles: true })) }, r); await p.waitForTimeout(60) };
  await como('ventas'); await ir('lista-precios', { lis: 'L2' });
  const rol = await p.evaluate(() => { const T = window.__t, m = document.querySelector('main'), a = { rol: T.ROLE && T.ROLE(), campos: m.querySelectorAll('[data-x],[data-a=lisDel],[data-a=lisFill],[data-a=lisCliAdd],[data-a=lisCliDel]').length, ve: /En esta lista/i.test(m.innerText) }; T.ACT.lisDel({ dataset: { v: 'L2' } }); a.sigue = !!T.S.cfg.listas.L2; return a });
  await como('bodega'); rol.bodega = /En esta lista/i.test(await ir('lista-precios', { lis: 'L2' })); await como('admin');
  prueba('Un vendedor ve la lista y no la puede cambiar; bodega no la ve', rol.ve && !rol.campos && rol.sigue && !rol.bodega, JSON.stringify(rol));
  // eliminar pide confirmar y devuelve a los clientes al precio normal
  await ir('lista-precios', { lis: 'L2' }); await p.locator('[data-a=lisDel]').click(); const antes = await S(() => !!window.__t.S.cfg.listas.L2); await p.locator('[data-a=cfmOk]').click();
  prueba('Eliminar la lista pide confirmar y el cliente vuelve a su precio de antes', antes && await S(() => !window.__t.S.cfg.listas.L2 && !('lp' in window.__t.S.cli['1000103'])) && await guarda('1000103', '100001') === Math.round(24500 * .97));
  // plan Básico: no aplica
  await ir('planes'); await p.locator('[data-a=setPlan]', { hasText: 'Básico' }).click();
  prueba('En el plan Básico la pantalla ofrece el plan Pro y se cobra el precio normal', /función es del plan Pro/.test(await ir('precios')) && await guarda('1000101', '100001') === 24500);
  prueba('Listas de precios sin errores de JavaScript', !errs.length, errs.join(' | ')); await ctx.close();
}

/* ---------- metas de venta por vendedor ---------- */
async function metas(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 390, false, true);
  const S = (f, a) => p.evaluate(f, a), txt = () => p.evaluate(() => document.querySelector('main').innerText);
  const ir = async r => { await p.evaluate(r => window.__t.go(r), r); await p.waitForTimeout(60); return txt() };
  const pesos = n => '$' + Math.round(n).toLocaleString('es-CL'), fila = n => p.locator('#t-mt tbody tr', { hasText: n }).innerText();
  // lo vendido en noviembre, calculado aparte desde los despachos y los precios de cada pedido
  const esperado = await S(() => { const S = window.__t.S, o = {}; for (const e of S.en) if (e.sm && e.f.slice(0, 7) === '2026-11') { const v = S.va.find(x => x.n === e.va); for (const q of e.pos) { const k = S.cli[v.cli].ven || '-'; o[k] = (o[k] || 0) + q.q * v.pos.find(x => x.p === q.vp).pr } } return o });
  await ir('metas'); await p.selectOption('[data-b="mt.mes"]', '2026-11'); await p.waitForTimeout(60);
  const c = await fila('Camila Rojas'), m = await fila('Matías Soto');
  prueba('Metas: lo vendido por cada vendedor en un mes calza con sus despachos', esperado.V1 > 0 && esperado.V2 > 0 && c.includes(pesos(esperado.V1)) && m.includes(pesos(esperado.V2)), JSON.stringify(esperado) + ' ' + c.replace(/\s+/g, ' '));
  prueba('Metas: la comisión del mes sale de lo vendido', c.includes(pesos(esperado.V1 * .02)) && m.includes(pesos(esperado.V2 * .015)));
  prueba('Metas: un mes cerrado no se puede cambiar', await p.locator('#t-mt [data-x]').count() === 0 && /Cumplida|No cumplida/.test(c));
  // una devolución descuenta
  await S(() => { const S = window.__t.S, v = S.va.find(x => S.cli[x.cli].ven === 'V1' && x.pos[0].ent > 0); S.docs.push({ n: 'DEV1', f: '2026-11-30', h: '10:00', u: 'X', txt: '', pos: [{ i: 1, bw: '651', m: v.pos[0].m, a: '0001', q: 1, va: v.n }] }); window.__dev = v.pos[0].pr; window.__t.render() });
  prueba('Metas: una devolución se descuenta', (await fila('Camila Rojas')).includes(pesos(esperado.V1 - await S(() => window.__dev))));
  // cambiar la meta de diciembre no toca la de noviembre
  await p.selectOption('[data-b="mt.mes"]', '2026-12'); await p.waitForTimeout(60); const caja = p.locator('#t-mt [data-x="ven.0.mt.2026-12"]'); await caja.fill('5500000'); await caja.blur(); await p.waitForTimeout(60);
  const dic = await txt(); await p.selectOption('[data-b="mt.mes"]', '2026-11'); await p.waitForTimeout(60);
  prueba('Metas: cambiar la de este mes no altera los meses pasados', /de \$8,5 M en diciembre/.test(dic) && (await fila('Camila Rojas')).includes('$4.000.000'), dic.slice(0, 260).replace(/\s+/g, ' '));
  // la meta sigue vigente el mes siguiente
  prueba('Metas: la portada muestra el avance del equipo', /Meta de diciembre/.test(await ir('inicio')));
  // cumplida, atrasada y vendedor sin metas de una versión anterior
  await S(() => { const T = window.__t, S = T.S; T.ui.mt = { mes: '2026-12' }; S.ven.push({ id: 'V3', n: '<img src=x onerror=window.__xss=1>', com: 0 }); const c = Object.keys(S.cli).find(k => S.cli[k].ven === 'V1'); S.docs.push({ n: 'VTA1', f: '2026-12-02', h: '10:00', u: 'X', txt: '', pos: [{ i: 1, bw: '601', m: '100001', a: '0001', q: 1000, va: S.va.find(v => v.cli === c).n }] }) });
  await ir('metas'); const nueva = p.locator('#t-mt [data-x="ven.2.mt.2026-12"]'); await nueva.fill('1000000'); await nueva.blur(); await p.waitForTimeout(60);
  prueba('Metas: marca la cumplida, la que va bien y la atrasada', /Cumplida/.test(await fila('Camila Rojas')) && /Va bien/.test(await fila('Matías Soto')) && /Atrasada/.test(await fila('<img src=x')), (await txt()).slice(0, 500).replace(/\s+/g, ' '));
  prueba('Metas: un vendedor sin metas guardadas recibe la primera', await S(() => window.__t.S.ven[2].mt['2026-12'] === 1000000)); prueba('Metas: avisa si un vendedor no tiene clientes', /no tiene clientes asignados/.test(await txt()));
  // permisos: el servidor rechaza a quien no es administrador si la sección «ven» cambia, así que verla no debe modificarla
  const como = async r => { await S(r => { const s = document.querySelector('[data-g=who]'); s.value = window.__t.S.users.find(u => u.r === r).u; s.dispatchEvent(new Event('change', { bubbles: true })) }, r); await p.waitForTimeout(60) }, foto = () => S(() => JSON.stringify(window.__t.S.ven));
  await como('ventas'); const a0 = await foto(); const v = await ir('metas');
  prueba('Metas: un vendedor las ve y no las puede cambiar', /Camila Rojas/.test(v) && await p.locator('main [data-x],main [data-a=venAdd]').count() === 0 && a0 === await foto());
  await como('bodega'); const inB = await ir('inicio'), boB = await ir('metas'); prueba('Metas: bodega no las ve', !/Meta de/.test(inB) && !/Camila Rojas/.test(boB)); await como('admin');
  prueba('Metas: el nombre del vendedor se muestra como texto', !(await S(() => window.__xss)));
  // sin metas no hay tarjeta en la portada; sin vendedores se ofrece agregar uno
  await S(() => { for (const v of window.__t.S.ven) delete v.mt }); const sinM = await ir('inicio'), pide = await ir('metas'); await S(() => { window.__t.S.ven = []; });
  prueba('Metas: sin metas la portada no cambia y la pantalla las pide', !/Meta de/.test(sinM) && /Escribe la meta/.test(pide));
  await ir('metas'); await p.fill('[data-b="vnn.n"]', 'Ana Torres'); await p.locator('[data-a=venAdd]').click(); await p.waitForTimeout(60);
  prueba('Metas: se puede agregar el primer vendedor ahí mismo', await S(() => window.__t.S.ven.length === 1) && /Ana Torres/.test(await txt()));
  await ir('planes'); await p.locator('[data-a=setPlan]', { hasText: 'Básico' }).click(); prueba('Metas: en el plan Básico ofrece el plan Pro', /función es del plan Pro/.test(await ir('metas')));
  prueba('Metas sin errores de JavaScript', !errs.length, errs.join(' | ')); await ctx.close();
}

/* ---------- mirar una pantalla no cambia lo que el servidor protege ---------- */
async function permisos(b, base) {
  // las mismas secciones que revisa guardar_datos: si una cambia, a esa persona se le rechaza el guardado
  const COMUN = ['cfg', 'emp', 'prov', 'alm', 'bank', 'integ', 'ven', 'sii', 'asi', 'fp', 'af', 'pres', 'cierre', 'cierreH', 'cc', 'ctas', 'bh', 'remE', 'recv'], MAS = { bodega: ['cli', 'cot', 'fac'], ventas: ['pc'] };
  const { p, ctx, errs } = await abrir(b, base, 1280);
  await p.evaluate(() => { const s = document.querySelector('[data-g=plan]'); s.value = 'corporativo'; s.dispatchEvent(new Event('change', { bubbles: true })) }); await p.waitForTimeout(80);
  for (const rol of ['bodega', 'ventas']) for (const falta of [false, true]) {
    const r = await p.evaluate(async ({ rol, falta, claves }) => {
      const T = window.__t, espera = ms => new Promise(ok => setTimeout(ok, ms)), que = x => { const s = document.querySelector('[data-g=who]'); s.value = T.S.users.find(u => u.r === x).u; s.dispatchEvent(new Event('change', { bubbles: true })) };
      que(rol); await espera(60);
      // con las secciones que nacen al usarlas, y sin ellas
      if (falta) { delete T.S.pres; delete T.S.sii; delete T.S.recv; delete T.S.remE } else T.S.pres = { '2026-01': { '5201|ADM': 1000 } };
      const foto = () => claves.map(k => JSON.stringify(T.S[k])), mal = [], vistas = new Set(); let a = foto();
      const abierta = () => !/no tiene acceso a esta pantalla/.test(document.querySelector('#main').innerText);
      const mira = async n => { await espera(20); if (abierta()) vistas.add(document.querySelector('#main h1')?.textContent); const c = foto(); c.forEach((x, i) => { if (x !== a[i]) mal.push(n + ':' + claves[i]) }); a = c };
      for (const x in T.R) { T.go(x); await mira(x) }
      // la contabilidad es solo del administrador: ninguna de sus pestañas se abre
      let conta = 0; for (const tab of ['panel', 'resultados', 'balance', 'diario', 'mayor', 'plan', 'asiento', 'cierre', 'pres', 'af']) { T.ui.cnt = { ...(T.ui.cnt || {}), tab }; T.go('contabilidad'); await mira('contabilidad:' + tab); if (abierta()) conta++ }
      que('admin'); await espera(60); T.go('contabilidad'); await espera(40); return { mal, conta, adm: abierta() && /Balance/.test(document.querySelector('#main').innerText), vistas: vistas.size };
    }, { rol, falta, claves: [...COMUN, ...MAS[rol]] });
    prueba(`Permisos: ${rol} recorre todas las pantallas sin cambiar nada de lo que no puede guardar${falta ? ' (empresa nueva)' : ''}`, !r.mal.length && !r.conta && r.adm && r.vistas > 10, `${r.vistas} pantallas · ${r.mal.join(', ')} · contabilidad ${r.conta} · administrador ${r.adm}`);
  }
  prueba('Permisos sin errores de JavaScript', !errs.length, errs.join(' | ')); await ctx.close();
}

async function criticas(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 1280);
  // 1. confirmar un despacho no le quita lo reservado a otro pedido
  const des = await p.evaluate(() => {
    const T = window.__t, S = T.S, foto = JSON.stringify(S), e = S.en.find(x => !x.sm), v = S.va.find(x => x.n === e.va), q = e.pos[0], m = q.m, a = e.a;
    // otro pedido, con todo lo que queda libre reservado: el stock justo alcanza para los dos
    S.va = [v]; S.en = [e]; e.pos = [q]; q.q = 10; const lin = v.pos.find(x => x.p === q.vp); lin.q = 10; lin.conf = 10; lin.ent = 0; v.pos = [lin];
    const otro = JSON.parse(JSON.stringify(v)); otro.n = '99901'; otro.pos[0].q = otro.pos[0].conf = 20; S.va.push(otro);
    S.st[m][a] = 30; if (S.lot[m]) S.lot[m][a] = [{ l: 'L1', v: '2027-12-31', q: 30 }];
    T.ui.sel.en = e.n; T.ui.pick = {}; T.ui.pickS = {}; T.go('despachos'); T.ACT.pgi();
    const o = { sm: e.sm, st: S.st[m][a], otro: S.va.find(x => x.n === '99901').pos[0].conf };
    T.S = JSON.parse(foto); T.prep(); T.ui.pick = {}; return o;
  });
  prueba('Confirmar un despacho rebaja el stock y no toca lo reservado para otro pedido', des.sm && des.sm !== '…' && des.st === 20 && des.otro === 20, JSON.stringify(des));

  // 3. ningún texto de los datos se interpreta como código, en ninguna pantalla
  const xss = await p.evaluate(async () => {
    const T = window.__t, foto = JSON.stringify(T.S), P = `"'><i data-roto></i>`, S = T.S, mal = [];
    for (const x of S.mats) { x.d += P; x.gr += P; x.ean += P; x.prov += P }
    for (const k in S.alm) S.alm[k] += P;
    for (const k of ['pc', 'fac', 'en', 'docs', 'fp']) for (const x of S[k] || []) x.n += P;
    for (const x of S.en) if (x.sm) x.sm += P; for (const x of S.va) x.or = 'Web' + P; for (const x of S.log) { x.h += P; x.u += P; x.t += P }
    for (const k in S.cli) S.cli[k].n += P; for (const x of S.bank) x.id += P; for (const x of S.users.slice(1)) x.u += P;
    S.cfg.logo = 'data:' + P;
    for (const x of S.trab || []) { x.n += P; x.cargo = (x.cargo || '') + P }
    for (const m in (S.liq || {})) for (const l of S.liq[m].L) l.n += P;
    S.ctas = [['9' + P, 'Cuenta' + P, 'A']];
    (S.asi = S.asi || []).push({ n: 'M9' + P, f: T.hoy(), gl: 'glosa' + P, L: [{ c: '9' + P, d: 100 }, { c: '9' + P, h: 100 }] });
    T.prep();
    const vistas = new Set(); for (const r in T.R) { T.go(r); await new Promise(ok => setTimeout(ok, 40)); vistas.add(document.querySelector('#main h1')?.textContent); if (document.querySelector('[data-roto]')) mal.push(r) }
    for (const tab of ['panel', 'resultados', 'balance', 'diario', 'mayor', 'plan', 'asiento']) { T.ui.cnt = T.ui.cnt || {}; T.ui.cnt.tab = tab; T.go('contabilidad'); await new Promise(ok => setTimeout(ok, 30)); if (document.querySelector('[data-roto]')) mal.push('contabilidad:' + tab) }
    for (const m in (S.liq || {})) { for (let i = 0; i < S.liq[m].L.length; i++) { T.ui.sel.liq = m + '|' + i; T.go('liquidacion'); await new Promise(ok => setTimeout(ok, 30)); vistas.add(document.querySelector('#main h1')?.textContent); if (document.querySelector('[data-roto]')) mal.push('liquidacion'); } break }
    const csp = await new Promise(ok => { window.__x = 0; const d = document.createElement('div'); d.innerHTML = '<img src=x onerror="window.__x=1">'; document.body.append(d); setTimeout(() => { d.remove(); ok(window.__x) }, 400) });
    T.S = JSON.parse(foto); T.prep(); T.go('inicio'); return { mal, csp, vistas: vistas.size };
  });
  prueba('Los textos de productos, bodegas, documentos y clientes se muestran como texto en todas las pantallas', !xss.mal.length && xss.vistas > 30, `${xss.vistas} pantallas · ${xss.mal.join(', ')}`);
  prueba('El navegador no ejecuta código puesto en atributos', xss.csp === 0);

  // 9. tasas, finiquito y contabilidad de proveedores
  const cal = await p.evaluate(() => {
    const T = window.__t, S = T.S, o = {}, w = { fi: '2020-01-01', con: 'ind', base: 600000, gra: false, aus: [] }, f = (fi, ft) => T.finCalc({ ...w, fi }, { ft, causal: '161', aviso: true });
    o.ias = [['2025-01-01', '2025-12-31'], ['2025-01-01', '2025-12-30'], ['2023-01-01', '2025-06-30'], ['2023-01-01', '2025-07-01'], ['2020-01-01', '2021-12-31']].map(([a, z]) => f(a, z).ias);
    const nf = S.fp.length, bal = () => { const t = {}; for (const e of T.asientos()) for (const l of e.L || e.l || e.lines || []) { t[l.c] = (t[l.c] || 0) + (l.d || 0) - (l.h || 0) } return t }, a = bal();
    S.fp.push({ n: 9001, td: 33, folio: 1, rs: 'Bebidas', f: '2026-11-10', neto: 100000, exe: 0, iva: 19000, m: 129000 }, { n: 9002, td: 61, folio: 2, rs: 'Bebidas', f: '2026-11-11', neto: -10000, exe: 0, iva: -1900, m: -11900 });
    const z = bal(), E = T.asientos(); o.dif = ['1103', '1105', '2101'].map(c => Math.round((z[c] || 0) - (a[c] || 0))); o.cuadra = Math.round(Object.values(z).reduce((x, y) => x + y, 0) - Object.values(a).reduce((x, y) => x + y, 0));
    o.neg = E.some(e => (e.L || e.l || e.lines || []).some(l => l.d < 0 || l.h < 0)); o.claves = Object.keys(E[0]).join(); S.fp.length = nf; return o;
  });
  prueba('Finiquito: el último día cuenta (1 ene a 31 dic es un año) y la fracción solo suma si pasa de 6 meses', cal.ias.join() === '1,0,2,3,2', cal.ias.join());
  prueba('Factura con impuesto adicional y nota de crédito de proveedor: el asiento queda completo y cuadra', cal.dif.join() === '17100,10000,-117100' && cal.cuadra === 0 && !cal.neg, JSON.stringify(cal));
  await p.evaluate(() => { window.__t.ui.rem = { tab: 'tasas', mes: '2026-11' }; window.__t.go('remuneraciones') });
  const tasas = await p.evaluate(() => {
    const T = window.__t, S = T.S, t0 = JSON.stringify(S.remT ?? null), lee = v => { T.ui.rt = JSON.parse(JSON.stringify(T.remT())); const u = T.ui.rt.utm, k = Object.keys(u).sort().pop(); u[k] = v; T.ACT.rtSave(); const r = T.remT().utm[k]; S.remT = JSON.parse(t0); return r };
    return [lee('72.802'), lee('72802'), lee('72.802,5'), lee('72,8')];
  });
  prueba('UTM con punto de miles se lee en pesos, y un valor imposible no se guarda', tasas.slice(0, 3).join() === '72802,72802,72802.5' && tasas[3] >= 10000, tasas.join(' · '));

  // 4. documentos electrónicos: el envío automático solo firma lo emitido por esta persona
  const dte = await p.evaluate(async () => {
    const T = window.__t, S = T.S, d = n => ({ td: 33, f: n, k: 'fac', n: 'F' + n, est: 'timbrado', rs: 'Cliente ' + n, cli: 'x', d: { folio: n, fecha: '2026-12-02', emisor: {}, receptor: { rs: 'Cliente ' + n }, items: [{ qty: 1, prc: 1000 }], refs: [] } });
    S.dte = [d(1), d(2)]; S.sii = { ...(S.sii || {}), nro: 0, fch: '2026-01-01', renv: '11111111-1' }; T.setCert({ rut: '11111111-1' });
    await T.dteEnviar(true); const auto = S.dte.map(x => x.est + (x.err ? '!' : '')).join(), c = T.CONF.dteEnviar ? T.CONF.dteEnviar() : null; S.dte = []; T.setCert(null); return { auto, c: c && c[0] };
  });
  prueba('Firma automática: no toca documentos que emitió otra persona', dte.auto === 'timbrado,timbrado', dte.auto);
  prueba('«Firmar y enviar» pide confirmar y muestra cliente, folio y monto', !!dte.c && /Cliente 1 por \$1\.190/.test(dte.c) && /Cliente 2/.test(dte.c), dte.c || 'sin confirmación');

  // 8. la fecha avanza si la app queda abierta
  await p.evaluate(() => window.__t.go('ajustar'));
  await ctx.clock.setFixedTime(new Date('2026-12-03T08:00:00'));
  await p.locator('main h1').click();
  const hoy = await p.evaluate(() => ({ h: window.__t.hoy(), np: window.__t.ui.np && window.__t.ui.np.f }));
  prueba('Con la app abierta de un día para otro, la fecha se actualiza antes de registrar', hoy.h === '2026-12-03', JSON.stringify(hoy));
  const js = errs.filter(e => !/Failed to load resource|ERR_TUNNEL|supabase|Content Security Policy|script-src-attr/i.test(e));
  prueba('Críticas sin errores de JavaScript', !js.length, js.join(' | '));
  await ctx.close();
}

/* ---------- guardado en línea, con un servidor simulado ---------- */
async function nube(b, base) {
  const db = { data: null, version: 1, ups: 0, cae: false };
  const abrirNube = async (previo = {}) => {
    const ctx = await b.newContext({ viewport: { width: 1280, height: 900 } }); await ctx.route(/jsdelivr|googleapis|gstatic/, r => r.abort());
    const p = await ctx.newPage(), errs = []; p.on('pageerror', e => errs.push(e.message)); p.on('dialog', d => d.accept());
    await ctx.exposeFunction('__rpc', (n, a) => {
      if (n === 'iniciar_cuenta') { if (!db.data) db.data = a.p_vacio; return 1 }
      if (n !== 'guardar_datos') return null;
      if (db.cae) return { __err: { message: 'sin conexión' } };
      if (a.p_version !== db.version) return { __err: { code: 'RU409', message: 'conflicto' } };
      db.version++; db.data = a.p_data; db.ups++; return [{ version: db.version, updated_at: '2026-12-29T10:00:00Z' }];
    });
    await ctx.exposeFunction('__sel', (t, ya) => t === 'datos' ? ya === db.version ? null : (db.bajadas = (db.bajadas || 0) + 1, { data: db.data, version: db.version, updated_at: '2026-12-29T10:00:00Z', updated_by: 'u2' }) : t === 'remuneraciones' ? { data: { trab: [{ id: 1, n: 'Trabajador Reservado', rut: '11111111-1', fi: '2024-01-01', base: 777777, con: 'ind', afp: 'uno', sal: 'fonasa', aus: [] }], liq: {}, remT: null }, version: 3 } : null);
    await ctx.addInitScript(prev => {
      if (!localStorage.getItem('__ya')) { localStorage.setItem('__ya', '1'); localStorage.setItem('ruta-v4-auth', '1'); localStorage.setItem('ruta-v4-tour', '1'); for (const k in prev) localStorage.setItem(k, prev[k]) }
      const rows = t => t === 'miembros' ? [{ empresa_id: 'e1', user_id: 'u1', email: 'a@b.cl', nombre: 'Ana', rol: 'admin', empresas: { nombre: 'Mi empresa', plan: 'corporativo', prueba_hasta: '2099-01-10', created_at: '2026-12-28' } }, { empresa_id: 'e1', user_id: 'u2', email: 'c@d.cl', nombre: 'Beto', rol: 'bodega' }].slice(0, 2) : [];
      const q = t => { const o = {}; let una = 0; for (const k of ['select', 'eq', 'order', 'update', 'insert', 'delete']) o[k] = a => { if (k === 'select' && /empresas\(/.test(a || '')) una = 1; return o }; let ya; o.neq = (c, v) => { ya = v; return o }; o.maybeSingle = async () => ({ data: await __sel(t, ya) }); o.then = (f, g) => Promise.resolve({ data: una ? rows(t).slice(0, 1) : rows(t) }).then(f, g); return o };
      const ch = { on: (e, c, f) => { window.__vivo = f; return ch }, subscribe: () => ch };
      const mk = { createClient: () => ({ auth: { onAuthStateChange(f) { window.__auth = f; setTimeout(() => f('INITIAL_SESSION', { user: { id: 'u1', email: 'a@b.cl' } }), 50) }, signOut: async () => { window.__auth('SIGNED_OUT', null); return {} } }, rpc: async (n, a) => { const r = await __rpc(n, a); return r && r.__err ? { error: r.__err } : { data: r } }, from: q, channel: () => ch, removeChannel() {}, functions: { invoke: async () => ({ data: {} }) } }) };
      Object.defineProperty(window, 'supabase', { get: () => mk, set() {} });
    }, previo);
    await p.goto(base + '/app.html'); await p.waitForFunction(() => window.__t && window.__t.EQ.yo && /Guardado en línea/.test((document.getElementById('nube') || {}).innerText || ''));
    return { p, ctx, errs };
  };
  const chip = p => p.evaluate(() => document.getElementById('nube').innerText);
  const guarda = async (p, txt) => { const n = db.ups; await p.evaluate(t => { const T = window.__t; T.S.cfg.nota = t; T.ui.ncl = null; T.ui.prod.d = t; T.ui.prod.pr = 100; T.ui.prod.cost = 50; T.go('nuevo-producto'); T.ACT.prodSave() }, txt); for (let i = 0; i < 80 && db.ups === n; i++) await p.waitForTimeout(100); await p.waitForTimeout(300); return db.ups > n };

  let { p, ctx, errs } = await abrirNube();
  await p.evaluate(() => { window.__t.S.alm['0001'] = window.__t.S.alm['0001'] || 'Central' });
  const ok0 = await guarda(p, 'Producto uno');
  prueba('En línea: un producto nuevo llega al servidor', ok0 && db.data.mats.some(m => m.d === 'Producto uno'), await chip(p));

  // volver a la app sin cambios en línea no descarga los datos otra vez
  const baj = db.bajadas; await p.evaluate(() => { Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true }); document.dispatchEvent(new Event('visibilitychange')) }); await p.waitForTimeout(400);
  prueba('Volver a la app: si nadie cambió nada, no se descargan los datos de nuevo', db.bajadas === baj && /Guardado en línea/.test(await chip(p)), `${baj} → ${db.bajadas}`);

  // 7. llega un cambio del equipo mientras se escribe
  await p.evaluate(() => { const T = window.__t; T.go('nuevo-producto'); T.ui.prod.d = 'A medio escribir'; T.ui.pick = { 800: { 1: 3 } }; T.ui.pickS = { '800|1': 1 }; T.ui.ncl = { n: 'Cliente a medias' } });
  db.data = JSON.parse(JSON.stringify(db.data)); db.data.cfg.nota = 'del equipo'; db.version++;
  await p.evaluate(() => { Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true }); document.dispatchEvent(new Event('visibilitychange')) });
  await p.waitForFunction(() => window.__t.S.cfg.nota === 'del equipo'); await p.waitForTimeout(200);
  const f7 = await p.evaluate(() => ({ d: window.__t.ui.prod.d, ncl: window.__t.ui.ncl && window.__t.ui.ncl.n, pick: JSON.stringify(window.__t.ui.pick), s: JSON.stringify(window.__t.ui.pickS) }));
  prueba('Cuando guarda otra persona no se borra lo que se está escribiendo', f7.d === 'A medio escribir' && f7.ncl === 'Cliente a medias', JSON.stringify(f7));
  prueba('Lo escaneado y su marca se conservan o se borran siempre juntos', f7.pick === '{}' && f7.s === '{}', JSON.stringify(f7));
  // el despacho a medio escanear sigue igual si nadie lo tocó, y se reinicia con aviso si cambió
  const desp = { n: '800', va: '500', a: '0001', pos: [{ p: 1, vp: 1, m: db.data.mats[0].m, q: 10 }] }, ped = { n: '500', cli: 'c1', f: '2026-12-01', fe: '2026-12-30', a: '0001', pos: [{ p: 1, m: db.data.mats[0].m, q: 10, conf: 10, ent: 0, pr: 100 }] };
  const otro = async cambia => { const d = JSON.parse(JSON.stringify(db.data)); cambia(d); db.data = d; db.version++; d.cfg.nota = 'v' + db.version; await p.evaluate(() => document.dispatchEvent(new Event('visibilitychange'))); await p.waitForFunction(n => window.__t.S.cfg.nota === n, d.cfg.nota); await p.waitForTimeout(200) };
  await otro(d => { d.cli.c1 = { n: 'Cliente', c: 'Maipú', lim: 0, desc: 0 }; d.va = [ped]; d.en = [desp] });
  await p.evaluate(() => { const T = window.__t; T.ui.sel.en = '800'; T.ui.pick = { 800: { 1: 3 } }; T.ui.pickS = { '800|1': 1 }; T.go('despachos') });
  await otro(() => {}); const s1 = await p.evaluate(() => (window.__t.ui.pick['800'] || {})[1]);
  await otro(d => { d.en[0].pos[0].q = 8 }); const s2 = await p.evaluate(() => ({ s: JSON.stringify(window.__t.ui.pickS), t: document.getElementById('tw').innerText }));
  prueba('Despacho a medio escanear (3 de 10): sigue en 3 si nadie lo tocó, y avisa si otra persona lo cambió', +s1 === 3 && s2.s === '{}' && /800/.test(s2.t), JSON.stringify([s1, s2]));

  // timbre: el documento llega al servidor antes de pedir su folio, también si al principio no había conexión
  await p.evaluate(() => { const T = window.__t, S = T.S;
    const caf = '<CAF version="1.0"><DA><RE>76000000-0</RE><RS>E</RS><TD>33</TD><RNG><D>1</D><H>50</H></RNG><FA>2026-12-01</FA><RSAPK><M>TU9E</M><E>Aw==</E></RSAPK><IDK>100</IDK></DA><FRMA algoritmo="SHA1withRSA">eA==</FRMA></CAF>';
    S.sii = { on: true, amb: 'cert', caf: [{ td: 33, re: '76000000-0', d: 1, h: 50, caf }] }; window.__ped = [];
    T.setSii(async x => { const g = await __sel('datos'); window.__ped.push(x.n + ':' + (g.data.dte || []).some(y => y.k === x.k && y.n === x.n && y.est === 'borrador')); return { frmt: 'RklSTUE=' } });
    window.__doc = (f, n) => { T.S.dte = T.S.dte || []; T.S.dte.push({ td: 33, f, k: 'fac', n, fe: '2026-12-02', cli: 'c1', rs: 'R', mnt: 1190, est: 'borrador', tsT: '2026-12-02T10:00:00', d: { td: 33, folio: f, fecha: '2026-12-02', emisor: { rut: '76000000-0', rs: 'E', giro: 'G', acteco: ['463020'], dir: 'D', cmna: 'C' }, receptor: { rut: '11111111-1', rs: 'R', giro: 'G', dir: 'D', cmna: 'C' }, items: [{ nom: 'P', qty: 1, prc: 1000 }], refs: [] } }) };
  });
  const t1 = await p.evaluate(async () => { const T = window.__t; window.__doc(1, 'F1'); T.save(); await T.dteTimbrar(); return { ped: window.__ped.join(), est: T.S.dte.find(x => x.n === 'F1').est } });
  prueba('El documento se guarda en línea antes de pedir su timbre', t1.ped === 'F1:true' && t1.est === 'timbrado', JSON.stringify(t1));
  db.cae = true;
  const t2 = await p.evaluate(async () => { const T = window.__t; window.__doc(2, 'F2'); T.save(); await T.dteTimbrar(); return { ped: window.__ped.join(), est: T.S.dte.find(x => x.n === 'F2').est } });
  db.cae = false; await p.evaluate(() => window.dispatchEvent(new Event('online')));
  const t3 = await p.waitForFunction(() => window.__t.S.dte.find(x => x.n === 'F2').est === 'timbrado', null, { timeout: 8000 }).then(() => true, () => false);
  prueba('Sin conexión no pide folio, y timbra solo cuando se logra guardar', t2.ped === 'F1:true' && t2.est === 'borrador' && t3 && await p.evaluate(() => window.__ped.every(x => /:true$/.test(x))), JSON.stringify([t2, t3, await p.evaluate(() => window.__ped)]));
  await p.waitForFunction(() => /Guardado en línea/.test(document.getElementById('nube').innerText)); await p.waitForTimeout(300);

  // 2. datos que no caben en el navegador
  const pesado = d => { for (let i = 0; i < 5000; i++) { d.mats.push({ m: 'P' + i, d: 'Producto ' + i + 'x'.repeat(1100), um: 'CJ', gr: 'ABARR', ean: '', cost: 100, pr: 200, min: 0, prov: '', lot: false }); d.st['P' + i] = { '0001': 0 } } };
  await otro(pesado); const n0 = db.data.mats.length;
  const e1 = await p.evaluate(() => ({ n: window.__t.S.mats.length, d: !!localStorage.getItem(Object.keys(localStorage).find(k => /-d-e1$|-e1-d$/.test(k)) || 'x') }));
  prueba('Empresa con más datos que los que caben en el navegador: se ven completos', e1.n === n0, JSON.stringify(e1));
  const okG = await guarda(p, 'Producto con muchos datos');
  prueba('…y lo que se guarda llega completo al servidor', okG && db.data.mats.length === n0 + 1 && db.data.mats.some(m => m.d === 'Producto con muchos datos'), `${db.data.mats.length} de ${n0 + 1} · ${await chip(p)}`);
  await p.reload(); await p.waitForFunction(() => window.__t && /Guardado en línea/.test((document.getElementById('nube') || {}).innerText || ''));
  const e2 = await p.evaluate(() => window.__t.S.mats.length); prueba('…y al recargar sigue todo', e2 === n0 + 1 && db.data.mats.length === n0 + 1, `${e2}`);
  db.cae = true; await p.evaluate(() => { const T = window.__t; T.ui.prod.d = 'Sin red'; T.ui.prod.pr = 100; T.ui.prod.cost = 50; T.go('nuevo-producto'); T.ACT.prodSave() }); await p.waitForTimeout(2500);
  const c2 = await chip(p); prueba('Si el servidor no guarda, no dice «Guardado en línea»', !/Guardado en línea/.test(c2), c2); db.cae = false;
  await ctx.close();

  // 6. cerrar sesión limpia el computador
  db.data = JSON.parse(JSON.stringify(db.data)); db.data.mats = db.data.mats.slice(0, 1); db.data.st = {}; db.version++;
  for (const como of ['botón', 'otra pestaña']) {
    const s = await abrirNube({}); await s.p.waitForFunction(() => (window.__t.S.trab || []).length); await s.p.evaluate(() => { localStorage.setItem(window.__t.CERTK(), 'cert'); window.__t.setCert({ rut: '1-9' }) });
    const antes = await s.p.evaluate(() => Object.values(localStorage).some(v => /Trabajador Reservado/.test(v)));
    if (como === 'botón') { await s.p.locator('#nube').click(); await s.p.locator('button', { hasText: /Cerrar sesión/ }).first().click() } else await s.p.evaluate(() => window.__auth('SIGNED_OUT', null));
    await s.p.waitForTimeout(500);
    const q = await s.p.evaluate(() => ({ quedan: Object.keys(localStorage).filter(k => /e1/.test(k) || k === window.__t.CERTK()), sueldos: Object.values(localStorage).some(v => /Trabajador Reservado/.test(v)), mem: JSON.stringify(window.__t.S.trab || []).includes('Reservado'), cert: !!window.__t.cert() }));
    prueba(`Cerrar sesión (${como}) no deja sueldos, certificado ni datos en el computador`, antes && !q.quedan.length && !q.sueldos && !q.mem && !q.cert, JSON.stringify({ antes, ...q }));
    errs.push(...s.errs); await s.ctx.close();
  }
  prueba('En línea sin errores de JavaScript', !errs.length, errs.join(' | '));
}

/* ---------- verificación en dos pasos, con un servidor simulado (la regla de verdad la prueba tests/segundo-paso.sql) ---------- */
async function dospasos(b, base) {
  const ctx = await b.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true }); await ctx.route(/jsdelivr|googleapis|gstatic/, r => r.abort());
  const p = await ctx.newPage(), errs = []; p.on('pageerror', e => errs.push(e.message)); p.on('dialog', d => d.accept());
  await ctx.addInitScript(() => {
    localStorage.setItem('ruta-v4-tour', '1'); localStorage.setItem('ruta-v4-auth', '1');
    // fac: dos pasos activados · nivel: la sesión ya pasó el código
    const Z = window.__z = { fac: [], nivel: 1, muerta: false, llam: [] }, falta = () => Z.fac.length && Z.nivel < 2, u = () => ({ id: 'u1', email: 'a@b.cl', factors: Z.fac });
    let datos = null, ver = 1; // la empresa vacía la arma la propia app
    const m = [{ empresa_id: 'e1', user_id: 'u1', email: 'a@b.cl', nombre: 'Ana', rol: 'admin', empresas: { nombre: 'Mi empresa', plan: 'corporativo', prueba_hasta: '2099-01-10', created_at: '2026-12-28' } }];
    const q = t => { const o = {}; for (const k of ['select', 'eq', 'order', 'update', 'insert', 'delete', 'neq']) o[k] = () => o; o.maybeSingle = async () => ({ data: !falta() && t === 'datos' ? { data: datos, version: ver, updated_at: '2026-12-29T10:00:00Z', updated_by: 'u1' } : null }); o.then = (f, g) => Promise.resolve({ data: !falta() && t === 'miembros' ? m : [] }).then(f, g); return o };
    const ch = { on: () => ch, subscribe: () => ch }, ev = e => window.__auth(e, { user: u() });
    const mfa = {
      listFactors: async () => Z.muerta ? { error: { message: 'Session from session_id claim in JWT does not exist' } } : { data: { totp: Z.fac, all: Z.fac } },
      enroll: async a => { Z.llam.push(a.issuer); return { data: { id: 'f1', totp: { secret: 'ABCDEFGHIJKLMNOP', uri: 'otpauth://totp/Ruta%20ERP:a@b.cl?secret=ABCDEFGHIJKLMNOP&issuer=Ruta%20ERP', qr_code: 'data:image/svg+xml;utf-8,<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="5" height="5" fill="#000"/></svg>' } } } },
      challengeAndVerify: async a => { Z.llam.push(a.code); if (a.code !== '123456') return { error: { message: 'Invalid TOTP code entered' } }; Z.fac = [{ id: 'f1', factor_type: 'totp', status: 'verified' }]; Z.nivel = 2; ev('MFA_CHALLENGE_VERIFIED'); return { data: {} } },
      unenroll: async () => { Z.fac = []; return { data: {} } } };
    const mk = { createClient: () => ({ auth: { mfa, onAuthStateChange(f) { window.__auth = f; setTimeout(() => ev('INITIAL_SESSION'), 50) }, refreshSession: async () => { ev('TOKEN_REFRESHED'); return {} }, signOut: async () => { window.__auth('SIGNED_OUT', null); return {} } },
      rpc: async (n, a) => {
        if (falta()) return { error: { code: 'RU401', message: 'falta_codigo' } }; if (n === 'iniciar_cuenta') { datos = datos || a.p_vacio; return { data: 1 } }
        if (n === 'guardar_datos') { datos = a.p_data; return { data: [{ version: ++ver, updated_at: '2026-12-29T10:00:00Z' }] } } return { data: null } }, from: q, channel: () => ch, removeChannel() {}, functions: { invoke: async () => ({ data: {} }) } }) };
    Object.defineProperty(window, 'supabase', { get: () => mk, set() {} });
  });
  await p.goto(base + '/app.html');
  const est = e => p.waitForFunction(x => document.getElementById('nube').dataset.e === x, e, { timeout: 8000 }).then(() => true, () => false);
  prueba('Sin dos pasos se entra igual que siempre', await est('ok') && !await p.$('[data-cod]'));
  // activar
  await p.click('#nube'); await p.click('[data-m=dos]'); await p.click('[data-m=si]'); await p.waitForSelector('.clv');
  const c = await p.evaluate(() => ({ h: document.querySelector('#nubev a.b').href, k: document.querySelector('.clv').textContent, w: document.querySelector('#nubev .cfm').scrollWidth <= document.querySelector('#nubev .cfm').clientWidth }));
  prueba('Activar en el celular: botón para la app de códigos y clave para guardar', /^otpauth:.*ABCDEFGHIJKLMNOP/.test(c.h) && c.k === 'ABCD EFGH IJKL MNOP' && c.w, JSON.stringify(c));
  await p.fill('[name=c]', '000000'); await p.waitForFunction(() => document.querySelector('#nubev .er').textContent);
  prueba('Un código malo se explica y no activa nada', /no es el de ahora/.test(await p.textContent('#nubev .er')) && !await p.evaluate(() => window.__z.fac.length));
  await p.fill('[name=c]', '123456'); await p.waitForSelector('#nubev', { state: 'detached' });
  prueba('Con el código bueno queda activada', await p.evaluate(() => window.__t.EQ.dos));
  // a la sesión le falta el código: no se borra lo de este navegador ni se da por quitada a la persona
  await p.evaluate(() => { window.__z.nivel = 1; const T = window.__t; T.S.cfg.nota = 'sin subir'; T.save() });
  await p.waitForSelector('[data-cod]');
  await p.evaluate(() => { Object.defineProperty(document, 'visibilityState', { get: () => 'visible', configurable: true }); document.dispatchEvent(new Event('visibilitychange')) }); await p.waitForTimeout(300);
  const f = await p.evaluate(() => ({ d: /sin subir/.test(localStorage.getItem('ruta-v4-d-e1') || ''), s: localStorage.getItem('ruta-v4-dirty-e1'), yo: !!window.__t.EQ.yo, t: document.getElementById('tw').innerText, e: document.getElementById('nube').innerText }));
  prueba('Si falta el código, lo que no se había subido sigue ahí', f.d && f.s === '1' && f.yo && !/Ya no eres parte/.test(f.t) && /Falta tu código/.test(f.e + await p.getAttribute('#nube', 'aria-label')), JSON.stringify(f));
  await p.fill('[name=c]', '123456'); const sube = await p.waitForFunction(() => localStorage.getItem('ruta-v4-dirty-e1') === '0', null, { timeout: 6000 }).then(() => true, () => false);
  prueba('Con el código, se sube solo lo pendiente', sube && await est('ok') && await p.evaluate(() => window.__t.S.cfg.nota === 'sin subir'));
  // contraseña olvidada
  await p.evaluate(() => { window.__auth('PASSWORD_RECOVERY', { user: { id: 'u1', email: 'a@b.cl', factors: window.__z.fac } }) }); await p.waitForTimeout(200);
  const r0 = await p.$('#nubev [name=p]'); await p.evaluate(() => { window.__z.nivel = 1; window.__t.save() }); await p.waitForSelector('[data-cod]'); await p.fill('[name=c]', '123456');
  prueba('Contraseña olvidada: primero el código, después la contraseña nueva', !r0 && await p.waitForSelector('#nubev [name=p]', { timeout: 4000 }).then(() => true, () => false));
  await p.keyboard.press('Escape');
  // la sesión ya no existe en el servidor
  await p.evaluate(() => { window.__z.nivel = 1; window.__t.save() }); await p.waitForSelector('[data-cod]'); await p.evaluate(() => window.__auth('SIGNED_OUT', null));
  prueba('Si la sesión se cerró, pasa directo a entrar con la contraseña', await p.waitForSelector('#nubev [name=e]', { timeout: 4000 }).then(() => true, () => false));
  prueba('Dos pasos sin errores de JavaScript', !errs.length, errs.join(' | '));
  await ctx.close();
}

/* ---------- aviso de errores, con un servidor simulado (los permisos y topes los prueba tests/errores.sql) ---------- */
async function errores(b, base) {
  const abre = async (cuenta, dueno, errs = []) => {
    const ctx = await b.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true, userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)' }); await ctx.route(/jsdelivr|googleapis|gstatic/, r => r.abort());
    const p = await ctx.newPage(); p.on('dialog', d => d.accept());
    await ctx.addInitScript(({ cuenta, dueno, errs }) => {
      localStorage.setItem('ruta-v4-tour', '1'); if (cuenta) localStorage.setItem('ruta-v4-auth', '1'); else localStorage.setItem('ruta-v4-nube-no', '1');
      const Z = window.__z = { env: [], sinRed: false, malo: false, ok: [], errs }; let datos = null, ver = 1;
      const m = [{ empresa_id: 'e1', user_id: 'u1', email: 'a@b.cl', nombre: 'Ana', rol: 'admin', empresas: { nombre: 'Mi empresa', plan: 'corporativo', prueba_hasta: '2099-01-10', created_at: '2026-12-28' } }];
      const q = t => { const o = {}; for (const k of ['select', 'eq', 'order', 'update', 'insert', 'delete', 'neq']) o[k] = () => o; o.maybeSingle = async () => ({ data: t === 'datos' ? { data: datos, version: ver, updated_at: '2026-12-29T10:00:00Z', updated_by: 'u1' } : null }); o.then = (f, g) => Promise.resolve({ data: t === 'miembros' ? m : t === 'duenos' && dueno ? [{ user_id: 'u1' }] : [] }).then(f, g); return o };
      const ch = { on: () => ch, subscribe: () => ch };
      const mk = { createClient: () => ({ auth: { onAuthStateChange(f) { setTimeout(() => f('INITIAL_SESSION', cuenta ? { user: { id: 'u1', email: 'a@b.cl' } } : null), 50) } },
        rpc: async (n, a) => {
          if (n === 'iniciar_cuenta') { datos = datos || a.p_vacio; return { data: 1 } }
          if (n === 'guardar_datos') { if (Z.malo) return { error: { code: '22023', message: 'datos_invalidos: Juan Pérez' } }; datos = a.p_data; return { data: [{ version: ++ver, updated_at: '2026-12-29T10:00:00Z' }] } }
          if (n === 'anotar_errores') { if (Z.sinRed) return { error: { message: 'Failed to fetch' } }; Z.env.push(...a.p); return { data: null } }
          if (n === 'panel_errores') return { data: Z.errs }; if (n === 'error_resuelto') { Z.ok.push(a.p_huella); return { data: null } } if (n === 'panel_empresas') return { data: [] }; return { data: null } },
        from: q, channel: () => ch, removeChannel() {}, functions: { invoke: async () => ({ data: {} }) } }) };
      Object.defineProperty(window, 'supabase', { get: () => mk, set() {} });
    }, { cuenta, dueno, errs });
    await p.goto(base + '/app.html'); await p.waitForFunction(c => window.__t && document.getElementById('nube').dataset.e === (c ? 'ok' : 'local'), cuenta);
    return { p, ctx };
  };
  const cola = p => p.evaluate(() => JSON.parse(localStorage.getItem('ruta-v4-errs') || '[]')), env = p => p.evaluate(() => window.__z.env);
  const llegan = (p, n) => p.waitForFunction(n => window.__z.env.length >= n, n, { timeout: 6000 }).then(() => true, () => false);

  let { p, ctx } = await abre(true, false);
  const lim = await p.evaluate(() => { const T = window.__t, f = s => { try { JSON.parse(s) } catch (e) { return T.errLimpio(e.message) } }; return [f('Juan Pérez, RUT 12.345.678-9'), f('{"n":"Juan Pérez"'), T.errLimpio('x "Juan Pérez" juan@correo.cl +56 987654321 $1.234.567 \'Pérez\' `Juan`'), T.errLimpio("Cannot read properties of undefined (reading 'fp')"), T.errLimpio("undefined is not an object (evaluating 'S.va.find(v=>v.n===n).pos')")] });
  prueba('El mensaje va sin textos, correos ni números, y conserva lo técnico', !/Juan|Pérez|juan|345|987|234/.test(lim.join()) && lim[3] === "Cannot read properties of undefined (reading 'fp')" && lim[4].includes("evaluating 'S.va.find(v=>v.n===n).pos'"), JSON.stringify(lim));
  const don = await p.evaluate(() => { const T = window.__t, o = location.origin, f = s => T.errDonde({ stack: s }); return [f(`vStock@${o}/app:120:33\nrender@${o}/app:2944:10\n[native code]`), f(`TypeError: x\n    at Object.prodSave (${o}/app.html:77:1)\n    at async HTMLDocument.<anonymous> (${o}/app.html:9:2)`), f('TypeError: x\n    at z (chrome-extension://abc/x.js:1:2)')] });
  prueba('Dice la función y la línea, en iPhone y en Chrome, e ignora extensiones', don[0] === 'vStock:120 render:2944' && don[1] === 'Object.prodSave:77 HTMLDocument.<anonymous>:9' && don[2] === null, JSON.stringify(don));

  await p.evaluate(() => { const T = window.__t; T.R.stock[1] = () => { const x = { mats: undefined }; return x.mats.fp }; T.go('stock') });
  const pant = await p.evaluate(() => document.querySelector('main').innerText); await llegan(p, 1); let e = await env(p);
  prueba('Una pantalla que se cae queda avisada con su nombre y equipo', /Algo salió mal/.test(pant) && e.length === 1 && e[0].p === 'stock' && /reading 'fp'/.test(e[0].m) && e[0].e === 'iPhone' && /render:\d+/.test(e[0].d) && !(await cola(p)).length, JSON.stringify(e));
  await p.evaluate(() => { const T = window.__t; for (let i = 0; i < 5; i++) T.render() }); await p.waitForTimeout(2800);
  prueba('El mismo error muchas veces seguidas no llena la lista', (await env(p)).length === 1, (await env(p)).length);
  // botón que falla, al instante y después de esperar
  await p.evaluate(() => { const T = window.__t; T.go('inicio'); T.ACT.pruebaUno = () => { null.uno }; T.ACT.pruebaDos = async () => { await 0; null.dos }; for (const a of ['pruebaUno', 'pruebaDos']) { const x = document.createElement('button'); x.dataset.a = a; document.querySelector('main').append(x); x.click() } });
  await llegan(p, 3); e = (await env(p)).slice(1);
  prueba('Un botón que falla queda avisado, también si falla después de esperar', e.length === 2 && e[0].a === 'pruebaUno' && e[0].p === 'inicio' && /'dos'/.test(e[1].m), JSON.stringify(e));
  // sin internet: se guarda y sale después
  await p.evaluate(() => { window.__z.sinRed = true; window.__t.anotar({ message: 'sin red aun' }) }); await p.waitForTimeout(2900); const q1 = await cola(p);
  await p.evaluate(() => { window.__z.sinRed = false; window.dispatchEvent(new Event('online')) }); const l4 = await llegan(p, 4);
  prueba('Sin internet se guarda y se envía cuando vuelve', q1.length === 1 && l4 && !(await cola(p)).length, JSON.stringify(q1));
  // el servidor rechaza un guardado
  await p.evaluate(() => { window.__z.malo = true; window.__t.save() }); await llegan(p, 5); e = (await env(p)).pop();
  prueba('Un guardado que el servidor rechaza queda avisado, sin los datos', /No se guardó en línea/.test(e.m) && e.d === 'codigo 22023' && !/Juan/.test(JSON.stringify(e)), JSON.stringify(e));
  const no = await p.evaluate(() => { window.__t.go('admin-ruta'); return document.querySelector('main').innerText });
  prueba('Quien no es dueño de Ruta no ve los errores', !/Errores de la app/.test(no), no.slice(0, 200)); await ctx.close();

  ({ p, ctx } = await abre(false, false)); await p.evaluate(() => { window.__t.anotar({ message: 'demo' }); setTimeout(() => { null.x }, 0) }); await p.waitForTimeout(2800);
  prueba('Sin cuenta (demo) no se guarda ni se envía nada', !(await env(p)).length && !(await cola(p)).length); await ctx.close();

  const F = { huella: 'h1', mensaje: "TypeError: <img src=x onerror=alert(1)> (reading 'fp')", pantalla: 'despachos', donde: 'vDesp:100', accion: 'pick', equipo: 'iPhone', veces: 4, personas: 2, primera: '2026-12-30T10:00:00Z', ultima: '2026-12-31T10:00:00Z' };
  ({ p, ctx } = await abre(true, true, [F, { ...F, huella: 'h2', pantalla: 'otra', veces: 1, personas: 1 }]));
  await p.waitForFunction(() => /La app falló/.test(document.querySelector('main').innerText)).catch(() => {}); const ini = await p.evaluate(() => document.querySelector('main').innerText);
  await p.evaluate(() => window.__t.go('admin-ruta')); await p.waitForSelector('#t-errs'); const ad = await p.evaluate(() => ({ t: document.querySelector('#t-errs').innerText, img: document.querySelectorAll('#t-errs img').length, w: document.documentElement.scrollWidth <= innerWidth }));
  prueba('El dueño lo ve en Inicio y en Administración de Ruta', /La app falló de 2 formas distintas/.test(ini) && /Despachos/i.test(ad.t) && /4 veces · 2 personas/.test(ad.t) && /1 vez · 1 persona/.test(ad.t) && /Otra pantalla/.test(ad.t) && !ad.img && ad.w, JSON.stringify([ini.slice(0, 200), ad]));
  if (process.env.FOTO) await (await p.$('#t-errs')).screenshot({ path: process.env.FOTO });
  await p.click('[data-a=errOk][data-v=h1]'); await p.waitForTimeout(200);
  prueba('«Resuelto» lo quita de la lista', await p.evaluate(() => window.__z.ok.join() === 'h1' && !/Despachos/i.test(document.querySelector('#t-errs').innerText)));
  await ctx.close();
}

/* ---------- portal con enlace: lo que ve el cliente y cómo llega el pedido (los permisos y precios los prueba tests/portal.sql) ---------- */
async function portal(b, base) {
  const K = 'AbCdEfGhIjKlMnOpQrSt12', tel = { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true };
  // --- el cliente
  const ctx = await b.newContext(tel), p = await ctx.newPage(), errs = [], Z = { ped: [], envios: 0, urls: [] }; p.on('pageerror', e => errs.push(e.message)); p.on('request', r => Z.urls.push(r.url()));
  Z.prod = [{ m: 'P1', d: 'Arroz <b>1 kg</b>', cont: '12 bolsas', um: 'CJ', pr: 10000, disp: 'si' }, { m: 'P2', d: 'Aceite', cont: '', um: 'UN', pr: 2005, disp: 'no' }];
  const j = (r, o, s = 200) => r.fulfill({ status: s, contentType: 'application/json', headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*' }, body: JSON.stringify(o) });
  await ctx.route('**/rest/v1/rpc/*', async r => {
    if (r.request().method() === 'OPTIONS') return j(r, {}); const a = r.request().postDataJSON(), f = r.request().url().split('/').pop();
    if (Z.sinRed) return r.abort(); if (a.p_token !== K) return j(r, { code: 'RU404' }, 400);
    if (f === 'portal_ver') return j(r, { empresa: 'Distribuidora <i>Sur</i>', tel: '912345678', cliente: 'Almacén Sol', productos: Z.prod, pedidos: Z.ped });
    Z.envios++; if (Z.error) { const c = Z.error; Z.error = ''; return j(r, { code: c }, 400) }
    if (!Z.ped.some(x => x.id === a.p_id)) Z.ped.unshift({ id: a.p_id, f: '2026-12-31T12:00:00Z', est: 'nuevo', n: null, nota: a.p_nota, neto: a.p_neto, items: a.p_items.map(x => ({ ...x, ...Z.prod.find(y => y.m === x.m) })) });
    if (Z.corta) { Z.corta = false; return r.abort() } return j(r, { id: a.p_id });
  });
  const txt = () => p.evaluate(() => document.querySelector('main').innerText), fila = i => p.locator('li[data-m]').nth(i), total = () => p.innerText('.tot .t dd');
  await p.goto(base + '/pedir.html#' + K); await p.waitForSelector('li[data-m]');
  prueba('Portal: el cliente ve sus productos y precios sin cuenta, y los textos no ejecutan código', /\$10\.000/.test(await txt()) && /Sin stock por ahora/.test(await txt()) && !(await p.locator('main li b, h1 i').count()));
  await fila(0).locator('[data-a=mas]').click(); await fila(0).locator('[data-a=mas]').click(); await fila(1).locator('input').fill('3x'); await p.reload(); await p.waitForSelector('.bar b');
  prueba('Portal: lo elegido sigue ahí si se cierra la página', /2 productos/.test(await p.innerText('.bar')) && /\$30\.958/.test(await p.innerText('.bar')), await p.innerText('.bar'));
  await p.click('[data-a=revisar]'); await p.fill('#nota', 'Antes de las 12'); prueba('Portal: neto, IVA y total cuadran', (await p.innerText('.tot')).replace(/\s+/g, ' ') === 'Neto $26.015 IVA $4.943 Total $30.958', await p.innerText('.tot'));
  Z.corta = true; await p.click('[data-a=enviar]'); await p.waitForSelector('.av'); const av = await p.innerText('.av'); await p.click('[data-a=enviar]'); await p.waitForSelector('.fin');
  prueba('Portal: si se corta la señal al enviar, reintentar no repite el pedido', /no se va a repetir/.test(av) && Z.ped.length === 1 && Z.envios === 1 && Z.ped[0].neto === 26015 && Z.ped[0].nota === 'Antes de las 12', JSON.stringify([av, Z.envios, Z.ped]));
  await p.click('[data-a=tab][data-v=mis]:visible'); const m1 = await txt(); Z.ped[0].est = 'confirmado'; Z.ped[0].n = '77'; await p.click('[data-a=tab][data-v=mis]:visible'); await p.waitForFunction(() => /Confirmado/.test(document.querySelector('main').innerText)).catch(() => {});
  prueba('Portal: el cliente ve cuándo lo confirman', /Por confirmar/.test(m1) && /Pedido 77/.test(await txt()), await txt());
  await p.click('[data-a=repetir]'); Z.prod = [{ ...Z.prod[0], pr: 11000 }, Z.prod[1]]; Z.error = 'RU409'; await p.click('[data-a=enviar]'); await p.waitForSelector('.av');
  prueba('Portal: si cambió un precio, avisa y muestra el nuevo total antes de enviar', /Cambió un precio/.test(await p.innerText('.av')) && /33\.338/.test(await total()) && Z.ped.length === 1, await total());
  Z.error = 'RU429'; await p.click('[data-a=enviar]'); await p.waitForFunction(() => /varios pedidos sin confirmar/.test(document.querySelector('main').innerText)); Z.sinRed = true; await p.click('[data-a=enviar]'); await p.waitForFunction(() => /conexión/.test((document.querySelector('.av') || {}).innerText)); Z.sinRed = false; await p.click('[data-a=enviar]'); await p.waitForSelector('.fin');
  prueba('Portal: sin internet el pedido se conserva y sale después', Z.ped.length === 2); prueba('Portal: la clave del enlace no viaja en ninguna dirección', !Z.urls.some(u => u.includes(K)));
  const p2 = await (await b.newContext(tel)).newPage(); await p2.route('**/rest/v1/rpc/*', r => j(r, { code: 'RU404' }, 400)); await p2.goto(base + '/pedir.html#' + 'x'.repeat(22)); await p2.waitForSelector('.fin'); const no = await p2.innerText('main');
  prueba('Portal: un enlace que no sirve explica qué hacer', /ya no sirve/.test(no) && /Pídele a tu distribuidor/.test(no), no); prueba('Portal: cabe en el celular y sin errores', !errs.length && await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), errs.join()); await ctx.close(); await p2.context().close();

  // --- la demo pública: el pedido de ejemplo, de los dos lados, sin pedir nada a internet y sin tocar un pedido real
  const cd = await b.newContext(tel), d = await cd.newPage(), fuera = [], ed = []; d.on('pageerror', e => ed.push(e.message)); d.on('request', r => { if (!r.url().startsWith(base) && !r.url().startsWith('data:')) fuera.push(r.url()) });
  const real1 = '{"t":"AbCdEfGhIjKlMnOpQrSt12","q":{"P1":2}}'; await cd.addInitScript(x => localStorage.setItem('ruta-pedir', x), real1);
  await d.goto(base + '/pedir.html#demo'); await d.waitForSelector('li[data-m]'); const dt = () => d.evaluate(() => document.body.innerText);
  const pr = await d.evaluate(() => [...document.querySelectorAll('li[data-m]')].map(l => l.dataset.m + ' ' + l.querySelector('strong').textContent + ' ' + l.querySelector('.pr').textContent + ' ' + (l.querySelector('.st') || { textContent: '' }).textContent));
  const { p: ap, ctx: ac } = await abrir(b, base, 390), enApp = await ap.evaluate(() => { const T = window.__t, c = Object.keys(T.S.cli).find(k => T.S.cli[k].n === 'Almacén Doña Rosa'); return T.S.mats.map(x => { const h = T.disp(x.m); return `${x.m} ${x.d} $${T.precio(c, x.m).toLocaleString('es-CL')} ${h <= 0 ? 'Sin stock por ahora' : h < x.min ? 'Quedan pocas' : ''}` }) }); await ac.close();
  prueba('Demo del portal: mismos productos, precios y stock que la demo de la app', pr.join('|') === enApp.join('|'), pr.join('|') + ' ≠ ' + enApp.join('|')); const a1 = await dt();
  await d.locator('[data-a=mas]').first().click(); await d.click('[data-a=revisar]'); await d.fill('#nota', '<img src=x onerror=alert(1)>'); await d.click('[data-a=enviar]'); await d.click('.fin [data-v=equipo]'); const a2 = await dt();
  prueba('Demo del portal: se ve cómo le llega el pedido a la distribuidora', /Esto ve tu cliente/.test(a1) && /Ahora ves lo que ves tú/.test(a2) && /Almacén Doña Rosa · \$26\.061/.test(a2) && /1 caja de Aceite/.test(a2) && !(await d.locator('main img').count()), a2);
  await d.click('[data-a=dRes][data-v=confirmado]'); const a3 = await dt(); await d.click('[data-a=tab][data-v=mis]:visible'); const a4 = await dt(); prueba('Demo del portal: al confirmar, el cliente lo ve confirmado', /Pedido 12326 confirmado/.test(a3) && /Confirmado/.test(a4) && /Pedido 12326/.test(a4), a3 + a4);
  await d.click('[data-a=repetir]'); await d.click('[data-a=enviar]'); await d.click('.fin [data-v=equipo]'); await d.click('[data-v=rechazado]'); await d.click('[data-a=tab][data-v=mis]:visible'); const a5 = await dt(); prueba('Demo del portal: también se puede rechazar', /No se pudo tomar/.test(a5), a5);
  prueba('Demo del portal: no pide nada a internet, no toca un pedido real y cabe en el celular', !fuera.length && !ed.length && await d.evaluate(x => localStorage.getItem('ruta-pedir') === x && document.documentElement.scrollWidth <= innerWidth, real1), fuera.join() + ed.join()); await cd.close();

  // --- el equipo de la distribuidora
  const equipo = async rol => {
    const c = await b.newContext(tel); await c.route(/jsdelivr|googleapis|gstatic/, r => r.abort()); const q = await c.newPage(); q.on('dialog', d => d.accept());
    await c.addInitScript(rol => {
      localStorage.setItem('ruta-v4-tour', '1'); localStorage.setItem('ruta-v4-auth', '1');
      const Z = window.__z = { ver: 1, resuelve: [], enl: [], pen: ['i1', 'i2'].map((id, i) => ({ id, cli: '1', nota: i ? '' : 'Portón <b>azul</b>', creado: '2026-12-31T12:00:00Z', items: [{ m: 'P1', d: 'Arroz', um: 'CJ', q: 2, pr: 9000 }, { m: 'NO', d: 'Borrado', um: 'UN', q: 1, pr: 500 }] })) };
      const m = [{ empresa_id: 'e1', user_id: 'u1', email: 'a@b.cl', nombre: 'Ana', rol, empresas: { nombre: 'Mi empresa', plan: 'empresa', prueba_hasta: '2099-01-10', created_at: '2026-12-28' } }];
      const q = t => { const o = {}; for (const k of ['select', 'eq', 'order', 'limit', 'neq']) o[k] = () => o; o.maybeSingle = async () => ({ data: t === 'datos' ? { data: JSON.parse(JSON.stringify(Z.d)), version: Z.ver, updated_at: '2026-12-29T10:00:00Z', updated_by: 'u1' } : null }); o.then = (f, g) => Promise.resolve({ data: t === 'miembros' ? m : t === 'pedidos_enlace' ? Z.pen.filter(x => !x.fin) : [] }).then(f, g); return o };
      const ch = { on: (a, b, f) => { if (b.table === 'pedidos_enlace') Z.vivo = f; return ch }, subscribe: () => ch };
      const mk = { createClient: () => ({ auth: { onAuthStateChange(f) { setTimeout(() => f('INITIAL_SESSION', { user: { id: 'u1', email: 'a@b.cl' } }), 50) } }, from: q, channel: () => ch, removeChannel() {}, functions: { invoke: async () => ({ data: {} }) },
        rpc: async (n, a) => {
          if (n === 'iniciar_cuenta') { Z.d = Z.d || { ...a.p_vacio, alm: { '0001': 'Central', '0002': 'Norte' }, cli: { 1: { n: 'Almacén Sol', c: 'Maipú', rut: '', tel: '9 1234 5678', lim: 0, desc: 0 } }, mats: [{ m: 'P1', d: 'Arroz', um: 'CJ', cont: '12', gr: 'ABARR', pr: 10000, cost: 1, min: 0, prov: '' }], st: { P1: { '0001': 1, '0002': 5 } }, seq: { ...a.p_vacio.seq, cli: 2 } }; return { data: 1 } }
          if (n === 'guardar_datos') { if (Z.choca) { Z.choca = false; Z.ver++; return { error: { code: 'RU409', message: 'conflicto' } } } Z.d = a.p_data; return { data: [{ version: ++Z.ver, updated_at: '2026-12-29T10:00:00Z' }] } }
          if (n === 'pedido_resolver') { Z.resuelve.push(a); const x = Z.pen.find(y => y.id === a.p_id), va = Z.d.va.some(v => v.pid === a.p_id); if (!va && !a.p_rechazar) return { data: 'nuevo' }; x.fin = 1; return { data: va ? 'confirmado' : 'rechazado' } }
          if (n === 'enlaces_ver') return { data: Z.enl }; if (n === 'enlace_crear') { Z.enl = [{ cli: a.p_cli, token: 'AbCdEfGhIjKlMnOpQrSt12', nombre: 'Almacén Sol', creado: '2026-12-31T12:00:00Z', ultimo: null }]; return { data: 'x' } } if (n === 'enlace_anular') { Z.enl = []; return { data: null } } return { data: null } } }) };
      Object.defineProperty(window, 'supabase', { get: () => mk, set() {} });
    }, rol);
    await q.goto(base + '/app.html'); await q.waitForFunction(() => window.__t && document.getElementById('nube').dataset.e === 'ok'); return q;
  };
  let q = await equipo('admin'); const ver = () => q.evaluate(() => document.querySelector('main').innerText), ir = async r => { await q.evaluate(r => window.__t.go(r), r); await q.waitForTimeout(150); return ver() };
  await q.waitForFunction(() => window.__t.penPed().length === 2); let t = await ir('inicio'); prueba('Portal: Inicio avisa cada pedido por confirmar', /Almacén Sol mandó un pedido por \$22\.015/.test(t), t.slice(0, 300));
  t = await ir('pedidos'); prueba('Portal: Pedidos muestra el detalle, la nota y lo que ya no existe', /2 pedidos por confirmar/.test(t) && /Portón <b>azul<\/b>/.test(t) && /ya no está en tus productos/.test(t) && await q.evaluate(() => document.documentElement.scrollWidth <= innerWidth), t.slice(0, 400));
  // otra persona guardó a la vez: el pedido no se pierde ni se repite
  await q.evaluate(() => { window.__z.choca = true }); await q.click('[data-a=penOk][data-v=i1]'); await q.waitForFunction(() => !window.__z.choca && window.__t.penPed().length === 2, null, { timeout: 8000 }).catch(() => {});
  prueba('Portal: si el guardado choca con el de otra persona, el pedido vuelve a la lista', await q.evaluate(() => window.__t.penPed().length === 2 && !window.__t.S.va.length));
  await ir('pedidos'); await q.click('[data-a=penOk][data-v=i1]'); await q.waitForFunction(() => window.__z.pen[0].fin, null, { timeout: 8000 }).catch(() => {});
  const v = await q.evaluate(() => ({ va: window.__z.d.va, r: window.__z.resuelve.at(-1), n: window.__t.penPed().length }));
  prueba('Portal: al confirmar queda el pedido con el precio que vio el cliente, en la bodega que tiene stock', v.va.length === 1 && v.va[0].pid === 'i1' && v.va[0].a === '0002' && v.va[0].pos.length === 1 && v.va[0].pos[0].pr === 9000 && v.va[0].pos[0].conf === 2 && v.r.p_rechazar === false && v.n === 1, JSON.stringify(v));
  await ir('pedidos'); await q.click('[data-a=penNo]'); await q.click('[data-a=cfmOk]'); await q.waitForFunction(() => !window.__t.penPed().length).catch(() => {}); prueba('Portal: rechazar pide confirmación y no crea un pedido', await q.evaluate(() => window.__z.d.va.length === 1 && window.__z.resuelve.at(-1).p_rechazar === true));
  await q.evaluate(() => { window.__z.pen.push({ ...window.__z.pen[1], id: 'i3', fin: 0 }); window.__z.vivo() }); await q.waitForFunction(() => /mandó un pedido/.test(document.getElementById('tw').innerText)).catch(() => {}); prueba('Portal: un pedido nuevo avisa en vivo', /Almacén Sol mandó un pedido/.test(await q.innerText('#tw')));
  await ir('portal'); await q.click('[data-a=enlCrear]'); await q.waitForSelector('main a[href*="wa.me"]'); const wa = decodeURIComponent(await q.getAttribute('main a[href*="wa.me"]', 'href'));
  prueba('Portal: crear el enlace deja listo el mensaje de WhatsApp', wa.includes('wa.me/56912345678') && /\/pedir#AbCdEfGhIjKlMnOpQrSt12/.test(wa), wa); if (process.env.FOTO) { await q.evaluate(() => { document.getElementById('tw').innerHTML = '' }); await q.screenshot({ path: process.env.FOTO }) }
  await q.click('[data-a=enlAnular]'); await q.click('[data-a=cfmOk]'); await q.waitForSelector('[data-a=enlCrear]'); prueba('Portal: anular el enlace lo quita', !(await q.locator('main a[href*="pedir#"]').count())); await q.context().close();
  q = await equipo('bodega'); await q.waitForTimeout(400); t = await ir('inicio'); prueba('Portal: bodega no ve estos pedidos ni sus precios', !/mandó un pedido/.test(t) && !/mandó|por confirmar/.test(await ir('pedidos')) && !/Enlace/.test(await ir('portal'))); await q.context().close();
}

/* ---------- avisos al celular: activarlos, probarlos y lo que muestra el service worker (el envío lo prueban tests/avisar.js y tests/avisos.sql) ---------- */
async function avisos(b, base) {
  const IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1', errs = [];
  const abre = async ({ rol = 'admin', permiso = 'default', push = true, ua, previo = '', marca = '' } = {}) => {
    const c = await b.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true, ...(ua ? { userAgent: ua } : {}) }); await c.route(/jsdelivr|googleapis|gstatic/, r => r.abort());
    const q = await c.newPage(); q.on('pageerror', e => errs.push(e.message)); q.on('dialog', d => d.accept());
    await c.addInitScript(({ rol, permiso, push, previo, marca }) => {
      localStorage.setItem('ruta-v4-tour', '1'); localStorage.setItem('ruta-v4-auth', '1'); if (marca) localStorage.setItem('ruta-v4-avisos', marca);
      const Z = window.__z = { rpc: [], pide: permiso, resp: 'granted', clave: 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8', err: {}, sub: null, n: 0 };
      const nueva = k => ({ endpoint: 'https://fcm.googleapis.com/fcm/send/' + ++Z.n, options: { applicationServerKey: k.buffer || k }, toJSON() { return { keys: { p256dh: 'P', auth: 'A' } } }, async unsubscribe() { Z.sub = null; Z.baja = (Z.baja || 0) + 1; return true } });
      if (previo) Z.sub = nueva(new Uint8Array([1, 2, 3]));
      const reg = { pushManager: { getSubscription: async () => Z.sub, subscribe: async o => { if (!o.userVisibleOnly) throw new Error('visible'); Z.largo = o.applicationServerKey.length; return Z.sub = nueva(o.applicationServerKey) } } }, oye = [];
      Object.defineProperty(navigator, 'serviceWorker', { value: { getRegistration: async () => reg, ready: Promise.resolve(reg), register: async () => reg, addEventListener: (t, f) => oye.push(f) } }); Z.mensaje = d => oye.forEach(f => f({ data: d }));
      if (push) { window.PushManager = window.PushManager || function () {}; window.Notification = { get permission() { return Z.pide }, requestPermission: async () => Z.pide = Z.resp } } else { delete window.PushManager; delete window.Notification }
      const m = [{ empresa_id: 'e1', user_id: 'u1', email: 'a@b.cl', nombre: 'Ana', rol, empresas: { nombre: 'Mi empresa', plan: 'empresa', prueba_hasta: '2099-01-10', created_at: '2026-12-28' } }];
      const t = n => { const o = {}; for (const k of ['select', 'eq', 'order', 'limit', 'neq']) o[k] = () => o; o.maybeSingle = async () => ({ data: n === 'datos' ? { data: JSON.parse(JSON.stringify(Z.d)), version: 1, updated_at: '2026-12-29T10:00:00Z', updated_by: 'u1' } : null }); o.then = (f, g) => Promise.resolve({ data: n === 'miembros' ? m : [] }).then(f, g); return o };
      const ch = { on: () => ch, subscribe: () => ch }; let aviso;
      const mk = { createClient: () => ({ auth: { onAuthStateChange(f) { aviso = f; setTimeout(() => f('INITIAL_SESSION', { user: { id: 'u1', email: 'a@b.cl' } }), 50) }, signOut: async () => { Z.rpc.push(['salir']); aviso('SIGNED_OUT', null) } }, from: t, channel: () => ch, removeChannel() {},
        functions: { invoke: async (n, o) => { Z.rpc.push([n, o.method]); return Z.clave ? { data: { clave: Z.clave } } : { error: { message: 'x' } } } },
        rpc: async (n, a) => { if (n === 'iniciar_cuenta') { Z.d = { ...a.p_vacio, cli: { 1: { n: 'Almacén Sol', c: 'Maipú', rut: '', tel: '', lim: 0, desc: 0 } }, mats: [{ m: 'P1', d: 'Arroz', um: 'CJ', cont: '12', gr: 'ABARR', pr: 1000, cost: 1, min: 0, prov: '' }] }; return { data: 1 } }
          if (/^aviso_/.test(n)) { Z.rpc.push([n, a]); if (Z.err[n]) return { error: { code: Z.err[n], message: 'x' } } } return { data: n === 'guardar_datos' ? [{ version: 2, updated_at: '2026-12-29T10:00:00Z' }] : n === 'enlaces_ver' ? [] : null } } }) };
      Object.defineProperty(window, 'supabase', { get: () => mk, set() {} });
    }, { rol, permiso, push, previo, marca });
    await q.goto(base + '/app.html'); await q.waitForFunction(() => window.__t && document.getElementById('nube').dataset.e === 'ok'); await q.waitForTimeout(150); return q;
  };
  const dlg = q => q.evaluate(() => { const d = document.getElementById('nubev'); return d ? d.innerText : '' }), Z = (q, f) => q.evaluate(f), abreDlg = async q => { await q.evaluate(() => window.__t.go('portal')); await q.waitForTimeout(720); await q.click('[data-a=avisos]'); return dlg(q) };

  let q = await abre(), t = await abreDlg(q); prueba('Avisos: antes de activar explica qué llega y qué se ve con la pantalla bloqueada', /pantalla bloqueada/.test(t) && /Activar avisos/.test(t) && !(await Z(q, () => window.__z.rpc.length)), t);
  await Z(q, () => { window.__z.clave = '' }); await q.click('#nubev [data-m=si]'); await q.waitForFunction(() => document.querySelector('#nubev .er').textContent); prueba('Avisos: si falla la conexión lo dice y deja reintentar', /Revisa tu conexión/.test(await dlg(q)) && await q.isEnabled('#nubev [data-m=si]') && !(await Z(q, () => localStorage.getItem('ruta-v4-avisos'))));
  await Z(q, () => { window.__z.clave = 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8' }); await q.click('#nubev [data-m=si]'); await q.waitForSelector('#nubev [data-m=prueba]');
  const z = await Z(q, () => ({ r: window.__z.rpc.at(-1), l: window.__z.largo, m: localStorage.getItem('ruta-v4-avisos') })); prueba('Avisos: activar inscribe este equipo con la llave del servidor', z.r[0] === 'aviso_activar' && z.r[1].p_endpoint.endsWith('/1') && z.r[1].p_p256dh === 'P' && z.l === 65 && z.m === 'u1' && /Activados/.test(await q.innerText('main')), JSON.stringify(z));
  await q.click('#nubev [data-m=prueba]'); await q.waitForFunction(() => /Enviado/.test(document.querySelector('#nubev .okm').textContent)); const pr = await Z(q, () => window.__z.rpc.at(-1)); await Z(q, () => { window.__z.err.aviso_probar = 'RU429' }); await q.click('#nubev [data-m=prueba]'); await q.waitForFunction(() => document.querySelector('#nubev .er').textContent);
  prueba('Avisos: el aviso de prueba va a este equipo, y si se repite muy seguido pide esperar', pr[0] === 'aviso_probar' && pr[1].p_endpoint.endsWith('/1') && /Espera unos segundos/.test(await dlg(q)) && await q.evaluate(() => document.documentElement.scrollWidth <= innerWidth), JSON.stringify(pr)); if (process.env.FOTO) await q.screenshot({ path: process.env.FOTO });
  await q.click('#nubev [data-m=no]'); await q.waitForFunction(() => !document.getElementById('nubev')); const no = await Z(q, () => ({ r: window.__z.rpc.at(-1), s: window.__z.sub, m: localStorage.getItem('ruta-v4-avisos') })); prueba('Avisos: desactivar da de baja este equipo', no.r[0] === 'aviso_quitar' && !no.s && !no.m, JSON.stringify(no));
  await Z(q, () => { window.__z.resp = 'denied' }); await abreDlg(q); await q.click('#nubev [data-m=si]'); await q.waitForFunction(() => /bloqueados/.test(document.getElementById('nubev').innerText)); prueba('Avisos: si se niega el permiso explica cómo volver a darlo', /Notificaciones/.test(await dlg(q))); await q.context().close();

  q = await abre({ permiso: 'granted', previo: '1', marca: 'u1' }); let r = await Z(q, () => ({ r: window.__z.rpc, b: window.__z.baja, l: window.__z.largo })); prueba('Avisos: al volver a entrar se renuevan, también si cambió la llave del servidor', r.r.some(x => x[0] === 'aviso_activar') && r.b === 1 && r.l === 65, JSON.stringify(r));
  await Z(q, () => window.__z.mensaje({ ir: 'pedidos' })); prueba('Avisos: tocar la notificación con Ruta abierta lleva a Pedidos', await q.evaluate(() => location.hash) === '#pedidos');
  await q.click('#nube'); prueba('Avisos: también están en el menú de la cuenta', /Avisos en este equipo: activados/.test(await dlg(q))); await q.click('#nubev [data-m=salir]'); await q.waitForFunction(() => window.__z.rpc.some(x => x[0] === 'salir')); await q.waitForTimeout(100); r = await Z(q, () => ({ r: window.__z.rpc.map(x => x[0]), s: window.__z.sub, m: localStorage.getItem('ruta-v4-avisos') }));
  prueba('Avisos: al cerrar sesión este equipo deja de recibirlos', r.r.indexOf('aviso_quitar') > -1 && r.r.indexOf('aviso_quitar') < r.r.indexOf('salir') && !r.s && !r.m, JSON.stringify(r)); await q.context().close();
  q = await abre({ permiso: 'granted', previo: '1', marca: 'otra-persona' }); r = await Z(q, () => ({ r: window.__z.rpc.map(x => x[0]), s: window.__z.sub, m: localStorage.getItem('ruta-v4-avisos') })); prueba('Avisos: si los había activado otra persona en este equipo, se quitan', !r.s && !r.m && !r.r.includes('aviso_activar'), JSON.stringify(r)); await q.context().close();
  q = await abre({ push: false, ua: IPHONE }); t = await abreDlg(q); prueba('Avisos: en el iPhone explica cómo agregar Ruta al inicio', /Agregar a inicio/.test(t) && /16\.4/.test(t), t); await q.context().close();
  q = await abre({ rol: 'bodega' }); await q.click('#nube'); prueba('Avisos: bodega no los ve', !/Avisos en este equipo/.test(await dlg(q))); await q.context().close(); prueba('Avisos sin errores de JavaScript', !errs.length, errs.join(' | '));

  // --- el service worker de verdad. El navegador de las pruebas no muestra notificaciones: se anota lo que pide mostrar
  const srv = await servirRepo(), sitio = 'http://127.0.0.1:' + srv.address().port, c = await b.newContext(), p = await c.newPage();
  await p.goto(sitio + '/privacidad'); await p.evaluate(async () => { await navigator.serviceWorker.register('/sw.js'); await navigator.serviceWorker.ready }); const w = c.serviceWorkers()[0] || await c.waitForEvent('serviceworker');
  await w.evaluate(() => { self.vistos = []; self.registration.showNotification = async (t, o) => { self.vistos.push([t, o.body, o.tag, o.icon]) } });
  const llega = data => w.evaluate(async data => { self.vistos.length = 0; self.dispatchEvent(new PushEvent('push', data === null ? {} : { data })); await new Promise(r => setTimeout(r, 50)); return self.vistos }, data);
  const n1 = await llega('{"id":"i1","t":"Almacén Sol mandó un pedido","b":"$21.420 con IVA · 3 productos"}'); prueba('Avisos: la notificación muestra el cliente y el total', JSON.stringify(n1) === '[["Almacén Sol mandó un pedido","$21.420 con IVA · 3 productos","i1","/icon-192.png"]]', JSON.stringify(n1));
  const n2 = [await llega('no es json'), await llega('null'), await llega(null)]; prueba('Avisos: si llega algo ilegible igual muestra un aviso', n2.every(x => x.length === 1 && x[0][0] === 'Tienes un pedido nuevo'), JSON.stringify(n2));
  await p.addInitScript(() => navigator.serviceWorker.addEventListener('message', e => { window.__m = e.data })); await p.goto(sitio + '/app');
  const toca = () => w.evaluate(async () => { let cerrada = 0, espera; const abre = []; self.clients.openWindow = async u => { abre.push(u) }; self.dispatchEvent(Object.assign(new Event('notificationclick'), { notification: { close() { cerrada++ } }, waitUntil(x) { espera = x } })); await espera; return [cerrada, abre] });
  const t1 = await toca(); await p.waitForFunction(() => window.__m, null, { timeout: 5000 }).catch(() => {}); prueba('Avisos: al tocarla se cierra y lleva a Pedidos en la ventana abierta', t1[0] === 1 && !t1[1].length && await p.evaluate(() => window.__m && window.__m.ir) === 'pedidos', JSON.stringify(t1));
  await p.goto(sitio + '/privacidad'); const t2 = await toca(); prueba('Avisos: con Ruta cerrada, la abre en Pedidos', t2[1].join() === '/app#pedidos', JSON.stringify(t2)); await c.close(); srv.close();
}

/* ---------- pedido desde un mensaje pegado: lector de reglas, dudas, aprendizaje por cliente ---------- */
async function mensajes(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 390, false, true), pedidos = []; p.on('request', r => { if (r.method() !== 'GET') pedidos.push(r.url()) });
  const lee = (t, c = '1000100') => p.evaluate(([t, c]) => { const r = window.__t.leerPedido(t, c); return [r.L.map(x => (x.m ? x.m.slice(-1) : '?') + 'x' + x.q + (x.e === 'rev' ? '*' : '')).join(' '), r.ig.join('|')] }, [t, c]);
  /* 1 aceite CJ/12 · 2 azúcar FAR/10 · 3 harina FAR · 4 fideos CJ/20 · 5 leche CJ · 6 detergente CJ · 7 arroz grado 2 FAR · 8 yogur PAK · 9 té negro CJ. «*» = pide revisar, «?» = hay que elegir */
  const casos = [['hola buenas tardes, mándame 3 cjas de arros y 2 de aseite porfa', '7x3 1x2'], ['Buenos dias vecino\nnecesito\n3 fardos azucar\n2 harina\n1 caja de leche\nGracias', '2x3 3x2 5x1'], ['arroz 3 aceite 2 fideos 4', '7x3 1x2 4x4'], ['3 aceite 2 azucar 1 leche', '1x3 2x2 5x1'], ['Aceite (3) azucar x 2', '1x3 2x2'],
    ['dos cajas de te negro y una de yogurt', '9x2 8x1'], ['arroz grado 2 3 fardos', '7x3'], ['harina sin polvos 2 fardos', '3x2'], ['aceite 1 litro 3 cajas', '1x3'], ['24 botellas de aceite', '1x2*'], ['2 docenas de detergente', '6x6*'], ['5 kilos de azucar', '2x1*'], ['2 cajas y media de aceite', '1x2*'], ['arroz', '7x1*'], ['3 galletas', '?x3'], ['10 de leche, 5 leche', '5x10* 5x5*'],
    ['[12/30/26, 10:22:01] Rosa: 2 leche\n[12/30/26, 10:23:01] Rosa: llega antes de las 10', '5x2'], ['2 leche a las 10:30 en Av. Las Rosas 1234, $12.000', '5x2'], ['no mandes aceite, si 3 leche', '5x3'], ['no olvides 3 cajas de leche', '5x3'], ['tienes arroz?', ''], ['ya no quiero la leche', ''], ['ok gracias 👍', ''], ['constructor 2, __proto__ 3', '?x2 ?x3'], ['<img src=x onerror=alert(1)>', '?x1']];
  const mal = []; for (const [t, e] of casos) { const [g] = await lee(t); if (g !== e) mal.push(`${t} → ${g} (esperado ${e})`) } prueba(`Mensajes: lee ${casos.length} formas de pedir`, !mal.length, mal.join(' ; '));
  prueba('Mensajes: lo que no entiende como producto lo muestra, no lo esconde', (await lee('2 leche, no mandes aceite, te deposité $50.000'))[1] === '$50.000|no mandes aceite|te deposité' || /no mandes aceite/.test((await lee('2 leche, no mandes aceite'))[1]));
  const ult = await p.evaluate(() => { const v = [...window.__t.S.va].reverse().find(v => v.cli === '1000101' && !v.cancel); return v.pos.map(x => x.m.slice(-1) + 'x' + x.q) });
  const s1 = (await lee('lo de siempre', '1000101'))[0], s2 = (await lee('lo de siempre pero sin fideos y 2 de aceite', '1000101'))[0]; prueba('Mensajes: «lo de siempre» trae el último pedido, y se le puede quitar o agregar', s1 === ult.join(' ') && s2 === [...ult.filter(x => x[0] !== '4'), '1x2'].join(' '), s1 + ' / ' + s2);
  prueba('Mensajes: avisa si pide mucho más que lo habitual', (await lee('100 fardos de harina'))[0] === '3x100*');

  // --- en la pantalla
  await p.evaluate(() => window.__t.go('pedidos')); await p.click('[data-a=npPega]'); await p.waitForSelector('#np-msg'); await p.selectOption('[data-b="np.cli"]', '1000101');
  await p.fill('#np-msg', 'Hola! 3 cjas de aseite y 2 galletas, que lleguen <b>temprano</b>'); await p.click('[data-a=npLee]'); const m1 = await p.innerText('main');
  prueba('Mensajes: arma las líneas, muestra lo que escribió el cliente y pregunta lo que no encontró', /Escribió «3 cjas de aseite»/.test(m1) && /No encontré ese producto/.test(m1) && !(await p.locator('main b:text-is("temprano")').count()), m1.slice(0, 900));
  prueba('Mensajes: en el celular el producto se lee completo y nada se desborda', await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth && document.querySelector('[data-b="np.rows.0.m"]').offsetWidth > 280 && [...document.querySelectorAll('table.lr td')].every(x => x.getBoundingClientRect().right <= innerWidth))); if (process.env.FOTO) await p.screenshot({ path: process.env.FOTO, fullPage: true });
  await p.waitForTimeout(750); await p.click('[data-a=npSave]'); prueba('Mensajes: no deja guardar si falta elegir un producto', /Elige el producto de/.test(await p.innerText('#tw')) && await p.evaluate(() => location.hash === '#nuevo-pedido'));
  await p.selectOption('[data-b="np.rows.1.m"]', '100004'); prueba('Mensajes: al elegirlo dice que lo va a recordar', /La próxima vez lo entenderá solo/.test(await p.innerText('main')));
  await p.fill('[data-b="np.rows.0.q"]', '4'); await p.selectOption('[data-b="np.cli"]', '1000103'); const g = await p.evaluate(() => window.__t.ui.np.rows.map(r => r.m + 'x' + r.q)); prueba('Mensajes: cambiar de cliente vuelve a leer sin perder lo corregido', g.join() === '100001x4,100004x2', g.join()); await p.selectOption('[data-b="np.cli"]', '1000101');
  await p.waitForTimeout(750); await p.click('[data-a=npSave]'); const v = await p.evaluate(() => { const S = window.__t.S, v = S.va.at(-1); return { cli: v.cli, or: v.or, pos: v.pos.map(x => x.m + 'x' + x.q + 'x' + x.pr).join(), voc: JSON.stringify(S.voc), msg: window.__t.ui.np.msg } });
  prueba('Mensajes: guarda el pedido con los precios del cliente y sin guardar el mensaje', v.cli === '1000101' && v.or === 'Mensaje del cliente' && v.pos === '100001x4x21900,100004x2x11600' && v.msg === '', JSON.stringify(v));
  const a1 = (await lee('5 galletas', '1000101'))[0], a2 = (await lee('5 galletas', '1000103'))[0]; const a3 = (await lee('5 galletas soda', '1000101'))[0]; prueba('Mensajes: aprende cómo lo llama ese cliente; a otro, o si lo dice distinto, lo propone para revisar', a1 === '4x5' && a2 === '4x5*' && a3 === '4x5*', [a1, a2, a3, v.voc].join(' / '));
  const c = await p.evaluate(() => { const T = window.__t, S = T.S, r = m => T.leerPedido('5 galletas', '1000101').L.map(x => ({ ...x, m0: x.m, m })); T.lmAprende('1000101', r('100005')); const d = S.voc['1000101'], n = Object.keys(d).length; for (let i = 0; i < 400; i++) T.lmAprende('1000101', [{ t: 'x', fr: 'f' + i, m: '100001', m0: '' }]); const k = Object.keys(d).length; S.mats = S.mats.filter(x => x.m !== '100001'); return [Object.values(d)[0], n, k, T.leerPedido('2 f399', '1000101').L[0].m] });
  prueba('Mensajes: si lo corriges, aprende lo nuevo; guarda hasta 300 y olvida productos borrados', c[1] === 1 && c[2] === 300 && c[3] === '', JSON.stringify(c));
  prueba('Mensajes: nada sale del equipo y sin errores de JavaScript', !pedidos.length && !errs.length, pedidos.concat(errs).join(' | ')); await ctx.close();
}

/* ---------- mensaje pegado: quién escribe, para cuándo, pegar con un toque y compartir desde Android ---------- */
async function remitente(b, base) {
  const { p, ctx, errs } = await abrir(b, base, 390, false, true);
  /* hoy es miércoles 2-12-2026. Se espera: fechas | cliente (último dígito) | productos */
  const lee = t => p.evaluate(t => { const T = window.__t, M = T.lmSobre(t, ''), c = M.q && M.q.c || ''; return [[...new Set(M.F.map(x => x.f.slice(5)))].join(), M.elige ? 'elige' : c.slice(-1), T.leerPedido(M.t, c).L.map(x => (x.m ? x.m.slice(-1) : '?') + 'x' + x.q).join(' ')].join('|') }, t);
  const F = [['Hola, para el viernes 3 aceites', '12-04||1x3'], ['para mañana 2 leche y 1 azucar', '12-03||5x2 2x1'], ['necesito 2 leche pasado mañana', '12-04||5x2'], ['2 leche para hoy', '12-02||5x2'], ['para el viernes 4 cajas de aceite', '12-04||1x4'], ['para el viernes 11, 2 leche', '12-11||5x2'], ['2 leche para el miercoles', '12-09||5x2'],
    ['3 aceite para el 15', '12-15||1x3'], ['3 aceite para el 5 de enero', '01-05||1x3'], ['3 aceite para el 10/12', '12-10||1x3'], ['mándame el lunes 2 leche', '12-07||5x2'], ['2 leche\npara el sábado porfa', '12-05||5x2'], ['2 leche a más tardar el jueves', '12-03||5x2'], ['no te olvides, para el viernes 2 leche', '12-04||5x2'],
    ['para el 20 necesito 2 leche', '12-20||5x2'], ['2 leche, los paso a buscar el sábado', '12-05||5x2'], ['para el 3 aceite', '||1x3'], ['2 leche, te pago el viernes', '||5x2'], ['2 leche. Nos vemos mañana', '||5x2'], ['2 leche, hasta mañana', '||5x2'], ['1/2 caja de leche', '||5x1'], ['2 leche en la mañana', '||5x2'], ['2 leche, el lunes no abrimos', '||5x2'], ['lo mismo que el viernes pasado', '||'], ['buenos dias, 2 leche', '||5x2'], ['3 aceite 5 azucar', '||1x3 2x5'], ['2 leche para el 31 de febrero', '||5x2 ?x31'],
    ['2 leche para el viernes, 3 aceite para el lunes', '12-04,12-07||5x2 1x3']];
  const Q = [['[02/12, 10:22] Rosa: 2 leche\n[02/12, 10:23] Rosa: para mañana', '12-03|1|5x2'], ['[10:22, 1/12/2026] Rosa: 2 leche para mañana', '12-02|1|5x2'], ['[12/1/26, 10:22:01 AM] Rosa Doña: 2 leche para mañana', '12-02|1|5x2'], ['1/12/2026, 10:22 a. m. - El Fogón: 2 leche\ny 3 azucar', '|3|5x2 2x3'], ['[02/12, 10:22] Los Aromos Maipú: 2 leche', '|0|5x2'],
    ['[02/12, 10:22] Juan Pérez: 2 leche', '||5x2'], ['[02/12, 10:22] Minimarket: 2 leche', '||5x2'], ['[02/12, 10:22] Rosa: 2 leche\n[02/12, 10:23] Yo: te mando 9 azucar', '|1|5x2'], ['[02/12, 10:22] Ana: 2 leche\n[02/12, 10:23] Luis: 3 aceite', '|elige|'], ['Hola, soy la Rosa, 2 leche', '|1|5x2'], ['soy cliente nuevo, 2 leche', '||5x2'], ['[02/12, 10:22] constructor: 2 leche', '||5x2'], ['[02/12, 10:22] __proto__: 2 leche', '||5x2']];
  for (const [n, L] of [['entiende para cuándo es y no confunde pagos ni saludos', F], ['reconoce a quien escribe', Q]]) { const mal = []; for (const [t, e] of L) { const g = await lee(t); if (g !== e) mal.push(`${t.replace(/\n/g, '⏎')} → ${g} (esperado ${e})`) } prueba(`Remitente: ${n} (${L.length} casos)`, !mal.length, mal.join(' ; ')) }

  // --- pegar con un toque: contacto desconocido, se elige una vez y se recuerda
  await ctx.grantPermissions(['clipboard-read', 'clipboard-write']); const copia = t => p.evaluate(t => navigator.clipboard.writeText(t), t), np = () => p.evaluate(() => { const g = window.__t.ui.np; return { cli: g.cli, fe: g.fe, n: g.rows.filter(r => r.t).length, msg: g.msg } });
  const pega = async t => { await copia(t); await p.evaluate(() => window.__t.go('pedidos')); await p.waitForTimeout(750); await p.click('[data-a=npPega]'); await p.waitForFunction(t => window.__t.ui.np.msg === t && document.querySelector('#toast,.toast'), t); return p.innerText('main') };
  const m1 = await pega('[02/12, 10:22] Juan <i>P</i>: para el sábado 3 aceite y 2 leche'), g1 = await np(); prueba('Remitente: un toque pega, arma y pone la fecha; si no conoce al contacto no inventa el cliente', g1.cli === '' && g1.fe === '2026-12-05' && g1.n === 2 && /¿Qué cliente es\?/.test(m1) && /sábado,? 5 de diciembre/.test(m1) && !(await p.locator('main i').count()), JSON.stringify(g1) + m1.slice(0, 500));
  prueba('Remitente: en el celular nada se desborda', await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth)); if (process.env.FOTO) await p.screenshot({ path: process.env.FOTO, fullPage: true });
  const nv = () => p.evaluate(() => window.__t.S.va.length), n0 = await nv(); await p.waitForTimeout(750); await p.click('[data-a=npSave]'); prueba('Remitente: sin cliente no se guarda', /Elige el cliente/.test(await p.innerText('#tw')) && await nv() === n0);
  await p.selectOption('[data-b="np.cli"]', '1000102'); await p.waitForTimeout(750); await p.click('[data-a=npSave]'); const v = await p.evaluate(() => { const v = window.__t.S.va.at(-1); return v.cli + ' ' + v.fe }); prueba('Remitente: guarda con el cliente elegido y la fecha pedida', v === '1000102 2026-12-05', v);
  await pega('[02/12, 11:00] Juan <i>P</i>: 1 leche'); const g2 = await np(); prueba('Remitente: la próxima vez reconoce al contacto, y la fecha del mensaje anterior no se queda', g2.cli === '1000102' && g2.n === 1 && g2.fe === '2026-12-04', JSON.stringify(g2));

  // --- no pisa lo que la persona eligió
  await p.selectOption('[data-b="np.cli"]', '1000103'); await p.fill('[data-b="np.fe"]', '2026-12-20'); await p.fill('#np-msg', '[02/12, 11:00] Rosa: para el viernes 1 leche'); await p.waitForTimeout(750); await p.click('[data-a=npLee]'); const m3 = await p.innerText('main'), g3 = await np();
  prueba('Remitente: si ya elegiste cliente y fecha no los cambia, te avisa', g3.cli === '1000103' && g3.fe === '2026-12-20' && /parece ser otro cliente/.test(m3) && /sería el viernes/.test(m3), JSON.stringify(g3));
  await p.click('[data-a=npCli]'); prueba('Remitente: el botón cambia al cliente del mensaje', (await np()).cli === '1000101');
  await pega('[02/12, 10:22] Ana: 2 leche\n[02/12, 10:23] Luis: 3 aceite'); const g4 = await np(); await p.waitForTimeout(750); await p.click('[data-a=npDe][data-v=Luis]'); const m5 = await p.innerText('main'), r5 = await p.evaluate(() => window.__t.ui.np.rows.map(r => r.m + 'x' + r.q).join());
  prueba('Remitente: con varias personas pregunta de quién es y lee solo sus mensajes', g4.n === 0 && g4.cli === '' && g4.fe === '2026-12-04' && r5 === '100001x3' && /No leí los mensajes de:\s*Ana/.test(m5), JSON.stringify(g4) + r5);
  const fut = await p.evaluate(() => { const T = window.__t, S = T.S; S.quien = { rosa: '9999999' }; const a = T.lmQuien('Rosa').c; S.cli['1000104'].tel = '9 8765 4321'; return [a, T.lmQuien('+56 9 8765 4321').c, T.lmQuien('+56 9 1111 1111').c] }); prueba('Remitente: reconoce el número si está en la ficha, y olvida clientes borrados', fut.join() === '1000101,1000104,', fut.join());
  prueba('Remitente: sin errores de JavaScript', !errs.length, errs.join(' | ')); await ctx.close();

  // --- sin permiso para leer lo copiado, se puede pegar a mano
  const c2 = await abrir(b, base, 390, false, true); await c2.p.evaluate(() => { navigator.clipboard.readText = () => Promise.reject(new Error('no')); window.__t.go('pedidos') }); await c2.p.click('[data-a=npPega]'); await c2.p.waitForSelector('#np-msg'); await c2.p.click('[data-a=npPortapapeles]'); await c2.p.waitForSelector('.toast');
  prueba('Remitente: si el navegador no deja leer lo copiado, explica cómo pegar', /Mantén apretado/.test(await c2.p.innerText('#tw')) && !c2.errs.length, c2.errs.join()); await c2.ctx.close();

  // --- compartir desde Android: lo recibe el service worker y no llega al servidor
  const srv = await servirRepo(), o = 'http://127.0.0.1:' + srv.address().port, llegan = []; srv.on('request', q => { if (q.method !== 'GET' || /compartir|leche/.test(q.url)) llegan.push(q.method + ' ' + q.url) });
  const c3 = await b.newContext(), q = await c3.newPage(); await q.addInitScript(() => { localStorage.setItem('ruta-v4-nube-no', '1'); localStorage.setItem('ruta-v4-tour', '1') }); await q.goto(o + '/app'); await q.evaluate(async () => { await navigator.serviceWorker.register('/sw.js'); await navigator.serviceWorker.ready; if (!navigator.serviceWorker.controller) await new Promise(r => navigator.serviceWorker.addEventListener('controllerchange', r, { once: true })) });
  await q.evaluate(() => { const f = document.createElement('form'); f.method = 'POST'; f.action = '/compartir'; f.enctype = 'multipart/form-data'; f.innerHTML = '<textarea name="texto">Hola 2 leche para mañana</textarea>'; document.body.appendChild(f); f.submit() });
  await q.waitForSelector('#np-msg'); const t3 = await q.inputValue('#np-msg'), h3 = await q.evaluate(async () => [location.hash, !!(await caches.match('/_compartido'))].join()); prueba('Compartir: el mensaje llega al pedido nuevo, se borra del teléfono y no pasa por el servidor', t3 === 'Hola 2 leche para mañana' && h3 === '#nuevo-pedido,false' && !llegan.length, [t3, h3, llegan].join(' / ')); await c3.close(); srv.close();
}

const G = { humo, tactil, sitio, remuneraciones, archivos, folios, proveedores, importar, numeros, precios, metas, permisos, criticas, nube, dospasos, errores, portal, avisos, mensajes, remitente };
if (GRUPO === '--grupos') { console.log(Object.keys(G).join('\n')); fs.rmSync(TMP, { recursive: true, force: true }); process.exit(0) }
if (GRUPO && !G[GRUPO]) { console.error(`No existe el grupo «${GRUPO}».`); process.exit(2) }

(async () => {
  copiaConGancho();
  const srv = await servir(), base = 'http://127.0.0.1:' + srv.address().port;
  // el entorno puede tener un proxy de salida: el servidor local se pide directo
  const b = await chromium.launch({ args: ['--proxy-bypass-list=127.0.0.1;localhost'] });
  try {
    for (const [k, f] of Object.entries(G)) if (!GRUPO || GRUPO === k) try { await f(b, base) } catch (e) { prueba(`El grupo «${k}» llega hasta el final`, false, String(e.message).split('\n')[0]) }
  } finally { await b.close(); srv.close(); fs.rmSync(TMP, { recursive: true, force: true }) }
  for (const x of res) console.log(`${x.c ? 'PASA ' : 'FALLA'} · ${x.n}${x.d ? ' · ' + x.d : ''}`);
  const f = res.filter(x => !x.c).length;
  console.log(`\n${res.length - f}/${res.length} pruebas pasan`);
  process.exit(f ? 1 : 0);
})().catch(e => { console.error(e); process.exit(2) });
