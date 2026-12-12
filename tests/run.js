#!/usr/bin/env node
/* Pruebas de navegador de Ruta ERP (Playwright, sin dependencias nuevas).
   Uso:  node tests/run.js            → todas
         node tests/run.js humo       → solo las de un grupo (humo | tactil | sitio | remuneraciones | archivos | folios | proveedores | importar)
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
  const gancho = 'window.__t={get S(){return S},set S(v){S=v},liqCalc,go,render,ui,R,remArch,remT,remGenMes,TREM,dteTimbrar,DTE,setSii:f=>{siiFn=f},setCert:c=>{CERT=c},setTok:t=>{TOKEN=t},recSubir,ACT_SII,rutN,finCalc,licMes,remDias,habiles,ferSin,afc11,recACxp,f29Mes,f29Rem,licBase,afIngreso,polE,POL_DEF,afTr,dj1887,ACT,SCAN,EQ,vRemun,vLiq,SUS,setNemp:v=>{NEMP=v}};\n';
  fs.writeFileSync(path.join(TMP, 'app.html'), s.slice(0, i) + gancho + s.slice(i));
}

function servir() {
  return new Promise(ok => {
    const srv = http.createServer((req, res) => {
      const f = path.join(TMP, decodeURIComponent(req.url.split('?')[0].split('#')[0]).replace(/^\/+/, '') || 'app.html');
      fs.readFile(f, (e, d) => { if (e) { res.writeHead(404); res.end(); return } res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }); res.end(d) });
    });
    srv.listen(0, '127.0.0.1', () => ok(srv));
  });
}

/* servidor del repositorio tal cual, como Vercel con cleanUrls (/app → app.html), para probar el sitio público */
const TIPOS = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.png': 'image/png', '.webmanifest': 'application/manifest+json', '.json': 'application/json' };
function servirRepo() {
  return new Promise(ok => {
    const srv = http.createServer((req, res) => {
      let u = decodeURIComponent(req.url.split('?')[0].split('#')[0]).replace(/^\/+/, '') || 'index.html';
      if (!path.extname(u)) u += '.html';
      const f = path.join(RAIZ, u);
      if (!f.startsWith(RAIZ)) { res.writeHead(403); res.end(); return }
      fs.readFile(f, (e, d) => { if (e) { res.writeHead(404); res.end(); return } res.writeHead(200, { 'Content-Type': TIPOS[path.extname(f)] || 'application/octet-stream' }); res.end(d) });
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
async function sitio(b) {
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
    const usados = new Map([[5, 'otro documento']]), pedidos = [];
    T.setSii(async x => {
      pedidos.push(x.accion + ':' + x.folio);
      const MSG = { sin_caf: 'la llave de esos folios no está guardada en línea.', folio_usado: 'ese folio ya se usó.' };
      const err = (code, j) => { const e = new Error(MSG[code] || code); e.code = code; e.j = j || {}; return e }; // como siiFn
      if (x.accion !== 'timbrar') throw err('accion');
      if (x.folio === 20) throw err('sin_caf');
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

(async () => {
  copiaConGancho();
  const srv = await servir(), base = 'http://127.0.0.1:' + srv.address().port;
  // el entorno puede tener un proxy de salida: el servidor local se pide directo
  const b = await chromium.launch({ args: ['--proxy-bypass-list=127.0.0.1;localhost'] });
  const G = { humo, tactil, sitio, remuneraciones, archivos, folios, proveedores, importar, numeros };
  try {
    for (const [k, f] of Object.entries(G)) if (!GRUPO || GRUPO === k) await f(b, base);
  } finally { await b.close(); srv.close(); fs.rmSync(TMP, { recursive: true, force: true }) }
  for (const x of res) console.log(`${x.c ? 'PASA ' : 'FALLA'} · ${x.n}${x.d ? ' · ' + x.d : ''}`);
  const f = res.filter(x => !x.c).length;
  console.log(`\n${res.length - f}/${res.length} pruebas pasan`);
  process.exit(f ? 1 : 0);
})().catch(e => { console.error(e); process.exit(2) });
