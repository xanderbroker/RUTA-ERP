#!/usr/bin/env node
/* Prueba la acción «timbrar» de supabase/functions/sii con una base de datos simulada (no llama al SII ni a Supabase).
   Necesita Node 22.13+ y node-forge:  npm i --no-save node-forge@1.4.4 && node tests/sii-timbrar.js */
const fs = require('fs'), path = require('path'), { stripTypeScriptTypes } = require('module'), forge = require('node-forge');
const src = stripTypeScriptTypes(fs.readFileSync(path.join(__dirname, '..', 'supabase', 'functions', 'sii', 'index.ts'), 'utf8')).replace(/^import .*$/gm, '');

const kp = forge.pki.rsa.generateKeyPair({ bits: 512, e: 3 }), pem = forge.pki.privateKeyToPem(kp.privateKey);
const EMP = '00000000-0000-0000-0000-00000000000e';
let rol = 'ventas', reserva = 'ok', llamadas = [], atender;
const fila = t => ({ miembros: { rol }, empresas: { prueba_hasta: new Date(Date.now() + 864e5).toISOString(), pagado_hasta: null }, caf_llaves: { rsask: pem, modulo: 'TU9E' } })[t];
const createClient = () => ({
  auth: { getUser: async () => ({ data: { user: { id: 'u1' } } }) },
  from: t => { const q = {}; for (const m of ['select', 'eq', 'lte', 'gte']) q[m] = () => q; q.single = q.maybeSingle = async () => ({ data: fila(t) }); return q },
  rpc: async (f, a) => { llamadas.push([f, a]); return { data: f === 'folio_libre' ? 12 : reserva } },
});
new Function('Deno', 'createClient', 'forge', src)({ env: { get: () => 'x' }, serve: f => { atender = f } }, createClient, forge);

const dd = '<DD><RE>76000000-0</RE><TD>33</TD><F>7</F><FE>2026-12-02</FE><RR>11111111-1</RR><RSR>R</RSR><MNT>1190</MNT><IT1>P</IT1><CAF version="1.0"><DA><RE>76000000-0</RE><RS>E</RS><TD>33</TD><RNG><D>1</D><H>50</H></RNG><RSAPK><M>TU9E</M><E>Aw==</E></RSAPK></DA></CAF><TSTED>2026-12-02T10:00:00</TSTED></DD>';
const pedir = async (x = {}) => { llamadas = []; const r = await atender(new Request('http://x', { method: 'POST', body: JSON.stringify({ empresa_id: EMP, amb: 'cert', accion: 'timbrar', td: 33, folio: 7, dd, k: 'fac', n: '900', ...x }) })); return { s: r.status, j: await r.json() } };
let ok = 0, mal = 0; const chk = (n, c, d = '') => { c ? ok++ : mal++; console.log((c ? 'PASA ' : 'FALLA') + ' · ' + n + (c ? '' : ' · ' + d)) };

(async () => {
  let r = await pedir(); const a = llamadas[0] || [];
  const md = forge.md.sha1.create(); md.update(dd, 'raw');
  chk('documento guardado: firma el timbre', r.s === 200 && kp.publicKey.verify(md.digest().getBytes(), forge.util.decode64(r.j.frmt)), JSON.stringify(r));
  chk('la reserva lleva el documento y lo que dice el timbre', a[0] === 'reservar_folio_doc' && [a[1].p_k, a[1].p_n, a[1].p_fe, a[1].p_rr, a[1].p_mnt, a[1].p_folio].join() === 'fac,900,2026-12-02,11111111-1,1190,7', JSON.stringify(a));
  r = await pedir({ k: undefined, n: undefined }); chk('sin decir qué documento es: no reserva', r.s === 409 && r.j.error === 'sin_doc' && !llamadas.length, JSON.stringify(r));
  reserva = 'sin_doc'; r = await pedir(); chk('documento no guardado: no firma', r.s === 409 && r.j.error === 'sin_doc' && !r.j.frmt, JSON.stringify(r));
  reserva = 'propio:4'; r = await pedir(); chk('el documento ya tenía folio: responde ese', r.s === 409 && r.j.error === 'folio_usado' && r.j.propio === 4, JSON.stringify(r));
  reserva = 'usado'; r = await pedir(); chk('folio de otro documento: responde el siguiente libre', r.s === 409 && r.j.libre === 12, JSON.stringify(r));
  reserva = null; r = await pedir(); chk('respuesta inesperada de la base: no firma', r.s === 502 && !r.j.frmt, JSON.stringify(r));
  reserva = 'ok'; rol = 'bodega'; r = await pedir(); chk('bodega completa el timbre pendiente de una factura guardada', r.s === 200, JSON.stringify(r));
  rol = 'ventas'; r = await pedir({ folio: 8 }); chk('folio distinto al del timbre: no reserva', r.s === 400 && !llamadas.length, JSON.stringify(r));
  console.log(`\n${ok}/${ok + mal} pruebas pasan`); process.exit(mal ? 1 : 0);
})();
