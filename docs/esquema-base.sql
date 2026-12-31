-- Esquema base de Ruta ERP (reconstruido desde la base de producción el 2026-12-29).
-- Solo DDL: funciones, tablas, RLS, triggers y grants. Sin datos ni secretos.
-- Fuente de referencia para auditar/reconstruir; las migraciones por fecha aplican los cambios encima.

-- Al día con las migraciones hasta 2026-12-31-avisos-al-celular.sql.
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

create table privado.enlaces (
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  cli text not null check (char_length(cli) between 1 and 40),
  token text not null unique check (token ~ '^[A-Za-z0-9_-]{22}$'),
  nombre text not null, -- el nombre del cliente al crear el enlace: si ese número pasa a ser otro cliente, el enlace deja de servir
  creado timestamptz not null default now(),
  creado_por uuid references auth.users(id) on delete set null,
  ultimo timestamptz,
  dia date not null default current_date,
  vistas integer not null default 0,
  primary key (empresa_id, cli)
);
create index enlaces_creado_por on privado.enlaces (creado_por);
alter table privado.enlaces enable row level security;
revoke all on privado.enlaces from public, anon, authenticated, service_role;

create table public.pedidos_enlace (
  id uuid primary key,
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  cli text not null,
  items jsonb not null check (jsonb_typeof(items) = 'array'),
  nota text not null default '' check (char_length(nota) <= 300),
  neto bigint not null check (neto > 0),
  estado text not null default 'nuevo' check (estado in ('nuevo', 'confirmado', 'rechazado')),
  pedido text check (char_length(pedido) <= 40),
  creado timestamptz not null default now(),
  resuelto timestamptz,
  resuelto_por uuid references auth.users(id) on delete set null,
  avisado timestamptz
);
create index pedidos_enlace_lista on public.pedidos_enlace (empresa_id, cli, creado desc);
create index pedidos_enlace_resuelto_por on public.pedidos_enlace (resuelto_por);
alter table public.pedidos_enlace enable row level security;
revoke all on public.pedidos_enlace from public, anon, authenticated, service_role;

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

