// Web Push sin librerías: cifra el aviso para un celular (RFC 8291, aes128gcm) y lo firma con la llave del servidor (VAPID, RFC 8292).
// Solo usa WebCrypto, así que corre igual en Deno y en Node (tests/avisar.js lo prueba con el ejemplo de la norma).
const te = new TextEncoder();
export const b64 = (u) => btoa(String.fromCharCode(...new Uint8Array(u))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
export const de64 = (s) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const junta = (...a) => { const r = new Uint8Array(a.reduce((n, x) => n + x.length, 0)); let i = 0; for (const x of a) { r.set(x, i); i += x.length } return r };
const ECDH = { name: "ECDH", namedCurve: "P-256" }, ECDSA = { name: "ECDSA", namedCurve: "P-256" };

// solo se manda a los servicios de avisos conocidos: nunca a una dirección cualquiera
export const destinoOk = (e) => {
  try {
    const u = new URL(e);
    return u.protocol === "https:" && !u.port && !u.username && /^(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)*push\.apple\.com|([a-z0-9-]+\.)*notify\.windows\.com)$/.test(u.hostname);
  } catch { return false }
};

export async function nuevaLlave() {
  const k = await crypto.subtle.generateKey(ECDSA, true, ["sign", "verify"]);
  return { publica: b64(await crypto.subtle.exportKey("raw", k.publicKey)), privada: await crypto.subtle.exportKey("jwk", k.privateKey) };
}

async function hkdf(sal, material, info, largo) {
  const k = await crypto.subtle.importKey("raw", material, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt: sal, info }, k, largo * 8));
}

// «fijo» (sal y par de llaves) solo lo usa la prueba con el ejemplo de la norma
export async function cifrar(texto, p256dh, auth, fijo) {
  const suya = de64(p256dh), sal = fijo ? fijo.sal : crypto.getRandomValues(new Uint8Array(16));
  const par = fijo ? fijo.par : await crypto.subtle.generateKey(ECDH, true, ["deriveBits"]);
  const mia = new Uint8Array(await crypto.subtle.exportKey("raw", par.publicKey));
  const comun = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: await crypto.subtle.importKey("raw", suya, ECDH, false, []) }, par.privateKey, 256));
  const ikm = await hkdf(de64(auth), comun, junta(te.encode("WebPush: info\0"), suya, mia), 32);
  const cek = await hkdf(sal, ikm, te.encode("Content-Encoding: aes128gcm\0"), 16), nonce = await hkdf(sal, ikm, te.encode("Content-Encoding: nonce\0"), 12);
  const k = await crypto.subtle.importKey("raw", cek, "AES-GCM", false, ["encrypt"]);
  const c = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, k, junta(te.encode(texto), new Uint8Array([2]))));
  return junta(sal, new Uint8Array([0, 0, 16, 0, mia.length]), mia, c);
}

export async function firma(endpoint, llave, sitio, ahora = Date.now()) {
  const j = (o) => b64(te.encode(JSON.stringify(o)));
  const t = j({ typ: "JWT", alg: "ES256" }) + "." + j({ aud: new URL(endpoint).origin, exp: Math.floor(ahora / 1000) + 12 * 3600, sub: sitio });
  const k = await crypto.subtle.importKey("jwk", llave.privada, ECDSA, false, ["sign"]);
  return `vapid t=${t}.${b64(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, k, te.encode(t)))}, k=${llave.publica}`;
}

// devuelve el código de respuesta del servicio de avisos (0 si no respondió)
export async function mandar(equipo, texto, llave, sitio) {
  if (!destinoOk(equipo.endpoint)) return 410;
  try {
    const r = await fetch(equipo.endpoint, {
      method: "POST", redirect: "manual", signal: AbortSignal.timeout(10000), body: await cifrar(texto, equipo.p256dh, equipo.auth),
      headers: { "Authorization": await firma(equipo.endpoint, llave, sitio), "Content-Encoding": "aes128gcm", "Content-Type": "application/octet-stream", "TTL": "14400", "Urgency": "high" },
    });
    // si el servicio lo rechaza por otra razón que «ese equipo ya no existe», queda anotado el motivo (una palabra, sin datos de nadie)
    if (r.status >= 400 && r.status !== 404 && r.status !== 410) console.warn("rechazado:", new URL(equipo.endpoint).hostname, r.status, /"reason"\s*:\s*"(\w{1,40})"/.exec(await r.text())?.[1] ?? "");
    else await r.body?.cancel();
    return r.status;
  } catch { return 0 }
}
