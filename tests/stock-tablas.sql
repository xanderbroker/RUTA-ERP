-- Prueba local de docs/migraciones/2026-12-07-stock-en-tablas-propias.sql en un Postgres vacío (no Supabase).
-- Uso (desde la raíz del repo):
--   createdb ruta_prueba && psql -v ON_ERROR_STOP=1 -q -d ruta_prueba -f tests/stock-tablas.sql
-- Imita lo mínimo de Supabase (auth.uid, roles, privado.*) y ejecuta casos con assert; termina con «stock-tablas: OK».

-- --- imitación mínima de Supabase ---
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
end $$;
create schema if not exists auth;
create schema if not exists privado;
create or replace function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('prueba.uid', true), '')::uuid $$;
create table public.empresas (id uuid primary key default gen_random_uuid(), nombre text not null, plan text not null default 'empresa');
create table public.miembros (empresa_id uuid not null, user_id uuid not null, rol text not null default 'admin', primary key (empresa_id, user_id));
create table public.datos (empresa_id uuid primary key, data jsonb not null, version bigint not null default 1, updated_at timestamptz not null default now(), updated_by uuid);
create or replace function privado.empresa_activa(uuid) returns boolean language sql stable as $$ select true $$;
create or replace function privado.es_dueno() returns boolean language sql stable as $$ select false $$;
create or replace function privado.sin_llaves(d jsonb) returns jsonb language sql immutable as $$ select d $$;
create or replace function privado.es_miembro(e uuid) returns boolean language sql stable security definer set search_path to '' as $$ select exists (select 1 from public.miembros m where m.empresa_id = e and m.user_id = auth.uid()) $$;
grant usage on schema auth, privado to authenticated;
create or replace function privado.mats_fijos(d jsonb) returns jsonb language sql immutable as $$ select d->'mats' $$;

-- funciones de stock en producción (mov_stock, mov_fijo, revisar_stock) y la migración nueva
\i docs/migraciones/2026-12-06-stock-solo-por-movimientos.sql
\i docs/migraciones/2026-12-07-stock-en-tablas-propias.sql

-- --- datos ---
-- empresa E con 2 movimientos: entrada 501 de 10 en B1 y traspaso 311 de 3 de B1 a B2 → st = {P: {B1: 7, B2: 3}}
insert into public.empresas (id, nombre) values ('00000000-0000-0000-0000-00000000000e', 'E'), ('00000000-0000-0000-0000-0000000000ff', 'Otra');
insert into public.miembros values
  ('00000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-0000000000a1', 'admin'),
  ('00000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-0000000000b1', 'bodega');
insert into public.datos (empresa_id, data) values ('00000000-0000-0000-0000-00000000000e', '{
  "log": [], "mats": [{"m":"P"}],
  "docs": [{"n":"1","f":"2026-12-01","txt":"","pos":[{"i":1,"bw":"501","m":"P","a":"B1","q":10}]},
           {"n":"2","f":"2026-12-02","txt":"","pos":[{"i":1,"bw":"311","m":"P","a":"B1","a2":"B2","q":3}]}],
  "st": {"P": {"B1": 7, "B2": 3}}}');

create or replace function pg_temp.falla(sql text) returns text language plpgsql as $$
begin execute sql; return null; exception when others then return sqlstate || ' ' || sqlerrm; end $$;