-- administradores y vendedores: bodega no ve precios
CREATE OR REPLACE FUNCTION privado.es_ventas(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.miembros m where m.empresa_id = e and m.user_id = (select auth.uid()) and m.rol in ('admin', 'ventas')) and (select privado.sesion_ok()) $function$
;
-- número guardado como número o como texto; lo que no es número vale 0
CREATE OR REPLACE FUNCTION privado.num(v jsonb)
 RETURNS double precision
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case when jsonb_typeof(v) = 'number' or (jsonb_typeof(v) = 'string' and (v #>> '{}') ~ '^-?\d{1,15}(\.\d{1,10})?$') then (v #>> '{}')::double precision else 0 end $function$
;

-- lo que ve el cliente: el mismo precio que calcula la app (precio) y si hay stock, sin decir cuánto
CREATE OR REPLACE FUNCTION privado.portal_catalogo(d jsonb, c text)
 RETURNS TABLE(i bigint, m text, nom text, cont text, um text, pr bigint, disp text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with cl as (select d->'cli'->c v), lis as (select d->'cfg'->'listas'->(cl.v->>'lp')->'p' p, privado.num(cl.v->'desc') dto from cl),
  ped as (select p->>'m' m, sum(privado.num(p->'conf')) q from jsonb_array_elements(privado.lista(d->'va')) v, jsonb_array_elements(privado.lista(v->'pos')) p group by 1),
  prep as (select p->>'m' m, sum(privado.num(p->'q')) q from jsonb_array_elements(privado.lista(d->'en')) e, jsonb_array_elements(privado.lista(e->'pos')) p
    where coalesce(e->>'sm', '') in ('', 'false') group by 1),
  pr as (select t.i, x, x->>'m' m,
      case when privado.num(lis.p->(x->>'m')) > 0 then floor(privado.num(lis.p->(x->>'m')) + 0.5)
        else floor(privado.num(x->'pr') * (1 - lis.dto / 100) + 0.5) end pr,
      (select coalesce(sum(privado.num(s.value)), 0) from jsonb_each(case when jsonb_typeof(d->'st'->(x->>'m')) = 'object' then d->'st'->(x->>'m') else '{}'::jsonb end) s)
      - case when x->>'lot' = 'true' then (select coalesce(sum(privado.num(l->'q')), 0)
          from jsonb_each(case when jsonb_typeof(d->'lot'->(x->>'m')) = 'object' then d->'lot'->(x->>'m') else '{}'::jsonb end) b, jsonb_array_elements(privado.lista(b.value)) l
          where l->>'v' < to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD')) else 0 end
      - coalesce((select q from ped where ped.m = x->>'m'), 0) - coalesce((select q from prep where prep.m = x->>'m'), 0) hay
    from jsonb_array_elements(privado.lista(d->'mats')) with ordinality t(x, i), lis where x->>'m' <> '')
  select pr.i, pr.m, left(coalesce(x->>'d', pr.m), 120), left(coalesce(x->>'cont', ''), 60), coalesce(x->>'um', ''), pr.pr::bigint,
    case when hay <= 0 then 'no' when hay < privado.num(x->'min') then 'pocas' else 'si' end
  from pr where pr.pr between 1 and 1000000000 order by pr.i $function$
;

-- comprueba la clave del enlace. Todo lo que no sirve responde igual, para no dar pistas
CREATE OR REPLACE FUNCTION privado.portal_abrir(p_token text, OUT emp uuid, OUT c text, OUT d jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l privado.enlaces; hoy date := (now() at time zone 'America/Santiago')::date;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_-]{22}$' then raise exception 'enlace_no_vale' using errcode = 'RU404'; end if;
  update privado.enlaces e set vistas = case when e.dia = hoy then e.vistas + 1 else 1 end, dia = hoy, ultimo = now()
    where e.token = p_token and (e.dia <> hoy or e.vistas < 1000) returning * into l;
  if l.token is null then
    if exists (select 1 from privado.enlaces e where e.token = p_token) then raise exception 'muchas_veces' using errcode = 'RU429'; end if;
    raise exception 'enlace_no_vale' using errcode = 'RU404';
  end if;
  select x.data into d from public.datos x where x.empresa_id = l.empresa_id;
  if d is null or (d->'cli'->l.cli->>'n') is distinct from l.nombre then raise exception 'enlace_no_vale' using errcode = 'RU404'; end if;
  if not exists (select 1 from public.empresas e where e.id = l.empresa_id and e.plan in ('empresa', 'corporativo'))
    or not (privado.empresa_activa(l.empresa_id) or exists (select 1 from public.miembros m join public.duenos u on u.user_id = m.user_id where m.empresa_id = l.empresa_id)) then
    raise exception 'pausado' using errcode = 'RU402';
  end if;
  emp := l.empresa_id; c := l.cli;
end $function$
;

CREATE OR REPLACE FUNCTION public.portal_ver(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare emp uuid; c text; d jsonb;
begin
  select a.emp, a.c, a.d into emp, c, d from privado.portal_abrir(p_token) a;
  return jsonb_build_object(
    'empresa', coalesce(nullif(btrim(d->'cfg'->>'rs'), ''), (select e.nombre from public.empresas e where e.id = emp)),
    'tel', coalesce(d->'cfg'->>'tel', ''),
    'cliente', d->'cli'->c->>'n',
    'productos', (select coalesce(jsonb_agg(jsonb_build_object('m', k.m, 'd', k.nom, 'cont', k.cont, 'um', k.um, 'pr', k.pr, 'disp', k.disp) order by k.i), '[]'::jsonb) from privado.portal_catalogo(d, c) k),
    -- el estado sale del pedido real: si el equipo cambió las cantidades al confirmarlo, el cliente ve las nuevas
    'pedidos', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'f', p.creado,
        'est', case when v.o is null then case when p.estado = 'nuevo' then 'nuevo' else 'rechazado' end when coalesce(v.o->>'cancel', '') not in ('', 'false') then 'cancelado'
          when (select bool_and(privado.num(x->'ent') >= privado.num(x->'q')) from jsonb_array_elements(privado.lista(v.o->'pos')) x) then 'despachado' else 'confirmado' end,
        'n', case when v.o is null then null else v.o->>'n' end,
        'items', case when v.o is null then p.items else (select coalesce(jsonb_agg(jsonb_build_object('m', x->>'m', 'q', privado.num(x->'q'), 'pr', privado.num(x->'pr'),
            'd', coalesce((select left(y->>'d', 120) from jsonb_array_elements(privado.lista(d->'mats')) y where y->>'m' = x->>'m' limit 1), 'Producto')) order by i), '[]'::jsonb)
          from jsonb_array_elements(privado.lista(v.o->'pos')) with ordinality t(x, i)) end) order by p.creado desc), '[]'::jsonb)
      from (select * from public.pedidos_enlace q where q.empresa_id = emp and q.cli = c order by q.creado desc limit 10) p
      left join lateral (select o from jsonb_array_elements(privado.lista(d->'va')) o where o->>'pid' = p.id::text and o->>'cli' = c limit 1) v on true));
end $function$
;

CREATE OR REPLACE FUNCTION public.portal_pedir(p_token text, p_id uuid, p_items jsonb, p_nota text, p_neto bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare emp uuid; c text; d jsonb; it jsonb; n int; tot numeric; k int;
begin
  select a.emp, a.c, a.d into emp, c, d from privado.portal_abrir(p_token) a;
  if p_id is null then raise exception 'pedido_invalido' using errcode = '22023'; end if;
  -- si el mismo envío llega dos veces (señal mala, doble toque), queda uno solo
  if exists (select 1 from public.pedidos_enlace p where p.id = p_id and p.empresa_id = emp and p.cli = c) then return jsonb_build_object('id', p_id); end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 200 then raise exception 'pedido_invalido' using errcode = '22023'; end if;
  n := jsonb_array_length(p_items);
  if exists (select 1 from jsonb_array_elements(p_items) x where case when jsonb_typeof(x) = 'object' and jsonb_typeof(x->'m') = 'string' and jsonb_typeof(x->'q') = 'number'
      then (x->>'q')::numeric <> trunc((x->>'q')::numeric) or (x->>'q')::numeric not between 1 and 9999 else true end)
    or (select count(distinct x->>'m') from jsonb_array_elements(p_items) x) <> n then raise exception 'pedido_invalido' using errcode = '22023'; end if;
  -- nombre y precio salen de la base, nunca de lo que manda el celular
  select count(*), jsonb_agg(jsonb_build_object('m', g.m, 'd', g.nom, 'um', g.um, 'q', (x->>'q')::int, 'pr', g.pr) order by t.ord), sum((x->>'q')::numeric * g.pr)
    into k, it, tot from jsonb_array_elements(p_items) with ordinality t(x, ord) join privado.portal_catalogo(d, c) g on g.m = x->>'m';
  if k <> n or tot is distinct from p_neto::numeric then raise exception 'cambio_precio' using errcode = 'RU409'; end if;
  if (select count(*) from public.pedidos_enlace p where p.empresa_id = emp and p.cli = c and p.estado = 'nuevo'
      and not exists (select 1 from jsonb_array_elements(privado.lista(d->'va')) o where o->>'pid' = p.id::text)) >= 5
    or (select count(*) from public.pedidos_enlace p where p.empresa_id = emp and p.cli = c and p.creado > now() - interval '1 day') >= 20 then
    raise exception 'muchos_pedidos' using errcode = 'RU429';
  end if;
  delete from public.pedidos_enlace p where p.empresa_id = emp and p.estado <> 'nuevo' and p.creado < now() - interval '180 days';
  insert into public.pedidos_enlace (id, empresa_id, cli, items, nota, neto) values (p_id, emp, c, it, left(btrim(regexp_replace(coalesce(p_nota, ''), '[[:cntrl:]]+', ' ', 'g')), 300), tot);
  return jsonb_build_object('id', p_id);
end $function$
;

CREATE OR REPLACE FUNCTION public.enlaces_ver(p_empresa uuid)
 RETURNS TABLE(cli text, token text, nombre text, creado timestamp with time zone, ultimo timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_ventas(p_empresa) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  return query select e.cli, e.token, e.nombre, e.creado, e.ultimo from privado.enlaces e where e.empresa_id = p_empresa;
end $function$
;

CREATE OR REPLACE FUNCTION public.enlace_crear(p_empresa uuid, p_cli text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare nom text; t text;
begin
  if not privado.es_ventas(p_empresa) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  if not exists (select 1 from public.empresas e where e.id = p_empresa and e.plan in ('empresa', 'corporativo'))
    or not (privado.empresa_activa(p_empresa) or privado.es_dueno()) then raise exception 'vencida' using errcode = 'RU402'; end if;
  select x.data->'cli'->p_cli->>'n' into nom from public.datos x where x.empresa_id = p_empresa;
  if nom is null then raise exception 'cliente_no_guardado' using errcode = 'RU404'; end if;
  -- 122 bits al azar: no se puede adivinar
  t := rtrim(translate(encode(decode(replace(gen_random_uuid()::text, '-', ''), 'hex'), 'base64'), '+/', '-_'), '=');
  insert into privado.enlaces as e (empresa_id, cli, token, nombre, creado_por) values (p_empresa, p_cli, t, nom, auth.uid())
    on conflict (empresa_id, cli) do update set token = case when e.nombre = excluded.nombre then e.token else excluded.token end, nombre = excluded.nombre
    returning e.token into t;
  return t;
end $function$
;

CREATE OR REPLACE FUNCTION public.enlace_anular(p_empresa uuid, p_cli text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_ventas(p_empresa) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  delete from privado.enlaces e where e.empresa_id = p_empresa and e.cli = p_cli;
end $function$
;

-- cierra un pedido por enlace. «Confirmado» solo si ya está guardado en los pedidos de la empresa; «rechazado» solo si no lo está
CREATE OR REPLACE FUNCTION public.pedido_resolver(p_id uuid, p_rechazar boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.pedidos_enlace; num text;
begin
  select * into r from public.pedidos_enlace p where p.id = p_id for update;
  if r.id is null or not privado.es_ventas(r.empresa_id) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  select o->>'n' into num from public.datos x, jsonb_array_elements(privado.lista(x.data->'va')) o where x.empresa_id = r.empresa_id and o->>'pid' = p_id::text limit 1;
  if num is null and (not coalesce(p_rechazar, false) or r.estado <> 'nuevo') then return r.estado; end if;
  update public.pedidos_enlace p set estado = case when num is null then 'rechazado' else 'confirmado' end, pedido = left(num, 40), resuelto = coalesce(p.resuelto, now()), resuelto_por = coalesce(p.resuelto_por, auth.uid())
    where p.id = p_id returning p.estado into r.estado;
  return r.estado;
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

-- == TRIGGERS ==
create trigger pedido_avisa after insert on public.pedidos_enlace for each row execute function privado.pedido_avisa();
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

create policy "ventas ve los pedidos por enlace" on public.pedidos_enlace as PERMISSIVE for SELECT to authenticated using (privado.es_ventas(empresa_id));
create policy "pide el segundo paso" on public.pedidos_enlace as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
grant SELECT on public.pedidos_enlace to authenticated;
grant all on public.pedidos_enlace to service_role;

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
revoke all on function privado.es_ventas(uuid) from public, anon, authenticated, service_role;
grant execute on function privado.es_ventas(uuid) to authenticated, service_role;

revoke all on function privado.num(jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.portal_catalogo(jsonb, text) from public, anon, authenticated, service_role;
revoke all on function privado.portal_abrir(text) from public, anon, authenticated, service_role;
revoke all on function public.portal_ver(text) from public, anon, authenticated, service_role;
revoke all on function public.portal_pedir(text, uuid, jsonb, text, bigint) from public, anon, authenticated, service_role;
revoke all on function public.enlaces_ver(uuid) from public, anon, authenticated, service_role;
revoke all on function public.enlace_crear(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.enlace_anular(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.pedido_resolver(uuid, boolean) from public, anon, authenticated, service_role;
-- las únicas dos que se pueden llamar sin cuenta
grant execute on function public.portal_ver(text) to anon, authenticated, service_role;
grant execute on function public.portal_pedir(text, uuid, jsonb, text, bigint) to anon, authenticated, service_role;
grant execute on function public.enlaces_ver(uuid) to authenticated, service_role;
grant execute on function public.enlace_crear(uuid, text) to authenticated, service_role;
grant execute on function public.enlace_anular(uuid, text) to authenticated, service_role;
grant execute on function public.pedido_resolver(uuid, boolean) to authenticated, service_role;

-- estas las puede ejecutar cualquiera (permiso por defecto de Postgres): privado.empresa_activa(uuid), privado.es_dueno(), privado.mov_fijo(jsonb), privado.mov_stock(jsonb), privado.revisar_stock(jsonb, jsonb), privado.sin_llaves(jsonb), public.ruta_set_updated_at()
grant execute on function public.ruta_set_updated_at() to anon, authenticated, service_role;
grant all on all tables in schema public to service_role;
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

-- con ella la base llama a la función «avisar»; en un Postgres sin pg_net los pedidos entran igual, sin aviso
do $$ begin if exists (select 1 from pg_available_extensions where name = 'pg_net') then create extension if not exists pg_net with schema extensions; end if; end $$;
-- avisa al equipo en vivo cuando llega un pedido
do $$ begin if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then alter publication supabase_realtime add table public.pedidos_enlace; end if; end $$;

