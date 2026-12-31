// Manda al celular el aviso de un pedido que llegó por enlace (o uno de prueba).
// La llama la base de datos con el número del pedido. No recibe textos ni destinatarios: los entrega la base con «aviso_tomar»,
// una sola vez por pedido y solo a administradores y vendedores con la sesión abierta. Llamarla con otro número no hace nada.
// Con GET entrega la llave pública que necesita la app para activar los avisos; la primera vez la crea.
import { createClient } from "npm:@supabase/supabase-js@2";
import { mandar, nuevaLlave } from "./push.js";

const SITIO = "https://ruta-erp.vercel.app";
const IVA = 0.19;
const H = {
  "Access-Control-Allow-Origin": SITIO,
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Content-Type": "application/json",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: H });
  const res = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: H });
  if (req.method !== "GET" && req.method !== "POST") return res(405, { error: "metodo" });

  let id = "";
  if (req.method === "POST") {
    try { id = String((await req.json()).id ?? ""); } catch { /* sin número no hay nada que hacer */ }
    if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(id)) return res(400, { error: "id" });
  }

  const base = Deno.env.get("SUPABASE_URL")!;
  const adm = createClient(base, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const url = base + "/functions/v1/avisar";
  let k = await adm.rpc("aviso_llave", { p_publica: null, p_privada: null, p_url: url });
  if (!k.error && !k.data) {
    const n = await nuevaLlave();
    k = await adm.rpc("aviso_llave", { p_publica: n.publica, p_privada: n.privada, p_url: url });
  }
  if (k.error || !k.data) { console.error("sin llave", k.error?.code); return res(502, { error: "base" }); }
  if (req.method === "GET") return res(200, { clave: k.data.publica });

  const a = await adm.rpc("aviso_tomar", { p_id: id });
  if (a.error) { console.error("no se pudo tomar", a.error.code); return res(502, { error: "base" }); }
  if (!a.data) return res(200, { ok: true });

  const d = a.data, plata = "$" + Math.round(Number(d.neto ?? 0) * (1 + IVA)).toLocaleString("es-CL");
  const texto = (varias: boolean) =>
    JSON.stringify(d.tipo === "prueba"
      ? { id, t: "Los avisos funcionan", b: "Así te va a llegar cada pedido de tus clientes." }
      : { id, t: `${d.cliente || "Un cliente"} mandó un pedido`, b: `${plata} con IVA · ${d.n} ${d.n === 1 ? "producto" : "productos"}${varias && d.empresa ? " · " + d.empresa : ""}` });
  // deno-lint-ignore no-explicit-any
  const r = await Promise.all(d.equipos.map(async (e: any) => {
    let s = await mandar(e, texto(!!e.varias), k.data, SITIO);
    if (s === 0 || s === 429 || s >= 500) { await new Promise((f) => setTimeout(f, 1500)); s = await mandar(e, texto(!!e.varias), k.data, SITIO); }
    return [e.endpoint, s] as [string, number];
  }));
  const muertos = r.filter(([, s]) => s === 404 || s === 410).map(([e]) => e);
  if (muertos.length) await adm.rpc("aviso_olvidar", { p_endpoints: muertos });
  console.log(d.tipo, "respuestas:", r.map(([, s]) => s).join(",") || "ningún equipo");
  return res(200, { ok: true });
});
