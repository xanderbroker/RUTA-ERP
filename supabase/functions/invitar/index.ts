// Invita a una persona a una empresa de Ruta y le manda el correo de invitación de Supabase Auth.
// La invitación se crea con los permisos de quien invita (la base exige que sea administrador);
// la clave de servidor solo se usa para mandar el correo.
import { createClient } from "npm:@supabase/supabase-js@2";

const SITIO = "https://ruta-erp.vercel.app";
const APP = SITIO + "/app";
const ORIGENES = [SITIO];
const MAX_POR_HORA = 20;

function cabeceras(origen: string | null) {
  return {
    "Access-Control-Allow-Origin": origen && ORIGENES.includes(origen) ? origen : SITIO,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json",
  };
}

Deno.serve(async (req: Request) => {
  const h = cabeceras(req.headers.get("Origin"));
  if (req.method === "OPTIONS") return new Response("ok", { headers: h });
  const res = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: h });
  if (req.method !== "POST") return res(405, { error: "metodo" });

  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const servicio = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const yo = createClient(url, anon, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false },
  });
  const { data: { user } } = await yo.auth.getUser();
  if (!user) return res(401, { error: "sin_sesion" });

  let b: Record<string, unknown>;
  try { b = await req.json(); } catch { return res(400, { error: "json" }); }
  const email = String(b.email ?? "").trim().toLowerCase();
  const rol = String(b.rol ?? "");
  const empresa = String(b.empresa_id ?? "");
  if (email.length > 120 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return res(400, { error: "correo" });
  if (!["admin", "bodega", "ventas"].includes(rol)) return res(400, { error: "rol" });
  if (!/^[0-9a-f-]{36}$/.test(empresa)) return res(400, { error: "empresa" });

  const adm = createClient(url, servicio, { auth: { persistSession: false } });
  const hace1h = new Date(Date.now() - 3600_000).toISOString();
  const { count } = await adm.from("invitaciones").select("email", { count: "exact", head: true })
    .eq("empresa_id", empresa).gte("created_at", hace1h);
  if ((count ?? 0) >= MAX_POR_HORA) return res(429, { error: "limite" });

  const ins = await yo.from("invitaciones").insert({ empresa_id: empresa, email, rol });
  if (ins.error) {
    const dup = ins.error.code === "23505";
    return res(dup ? 409 : 403, { error: dup ? "duplicada" : "sin_permiso" });
  }

  const ex = await adm.rpc("usuario_por_correo", { p_email: email });
  const previo = Array.isArray(ex.data) && ex.data.length ? ex.data[0] : null;
  if (previo && previo.last_sign_in_at) return res(200, { ok: true, correo: "existente" });

  const inv = await adm.auth.admin.inviteUserByEmail(email, { redirectTo: APP });
  if (inv.error) {
    if (!previo) {
      // si el correo no salió, no se deja una cuenta a medio crear
      const n = await adm.rpc("usuario_por_correo", { p_email: email });
      const u = Array.isArray(n.data) && n.data.length ? n.data[0] : null;
      if (u && !u.last_sign_in_at) await adm.auth.admin.deleteUser(u.id);
    }
    return res(200, { ok: true, correo: previo ? "existente" : "no_enviado", motivo: inv.error.code ?? inv.error.message });
  }
  return res(200, { ok: true, correo: "enviado" });
});
