#!/usr/bin/env node
/* Prueba supabase/functions/avisar: el cifrado con el ejemplo de la norma (RFC 8291) y el envío con una base y un servicio de avisos simulados.
   No se conecta a internet. Necesita Node 22.13+:  node tests/avisar.js */
const fs = require('fs'), path = require('path'), { stripTypeScriptTypes } = require('module'), DIR = path.join(__dirname, '..', 'supabase', 'functions', 'avisar');
let ok = 0, mal = 0; const chk = (n, c, d = '') => { c ? ok++ : mal++; console.log((c ? 'PASA ' : 'FALLA') + ' · ' + n + (c ? '' : ' · ' + d)) };
const S = crypto.subtle, EC = { name: 'ECDH', namedCurve: 'P-256' };

(async () => {
  const P = await import('data:text/javascript;base64,' + fs.readFileSync(path.join(DIR, 'push.js')).toString('base64'));
  // RFC 8291, sección 5
  const pub = 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8', xy = P.de64(pub), jwk = { kty: 'EC', crv: 'P-256', x: P.b64(xy.slice(1, 33)), y: P.b64(xy.slice(33)), ext: true };
  const par = { privateKey: await S.importKey('jwk', { ...jwk, d: 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw' }, EC, true, ['deriveBits']), publicKey: await S.importKey('jwk', jwk, EC, true, []) };
  const c = await P.cifrar('When I grow up, I want to be a watermelon', 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4', 'BTBZMqHH6r4Tts7J_aSIgg', { sal: P.de64('DGv6ra1nlYgDCS1FRnbzlw'), par });
  chk('cifra igual que el ejemplo de la norma', P.b64(c) === 'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN', P.b64(c));
  for (const [u, si] of [['https://fcm.googleapis.com/fcm/send/x', 1], ['https://web.push.apple.com/x', 1], ['https://updates.push.services.mozilla.com/x', 1], ['https://wns2-par02p.notify.windows.com/x', 1],
    ['http://fcm.googleapis.com/x', 0], ['https://fcm.googleapis.com.malo.cl/x', 0], ['https://malo.cl/fcm.googleapis.com', 0], ['https://127.0.0.1/x', 0], ['https://a@fcm.googleapis.com/x', 0], ['https://fcm.googleapis.com:8443/x', 0], ['https://xpush.apple.com/x', 0], ['nada', 0]])
    if (P.destinoOk(u) !== !!si) chk('destino ' + u, false); chk('solo manda a servicios de avisos conocidos', !mal);

  // un celular inventado, que sabe abrir lo que recibe
  const cel = await S.generateKey(EC, true, ['deriveBits']), p256dh = P.b64(await S.exportKey('raw', cel.publicKey)), auth = P.b64(crypto.getRandomValues(new Uint8Array(16)));
  const hk = async (salt, m, info, n) => new Uint8Array(await S.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt, info }, await S.importKey('raw', m, 'HKDF', false, ['deriveBits']), n * 8)), T = s => new TextEncoder().encode(s);
  const abrir = async b => { const sal = b.slice(0, 16), suya = b.slice(21, 86), com = await S.deriveBits({ name: 'ECDH', public: await S.importKey('raw', suya, EC, false, []) }, cel.privateKey, 256);
    const ikm = await hk(P.de64(auth), com, Buffer.concat([T('WebPush: info\0'), P.de64(p256dh), suya]), 32), k = await S.importKey('raw', await hk(sal, ikm, T('Content-Encoding: aes128gcm\0'), 16), 'AES-GCM', false, ['decrypt']);
    const t = Buffer.from(await S.decrypt({ name: 'AES-GCM', iv: await hk(sal, ikm, T('Content-Encoding: nonce\0'), 12) }, k, b.slice(86))); return JSON.parse(t.subarray(0, t.lastIndexOf(2)).toString()) };

  let guardada = null, dir = '', aviso = null, tomados = [], olvidados = [], enviados = [], respuestas = {}, atender, creadas = 0, errores = 0;
  const createClient = (u, k) => ({ rpc: async (f, a) => {
    if (k !== 'servicio') return { error: { code: '42501' } };
    if (f === 'aviso_llave') { if (a.p_publica && !guardada) { guardada = { publica: a.p_publica, privada: a.p_privada }; creadas++ } dir = a.p_url; return { data: guardada } }
    if (f === 'aviso_tomar') { tomados.push(a.p_id); const x = aviso; aviso = null; return { data: x } }
    if (f === 'aviso_olvidar') { olvidados.push(...a.p_endpoints); return { data: null } } } });
  const fetchDe = async (u, o) => { enviados.push([u, o]); const r = respuestas[u]; const s = Array.isArray(r) ? r.shift() : r ?? 201; if (s === 'corta') throw new Error('red'); return new Response(null, { status: s }) };
  const src = stripTypeScriptTypes(fs.readFileSync(path.join(DIR, 'index.ts'), 'utf8')).replace(/^import .*$/gm, ''), real = globalThis.fetch; globalThis.fetch = fetchDe;
  new Function('Deno', 'createClient', 'mandar', 'nuevaLlave', 'console', src)({ env: { get: k => ({ SUPABASE_URL: 'https://p.supabase.co', SUPABASE_SERVICE_ROLE_KEY: 'servicio' })[k] }, serve: f => { atender = f } }, createClient, P.mandar, P.nuevaLlave, { log() {}, error() { errores++ } });
  const ID = '11111111-2222-3333-4444-555555555555', E = x => ({ endpoint: 'https://fcm.googleapis.com/fcm/send/' + x, p256dh, auth }), pide = async (m, b) => { enviados = []; olvidados = []; const r = await atender(new Request('https://p.supabase.co/functions/v1/avisar', { method: m, body: b })); return { s: r.status, j: await r.json().catch(() => null) } };

  let r = await pide('GET'), r2 = await pide('GET'); chk('crea su llave una sola vez y entrega solo la parte pública', creadas === 1 && r.j.clave === guardada.publica && r2.j.clave === r.j.clave && Object.keys(r.j).join() === 'clave' && P.de64(r.j.clave).length === 65 && dir === 'https://p.supabase.co/functions/v1/avisar', JSON.stringify(r));
  for (const b of ['', '{}', '{"id":"x"}', '{"id":"' + ID + '\' or 1=1"}']) { r = await pide('POST', b); if (r.s !== 400) chk('número inválido: ' + b, false) } chk('sin un número de pedido válido no consulta la base', !tomados.length);
  r = await pide('POST', JSON.stringify({ id: ID })); chk('un número que no existe o ya se avisó no manda nada', r.s === 200 && !enviados.length);
  aviso = { tipo: 'pedido', cliente: 'Almacén Sol', neto: 18000, n: 3, empresa: 'Distribuidora Ñandú', equipos: [E('uno'), { ...E('dos'), varias: true }] }; r = await pide('POST', JSON.stringify({ id: ID }));
  const m = await Promise.all([...enviados].sort((a, b) => a[0] < b[0] ? 1 : -1).map(async ([, o]) => abrir(o.body)));/* salen a la vez: se ordenan (uno, dos) */ chk('el celular abre el aviso con el cliente y el total', m[0].t === 'Almacén Sol mandó un pedido' && m[0].b === '$21.420 con IVA · 3 productos' && m[1].b.endsWith(' · Distribuidora Ñandú') && m[0].id === ID, JSON.stringify(m));
  chk('la respuesta no cuenta nada del pedido', JSON.stringify(r.j) === '{"ok":true}');
  const h = enviados[0][1].headers, [, t, k] = h.Authorization.match(/^vapid t=([^,]+), k=(.+)$/), [a1, a2, a3] = t.split('.'), cu = JSON.parse(Buffer.from(a2, 'base64url'));
  const val = await S.verify({ name: 'ECDSA', hash: 'SHA-256' }, await S.importKey('raw', P.de64(k), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']), P.de64(a3), T(a1 + '.' + a2));
  chk('la firma es válida, dura menos de un día y es para ese servicio', val && cu.aud === 'https://fcm.googleapis.com' && cu.exp - Date.now() / 1000 < 86400 && cu.exp > Date.now() / 1000 && cu.sub === 'https://ruta-erp.vercel.app', JSON.stringify(cu));
  chk('el servicio de avisos no puede leer el texto', !enviados.some(([, o]) => Buffer.from(o.body).includes('Sol')) && h['Content-Encoding'] === 'aes128gcm' && +h.TTL > 0 && enviados[0][1].redirect === 'manual');
  respuestas = { [E('uno').endpoint]: 410, [E('dos').endpoint]: ['corta', 201], [E('tres').endpoint]: 403 }; aviso = { tipo: 'pedido', cliente: null, neto: 1000, n: 1, equipos: [E('uno'), E('dos'), E('tres'), { ...E('x'), endpoint: 'https://malo.cl/x' }] }; await pide('POST', JSON.stringify({ id: ID }));
  chk('olvida los equipos que ya no existen y reintenta los que no respondieron', olvidados.join() === [E('uno').endpoint, 'https://malo.cl/x'].join() && enviados.filter(([u]) => u.endsWith('dos')).length === 2 && !enviados.some(([u]) => u.includes('malo')), JSON.stringify([olvidados, enviados.map(x => x[0])]));
  respuestas = {}; aviso = { tipo: 'prueba', equipos: [E('uno')] }; await pide('POST', JSON.stringify({ id: ID })); chk('aviso de prueba', (await abrir(enviados[0][1].body)).t === 'Los avisos funcionan' && !errores);
  globalThis.fetch = real; console.log(`\n${ok}/${ok + mal} pruebas pasan`); process.exit(mal ? 1 : 0);
})();
