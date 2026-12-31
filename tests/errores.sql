-- Aviso de errores (docs/migraciones/2026-12-31-aviso-de-errores.sql): se prueba docs/esquema-base.sql completo en un Postgres vacío.
-- Uso (desde la raíz del repo):  createdb ruta_prueba && psql -v ON_ERROR_STOP=1 -q -d ruta_prueba -f tests/errores.sql
-- Termina con «errores: OK».
do $$ declare r text; begin
  foreach r in array array['anon','authenticated','service_role'] loop if not exists (select 1 from pg_roles where rolname = r) then execute 'create role ' || r; end if; end loop;
end $$;
create schema auth; grant usage on schema auth, public to anon, authenticated, service_role;
create table auth.users (id uuid primary key, email text, email_confirmed_at timestamptz, last_sign_in_at timestamptz, created_at timestamptz);
create table auth.mfa_factors (id uuid primary key default gen_random_uuid(), user_id uuid not null, status text not null);
create function auth.jwt() returns jsonb language sql stable as $$ select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
\o /dev/null
\i docs/esquema-base.sql
\o
insert into auth.users(id) select ('00000000-0000-0000-0000-0000000000' || x)::uuid from unnest(array['d1','a1','b1']) x; -- d1 es el dueño
insert into public.duenos(user_id) values ('00000000-0000-0000-0000-0000000000d1');
create function public.t_como(x text) returns void language sql as $$ select set_config('request.jwt.claims', jsonb_build_object('sub', '00000000-0000-0000-0000-0000000000' || x, 'aal', 'aal1')::text, false) $$;
create function public.t_err(q text) returns text language plpgsql as $$ begin execute q; return 'ok'; exception when others then return sqlstate; end $$;

set role anon;
do $$ begin assert t_err('select public.anotar_errores(''[]'')') = '42501' and t_err('select * from public.panel_errores()') = '42501', '1 sin cuenta no puede nada'; end $$;
reset role; set role authenticated;
do $$ declare r record; e jsonb; begin
  perform t_como('a1');
  assert t_err('select * from privado.errores') = '42501' and t_err('delete from privado.errores') = '42501' and t_err('insert into privado.errores_quien values (''x'', auth.uid())') = '42501', '2 nadie toca las tablas directo';
  assert t_err('select * from public.panel_errores()') = '42501' and t_err('select public.error_resuelto(''x'')') = '42501', '3 solo el dueño ve y resuelve';
  -- 4. lo mismo de dos personas es una sola línea, aunque cambie el número de línea del código
  perform public.anotar_errores('[{"m":"TypeError: x (reading ''fp'')","p":"despachos","d":"vDesp:100 render:20","a":"pick","e":"iPhone","n":3}]');
  perform t_como('b1');
  perform public.anotar_errores('[{"m":"TypeError: x (reading ''fp'')","p":"despachos","d":"vDesp:111 render:25","a":"pick","e":"Android","n":1}]');
  -- 5. datos que no deben quedar, y campos raros
  perform public.anotar_errores('[{"m":"SyntaxError: \"Juan Pérez 12.345.678-9\" juan@ejemplo.cl 987654321 \"cola sin cerrar Ana","p":"<b>x</b>","d":"<img src=x onerror=1>","a":"a b","e":"Marciano","n":"9999"}]');
  -- 6. basura: no falla ni guarda
  perform public.anotar_errores('{"m":"x"}'), public.anotar_errores('[1,null,"a",{},{"m":"  "}]'), public.anotar_errores(null);
  perform t_como('d1');
  assert (select count(*) from public.panel_errores()) = 2, '6 líneas: ' || (select count(*) from public.panel_errores());
  select * into r from public.panel_errores() where pantalla = 'despachos';
  assert r.veces = 4 and r.personas = 2 and r.donde = 'vDesp:111 render:25' and r.equipo = 'Android', '4 ' || r::text;
  select * into r from public.panel_errores() where pantalla = 'otra';
  assert r.mensaje !~ 'Juan|Ana|juan|345|987' and r.donde = '' and r.accion = '' and r.equipo = 'Otro' and r.veces = 1, '5 ' || r::text;
  -- 7. resuelto se va; si vuelve a pasar, aparece de nuevo desde cero
  perform public.error_resuelto((select huella from public.panel_errores() where pantalla = 'despachos'));
  assert (select count(*) from public.panel_errores()) = 1, '7 resuelto';
  -- 8. topes: 10 por envío y 30 distintos por persona al día
  perform t_como('a1');
  for i in 1..6 loop perform public.anotar_errores((select jsonb_agg(jsonb_build_object('m', 'E ' || chr(64 + i) || chr(96 + j), 'p', 'stock')) from generate_series(1, 15) j)); end loop;
  perform t_como('d1');
  assert (select count(*) from public.panel_errores() where pantalla = 'stock') = 30, '8 tope: ' || (select count(*) from public.panel_errores() where pantalla = 'stock');
end $$;
reset role;
-- 9. lo que no se repite en 90 días se borra, y quien cierra su cuenta no deja rastro
update privado.errores set ultima = now() - interval '91 days' where pantalla = 'stock';
do $$ begin
  perform t_como('b1'); perform public.anotar_errores('[{"m":"nuevo","p":"stock"}]');
  assert (select count(*) from privado.errores where pantalla = 'stock') = 1, '9 vencidos';
  delete from auth.users where id = '00000000-0000-0000-0000-0000000000b1';
  assert (select count(*) from privado.errores_quien where user_id = '00000000-0000-0000-0000-0000000000b1') = 0, '9 cuenta borrada';
  -- 10. con los dos pasos activados y sin el código, tampoco
  insert into auth.mfa_factors(user_id, status) values ('00000000-0000-0000-0000-0000000000d1', 'verified'); perform t_como('d1');
  assert t_err('select public.anotar_errores(''[]'')') = 'RU401' and t_err('select * from public.panel_errores()') = '42501', '10 falta el código';
end $$;
select 'errores: OK';
