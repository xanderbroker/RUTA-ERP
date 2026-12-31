-- Avisos al celular: cuando un cliente manda un pedido por su enlace, a los administradores y vendedores que lo activaron les llega una notificación.
-- APLICADA en producción el 2026-12-31, junto con supabase/functions/avisar (se despliega sin exigir JWT y se abre una vez: ahí crea su llave).
-- El disparador solo le pasa a la función el número del pedido. La función lo toma con «aviso_tomar», que lo entrega una sola vez.
-- El aviso va cifrado para cada celular (Web Push): Apple, Google o Mozilla lo transportan sin poder leerlo.
begin;

create extension if not exists pg_net with schema extensions;

-- la llave con que la función firma los avisos y su dirección. La crea la propia función; nadie más la lee
create table privado.avisos_conf (
  unico boolean primary key default true check (unico),
  publica text not null,
  privada jsonb not null,
  url text not null
);
alter table privado.avisos_conf enable row level security;
revoke all on privado.avisos_conf from public, anon, authenticated, service_role;

-- un celular o navegador con avisos activados. Vale mientras siga abierta la sesión que lo activó
create table privado.avisos (
  endpoint text primary key check (char_length(endpoint) <= 1000 and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|([a-z0-9-]+\.)*push\.apple\.com|([a-z0-9-]+\.)*notify\.windows\.com)/[^\s]+$'),
  user_id uuid not null references auth.users(id) on delete cascade,
  sesion uuid not null,
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth text not null check (auth ~ '^[A-Za-z0-9_-]{22}$'),
  creado timestamptz not null default now(),
  prueba uuid,
  probado timestamptz
);
create index avisos_user_id on privado.avisos (user_id);
alter table privado.avisos enable row level security;
revoke all on privado.avisos from public, anon, authenticated, service_role;

alter table public.pedidos_enlace add column avisado timestamptz;

-- llama a la función del servidor. Si algo falla, el pedido entra igual: el aviso nunca puede impedir una venta
CREATE OR REPLACE FUNCTION privado.avisar(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u text;
begin
  select c.url into u from privado.avisos_conf c;
  if u is null then return; end if;
  perform net.http_post(url := u, body := jsonb_build_object('id', p_id), headers := '{"Content-Type":"application/json"}'::jsonb, timeout_milliseconds := 20000);
exception when others then raise warning 'aviso no enviado: %', sqlerrm;
end $function$
;

CREATE OR REPLACE FUNCTION privado.pedido_avisa()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from privado.avisos a join public.miembros m on m.user_id = a.user_id where m.empresa_id = new.empresa_id and m.rol in ('admin', 'ventas')) then
    perform privado.avisar(new.id);
  end if;
  return null;
end $function$
;
create trigger pedido_avisa after insert on public.pedidos_enlace for each row execute function privado.pedido_avisa();

