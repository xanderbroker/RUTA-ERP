// Puente entre Ruta y los servicios web del SII (facturación electrónica).
// La firma de los documentos se hace en el navegador con el certificado del usuario: esta función lleva al SII lo que
// ya viene firmado (semilla firmada y sobres EnvioDTE) y devuelve la respuesta.
// Además guarda las llaves de los CAF (caf_subir) y firma el timbre de cada documento (timbrar): la llave de los folios
// nunca vuelve al navegador, y un folio solo se timbra para un documento. También registra en el SII la aceptación o el
// reclamo de las facturas de proveedores (reclamo) y consulta cuándo las recibió el SII (recepcion). Solo la pueden usar
// los miembros de la empresa.
import { createClient } from "npm:@supabase/supabase-js@2";
import forge from "npm:node-forge@1.4.4";

const SITIO = "https://ruta-erp.vercel.app";
const ORIGENES = [SITIO];
const HOST: Record<string, string> = { cert: "https://maullin.sii.cl", prod: "https://palena.sii.cl" };
const UA = "Mozilla/4.0 (compatible; PROG 1.0; Windows NT 5.0; YComp 5.0.2.4)";
const MAX_XML = 5_000_000;
const TIPOS = [33, 34, 39, 41, 46, 52, 56, 61];

function cabeceras(origen: string | null) {
  return {
    "Access-Control-Allow-Origin": origen && ORIGENES.includes(origen) ? origen : SITIO,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json",
  };
}
const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const unesc = (s: string) => s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#xD;/gi, "\r").replace(/&amp;/g, "&");
const tag = (xml: string, t: string) => { const m = xml.match(new RegExp(`<(?:[\\w]+:)?${t}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:[\\w]+:)?${t}>`)); return m ? m[1].trim() : ""; };
const tags = (xml: string, t: string) => [...xml.matchAll(new RegExp(`<(?:[\\w]+:)?${t}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:[\\w]+:)?${t}>`, "g"))].map((m) => m[1].trim());
const rutOk = (r: string) => /^\d{1,8}-[\dK]$/.test(r);

/* ---------- llaves de los CAF: las mismas operaciones que hace el navegador con node-forge ---------- */
// módulo de la llave en base64, en las dos formas que acepta el navegador al leer un CAF
// deno-lint-ignore no-explicit-any
function modulos(key: any) {
  const h: string = key.n.toString(16);
  const a = forge.util.encode64(forge.util.hexToBytes(h.length % 2 ? "0" + h : h));
  const b = forge.util.encode64(forge.util.hexToBytes(h.padStart(2, "0")));
  return [a, b];
}
// SHA1withRSA sobre los bytes del texto (cada carácter es un byte ISO-8859-1), igual que el timbre del navegador
function firmarSha1(pem: string, texto: string) {
  const md = forge.md.sha1.create();
  md.update(texto, "raw");
  return forge.util.encode64(forge.pki.privateKeyFromPem(pem).sign(md));
}
function sha1Hex(texto: string) {
  const md = forge.md.sha1.create();
  md.update(texto, "raw");
  return md.digest().toHex();
}

async function llamar(url: string, init: RequestInit, ms = 30000) {
  const c = new AbortController();
  const t = setTimeout(() => c.abort(), ms);
  try {
    const r = await fetch(url, { ...init, signal: c.signal });
    const buf = new Uint8Array(await r.arrayBuffer());
    const ct = r.headers.get("content-type") ?? "";
    const txt = new TextDecoder(/8859|latin/i.test(ct) ? "iso-8859-1" : "utf-8").decode(buf);
    return { status: r.status, txt };
  } finally { clearTimeout(t); }
}
async function soap(host: string, servicio: string, metodo: string, args: Record<string, string>) {
  // estilo rpc, con el espacio de nombres del servicio como lo declara su WSDL
  const cuerpo = `<?xml version="1.0" encoding="UTF-8"?><soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/"><soapenv:Body><ns1:${metodo} xmlns:ns1="${host}/DTEWS/${servicio}.jws">` +
    Object.entries(args).map(([k, v]) => `<${k}>${esc(v)}</${k}>`).join("") + `</ns1:${metodo}></soapenv:Body></soapenv:Envelope>`;
  const r = await llamar(`${host}/DTEWS/${servicio}.jws`, {
    method: "POST",
    headers: { "Content-Type": "text/xml; charset=utf-8", "SOAPAction": '""', "User-Agent": UA },
    body: cuerpo,
  });
  const ret = tag(r.txt, `${metodo}Return`);
  if (r.status >= 500 && !ret) throw new Error("sii_caido");
  return unesc(ret);
}

