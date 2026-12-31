-- Esquema base de Ruta ERP (reconstruido desde la base de producción el 2026-12-29).
-- Solo DDL: funciones, tablas, RLS, triggers y grants. Sin datos ni secretos.
-- Fuente de referencia para auditar/reconstruir; las migraciones por fecha aplican los cambios encima.

-- Al día con las migraciones hasta 2026-12-31-aviso-de-errores.sql.
-- Se puede cargar completo en una base que ya tenga auth.users y los roles de Supabase (lo hace tests/respaldo.sh).
create schema if not exists privado;
set check_function_bodies = off;
-- un proyecto nuevo de Supabase abre a todos lo que se crea; aquí los permisos son solo los de la sección GRANTS
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated, service_role;
alter default privileges for role postgres in schema public revoke all on functions from anon, authenticated, service_role;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated, service_role;

-- == TABLAS ==
create table public.empresas (
  id uuid default gen_random_uuid() not null,
  nombre text not null,
  creada_por uuid,
  created_at timestamp with time zone default now() not null,
  plan text default 'empresa'::text not null,
  prueba_hasta timestamp with time zone default (now() + '14 days'::interval) not null,
  pagado_hasta timestamp with time zone,
  PRIMARY KEY (id),
  FOREIGN KEY (creada_por) REFERENCES auth.users(id) ON DELETE SET NULL,
  CHECK ((plan = ANY (ARRAY['basico'::text, 'pro'::text, 'empresa'::text, 'corporativo'::text]))),
  CHECK (((char_length(nombre) >= 1) AND (char_length(nombre) <= 80)))
);

create table public.ajustes (
  clave text not null,
  valor text not null,
  PRIMARY KEY (clave),
  CHECK ((char_length(valor) <= 2000))
);

create table public.caf_llaves (
  empresa_id uuid not null,
  td smallint not null,
  desde bigint not null,
  hasta bigint not null,
  rsask text not null,
  modulo text not null,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  PRIMARY KEY (empresa_id, td, desde),
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  FOREIGN KEY (created_by) REFERENCES auth.users(id),
  CHECK ((td = ANY (ARRAY[33, 34, 39, 41, 46, 52, 56, 61]))),
  CHECK ((char_length(rsask) < 4000)),
  CHECK ((hasta >= desde)),
  CHECK ((char_length(modulo) < 1000)),
  CHECK ((desde > 0))
);

create table public.datos (
  empresa_id uuid not null,
  data jsonb not null,
  version bigint default 1 not null,
  updated_at timestamp with time zone default now() not null,
  updated_by uuid,
  PRIMARY KEY (empresa_id),
  FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  CHECK ((pg_column_size(data) < 5000000))
);

create table public.dte_xml (
  empresa_id uuid not null,
  tipo smallint not null,
  folio bigint not null,
  xml text not null,
  created_at timestamp with time zone default now() not null,
  created_by uuid default auth.uid() not null,
  PRIMARY KEY (empresa_id, tipo, folio),
  FOREIGN KEY (created_by) REFERENCES auth.users(id),
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  CHECK ((length(xml) < 400000)),
  CHECK ((tipo = ANY (ARRAY[33, 34, 39, 41, 46, 52, 56, 61]))),
  CHECK ((folio > 0))
);

