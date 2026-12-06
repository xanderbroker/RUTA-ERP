#!/usr/bin/env node
/* Prueba que el timbre que firma la función «sii» del servidor es idéntico al que firma el navegador.
   Necesita node-forge (la misma librería que usan la app y el servidor):  npm i --no-save node-forge@1.4.4 && node tests/firma-servidor.js */
const fs = require('fs'), forge = require('node-forge');
global.forge = forge;
const app = fs.readFileSync(process.argv[2] || require('path').join(__dirname, '..', 'app.html'), 'utf8');
const i = app.indexOf('const DTE=(()=>{'), j = app.indexOf('})();', app.indexOf('return{NS,lat', i)) + 5;
const DTE = new Function(app.slice(i, j) + '\nreturn DTE;')();

// ---- copia exacta de las funciones del servidor ----
const tag = (xml, t) => { const m = xml.match(new RegExp(`<(?:[\\w]+:)?${t}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:[\\w]+:)?${t}>`)); return m ? m[1].trim() : ""; };
function modulos(key) { let h = key.n.toString(16); return [forge.util.encode64(forge.util.hexToBytes(h.length % 2 ? "0" + h : h)), forge.util.encode64(forge.util.hexToBytes(h.padStart(2, "0")))]; }
function firmarSha1(pem, texto) { const md = forge.md.sha1.create(); md.update(texto, "raw"); return forge.util.encode64(forge.pki.privateKeyFromPem(pem).sign(md)); }
function sha1Hex(texto) { const md = forge.md.sha1.create(); md.update(texto, "raw"); return md.digest().toHex(); }

let ok = 0, mal = 0; const chk = (n, c, d = '') => { c ? ok++ : mal++; console.log((c ? 'PASA ' : 'FALLA') + ' · ' + n + (d ? ' · ' + d : '')); };

// CAF de prueba con una llave nueva (el SII usa RSA 512)
const kp = forge.pki.rsa.generateKeyPair({ bits: 512, e: 3 });
const pem = forge.pki.privateKeyToPem(kp.privateKey);
const n64 = forge.util.encode64(forge.util.hexToBytes((h => h.length % 2 ? '0' + h : h)(kp.publicKey.n.toString(16))));
const cafXml = `<?xml version="1.0"?><AUTORIZACION><CAF version="1.0"><DA><RE>76000000-0</RE><RS>EMPRESA DE PRUEBA &amp; CIA</RS><TD>33</TD><RNG><D>1</D><H>50</H></RNG><FA>2026-12-01</FA><RSAPK><M>${n64}</M><E>Aw==</E></RSAPK><IDK>100</IDK></DA><FRMA algoritmo="SHA1withRSA">ZmFrZQ==</FRMA></CAF><RSASK>${pem}</RSASK><RSAPUBK>x</RSAPUBK></AUTORIZACION>`;
const caf = DTE.caf(cafXml);
chk('el navegador lee el CAF de prueba', caf.td === 33 && caf.d === 1 && caf.h === 50);

const d = { td: 33, folio: 7, fecha: '2026-12-06', emisor: { rut: '76000000-0', rs: 'Empresa de prueba & Cía', giro: 'Comercio', acteco: ['463020'], dir: 'Calle 1', cmna: 'Santiago' },
  receptor: { rut: '11111111-1', rs: 'Cliente «Ñandú» Ltda.', giro: 'Retail', dir: 'Av 2', cmna: 'Ñuñoa' }, items: [{ cod: 'A1', nom: 'Producto con acento é y "comillas"', qty: 3, prc: 1990.5, und: 'UN' }], refs: [] };
const ts = '2026-12-06T10:11:12';

const local = DTE.timbre(d, caf, ts);
const t = DTE.timbreDD(d, caf, ts);
const frmtServ = firmarSha1(caf.pem, t.s);
const tedServ = DTE.tedFin(t, frmtServ);
chk('timbre del servidor = timbre del navegador', tedServ === local.ted);
chk('la firma verifica con la llave pública del CAF', (() => { const md = forge.md.sha1.create(); md.update(t.s, 'raw'); return kp.publicKey.verify(md.digest().getBytes(), forge.util.decode64(frmtServ)); })());

// lo que revisa el servidor antes de firmar
const cafIn = tag(t.s, 'CAF');
chk('servidor: el DD es <DD>…</DD>', /^<DD>[\s\S]*<\/DD>$/.test(t.s));
chk('servidor: RE/TD/F del DD', tag(t.s, 'RE') === '76000000-0' && +tag(t.s, 'TD') === 33 && +tag(t.s, 'F') === 7, `${tag(t.s, 'RE')} ${tag(t.s, 'TD')} ${tag(t.s, 'F')}`);
chk('servidor: rango y RE del CAF dentro del DD', +tag(cafIn, 'D') === 1 && +tag(cafIn, 'H') === 50 && tag(cafIn, 'RE') === '76000000-0' && +tag(cafIn, 'TD') === 33);
chk('servidor: módulo del CAF en el DD = módulo de la llave', modulos(forge.pki.privateKeyFromPem(caf.pem)).includes(tag(cafIn, 'M').replace(/\s/g, '')));
chk('servidor: módulo del CAF subido (caf_subir) = llave', modulos(forge.pki.privateKeyFromPem(caf.pem)).includes(tag(caf.caf, 'M').replace(/\s/g, '')) && /^<CAF[\s>][\s\S]*<\/CAF>$/.test(caf.caf));
chk('servidor: misma hora de timbre → misma huella (reintento idempotente)', sha1Hex(DTE.timbreDD(d, caf, ts).s) === sha1Hex(t.s));
chk('servidor: otro documento con el mismo folio → otra huella', sha1Hex(DTE.timbreDD({ ...d, items: [{ ...d.items[0], qty: 4 }] }, caf, ts).s) !== sha1Hex(t.s));

// el documento completo (firmado con un certificado de prueba) es igual con cualquiera de los dos timbres
const ck = forge.pki.rsa.generateKeyPair({ bits: 1024, e: 0x10001 }), c = forge.pki.createCertificate();
c.publicKey = ck.publicKey; c.serialNumber = '01'; c.validity.notBefore = new Date(); c.validity.notAfter = new Date(Date.now() + 864e5);
c.setSubject([{ name: 'commonName', value: 'Prueba 12345678-5' }]); c.setIssuer([{ name: 'commonName', value: 'Prueba' }]); c.sign(ck.privateKey);
const p12 = forge.asn1.toDer(forge.pkcs12.toPkcs12Asn1(ck.privateKey, [c], 'clave')).getBytes();
const cer = DTE.cert(p12, 'clave');
const docLocal = DTE.documento(d, caf, cer, ts, local.ted), docServ = DTE.documento(d, caf, cer, ts, tedServ);
chk('documento firmado idéntico con timbre local o del servidor', docLocal.xml === docServ.xml);
// sin llave en el navegador (como queda con cuenta en línea), el documento se arma igual con el timbre del servidor
const cafSinLlave = { ...caf }; delete cafSinLlave.pem;
chk('sin la llave del CAF en el navegador se arma el documento', DTE.documento(d, cafSinLlave, cer, ts, tedServ).xml === docLocal.xml);
let lanza = false; try { DTE.timbre(d, cafSinLlave, ts) } catch (e) { lanza = true }
chk('sin la llave, el navegador no puede timbrar solo', lanza);
console.log(`\n${ok}/${ok + mal} pruebas pasan`); process.exit(mal ? 1 : 0);