/* ---------- registro de aceptación y reclamo de documentos recibidos (Ley 19.983, servicio RegistroReclamoDTE) ---------- */
const RECLAMO: Record<string, string> = {
  cert: "https://ws2.sii.cl/WSREGISTRORECLAMODTECERT/registroreclamodteservice",
  prod: "https://ws1.sii.cl/WSREGISTRORECLAMODTE/registroreclamodteservice",
};
const NS_RECLAMO = "http://ws.registroreclamodte.diii.sdi.sii.cl"; // el del WSDL del SII (ws1 y ws2)
const nsCache: Record<string, string> = {};
// el espacio de nombres se toma del WSDL publicado por el SII; si no responde, se usa el conocido
async function nsReclamo(u: string) {
  if (nsCache[u]) return nsCache[u];
  try {
    const r = await llamar(u + "?wsdl", { headers: { "User-Agent": UA } }, 10000);
    const m = r.txt.match(/targetNamespace="([^"]+)"/);
    if (r.status === 200 && m) return (nsCache[u] = m[1]);
  } catch { /* se usa el conocido */ }
  return NS_RECLAMO;
}
// llamada document/literal con el token de la sesión SII en la cookie TOKEN
async function reclamoWs(amb: string, metodo: string, args: Record<string, string>, token: string): Promise<{ falla?: string; txt: string }> {
  const u = RECLAMO[amb], ns = await nsReclamo(u);
  const cuerpo = `<?xml version="1.0" encoding="UTF-8"?><soapenv:Envelope xmlns:soapenv="http://schemas.xmlsoap.org/soap/envelope/" xmlns:ws="${ns}"><soapenv:Body><ws:${metodo}>` +
    Object.entries(args).map(([k, v]) => `<${k}>${esc(v)}</${k}>`).join("") + `</ws:${metodo}></soapenv:Body></soapenv:Envelope>`;
  const r = await llamar(u, {
    method: "POST",
    headers: { "Content-Type": "text/xml; charset=utf-8", "SOAPAction": '""', "Cookie": `TOKEN=${token}`, "User-Agent": UA },
    body: cuerpo,
  });
  const falla = unesc(tag(r.txt, "faultstring"));
  if (falla) return { falla, txt: "" };
  if (r.status >= 500) throw new Error("sii_caido");
  return { txt: r.txt };
}
// tipos que se aceptan o reclaman en el registro del SII (facturas); guías y notas no pasan por él
const TIPOS_RECLAMO = [33, 34, 43, 46];
const ACCIONES = ["ACD", "RCD", "ERM", "RFP", "RFT"];

