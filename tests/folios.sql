-- Prueba local de docs/migraciones/2026-12-29-folio-por-documento.sql en un Postgres vacío (no Supabase).
-- Uso (desde la raíz del repo):
--   createdb ruta_folios && psql -v ON_ERROR_STOP=1 -q -d ruta_folios -f tests/folios.sql
create schema privado;
do $$ declare r text; begin foreach r in array array['anon','authenticated','service_role'] loop
  if not exists (select 1 from pg_roles where rolname = r) then execute 'create role ' || r; end if; end loop; end $$;
create function privado.lista(j jsonb) returns jsonb language sql immutable as $$ select case when jsonb_typeof(j) = 'array' then j else '[]'::jsonb end $$;
create table public.datos (empresa_id uuid primary key, data jsonb not null);
create table public.caf_llaves (empresa_id uuid, td smallint, desde bigint, hasta bigint);
create table public.folios (empresa_id uuid not null, td smallint not null, folio bigint not null, dd_sha1 text not null, user_id uuid,
  created_at timestamptz not null default now(), primary key (empresa_id, td, folio));
\i docs/migraciones/2026-12-29-folio-por-documento.sql

insert into public.caf_llaves values ('00000000-0000-0000-0000-00000000000e', 33, 1, 50);
insert into public.folios values ('00000000-0000-0000-0000-00000000000e', 33, 5, repeat('a', 40), null);
insert into public.datos values ('00000000-0000-0000-0000-00000000000e', '{"dte":[
  {"td":33,"f":5,"k":"fac","n":"900","fe":"2026-12-02","mnt":1190,"est":"borrador","d":{"receptor":{"rut":"1-9"}}},
  {"td":33,"f":6,"k":"fac","n":"901","fe":"2026-12-02","mnt":2380,"est":"borrador","d":{"receptor":{"rut":"1-9"}}},
  {"td":33,"f":4,"k":"fac","n":"800","fe":"2026-12-01","mnt":500,"est":"timbrado","d":{"receptor":{"rut":"1-9"}}}]}');

create function pg_temp.r(folio bigint, h text, n text, mnt text default '1190', fe text default '2026-12-02', td int default 33, rr text default '1-9', emp text default 'e') returns text language sql as $$
  select public.reservar_folio_doc(('00000000-0000-0000-0000-00000000000' || emp)::uuid, td::smallint, folio, repeat(h, 40), null, 'fac', n, fe, rr, mnt) $$;
create function pg_temp.igual(a text, b text, que text) returns void language plpgsql as $$ begin
  if a is distinct from b then raise exception '%: se esperaba «%» y dio «%»', que, b, a; end if; end $$;

do $$ begin
  perform pg_temp.igual(pg_temp.r(7, 'b', '999'), 'sin_doc', 'documento que no existe');
  perform pg_temp.igual(pg_temp.r(7, 'b', '900', '9999'), 'sin_doc', 'monto distinto');
  perform pg_temp.igual(pg_temp.r(7, 'b', '900', fe => '2026-12-03'), 'sin_doc', 'fecha distinta');
  perform pg_temp.igual(pg_temp.r(7, 'b', '900', rr => '2-7'), 'sin_doc', 'cliente distinto');
  perform pg_temp.igual(pg_temp.r(7, 'b', '800', '500', '2026-12-01'), 'sin_doc', 'documento ya timbrado');
  perform pg_temp.igual(pg_temp.r(7, 'b', '900', emp => 'f'), 'sin_caf', 'otra empresa');
  perform pg_temp.igual(pg_temp.r(51, 'b', '900'), 'sin_caf', 'folio fuera de rango');
  perform pg_temp.igual((select count(*)::text from public.folios), '1', 'lo rechazado no reserva folios');
  perform pg_temp.igual(pg_temp.r(5, 'b', '900'), 'usado', 'folio de otro documento');
  perform pg_temp.igual(pg_temp.r(5, 'a', '900'), 'ok', 'mismo timbre anterior a la migración');
  perform pg_temp.igual(pg_temp.r(6, 'b', '900'), 'ok', 'primer folio del documento');
  perform pg_temp.igual(pg_temp.r(6, 'b', '900'), 'ok', 'reintento idéntico');
  perform pg_temp.igual(pg_temp.r(7, 'c', '900'), 'propio:6', 'segundo folio para el mismo documento');
  perform pg_temp.igual(pg_temp.r(5, 'c', '900'), 'propio:6', 'folio ajeno cuando ya tiene uno');
  perform pg_temp.igual(pg_temp.r(6, 'd', '900'), 'ok', 'retimbrar en su propio folio');
  perform pg_temp.igual(pg_temp.r(6, 'e', '901', '2380'), 'usado', 'folio de otro documento nuevo');
  perform pg_temp.igual(pg_temp.r(7, 'e', '901', '2380'), 'ok', 'otro documento, otro folio');
  perform pg_temp.igual((select string_agg(folio::text, ',' order by folio) from public.folios), '5,6,7', 'folios ocupados');
  -- datos restaurados: el mismo número interno con otro contenido es otro documento y no toca el folio anterior
  update public.datos set data = jsonb_set(data, '{dte,0,mnt}', '4000');
  perform pg_temp.igual(pg_temp.r(6, 'f', '900', '4000'), 'usado', 'número interno repetido con otro contenido');
  if has_function_privilege('authenticated', 'public.reservar_folio_doc(uuid,smallint,bigint,text,uuid,text,text,text,text,text)', 'execute')
    or has_function_privilege('anon', 'public.reservar_folio_doc(uuid,smallint,bigint,text,uuid,text,text,text,text,text)', 'execute') then
    raise exception 'solo service_role puede reservar'; end if;
end $$;
\echo folios: OK