create table public.duenos (
  user_id uuid not null,
  PRIMARY KEY (user_id),
  FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

create table public.folios (
  empresa_id uuid not null,
  td smallint not null,
  folio bigint not null,
  dd_sha1 text not null,
  user_id uuid,
  created_at timestamp with time zone default now() not null,
  doc text,
  PRIMARY KEY (empresa_id, td, folio),
  FOREIGN KEY (user_id) REFERENCES auth.users(id),
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  CHECK ((char_length(dd_sha1) = 40)),
  CHECK (((char_length(doc) >= 1) AND (char_length(doc) <= 300))),
  CHECK ((folio > 0))
);
create unique index folios_doc_idx on public.folios (empresa_id, td, doc) where doc is not null;

create table public.invitaciones (
  empresa_id uuid not null,
  email text not null,
  rol text not null,
  invitado_por uuid default auth.uid(),
  created_at timestamp with time zone default now() not null,
  PRIMARY KEY (empresa_id, email),
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  FOREIGN KEY (invitado_por) REFERENCES auth.users(id) ON DELETE SET NULL,
  CHECK (((email = lower(email)) AND (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text))),
  CHECK ((rol = ANY (ARRAY['admin'::text, 'bodega'::text, 'ventas'::text])))
);

create table public.miembros (
  empresa_id uuid not null,
  user_id uuid not null,
  email text not null,
  nombre text,
  rol text default 'admin'::text not null,
  created_at timestamp with time zone default now() not null,
  PRIMARY KEY (empresa_id, user_id),
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CHECK (((nombre IS NULL) OR ((char_length(nombre) >= 1) AND (char_length(nombre) <= 60)))),
  CHECK ((rol = ANY (ARRAY['admin'::text, 'bodega'::text, 'ventas'::text])))
);

create table public.remuneraciones (
  empresa_id uuid not null,
  data jsonb default '{}'::jsonb not null,
  version bigint default 1 not null,
  updated_at timestamp with time zone default now() not null,
  updated_by uuid,
  PRIMARY KEY (empresa_id),
  FOREIGN KEY (updated_by) REFERENCES auth.users(id),
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  CHECK (((jsonb_typeof(data) = 'object'::text) AND (pg_column_size(data) < 5000000)))
);

create table public.ruta_datos (
  user_id uuid default auth.uid() not null,
  empresa text not null,
  data jsonb not null,
  updated_at timestamp with time zone default now() not null,
  migrado boolean default false not null,
  PRIMARY KEY (user_id, empresa),
  FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CHECK (((char_length(empresa) >= 1) AND (char_length(empresa) <= 40))),
  CHECK ((pg_column_size(data) < 5000000))
);

create table public.solicitudes (
  id bigint not null,
  empresa_id uuid not null,
  plan text not null,
  user_id uuid default auth.uid(),
  nota text,
  atendida boolean default false not null,
  created_at timestamp with time zone default now() not null,
  PRIMARY KEY (id),
  FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL,
  FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE,
  CHECK (((nota IS NULL) OR (char_length(nota) <= 300))),
  CHECK ((plan = ANY (ARRAY['basico'::text, 'pro'::text, 'empresa'::text, 'corporativo'::text])))
);

-- == FUNCIONES ==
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

CREATE OR REPLACE FUNCTION privado.dte_fijo(v jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select (v - 'est' - 'ted' - 'ts' - 'tsT' - 'err' - 'f' - 'd') || jsonb_build_object('d',
    case when jsonb_typeof(v->'d') = 'object' then ((v->'d') - 'folio' - 'refs') || jsonb_build_object('refs',
      (select coalesce(jsonb_agg(case when jsonb_typeof(r) = 'object' then r - 'folio' else r end order by i), '[]'::jsonb)
         from jsonb_array_elements(privado.lista(v->'d'->'refs')) with ordinality t(r, i)))
    else v->'d' end) $function$
;

CREATE OR REPLACE FUNCTION privado.empresa_activa(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.empresas x where x.id = e and (x.prueba_hasta >= now() or coalesce(x.pagado_hasta, '-infinity') + interval '10 days' >= now())) $function$
;

CREATE OR REPLACE FUNCTION privado.sesion_ok()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce((select auth.jwt())->>'aal', 'aal1') = 'aal2'
    or not exists(select 1 from auth.mfa_factors f where f.user_id = (select auth.uid()) and f.status = 'verified') $function$
;

CREATE OR REPLACE FUNCTION privado.es_admin(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.miembros m where m.empresa_id = e and m.user_id = (select auth.uid()) and m.rol = 'admin') and (select privado.sesion_ok()) $function$
;

CREATE OR REPLACE FUNCTION privado.es_dueno()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.duenos d where d.user_id = (select auth.uid())) and (select privado.sesion_ok()) $function$
;

CREATE OR REPLACE FUNCTION privado.es_miembro(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.miembros m where m.empresa_id = e and m.user_id = (select auth.uid())) and (select privado.sesion_ok()) $function$
;

CREATE OR REPLACE FUNCTION privado.lista(v jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ select case when jsonb_typeof(v) = 'array' then v else '[]'::jsonb end $function$
;

CREATE OR REPLACE FUNCTION privado.mats_fijos(d jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(x - 'cost' - 'ean' - 'eanE' - 'ub' order by i), '[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(d->'mats') = 'array' then d->'mats' else '[]'::jsonb end) with ordinality t(x, i) $function$
;

CREATE OR REPLACE FUNCTION privado.mov_fijo(d jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('bw', p->'bw', 'm', p->'m', 'a', p->'a', 'a2', p->'a2', 'q', p->'q') order by i), '[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(d->'pos') = 'array' then d->'pos' else '[]'::jsonb end) with ordinality t(p, i) $function$
;

CREATE OR REPLACE FUNCTION privado.mov_stock(docs jsonb)
 RETURNS TABLE(m text, a text, q numeric)
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  with pos as (
    select p from jsonb_array_elements(case when jsonb_typeof(docs) = 'array' then docs else '[]'::jsonb end) d,
      jsonb_array_elements(case when jsonb_typeof(d->'pos') = 'array' then d->'pos' else '[]'::jsonb end) p
    where jsonb_typeof(p->'q') = 'number')
  select p->>'m', p->>'a',
    case when p->>'bw' in ('311', '312') then -1
         when p->>'bw' in ('561', '101', '501', '552', '701', '602', '651') then 1
         when p->>'bw' in ('562', '102', '502', '551', '702', '601', '652') then -1
         else 0 end * (p->>'q')::numeric
  from pos
  union all
  select p->>'m', p->>'a2', (p->>'q')::numeric from pos where p->>'bw' in ('311', '312') $function$
;

CREATE OR REPLACE FUNCTION privado.revisar_dte(rol text, o jsonb, n jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare od jsonb := privado.lista(o->'dte'); nd jsonb := privado.lista(n->'dte'); ol int := jsonb_array_length(privado.lista(o->'dte'));
begin
  if privado.lista(o->'dtenv') <> privado.lista(n->'dtenv') then return 'dtenv'; end if;
  if od = nd then return null; end if;
  if exists (
    select 1 from jsonb_array_elements(od) with ordinality a(v, i)
    left join jsonb_array_elements(nd) with ordinality b(v, i) using (i)
    where b.v is null or (a.v <> b.v and (
      a.v->>'est' is distinct from 'borrador'
      or coalesce(b.v->>'est', '') not in ('borrador', 'timbrado')
      or privado.dte_fijo(a.v) <> privado.dte_fijo(b.v)))) then
    return 'dte';
  end if;
  if exists (
    select 1 from jsonb_array_elements(nd) with ordinality b(v, i)
    where i > ol and not coalesce(
      v->>'est' in ('borrador', 'timbrado')
      and case v->>'k'
        when 'en' then v->>'td' = '52' and rol in ('bodega', 'ventas')
          and exists (select 1 from jsonb_array_elements(privado.lista(n->'en')) e where e->>'n' = v->>'n')
        when 'fac' then v->>'td' in ('33', '56', '61') and rol = 'ventas'
          and exists (select 1 from jsonb_array_elements(privado.lista(n->'fac')) e where e->>'n' = v->>'n')
        else false end, false)) then
    return 'dte';
  end if;
  return null;
end $function$
;

CREATE OR REPLACE FUNCTION privado.revisar_forma(o jsonb, n jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare k text; od jsonb; nd jsonb; ol int;
begin
  foreach k in array array['docs','log','dte','dtenv'] loop
    if n ? k and jsonb_typeof(n->k) not in ('array', 'null') then return k; end if;
  end loop;
  od := privado.lista(o->'docs'); nd := privado.lista(n->'docs');
  if (select count(*) - count(distinct v->>'n') from jsonb_array_elements(nd) v)
   > (select count(*) - count(distinct v->>'n') from jsonb_array_elements(od) v) then return 'docs'; end if;
  if exists (
    select 1 from jsonb_array_elements(nd) v
    where v->>'n' is not null
      and v->>'n' not in (select w->>'n' from jsonb_array_elements(od) w where w->>'n' is not null)
      and (jsonb_typeof(v->'n') <> 'string' or (v->>'n') !~ '^[^<>"]{1,40}$'
        or coalesce(v->>'f', '') !~ '^\d{4}-\d{2}-\d{2}$'
        or jsonb_array_length(privado.lista(v->'pos')) = 0
        or exists (
          select 1 from jsonb_array_elements(privado.lista(v->'pos')) p
          where jsonb_typeof(p) <> 'object'
            or coalesce(jsonb_typeof(p->'m'), '') <> 'string' or p->>'m' = ''
            or coalesce(jsonb_typeof(p->'a'), '') <> 'string' or p->>'a' = ''
            or coalesce(p->>'bw', '') not in ('561','101','501','552','701','602','651','562','102','502','551','702','601','652','311','312')
            or (p->>'bw' in ('311', '312') and coalesce(p->>'a2', '') = '')
            or case when jsonb_typeof(p->'q') = 'number' then (p->>'q')::numeric < 0 or (p->>'q')::numeric > 1e12 else true end))) then
    return 'docs';
  end if;
  ol := jsonb_array_length(privado.lista(o->'log'));
  if exists (
    select 1 from jsonb_array_elements(privado.lista(n->'log')) with ordinality t(v, i)
    where i > ol and (jsonb_typeof(v) <> 'object' or length(v::text) > 8000
      or coalesce(jsonb_typeof(v->'t'), '') <> 'string' or coalesce(jsonb_typeof(v->'u'), '') <> 'string'
      or coalesce(v->>'f', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(v->>'h', '') !~ '^\d{1,2}:\d{2}')) then
    return 'log';
  end if;
  ol := jsonb_array_length(privado.lista(o->'dte'));
  if exists (
    select 1 from jsonb_array_elements(privado.lista(n->'dte')) with ordinality t(v, i)
    where i > ol and (jsonb_typeof(v) <> 'object' or coalesce(jsonb_typeof(v->'td'), '') <> 'number'
      or coalesce(jsonb_typeof(v->'f'), '') <> 'number' or coalesce(jsonb_typeof(v->'est'), '') <> 'string')) then
    return 'dte';
  end if;
  if n ? 'st' and jsonb_typeof(n->'st') <> 'object' then return 'st'; end if;
  if exists (
    select 1 from jsonb_each(case when jsonb_typeof(n->'st') = 'object' then n->'st' else '{}'::jsonb end) s
    where jsonb_typeof(s.value) <> 'object'
       or exists (select 1 from jsonb_each(s.value) t where jsonb_typeof(t.value) <> 'number')) then
    return 'st';
  end if;
  return null;
end $function$
;

CREATE OR REPLACE FUNCTION privado.revisar_stock(o jsonb, n jsonb)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare od jsonb := case when jsonb_typeof(o->'docs') = 'array' then o->'docs' else '[]'::jsonb end;
        nd jsonb := case when jsonb_typeof(n->'docs') = 'array' then n->'docs' else '[]'::jsonb end;
begin
  if o is null then return null; end if;
  if exists (
    select 1 from jsonb_array_elements(od) a(v)
    left join jsonb_array_elements(nd) b(v) on b.v->>'n' = a.v->>'n'
    where b.v is null or ((a.v->'pos') is distinct from (b.v->'pos') and privado.mov_fijo(a.v) is distinct from privado.mov_fijo(b.v))) then
    return 'movimientos';
  end if;
  if exists (
    select 1 from (
      select x.m, x.a, sum(x.q) q from (
        select s.key m, t.key a, (t.value)::numeric q
          from jsonb_each(case when jsonb_typeof(n->'st') = 'object' then n->'st' else '{}'::jsonb end) s,
               jsonb_each(case when jsonb_typeof(s.value) = 'object' then s.value else '{}'::jsonb end) t
          where jsonb_typeof(t.value) = 'number'
        union all
        select s.key, t.key, -(t.value)::numeric
          from jsonb_each(case when jsonb_typeof(o->'st') = 'object' then o->'st' else '{}'::jsonb end) s,
               jsonb_each(case when jsonb_typeof(s.value) = 'object' then s.value else '{}'::jsonb end) t
          where jsonb_typeof(t.value) = 'number'
        union all
        select k.m, k.a, -k.q from privado.mov_stock(
          (select coalesce(jsonb_agg(v), '[]'::jsonb) from jsonb_array_elements(nd) v
            where v->>'n' not in (select w->>'n' from jsonb_array_elements(od) w where w->>'n' is not null))) k
      ) x group by x.m, x.a) y
    where abs(y.q) > 0.000001) then
    return 'stock';
  end if;
  return null;
end $function$
;

CREATE OR REPLACE FUNCTION privado.sin_llaves(d jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case when jsonb_typeof(d->'sii'->'caf') = 'array' then
    jsonb_set(d, '{sii,caf}', (select coalesce(jsonb_agg(case when jsonb_typeof(c) = 'object' then c - 'pem' else c end order by i), '[]'::jsonb)
      from jsonb_array_elements(d->'sii'->'caf') with ordinality t(c, i)))
  else d end $function$
;

CREATE OR REPLACE FUNCTION privado.usuario_por_correo(p_email text)
 RETURNS TABLE(id uuid, created_at timestamp with time zone, last_sign_in_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select u.id, u.created_at, u.last_sign_in_at from auth.users u where lower(u.email) = lower(p_email) limit 1 $function$
;

CREATE OR REPLACE FUNCTION public.crear_empresa(p_nombre text, p_data jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := auth.uid(); v_email text; v_id uuid;
begin
  if uid is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  if not privado.sesion_ok() then raise exception 'falta_codigo' using errcode = 'RU401'; end if;
  if (select count(*) from public.empresas where creada_por = uid) >= 10 then raise exception 'limite_empresas' using errcode = 'RU002'; end if;
  select email into v_email from auth.users where id = uid;
  insert into public.empresas(nombre, creada_por) values (left(coalesce(nullif(trim(p_nombre),''),'Mi empresa'),80), uid) returning id into v_id;
  insert into public.miembros(empresa_id, user_id, email, rol) values (v_id, uid, lower(v_email), 'admin');
  insert into public.datos(empresa_id, data, version, updated_by) values (v_id, privado.sin_llaves(coalesce(p_data,'{}'::jsonb)), 1, uid); -- llaves
  return v_id;
end $function$
;

CREATE OR REPLACE FUNCTION public.extender_prueba(p_empresa uuid, p_dias integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  if p_dias not between 1 and 90 then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  update public.empresas set prueba_hasta = greatest(now(), prueba_hasta) + make_interval(days => p_dias) where id = p_empresa;
end $function$
;

CREATE OR REPLACE FUNCTION public.fijar_ajuste(p_clave text, p_valor text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  insert into public.ajustes(clave, valor) values (p_clave, p_valor) on conflict (clave) do update set valor = excluded.valor;
end $function$
;

CREATE OR REPLACE FUNCTION public.fijar_plan(p_empresa uuid, p_plan text, p_meses integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  if p_plan not in ('basico','pro','empresa','corporativo') or p_meses not between 0 and 24 then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  update public.empresas set plan = p_plan,
    pagado_hasta = case when p_meses = 0 then pagado_hasta else greatest(now(), coalesce(pagado_hasta, now())) + make_interval(months => p_meses) end
  where id = p_empresa;
  update public.solicitudes set atendida = true where empresa_id = p_empresa and not atendida;
end $function$
;

CREATE OR REPLACE FUNCTION public.folio_libre(p_empresa uuid, p_td smallint)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select min(x) from (
    select greatest(c.desde, coalesce((select max(f.folio) from public.folios f where f.empresa_id = p_empresa and f.td = p_td and f.folio between c.desde and c.hasta), c.desde - 1) + 1) x, c.hasta
    from public.caf_llaves c where c.empresa_id = p_empresa and c.td = p_td) s
  where x <= hasta $function$
;

CREATE OR REPLACE FUNCTION public.guardar_datos(p_empresa uuid, p_data jsonb, p_version bigint)
 RETURNS TABLE(version bigint, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_rol text; o jsonb; k text; v_bad text; secciones text[]; v_ver bigint;
begin
  select m.rol into v_rol from public.miembros m where m.empresa_id = p_empresa and m.user_id = auth.uid();
  if v_rol is null then raise exception 'sin_acceso' using errcode = '42501'; end if;
  if not privado.sesion_ok() then raise exception 'falta_codigo' using errcode = 'RU401'; end if;
  if not privado.empresa_activa(p_empresa) and not privado.es_dueno() then raise exception 'vencida' using errcode = 'RU402'; end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  p_data := p_data - 'trab' - 'liq' - 'remT';
  p_data := privado.sin_llaves(p_data);
  select d.data, d.version into o, v_ver from public.datos d where d.empresa_id = p_empresa for update;
  if v_ver is distinct from p_version or v_ver is null then raise exception 'conflicto' using errcode = 'RU409'; end if;
  v_bad := privado.revisar_forma(o, p_data);
  if v_bad is not null then raise exception 'datos_invalidos:%', v_bad using errcode = '22023'; end if;
  if exists (
    select 1 from jsonb_array_elements(case when jsonb_typeof(o->'log') = 'array' then o->'log' else '[]'::jsonb end) with ordinality a(v, i)
    left join jsonb_array_elements(case when jsonb_typeof(p_data->'log') = 'array' then p_data->'log' else '[]'::jsonb end) with ordinality b(v, i) using (i)
    where b.v is null or (a.v - 'k') <> (b.v - 'k')) then
    raise exception 'sin_permiso:historial' using errcode = 'RU403';
  end if;
  v_bad := privado.revisar_stock(o, p_data);
  if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  if v_rol <> 'admin' then
    secciones := array['cfg','emp','prov','alm','bank','integ','ven','sii'] || case when v_rol = 'bodega' then array['cli','cot','fac'] else array['pc'] end;
    foreach k in array secciones loop
      if (o->k) is distinct from (p_data->k) then v_bad := k; exit; end if;
    end loop;
    if v_bad is null then
      foreach k in array array['asi','fp','af','pres','cierre','cierreH','cc','ctas','bh'] loop
        if (o->k) is null then p_data := p_data - k; -- contab: lo que falta no lo crea quien no es administrador
        elsif (o->k) is distinct from (p_data->k) then v_bad := k; exit; end if;
      end loop;
    end if;
    if v_bad is null and (o->'remE') is distinct from (p_data->'remE') then v_bad := 'remE'; end if;
    if v_bad is null and (o->'recv') is distinct from (p_data->'recv') then v_bad := 'recv'; end if;
    if v_bad is null and privado.mats_fijos(o) is distinct from privado.mats_fijos(p_data) then v_bad := 'mats'; end if;
    if v_bad is null then v_bad := privado.revisar_dte(v_rol, o, p_data); end if;
    if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  end if;
  return query update public.datos d set data = p_data, version = d.version + 1, updated_at = now(), updated_by = auth.uid()
    where d.empresa_id = p_empresa and d.version = p_version returning d.version, d.updated_at;
  if not found then raise exception 'conflicto' using errcode = 'RU409'; end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.guardar_remuneraciones(p_empresa uuid, p_data jsonb, p_version bigint)
 RETURNS TABLE(version bigint, updated_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  if not privado.es_admin(p_empresa) then raise exception 'sin_acceso' using errcode = '42501'; end if;
  if not privado.empresa_activa(p_empresa) and not privado.es_dueno() then raise exception 'vencida' using errcode = 'RU402'; end if;
  if jsonb_typeof(p_data) <> 'object' then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  if coalesce(p_version, 0) = 0 then
    return query insert into public.remuneraciones as r (empresa_id, data, updated_by) values (p_empresa, p_data, auth.uid())
      on conflict (empresa_id) do nothing returning r.version, r.updated_at;
    if not found then raise exception 'conflicto' using errcode = 'RU409'; end if;
    return;
  end if;
  return query update public.remuneraciones r set data = p_data, version = r.version + 1, updated_at = now(), updated_by = auth.uid()
    where r.empresa_id = p_empresa and r.version = p_version returning r.version, r.updated_at;
  if not found then raise exception 'conflicto' using errcode = 'RU409'; end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.iniciar_cuenta(p_vacio jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := auth.uid(); v_email text; v_conf timestamptz; r record; v_id uuid;
begin
  if uid is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  if not privado.sesion_ok() then raise exception 'falta_codigo' using errcode = 'RU401'; end if;
  select lower(email), email_confirmed_at into v_email, v_conf from auth.users where id = uid;
  if v_conf is not null then
    insert into public.miembros(empresa_id, user_id, email, rol)
      select i.empresa_id, uid, v_email, i.rol from public.invitaciones i where i.email = v_email
      on conflict (empresa_id, user_id) do nothing;
    delete from public.invitaciones where email = v_email;
  end if;
  for r in select empresa, data from public.ruta_datos where user_id = uid and not migrado order by empresa loop
    v_id := public.crear_empresa(coalesce(r.data->>'emp','Mi empresa'), r.data);
    update public.miembros set nombre = left(nullif(r.data->'users'->0->>'n',''),60) where empresa_id = v_id and user_id = uid;
    update public.ruta_datos set migrado = true where user_id = uid and empresa = r.empresa;
  end loop;
  if not exists(select 1 from public.miembros where user_id = uid) then
    perform public.crear_empresa('Mi empresa', p_vacio);
  end if;
  return (select count(*) from public.miembros where user_id = uid);
end $function$
;

CREATE OR REPLACE FUNCTION public.mi_nombre(p_nombre text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  update public.miembros set nombre = left(nullif(trim(p_nombre),''),60) where user_id = (select auth.uid()) and (select privado.sesion_ok()) $function$
;

CREATE OR REPLACE FUNCTION public.miembros_ultimo_admin()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.rol = 'admin' and (tg_op = 'DELETE' or new.rol <> 'admin')
     and exists(select 1 from public.empresas e where e.id = old.empresa_id)
     and (select count(*) from public.miembros m where m.empresa_id = old.empresa_id and m.rol = 'admin') <= 1 then
    raise exception 'ultimo_admin' using errcode = 'RU001', hint = 'Debe quedar al menos un administrador.';
  end if;
  return coalesce(new, old);
end $function$
;

CREATE OR REPLACE FUNCTION public.panel_empresas()
 RETURNS TABLE(id uuid, nombre text, plan text, prueba_hasta timestamp with time zone, pagado_hasta timestamp with time zone, creada timestamp with time zone, personas bigint, admin_email text, solicitud text, solicitud_fecha timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  return query select e.id, e.nombre, e.plan, e.prueba_hasta, e.pagado_hasta, e.created_at,
    (select count(*) from public.miembros m where m.empresa_id = e.id),
    (select m.email from public.miembros m where m.empresa_id = e.id and m.rol = 'admin' order by m.created_at limit 1),
    (select s.plan from public.solicitudes s where s.empresa_id = e.id and not s.atendida order by s.created_at desc limit 1),
    (select s.created_at from public.solicitudes s where s.empresa_id = e.id and not s.atendida order by s.created_at desc limit 1)
  from public.empresas e order by e.created_at desc;
end $function$
;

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

CREATE OR REPLACE FUNCTION public.reservar_folio(p_empresa uuid, p_td smallint, p_folio bigint, p_hash text, p_user uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h text;
begin
  if not exists (select 1 from public.caf_llaves c where c.empresa_id = p_empresa and c.td = p_td and p_folio between c.desde and c.hasta) then
    return 'sin_caf';
  end if;
  insert into public.folios(empresa_id, td, folio, dd_sha1, user_id) values (p_empresa, p_td, p_folio, p_hash, p_user)
    on conflict (empresa_id, td, folio) do nothing;
  if found then return 'ok'; end if;
  select f.dd_sha1 into h from public.folios f where f.empresa_id = p_empresa and f.td = p_td and f.folio = p_folio;
  return case when h = p_hash then 'ok' else 'usado' end;
end $function$
;

CREATE OR REPLACE FUNCTION public.reservar_folio_doc(p_empresa uuid, p_td smallint, p_folio bigint, p_hash text, p_user uuid,
  p_k text, p_n text, p_fe text, p_rr text, p_mnt text)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_doc text := concat_ws(':', p_k, p_n, p_fe, p_rr, p_mnt); f public.folios%rowtype; v_otro bigint;
begin
  if not exists (select 1 from public.caf_llaves c where c.empresa_id = p_empresa and c.td = p_td and p_folio between c.desde and c.hasta) then
    return 'sin_caf';
  end if;
  -- el mismo timbre otra vez (se cortó la conexión antes de guardar)
  if exists (select 1 from public.folios x where x.empresa_id = p_empresa and x.td = p_td and x.folio = p_folio and x.dd_sha1 = p_hash) then
    return 'ok';
  end if;
  if not exists (
    select 1 from public.datos d cross join lateral jsonb_array_elements(privado.lista(d.data->'dte')) v
    where d.empresa_id = p_empresa and v->>'est' = 'borrador' and v->>'td' = p_td::text and v->>'k' = p_k and v->>'n' = p_n
      and v->>'fe' = p_fe and v->'d'->'receptor'->>'rut' = p_rr and v->>'mnt' = p_mnt) then
    return 'sin_doc';
  end if;
  insert into public.folios(empresa_id, td, folio, dd_sha1, user_id, doc) values (p_empresa, p_td, p_folio, p_hash, p_user, v_doc)
    on conflict do nothing;
  if found then return 'ok'; end if;
  select * into f from public.folios x where x.empresa_id = p_empresa and x.td = p_td and x.folio = p_folio;
  if f.doc = v_doc then -- el mismo documento, vuelto a timbrar en su mismo folio (cambia solo la hora del timbre)
    update public.folios x set dd_sha1 = p_hash where x.empresa_id = p_empresa and x.td = p_td and x.folio = p_folio;
    return 'ok';
  end if;
  select x.folio into v_otro from public.folios x where x.empresa_id = p_empresa and x.td = p_td and x.doc = v_doc;
  if found then return 'propio:' || v_otro; end if;
  return 'usado';
end $function$
;

CREATE OR REPLACE FUNCTION public.ruta_set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin new.updated_at := now(); return new; end; $function$
;

CREATE OR REPLACE FUNCTION public.usuario_por_correo(p_email text)
 RETURNS TABLE(id uuid, created_at timestamp with time zone, last_sign_in_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select u.id, u.created_at, u.last_sign_in_at from auth.users u where lower(u.email) = lower(p_email) limit 1 $function$
;

-- == TRIGGERS ==
CREATE TRIGGER miembros_ultimo_admin BEFORE DELETE OR UPDATE ON public.miembros FOR EACH ROW EXECUTE FUNCTION miembros_ultimo_admin();
CREATE TRIGGER ruta_datos_updated_at BEFORE INSERT OR UPDATE ON public.ruta_datos FOR EACH ROW EXECUTE FUNCTION ruta_set_updated_at();

-- == RLS (habilitar + políticas) ==
alter table public.ajustes enable row level security;
alter table public.caf_llaves enable row level security;
alter table public.datos enable row level security;
alter table public.dte_xml enable row level security;
alter table public.duenos enable row level security;
alter table public.empresas enable row level security;
alter table public.folios enable row level security;
alter table public.invitaciones enable row level security;
alter table public.miembros enable row level security;
alter table public.remuneraciones enable row level security;
alter table public.ruta_datos enable row level security;
alter table public.solicitudes enable row level security;
create policy "leer ajustes" on public.ajustes as PERMISSIVE for SELECT to authenticated using ((clave = 'pago'::text));
create policy "miembros ven sus rangos de folios" on public.caf_llaves as PERMISSIVE for SELECT to authenticated using (privado.es_miembro(empresa_id));
create policy "miembros leen datos" on public.datos as PERMISSIVE for SELECT to authenticated using (privado.es_miembro(empresa_id));
create policy "miembros guardan dte" on public.dte_xml as PERMISSIVE for INSERT to authenticated with check ((privado.es_miembro(empresa_id) AND (created_by = ( SELECT auth.uid() AS uid))));
create policy "miembros leen sus dte" on public.dte_xml as PERMISSIVE for SELECT to authenticated using (privado.es_miembro(empresa_id));
create policy "me veo como dueno" on public.duenos as PERMISSIVE for SELECT to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy "admin renombra" on public.empresas as PERMISSIVE for UPDATE to authenticated using (privado.es_admin(id)) with check (privado.es_admin(id));
create policy "ver mis empresas" on public.empresas as PERMISSIVE for SELECT to authenticated using (privado.es_miembro(id));
create policy "miembros ven sus folios" on public.folios as PERMISSIVE for SELECT to authenticated using (privado.es_miembro(empresa_id));
create policy "admin cancela invitacion" on public.invitaciones as PERMISSIVE for DELETE to authenticated using (privado.es_admin(empresa_id));
create policy "admin invita" on public.invitaciones as PERMISSIVE for INSERT to authenticated with check ((privado.es_admin(empresa_id) AND (invitado_por = ( SELECT auth.uid() AS uid))));
create policy "admin ve invitaciones" on public.invitaciones as PERMISSIVE for SELECT to authenticated using (privado.es_admin(empresa_id));
create policy "admin cambia rol" on public.miembros as PERMISSIVE for UPDATE to authenticated using (privado.es_admin(empresa_id)) with check (privado.es_admin(empresa_id));
create policy "admin quita a otros" on public.miembros as PERMISSIVE for DELETE to authenticated using ((privado.es_admin(empresa_id) AND (user_id <> ( SELECT auth.uid() AS uid))));
create policy "ver miembros de mi empresa" on public.miembros as PERMISSIVE for SELECT to authenticated using (privado.es_miembro(empresa_id));
create policy "solo admin lee remuneraciones" on public.remuneraciones as PERMISSIVE for SELECT to authenticated using (privado.es_admin(empresa_id));
create policy "borrar mis datos" on public.ruta_datos as PERMISSIVE for DELETE to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "crear mis datos" on public.ruta_datos as PERMISSIVE for INSERT to authenticated with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "editar mis datos" on public.ruta_datos as PERMISSIVE for UPDATE to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "ver mis datos" on public.ruta_datos as PERMISSIVE for SELECT to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "admin pide plan" on public.solicitudes as PERMISSIVE for INSERT to authenticated with check ((privado.es_admin(empresa_id) AND (user_id = ( SELECT auth.uid() AS uid)) AND (atendida = false)));
create policy "admin ve sus solicitudes" on public.solicitudes as PERMISSIVE for SELECT to authenticated using (privado.es_admin(empresa_id));
create policy "pide el segundo paso" on public.ajustes as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.caf_llaves as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.datos as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.dte_xml as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.duenos as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.empresas as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.folios as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.invitaciones as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.miembros as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.remuneraciones as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.ruta_datos as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
create policy "pide el segundo paso" on public.solicitudes as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));

-- == GRANTS (anon / authenticated) ==
grant usage on schema privado to authenticated, service_role;
grant SELECT on public.ajustes to authenticated;
grant SELECT on public.datos to authenticated;
grant INSERT on public.dte_xml to authenticated;
grant SELECT on public.dte_xml to authenticated;
grant SELECT on public.duenos to authenticated;
grant SELECT on public.empresas to authenticated;
grant SELECT on public.folios to authenticated;
grant DELETE on public.invitaciones to authenticated;
grant INSERT on public.invitaciones to authenticated;
grant SELECT on public.invitaciones to authenticated;
grant DELETE on public.miembros to authenticated;
grant SELECT on public.miembros to authenticated;
grant REFERENCES on public.remuneraciones to authenticated;
grant SELECT on public.remuneraciones to authenticated;
grant TRIGGER on public.remuneraciones to authenticated;
grant DELETE on public.ruta_datos to authenticated;
grant INSERT on public.ruta_datos to authenticated;
grant SELECT on public.ruta_datos to authenticated;
grant UPDATE on public.ruta_datos to authenticated;
grant INSERT on public.solicitudes to authenticated;
grant SELECT on public.solicitudes to authenticated;

-- grants por columna (no capturados por el volcado inicial; reflejan producción)
grant update (nombre) on public.empresas to authenticated;
grant update (rol) on public.miembros to authenticated;
-- usuario_por_correo: solo service_role (ver migración 2026-12-29-revoca-usuario-por-correo.sql)
-- funciones: nadie las ejecuta salvo lo que dice aquí
revoke all on function privado.dte_fijo(jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.es_admin(uuid) from public, anon, authenticated, service_role;
revoke all on function privado.es_miembro(uuid) from public, anon, authenticated, service_role;
revoke all on function privado.lista(jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.mats_fijos(jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.revisar_dte(text, jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.revisar_forma(jsonb, jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.sesion_ok() from public, anon, authenticated, service_role;
revoke all on function privado.usuario_por_correo(text) from public, anon, authenticated, service_role;
revoke all on function public.crear_empresa(text, jsonb) from public, anon, authenticated, service_role;
revoke all on function public.extender_prueba(uuid, integer) from public, anon, authenticated, service_role;
revoke all on function public.fijar_ajuste(text, text) from public, anon, authenticated, service_role;
revoke all on function public.fijar_plan(uuid, text, integer) from public, anon, authenticated, service_role;
revoke all on function public.folio_libre(uuid, smallint) from public, anon, authenticated, service_role;
revoke all on function public.guardar_datos(uuid, jsonb, bigint) from public, anon, authenticated, service_role;
revoke all on function public.guardar_remuneraciones(uuid, jsonb, bigint) from public, anon, authenticated, service_role;
revoke all on function public.iniciar_cuenta(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.mi_nombre(text) from public, anon, authenticated, service_role;
revoke all on function public.miembros_ultimo_admin() from public, anon, authenticated, service_role;
revoke all on function public.panel_empresas() from public, anon, authenticated, service_role;
revoke all on function public.reservar_folio(uuid, smallint, bigint, text, uuid) from public, anon, authenticated, service_role;
revoke all on function public.reservar_folio_doc(uuid, smallint, bigint, text, uuid, text, text, text, text, text) from public, anon, authenticated, service_role;
revoke all on function public.usuario_por_correo(text) from public, anon, authenticated, service_role;
grant execute on function public.crear_empresa(text, jsonb) to authenticated, service_role;
grant execute on function public.extender_prueba(uuid, integer) to authenticated, service_role;
grant execute on function public.fijar_ajuste(text, text) to authenticated, service_role;
grant execute on function public.fijar_plan(uuid, text, integer) to authenticated, service_role;
grant execute on function public.guardar_datos(uuid, jsonb, bigint) to authenticated, service_role;
grant execute on function public.guardar_remuneraciones(uuid, jsonb, bigint) to authenticated, service_role;
grant execute on function public.iniciar_cuenta(jsonb) to authenticated, service_role;
grant execute on function public.mi_nombre(text) to authenticated, service_role;
grant execute on function public.panel_empresas() to authenticated, service_role;
grant execute on function privado.es_admin(uuid) to authenticated, service_role;
grant execute on function privado.es_miembro(uuid) to authenticated, service_role;
grant execute on function privado.sesion_ok() to authenticated, service_role;
grant execute on function public.folio_libre(uuid, smallint) to service_role;
grant execute on function public.miembros_ultimo_admin() to service_role;
grant execute on function privado.usuario_por_correo(text) to service_role;
grant execute on function public.usuario_por_correo(text) to service_role;
grant execute on function public.reservar_folio(uuid, smallint, bigint, text, uuid) to service_role;
grant execute on function public.reservar_folio_doc(uuid, smallint, bigint, text, uuid, text, text, text, text, text) to service_role;
revoke all on function public.anotar_errores(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.panel_errores() from public, anon, authenticated, service_role;
revoke all on function public.error_resuelto(text) from public, anon, authenticated, service_role;
grant execute on function public.anotar_errores(jsonb) to authenticated, service_role;
grant execute on function public.panel_errores() to authenticated, service_role;
grant execute on function public.error_resuelto(text) to authenticated, service_role;
-- estas las puede ejecutar cualquiera (permiso por defecto de Postgres): privado.empresa_activa(uuid), privado.es_dueno(), privado.mov_fijo(jsonb), privado.mov_stock(jsonb), privado.revisar_stock(jsonb, jsonb), privado.sin_llaves(jsonb), public.ruta_set_updated_at()
grant execute on function public.ruta_set_updated_at() to anon, authenticated, service_role;
grant all on all tables in schema public to service_role;