Deno.serve(async (req: Request) => {
  const h = cabeceras(req.headers.get("Origin"));
  if (req.method === "OPTIONS") return new Response("ok", { headers: h });
  const res = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: h });
  if (req.method !== "POST") return res(405, { error: "metodo" });

  const url = Deno.env.get("SUPABASE_URL")!;
  const yo = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false },
  });
  const { data: { user } } = await yo.auth.getUser();
  if (!user) return res(401, { error: "sin_sesion" });

  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return res(400, { error: "json" }); }
  const empresa = String(b.empresa_id ?? "");
  if (!/^[0-9a-f-]{36}$/.test(empresa)) return res(400, { error: "empresa" });
  const m = await yo.from("miembros").select("rol").eq("empresa_id", empresa).eq("user_id", user.id).maybeSingle();
  if (m.error || !m.data) return res(403, { error: "sin_permiso" });
  const host = HOST[String(b.amb ?? "")];
  if (!host) return res(400, { error: "ambiente" });
  const accion = String(b.accion ?? "");

  try {
    /* ---------- folios: guardar la llave de un CAF (solo administradores) ---------- */
    if (accion === "caf_subir") {
      if (m.data.rol !== "admin") return res(403, { error: "sin_permiso" });
      const caf = String(b.caf ?? ""), pem = String(b.pem ?? "").trim();
      if (!/^<CAF[\s>][\s\S]*<\/CAF>$/.test(caf) || caf.length > 20000 || !pem || pem.length > 4000) return res(400, { error: "caf" });
      const td = +tag(caf, "TD"), desde = +tag(caf, "D"), hasta = +tag(caf, "H"), re = tag(caf, "RE").toUpperCase(), mod = tag(caf, "M").replace(/\s/g, "");
      if (!TIPOS.includes(td) || !Number.isSafeInteger(desde) || desde < 1 || !Number.isSafeInteger(hasta) || hasta < desde || !rutOk(re) || !mod) return res(400, { error: "caf" });
      let key;
      try { key = forge.pki.privateKeyFromPem(pem); } catch { return res(400, { error: "llave" }); }
      if (!modulos(key).includes(mod)) return res(400, { error: "llave" });
      const adm = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
      const d = await adm.from("datos").select("rut:data->cfg->>rut").eq("empresa_id", empresa).maybeSingle();
      const rutE = String((d.data as { rut?: string } | null)?.rut ?? "").replace(/[.\s]/g, "").toUpperCase();
      if (rutE !== re) return res(400, { error: "rut", re });
      const ex = await adm.from("caf_llaves").select("desde,hasta").eq("empresa_id", empresa).eq("td", td);
      if (ex.error) throw new Error(ex.error.message);
      if ((ex.data ?? []).some((x) => !(hasta < x.desde || desde > x.hasta) && !(x.desde === desde && x.hasta === hasta))) return res(409, { error: "solapa" });
      const up = await adm.from("caf_llaves").upsert({ empresa_id: empresa, td, desde, hasta, rsask: pem, modulo: mod, created_by: user.id });
      if (up.error) throw new Error(up.error.message);
      return res(200, { ok: true, td, desde, hasta });
    }
    /* ---------- folios: firmar el timbre (TED) de un documento ----------
       El navegador arma el DD (datos del documento con su CAF, en forma canónica) y lo manda. Se revisa que el DD sea de esta
       empresa, del tipo y folio pedidos, y que traiga el CAF cuya llave tenemos; se reserva el folio para este DD y se firma.
       El documento (k y n) tiene que estar guardado como borrador en la empresa, y usa un solo folio.
       Si el folio ya se timbró para otro documento, no se firma y se responde el siguiente folio libre (o el que ya tenía). */
    if (accion === "timbrar") {
      const td = Number(b.td), folio = Number(b.folio), dd = String(b.dd ?? "");
      if (!TIPOS.includes(td) || !Number.isSafeInteger(folio) || folio < 1 || dd.length > 20000 || !/^<DD>[\s\S]*<\/DD>$/.test(dd)) return res(400, { error: "datos" });
      const kDoc = String(b.k ?? ""), nDoc = String(b.n ?? "");
      if (!/^[a-z]{1,12}$/i.test(kDoc) || !nDoc || nDoc.length > 40) return res(409, { error: "sin_doc" }); // una app abierta desde antes de este cambio no los manda
      const adm = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
      const e = await adm.from("empresas").select("prueba_hasta,pagado_hasta").eq("id", empresa).single();
      // mora: el pago tiene 10 días de gracia (igual que privado.empresa_activa en la base de datos)
      const ahora = Date.now(), vence = (x: string | null) => x ? Date.parse(x) : -Infinity, GRACIA = 10 * 864e5;
      if (e.error || (vence(e.data.prueba_hasta) < ahora && vence(e.data.pagado_hasta) + GRACIA < ahora)) return res(402, { error: "vencida" });
      const cafIn = tag(dd, "CAF");
      const reDD = tag(dd, "RE"), tdDD = +tag(dd, "TD"), fDD = +tag(dd, "F");
      const cafRE = tag(cafIn, "RE"), cafTD = +tag(cafIn, "TD"), cafD = +tag(cafIn, "D"), cafH = +tag(cafIn, "H"), mod = tag(cafIn, "M").replace(/\s/g, "");
      if (!cafIn || tdDD !== td || fDD !== folio || cafTD !== td || reDD.toUpperCase() !== cafRE.toUpperCase() || folio < cafD || folio > cafH) return res(400, { error: "dd" });
      const k = await adm.from("caf_llaves").select("rsask,modulo").eq("empresa_id", empresa).eq("td", td).lte("desde", folio).gte("hasta", folio).maybeSingle();
      if (k.error) throw new Error(k.error.message);
      if (!k.data) return res(409, { error: "sin_caf" });
      if (k.data.modulo !== mod) return res(400, { error: "dd" });
      const r = await adm.rpc("reservar_folio_doc", {
        p_empresa: empresa, p_td: td, p_folio: folio, p_hash: sha1Hex(dd), p_user: user.id,
        p_k: kDoc, p_n: nDoc, p_fe: tag(dd, "FE"), p_rr: tag(dd, "RR"), p_mnt: tag(dd, "MNT"),
      });
      if (r.error) throw new Error(r.error.message);
      if (r.data === "sin_caf" || r.data === "sin_doc") return res(409, { error: r.data });
      const propio = /^propio:(\d+)$/.exec(String(r.data));
      if (propio) return res(409, { error: "folio_usado", propio: +propio[1] });
      if (r.data === "usado") {
        const l = await adm.rpc("folio_libre", { p_empresa: empresa, p_td: td });
        return res(409, { error: "folio_usado", libre: l.data ?? null });
      }
      if (r.data !== "ok") throw new Error("reserva");
      return res(200, { frmt: firmarSha1(k.data.rsask, dd) });
    }
    if (accion === "semilla") {
      const x = await soap(host, "CrSeed", "getSeed", {});
      const semilla = tag(x, "SEMILLA"), estado = tag(x, "ESTADO");
      if (estado !== "00" || !semilla) return res(502, { error: "semilla", estado, glosa: tag(x, "GLOSA") });
      return res(200, { semilla });
    }
    if (accion === "token") {
      const xml = String(b.xml ?? "");
      if (!xml || xml.length > 20000) return res(400, { error: "xml" });
      const x = await soap(host, "GetTokenFromSeed", "getToken", { pszXml: xml });
      const token = tag(x, "TOKEN"), estado = tag(x, "ESTADO");
      if (estado !== "00" || !token) return res(502, { error: "token", estado, glosa: tag(x, "GLOSA") });
      return res(200, { token });
    }
    if (accion === "enviar") {
      const token = String(b.token ?? ""), envia = String(b.rut_envia ?? "").toUpperCase(), emisor = String(b.rut_emisor ?? "").toUpperCase();
      const xml64 = String(b.xml64 ?? "");
      if (!/^[\w.-]{6,80}$/.test(token) || !rutOk(envia) || !rutOk(emisor)) return res(400, { error: "datos" });
      if (!xml64 || xml64.length > MAX_XML * 1.4) return res(400, { error: "xml" });
      const bytes = Uint8Array.from(atob(xml64), (c) => c.charCodeAt(0));
      const [rs, ds] = envia.split("-"), [rc, dc] = emisor.split("-");
      const fd = new FormData();
      fd.append("rutSender", rs); fd.append("dvSender", ds); fd.append("rutCompany", rc); fd.append("dvCompany", dc);
      fd.append("archivo", new Blob([bytes], { type: "text/xml" }), `${emisor}_envio.xml`);
      const r = await llamar(`${host}/cgi_dte/UPL/DTEUpload`, { method: "POST", headers: { "Cookie": `TOKEN=${token}`, "User-Agent": UA }, body: fd }, 60000);
      const status = tag(r.txt, "STATUS"), trackid = tag(r.txt, "TRACKID");
      if (status !== "0" || !trackid) return res(502, { error: "envio", status, detalle: tags(r.txt, "ERROR").concat(tags(r.txt, "SII:ERROR")).slice(0, 5), http: r.status });
      return res(200, { trackid });
    }
    if (accion === "estado") {
      const token = String(b.token ?? ""), emisor = String(b.rut_emisor ?? "").toUpperCase(), trackid = String(b.trackid ?? "");
      if (!/^[\w.-]{6,80}$/.test(token) || !rutOk(emisor) || !/^\d{1,15}$/.test(trackid)) return res(400, { error: "datos" });
      const [rc, dc] = emisor.split("-");
      const x = await soap(host, "QueryEstUp", "getEstUp", { RutCompania: rc, DvCompania: dc, TrackId: trackid, Token: token });
      const tipos = tags(x, "TIPO_DOCTO"), inf = tags(x, "INFORMADOS"), ac = tags(x, "ACEPTADOS"), re = tags(x, "RECHAZADOS"), rp = tags(x, "REPAROS");
      return res(200, {
        estado: tag(x, "ESTADO"), glosa: tag(x, "GLOSA"), err_code: tag(x, "ERR_CODE"), num_atencion: tag(x, "NUM_ATENCION"),
        tipos: tipos.map((t, i) => ({ tipo: t, informados: +inf[i] || 0, aceptados: +ac[i] || 0, rechazados: +re[i] || 0, reparos: +rp[i] || 0 })),
      });
    }
    /* ---------- documentos de proveedores: aceptar o reclamar en el registro del SII (solo administradores) ---------- */
    if (accion === "reclamo" || accion === "recepcion") {
      if (m.data.rol !== "admin") return res(403, { error: "sin_permiso" });
      const token = String(b.token ?? ""), emisor = String(b.rut_emisor ?? "").replace(/[.\s]/g, "").toUpperCase();
      const td = Number(b.td), folio = Number(b.folio), acc = String(b.accion_doc ?? "");
      if (!/^[\w.-]{6,80}$/.test(token) || !rutOk(emisor) || !TIPOS_RECLAMO.includes(td) || !Number.isSafeInteger(folio) || folio < 1) return res(400, { error: "datos" });
      if (accion === "reclamo" && !ACCIONES.includes(acc)) return res(400, { error: "datos" });
      const [rc, dc] = emisor.split("-");
      const args: Record<string, string> = { rutEmisor: rc, dvEmisor: dc, tipoDoc: String(td), folio: String(folio) };
      if (accion === "reclamo") args.accionDoc = acc;
      const x = await reclamoWs(String(b.amb), accion === "reclamo" ? "ingresarAceptacionReclamoDoc" : "consultarFechaRecepcionSii", args, token);
      if (x.falla !== undefined) return res(502, { error: "reclamo", glosa: x.falla.slice(0, 200) });
      if (accion === "recepcion") {
        // el SII responde DD-MM-AAAA HH:MM:SS; vacío si aún no lo recibe
        const f = x.txt.match(/(\d{2})-(\d{2})-(\d{4})[ T](\d{2}:\d{2}:\d{2})/);
        return res(200, { fecha: f ? `${f[3]}-${f[2]}-${f[1]}T${f[4]}` : null });
      }
      const cod = tag(x.txt, "codResp");
      if (!/^\d{1,3}$/.test(cod)) return res(502, { error: "reclamo", glosa: "respuesta sin código" });
      return res(200, { cod: +cod, glosa: unesc(tag(x.txt, "descResp")).slice(0, 300) });
    }
    return res(400, { error: "accion" });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    console.error("sii error:", msg);
    return res(502, { error: msg === "sii_caido" ? "sii_caido" : (msg.includes("abort") ? "tiempo" : "red") });
  }
});
