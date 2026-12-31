-- Aviso de errores: cuando la app le falla a alguien con cuenta, queda anotado para que el dueño de Ruta lo vea en «Administración de Ruta».
-- APLICADA en producción el 2026-12-31. Probada con tests/errores.sql y en vivo con una cuenta inventada que se deshizo.
-- No guarda datos de las empresas: solo el mensaje técnico (sin textos entre comillas, correos ni números largos), la pantalla, el botón,
-- el tipo de equipo y cuántas veces y a cuántas personas les pasó. Se borra solo a los 90 días sin repetirse.
-- Las tablas viven en «privado» y nadie las lee directo: se escribe con anotar_errores y se lee con panel_errores (solo el dueño).
begin;

create table privado.errores (
  huella text primary key,
  mensaje text not null,
  pantalla text not null,
  donde text not null default '',
  accion text not null default '',
  equipo text not null default '',
  veces integer not null default 0,
  primera timestamptz not null default now(),
  ultima timestamptz not null default now()
);
create table privado.errores_quien (
  huella text not null references privado.errores(huella) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  primera timestamptz not null default now(),
  primary key (huella, user_id)
);
create index errores_quien_user on privado.errores_quien (user_id, primera);
alter table privado.errores enable row level security;
alter table privado.errores_quien enable row level security;
revoke all on privado.errores, privado.errores_quien from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.anotar_errores(p jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := auth.uid(); x jsonb; m text; pa text; d text; ac text; eq text; h text; n int;
begin
  if uid is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  if not privado.sesion_ok() then raise exception 'falta_codigo' using errcode = 'RU401'; end if;
  if jsonb_typeof(p) is distinct from 'array' then return; end if;
  delete from privado.errores where ultima < now() - interval '90 days';
  for x in select v from jsonb_array_elements(p) with ordinality t(v, i) where i <= 10 and jsonb_typeof(v) = 'object' loop
    -- la app ya manda el mensaje limpio; aquí se limpia de nuevo por si llega de otra parte
    m := left(coalesce(x->>'m', ''), 400);
    m := regexp_replace(m, '"[^"]*("|$)', '«…»', 'g');
    m := regexp_replace(m, '\S+@\S+', '…', 'g');
    m := left(regexp_replace(m, '\d[\d.,-]{2,}', '#', 'g'), 200);
    continue when btrim(m) = '';
    pa := case when x->>'p' ~ '^[a-z0-9-]{1,40}$' then x->>'p' else 'otra' end;
    d := case when x->>'d' ~ '^[\w$.<> :/-]{1,200}$' then x->>'d' else '' end;
    ac := case when x->>'a' ~ '^[A-Za-z0-9]{1,30}$' then x->>'a' else '' end;
    eq := case when x->>'e' in ('iPhone', 'iPad', 'Android', 'Windows', 'Mac', 'Otro') then x->>'e' else 'Otro' end;
    n := case when x->>'n' ~ '^\d{1,2}$' then greatest(1, least(20, (x->>'n')::int)) else 1 end;
    -- el mismo error es uno solo aunque cambien los números de línea al publicar una versión nueva
    h := md5(m || '|' || pa || '|' || regexp_replace(d, ':\d+', '', 'g'));
    -- tope por persona: 30 errores distintos al día
    continue when not exists (select 1 from privado.errores_quien q where q.huella = h and q.user_id = uid)
      and (select count(*) from privado.errores_quien q where q.user_id = uid and q.primera > now() - interval '1 day') >= 30;
    insert into privado.errores as r (huella, mensaje, pantalla, donde, accion, equipo, veces) values (h, m, pa, d, ac, eq, n)
      on conflict (huella) do update set veces = least(r.veces + excluded.veces, 1000000), ultima = now(), donde = excluded.donde, accion = excluded.accion, equipo = excluded.equipo;
    insert into privado.errores_quien (huella, user_id) values (h, uid) on conflict do nothing;
  end loop;
  -- tope general: quedan los 500 más recientes
  delete from privado.errores where huella in (select e.huella from privado.errores e order by e.ultima desc, e.huella offset 500);
end $function$
;

CREATE OR REPLACE FUNCTION public.panel_errores()
 RETURNS TABLE(huella text, mensaje text, pantalla text, donde text, accion text, equipo text, veces integer, personas bigint, primera timestamp with time zone, ultima timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  return query select e.huella, e.mensaje, e.pantalla, e.donde, e.accion, e.equipo, e.veces,
    (select count(*) from privado.errores_quien q where q.huella = e.huella), e.primera, e.ultima
  from privado.errores e where e.ultima >= now() - interval '90 days' order by e.ultima desc limit 100;
end $function$
;

CREATE OR REPLACE FUNCTION public.error_resuelto(p_huella text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  delete from privado.errores e where e.huella = p_huella;
end $function$
;

revoke all on function public.anotar_errores(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.panel_errores() from public, anon, authenticated, service_role;
revoke all on function public.error_resuelto(text) from public, anon, authenticated, service_role;
grant execute on function public.anotar_errores(jsonb) to authenticated, service_role;
grant execute on function public.panel_errores() to authenticated, service_role;
grant execute on function public.error_resuelto(text) to authenticated, service_role;

commit;