CREATE OR REPLACE FUNCTION public.aviso_activar(p_endpoint text, p_p256dh text, p_auth text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := auth.uid(); s uuid := nullif(auth.jwt()->>'session_id', '')::uuid;
begin
  if uid is null or s is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  if not privado.sesion_ok() then raise exception 'falta_codigo' using errcode = 'RU401'; end if;
  insert into privado.avisos as a (endpoint, user_id, sesion, p256dh, auth) values (p_endpoint, uid, s, p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = excluded.user_id, sesion = excluded.sesion, p256dh = excluded.p256dh, auth = excluded.auth,
      creado = now(), prueba = null, probado = case when a.user_id = excluded.user_id then a.probado end;
  -- quedan los 10 más nuevos, y ninguno de una sesión cerrada
  delete from privado.avisos a where a.user_id = uid and (not exists (select 1 from auth.sessions x where x.id = a.sesion)
    or a.endpoint not in (select b.endpoint from privado.avisos b where b.user_id = uid order by b.creado desc, b.endpoint = p_endpoint desc limit 10));
end $function$
;

CREATE OR REPLACE FUNCTION public.aviso_quitar(p_endpoint text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  delete from privado.avisos a where a.endpoint = p_endpoint and a.user_id = auth.uid();
end $function$
;

-- manda un aviso de prueba a este equipo, por el mismo camino que uno real
CREATE OR REPLACE FUNCTION public.aviso_probar(p_endpoint text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t uuid := gen_random_uuid();
begin
  if auth.uid() is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  if not privado.sesion_ok() then raise exception 'falta_codigo' using errcode = 'RU401'; end if;
  if not exists (select 1 from privado.avisos a where a.endpoint = p_endpoint and a.user_id = auth.uid()) then raise exception 'no_activado' using errcode = 'RU404'; end if;
  update privado.avisos a set prueba = t, probado = now() where a.endpoint = p_endpoint and a.user_id = auth.uid() and (a.probado is null or a.probado < now() - interval '10 seconds');
  if not found then raise exception 'muy_seguido' using errcode = 'RU429'; end if;
  perform privado.avisar(t);
end $function$
;

-- == solo para la función del servidor (service_role) ==
-- entrega la llave guardada; si todavía no hay, guarda la que propone la función
CREATE OR REPLACE FUNCTION public.aviso_llave(p_publica text, p_privada jsonb, p_url text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if p_publica is not null then insert into privado.avisos_conf (publica, privada, url) values (p_publica, p_privada, p_url) on conflict do nothing; end if;
  -- al restaurar un respaldo en otro proyecto, la dirección cambia
  update privado.avisos_conf c set url = p_url where c.url <> p_url;
  return (select jsonb_build_object('publica', c.publica, 'privada', c.privada) from privado.avisos_conf c);
end $function$
;

-- toma un aviso pendiente (un pedido o una prueba) y dice a qué equipos mandarlo. Cada aviso se entrega una sola vez
CREATE OR REPLACE FUNCTION public.aviso_tomar(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.pedidos_enlace; e text; o jsonb;
begin
  update public.pedidos_enlace p set avisado = now() where p.id = p_id and p.avisado is null and p.estado = 'nuevo' and p.creado > now() - interval '1 hour' returning * into r;
  if r.id is not null then
    select jsonb_agg(jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth, 'varias', (select count(*) > 1 from public.miembros y where y.user_id = a.user_id))) into o
      from privado.avisos a join public.miembros m on m.user_id = a.user_id and m.empresa_id = r.empresa_id and m.rol in ('admin', 'ventas')
      where exists (select 1 from auth.sessions s where s.id = a.sesion and s.user_id = a.user_id and (s.not_after is null or s.not_after > now()));
    return jsonb_build_object('tipo', 'pedido', 'neto', r.neto, 'n', jsonb_array_length(r.items), 'equipos', coalesce(o, '[]'::jsonb),
      'cliente', (select left(d.data->'cli'->r.cli->>'n', 60) from public.datos d where d.empresa_id = r.empresa_id), 'empresa', (select left(x.nombre, 40) from public.empresas x where x.id = r.empresa_id));
  end if;
  update privado.avisos a set prueba = null where a.prueba = p_id and a.probado > now() - interval '10 minutes'
    and exists (select 1 from auth.sessions s where s.id = a.sesion and s.user_id = a.user_id and (s.not_after is null or s.not_after > now()))
    returning a.endpoint, jsonb_build_object('endpoint', a.endpoint, 'p256dh', a.p256dh, 'auth', a.auth) into e, o;
  if e is null then return null; end if;
  return jsonb_build_object('tipo', 'prueba', 'equipos', jsonb_build_array(o));
end $function$
;

-- olvida los equipos que ya no existen (la persona borró la app o quitó el permiso)
CREATE OR REPLACE FUNCTION public.aviso_olvidar(p_endpoints text[])
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  delete from privado.avisos a where a.endpoint = any(p_endpoints) $function$
;

revoke all on function privado.avisar(uuid) from public, anon, authenticated, service_role;
revoke all on function privado.pedido_avisa() from public, anon, authenticated, service_role;
revoke all on function public.aviso_activar(text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.aviso_quitar(text) from public, anon, authenticated, service_role;
revoke all on function public.aviso_probar(text) from public, anon, authenticated, service_role;
revoke all on function public.aviso_llave(text, jsonb, text) from public, anon, authenticated, service_role;
revoke all on function public.aviso_tomar(uuid) from public, anon, authenticated, service_role;
revoke all on function public.aviso_olvidar(text[]) from public, anon, authenticated, service_role;
grant execute on function public.aviso_activar(text, text, text) to authenticated;
grant execute on function public.aviso_quitar(text) to authenticated;
grant execute on function public.aviso_probar(text) to authenticated;
grant execute on function public.aviso_llave(text, jsonb, text) to service_role;
grant execute on function public.aviso_tomar(uuid) to service_role;
grant execute on function public.aviso_olvidar(text[]) to service_role;

commit;