-- --- casos ---
do $$
declare E uuid := '00000000-0000-0000-0000-00000000000e'; r jsonb; v text; d jsonb;
begin
  -- 1. sin interruptor: guardar_datos sigue como hoy (revisar_stock rechaza stock cambiado a mano)
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000a1', true);
  select data into d from public.datos where empresa_id = E;
  v := pg_temp.falla(format('select * from public.guardar_datos(%L, %L, 1)', E, jsonb_set(d, '{st,P,B1}', '99')));
  assert v like 'RU403 sin_permiso:stock%', '1 modo datos: stock a mano rechazado → ' || coalesce(v, 'null');
  assert pg_temp.falla(format('select public.registrar_movimientos(%L, %L)', E, '[{"n":"9","pos":[]}]')) like 'RU403 stock_en_datos%', '1 RPC rechazada sin interruptor';

  -- 2. solo un administrador migra
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000b1', true);
  assert pg_temp.falla(format('select public.migrar_stock_a_tablas(%L)', E)) like 'RU403 sin_permiso:admin%', '2 bodega no migra';
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000c9', true);
  assert pg_temp.falla(format('select public.migrar_stock_a_tablas(%L)', E)) like '42501%', '2 ajeno no migra';

  -- 3. migración
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000a1', true);
  r := public.migrar_stock_a_tablas(E);
  assert r = '{"movimientos": 2, "stock": 2, "sin_movimientos_que_lo_expliquen": 0}'::jsonb, '3 resumen ' || r;
  assert (select stock_tablas from public.empresas where id = E), '3 interruptor';
  assert (select not (data ? 'docs') and not (data ? 'st') and version = 2 from public.datos where empresa_id = E), '3 JSON sin docs ni st';
  assert (select q from public.stock where empresa_id = E and m = 'P' and a = 'B1') = 7, '3 stock B1';
  assert pg_temp.falla(format('select public.migrar_stock_a_tablas(%L)', E)) like 'RU409 ya_en_tablas%', '3 no migra dos veces';

  -- 4. registrar: despacho 601 de 5 desde B1 (cualquier rol)
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000b1', true);
  perform public.registrar_movimientos(E, '[{"n":"3","f":"2026-12-07","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":5}]}]');
  assert (select q from public.stock where empresa_id = E and m = 'P' and a = 'B1') = 2, '4 stock tras despacho';
  -- reintento del mismo movimiento: no duplica
  perform public.registrar_movimientos(E, '[{"n":"3","f":"2026-12-07","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":5}]}]');
  assert (select q from public.stock where empresa_id = E and m = 'P' and a = 'B1') = 2, '4 reintento no duplica';
  -- mismo número con otro contenido: conflicto
  v := pg_temp.falla(format('select public.registrar_movimientos(%L, %L)', E, '[{"n":"3","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":1}]}]'));
  assert v like 'RU409 conflicto%', '4 número repetido → ' || coalesce(v, 'null');
  -- no alcanza: sacar 3 de B1 con 2; nada queda registrado
  v := pg_temp.falla(format('select public.registrar_movimientos(%L, %L)', E, '[{"n":"4","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":3}]}]'));
  assert v like 'RU409 no_alcanza:P / B1%', '4 no alcanza → ' || coalesce(v, 'null');
  assert not exists (select 1 from public.mov_bodega where empresa_id = E and n = '4'), '4 nada registrado';
  assert (select q from public.stock where empresa_id = E and m = 'P' and a = 'B1') = 2, '4 stock intacto';
  -- entrada a un producto y bodega nuevos crea la fila
  perform public.registrar_movimientos(E, '[{"n":"5","pos":[{"i":1,"bw":"501","m":"Q","a":"B2","q":4}]}]');
  assert (select q from public.stock where empresa_id = E and m = 'Q' and a = 'B2') = 4, '4 fila nueva';
  -- datos inválidos
  assert pg_temp.falla(format('select public.registrar_movimientos(%L, %L)', E, '[{"pos":[]}]')) like '22023%', '4 sin número';

  -- 5. editar: el texto sí, la cantidad no
  perform public.editar_movimiento(E, '{"n":"3","f":"2026-12-07","txt":"Guía 120","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":5}]}');
  assert (select doc->>'txt' from public.mov_bodega where empresa_id = E and n = '3') = 'Guía 120', '5 texto';
  assert pg_temp.falla(format('select public.editar_movimiento(%L, %L)', E, '{"n":"3","pos":[{"i":1,"bw":"601","m":"P","a":"B1","q":1}]}')) like 'RU403 sin_permiso:movimientos%', '5 cantidad no';

  -- 6. guardar_datos en modo tablas: docs y st del navegador se ignoran; el resto de las reglas sigue
  select data into d from public.datos where empresa_id = E;
  perform * from public.guardar_datos(E, d || '{"docs": [], "st": {"P": {"B1": 999}}, "cli": [1]}', 2);
  assert (select not (data ? 'docs') and not (data ? 'st') and data->'cli' = '[1]' and version = 3 from public.datos where empresa_id = E), '6 docs/st ignorados';
  select data into d from public.datos where empresa_id = E;
  assert pg_temp.falla(format('select * from public.guardar_datos(%L, %L, 2)', E, d)) like 'RU409 conflicto%', '6 versión vieja → RU409';
  assert pg_temp.falla(format('select * from public.guardar_datos(%L, %L, 3)', E, d || '{"remE": {"pol": {}}}')) like 'RU403 sin_permiso:remE%', '6 bodega no cambia remE';
  assert pg_temp.falla(format('select * from public.guardar_datos(%L, %L, 3)', E, d || '{"cli": [2]}')) like 'RU403 sin_permiso:cli%', '6 bodega no cambia clientes';

  -- 7. lectura: RLS solo deja ver la propia empresa (se prueba como authenticated)
  insert into public.stock values ('00000000-0000-0000-0000-0000000000ff', 'X', 'B', 1);

  -- 8. vuelta atrás
  perform set_config('prueba.uid', '00000000-0000-0000-0000-0000000000a1', true);
  r := public.volver_stock_a_datos(E);
  assert r = '{"movimientos": 4}'::jsonb, '8 resumen ' || r;
  select data into d from public.datos where empresa_id = E;
  assert d->'st' = '{"P": {"B1": 2, "B2": 3}, "Q": {"B2": 4}}'::jsonb, '8 st ' || (d->'st');
  assert jsonb_array_length(d->'docs') = 4 and not (select stock_tablas from public.empresas where id = E), '8 docs e interruptor';
  assert privado.revisar_stock(d, d) is null, '8 JSON devuelto pasa revisar_stock';
  -- y se vuelve a migrar igual
  r := public.migrar_stock_a_tablas(E);
  assert r->>'movimientos' = '4' and r->>'sin_movimientos_que_lo_expliquen' = '0', '8 re-migración ' || r;
end $$;

-- 7 (cont.). RLS como authenticated
set role authenticated;
select set_config('prueba.uid', '00000000-0000-0000-0000-0000000000b1', false);
do $$ begin
  assert (select count(*) from public.stock) = 3 and (select count(*) from public.mov_bodega) = 4, '7 solo lo propio (P/B1, P/B2, Q/B2; no la fila de la otra empresa): ' || (select count(*) from public.stock);
end $$;
reset role;
select 'stock-tablas: OK';
