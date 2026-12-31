#!/usr/bin/env bash
# Ensayo completo del respaldo con datos inventados y un Supabase imitado: volcar, cifrar, abrir, restaurar y comparar.
# Uso (como root, desde la raíz del repo):  PGBIN=/usr/lib/postgresql/17/bin tests/respaldo.sh
# Con GUARDAR=carpeta deja ahí una copia del respaldo inventado, para ensayar en un proyecto de Supabase de prueba.
# Necesita PostgreSQL 17 y age. Usa una base temporal en /var/tmp, que se borra al terminar. No se conecta a internet.
set -euo pipefail
B=${PGBIN:?Falta PGBIN}; R=$(cd "$(dirname "$0")/.." && pwd); D=$(mktemp -d /var/tmp/ruta-respaldo.XXXX); export PATH="$B:$PATH"
fin() { su postgres -c "$B/pg_ctl -D $D/pg -m immediate stop" >/dev/null 2>&1 || true; rm -rf "$D"; }; trap fin EXIT
chown postgres "$D"; chmod 755 "$D"
su postgres -c "$B/initdb -D $D/pg -U supabase_admin -A trust >/dev/null && $B/pg_ctl -D $D/pg -o '-k $D -c listen_addresses= -c fsync=off -c wal_level=logical' -l $D/log -w start >/dev/null"
export PGHOST=$D
sa() { psql -Xq -v ON_ERROR_STOP=1 -U supabase_admin "$@"; }
# roles y límites como en Supabase: «postgres» no es superusuario, no puede tocar lo de supabase_admin, y puede usar session_replication_role
sa -d postgres <<'SQL'
create role postgres login createdb createrole bypassrls replication; create role anon; create role authenticated; create role service_role bypassrls;
grant anon, authenticated, service_role to postgres; create role supabase_auth_admin; grant set on parameter session_replication_role to postgres;
SQL
proyecto() {
  sa -d postgres -c "create database $1 owner postgres"
  sa -d "$1" >/dev/null <<'SQL'
create schema auth authorization supabase_auth_admin; create schema extensions; create extension pgcrypto schema extensions; grant usage on schema auth, extensions to postgres, anon, authenticated, service_role;
create table auth.users (instance_id uuid, id uuid primary key, aud varchar(255), role varchar(255), email varchar(255), encrypted_password varchar(255), email_confirmed_at timestamptz, invited_at timestamptz,
  confirmation_token varchar(255), confirmation_sent_at timestamptz, recovery_token varchar(255), recovery_sent_at timestamptz, email_change_token_new varchar(255), email_change varchar(255), email_change_sent_at timestamptz,
  last_sign_in_at timestamptz, raw_app_meta_data jsonb, raw_user_meta_data jsonb, is_super_admin boolean, created_at timestamptz, updated_at timestamptz, phone text default null unique, phone_confirmed_at timestamptz,
  phone_change text default '', phone_change_token varchar(255) default '', phone_change_sent_at timestamptz, confirmed_at timestamptz generated always as (least(email_confirmed_at, phone_confirmed_at)) stored,
  email_change_token_current varchar(255) default '', email_change_confirm_status smallint default 0, banned_until timestamptz, reauthentication_token varchar(255) default '', reauthentication_sent_at timestamptz,
  is_sso_user boolean default false not null, deleted_at timestamptz, is_anonymous boolean default false not null);
create table auth.identities (provider_id text not null, user_id uuid not null references auth.users(id) on delete cascade, identity_data jsonb not null, provider text not null, last_sign_in_at timestamptz,
  created_at timestamptz, updated_at timestamptz, email text generated always as (lower(identity_data ->> 'email')) stored, id uuid primary key default gen_random_uuid(), unique (provider_id, provider));
alter table auth.users owner to supabase_auth_admin; alter table auth.identities owner to supabase_auth_admin; grant all on auth.users, auth.identities to postgres;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;
create table auth.mfa_factors (id uuid primary key, user_id uuid not null, status text not null); alter table auth.mfa_factors owner to supabase_auth_admin; grant all on auth.mfa_factors to postgres;
grant usage on schema public to anon, authenticated, service_role;
-- un proyecto nuevo da permisos a todos sobre cada tabla y función que se crea en public
alter default privileges for role supabase_admin in schema public grant all on tables to postgres, anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on sequences to anon, authenticated, service_role;
create publication supabase_realtime; alter publication supabase_realtime owner to postgres;
SQL
}
proyecto origen; proyecto destino
export PGUSER=postgres
PGDATABASE=origen psql -Xq -v ON_ERROR_STOP=1 -o /dev/null -f "$R/docs/esquema-base.sql"
PGDATABASE=origen psql -Xq -v ON_ERROR_STOP=1 -o /dev/null <<'SQL'
set session_replication_role = replica;
insert into auth.users(instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) select '00000000-0000-0000-0000-000000000000', md5('u' || g)::uuid, 'authenticated', 'authenticated', 'persona' || g || '@ejemplo.cl', extensions.crypt('Clave-inventada-' || g, extensions.gen_salt('bf', 6)), now(), '', '', '', '', '{"provider":"email","providers":["email"]}', '{}', now(), now() from generate_series(1, 40) g;
insert into auth.identities(provider_id, user_id, provider, identity_data, last_sign_in_at, created_at, updated_at) select id::text, id, 'email', jsonb_build_object('email', email, 'sub', id), now(), now(), now() from auth.users;
insert into public.empresas(id, nombre) select md5('e' || g)::uuid, 'Distribuidora Ñandú «' || g || '»' from generate_series(1, 5) g;
insert into public.miembros(empresa_id, user_id, email, rol) select md5('e' || (g % 5 + 1))::uuid, md5('u' || g)::uuid, 'persona' || g || '@ejemplo.cl', 'admin' from generate_series(1, 40) g;
insert into public.datos(empresa_id, data) select id, jsonb_build_object('emp', nombre, 'mats', (select jsonb_agg(jsonb_build_object('m', i, 'd', E'Azúcar\t"1 kg"\n' || i)) from generate_series(1, 300) i)) from public.empresas;
alter publication supabase_realtime add table public.datos, public.miembros;
SQL
huella() { PGDATABASE=$1 psql -XAtq -v ON_ERROR_STOP=1 <<'SQL'
select 'datos ' || md5(string_agg(t::text, '' order by empresa_id)) from public.datos t;
select 'cuentas ' || md5(string_agg(id || email || encrypted_password, '' order by id)) from auth.users;
select 'miembros ' || md5(string_agg(t::text, '' order by user_id)) from public.miembros t;
select 'reglas ' || md5(string_agg(schemaname || tablename || policyname || cmd || coalesce(qual, '') || coalesce(with_check, '') || roles::text, '' order by tablename, policyname)) || ' ' || count(*) from pg_policies;
select 'rls ' || string_agg(relname || relrowsecurity::text, ',' order by relname) from pg_class c join pg_namespace n on n.oid = relnamespace where relkind = 'r' and nspname in ('public', 'privado');
select 'permisos ' || md5(string_agg(oid::regprocedure::text || prosecdef::text || (select string_agg(r || has_function_privilege(r, p.oid, 'execute')::text, '') from unnest(array['anon', 'authenticated', 'service_role']) r) || md5(prosrc), '' order by oid::regprocedure::text)) || ' ' || count(*) from pg_proc p where pronamespace in ('public'::regnamespace, 'privado'::regnamespace);
select 'tablas ' || md5(string_agg(relname || (select string_agg(r || x || has_table_privilege(r, c.oid, x)::text, '') from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['select', 'insert', 'update', 'delete']) x), '' order by relname)) from pg_class c where relkind = 'r' and relnamespace in ('public'::regnamespace, 'privado'::regnamespace);
select 'disparadores ' || md5(string_agg(tgrelid::regclass || tgname, '' order by 1)) || ' ' || count(*) from (select tgrelid, tgname from pg_trigger where not tgisinternal order by tgrelid::regclass::text, tgname) x;
select 'en vivo ' || string_agg(tablename, ',' order by tablename) from pg_publication_tables where pubname = 'supabase_realtime';
SQL
}
if [ -n "${CLAVE_PRIVADA:-}" ]; then cp "$CLAVE_PRIVADA" "$D/clave.txt"; else age-keygen -o "$D/clave.txt" 2>/dev/null; fi
PUB=${CLAVE_PUBLICA:-$(age-keygen -y "$D/clave.txt")}
PGDATABASE=origen bash "$R/.github/respaldo/volcar.sh" "$D/salida"
tar -czf "$D/r.tar.gz" -C "$D/salida" . && age -r "$PUB" -o "$D/r.tar.gz.age" "$D/r.tar.gz"
! grep -aq "Azúcar\|persona1@" "$D/r.tar.gz.age" || { echo "FALLA: el archivo cifrado deja ver datos"; exit 1; }
age-keygen -o "$D/otra.txt" 2>/dev/null; ! age -d -i "$D/otra.txt" "$D/r.tar.gz.age" >/dev/null 2>&1 || { echo "FALLA: se abrió con otra clave"; exit 1; }
mkdir "$D/abierto"; age -d -i "$D/clave.txt" "$D/r.tar.gz.age" | tar -xzf - -C "$D/abierto"
PGDATABASE=destino bash "$R/.github/respaldo/restaurar.sh" "$D/abierto"
[ -z "${GUARDAR:-}" ] || cp -r "$D/abierto" "$GUARDAR"
diff <(huella origen) <(huella destino) || { echo "FALLA: lo restaurado no es igual"; exit 1; }
if PGDATABASE=destino bash "$R/.github/respaldo/restaurar.sh" "$D/abierto" >/dev/null 2>&1; then echo "FALLA: restauró encima de un proyecto con datos"; exit 1; fi
[ -z "${VER:-}" ] || huella destino
echo "respaldo: OK"
