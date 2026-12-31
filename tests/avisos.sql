-- Avisos al celular (docs/migraciones/2026-12-31-avisos-al-celular.sql): se prueba docs/esquema-base.sql completo en un Postgres vacío.
-- Uso (desde la raíz del repo):  createdb ruta_prueba && psql -v ON_ERROR_STOP=1 -q -d ruta_prueba -f tests/avisos.sql
-- Termina con «avisos: OK». pg_net se imita con una tabla donde quedan las llamadas.
do $$ declare r text; begin
  foreach r in array array['anon','authenticated','service_role'] loop if not exists (select 1 from pg_roles where rolname = r) then execute 'create role ' || r; end if; end loop;
end $$;
create schema auth; grant usage on schema auth, public to anon, authenticated, service_role;
create table auth.users (id uuid primary key, email text, email_confirmed_at timestamptz, last_sign_in_at timestamptz, created_at timestamptz);
create table auth.sessions (id uuid primary key, user_id uuid not null, not_after timestamptz);
create table auth.mfa_factors (id uuid primary key default gen_random_uuid(), user_id uuid not null, status text not null);
create function auth.jwt() returns jsonb language sql stable as $$ select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
\o /dev/null
\i docs/esquema-base.sql
\o
create function public.t_u(x text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000000000' || x)::uuid $$;
-- cada persona tiene una sesión con su mismo número
create function public.t_como(x text) returns void language sql as $$ select set_config('request.jwt.claims', case when x = '' then '' else jsonb_build_object('sub', public.t_u(x), 'aal', 'aal1', 'session_id', public.t_u(x))::text end, false) $$;
create function public.t_err(q text) returns text language plpgsql as $$ begin execute q; return 'ok'; exception when others then return sqlstate; end $$;
create function public.t_ep(x text) returns text language sql immutable as $$ select 'https://fcm.googleapis.com/fcm/send/' || x $$;
create function public.t_act(x text) returns text language sql as $$ select public.t_err(format('select public.aviso_activar(%L, repeat(''A'', 87), repeat(''B'', 22))', x)) $$;
create function public.t_eq(d jsonb) returns text language sql as $$ select coalesce(string_agg(right(e->>'endpoint', 2), ',' order by e->>'endpoint'), '') from jsonb_array_elements(d->'equipos') e $$;
insert into auth.users(id) select t_u(x) from unnest(array['a1','b1','c1','f1']) x;
insert into auth.sessions(id, user_id) select id, id from auth.users;
insert into public.empresas(id, nombre, plan) values (t_u('01'), 'Distribuidora Uno', 'empresa'), (t_u('02'), 'Distribuidora Dos', 'empresa');
insert into public.miembros(empresa_id, user_id, email, rol) values (t_u('01'), t_u('a1'), 'a', 'admin'), (t_u('01'), t_u('b1'), 'b', 'bodega'), (t_u('01'), t_u('c1'), 'c', 'ventas'), (t_u('02'), t_u('f1'), 'f', 'admin'), (t_u('02'), t_u('a1'), 'a', 'ventas');
insert into public.datos(empresa_id, data) values (t_u('01'), '{"cli":{"1":{"n":"Almacén Sol"}},"mats":[{"m":"P1","d":"Arroz","um":"CJ","pr":1000}]}');
insert into privado.enlaces(empresa_id, cli, token, nombre) values (t_u('01'), '1', repeat('k', 22), 'Almacén Sol');
create function public.t_pide(x text) returns text language sql as $$ select public.t_err(format('select public.portal_pedir(repeat(''k'', 22), %L, ''[{"m":"P1","q":2}]'', '''', 2000)', public.t_u(x))) $$;

-- 1. nadie llega directo a las tablas ni a las funciones del servidor
do $$ declare r text; begin
  foreach r in array array['anon', 'authenticated'] loop
    execute 'set local role ' || r;
    assert t_err('select * from privado.avisos') = '42501' and t_err('select * from privado.avisos_conf') = '42501' and t_err('select privado.avisar(t_u(''99''))') = '42501', '1 tablas ' || r;
    assert t_err('select public.aviso_tomar(t_u(''99''))') = '42501' and t_err('select public.aviso_llave(null, null, ''x'')') = '42501' and t_err('select public.aviso_olvidar(''{}'')') = '42501', '1 servidor ' || r;
  end loop;
  set local role anon; assert t_act(t_ep('x1')) = '42501' and t_err('select public.aviso_quitar(''x'')') = '42501' and t_err('select public.aviso_probar(''x'')') = '42501', '1 sin cuenta';
  reset role;
end $$;

-- 2. sin configurar ni pg_net, el pedido entra igual
set role authenticated; select t_como('a1') \g /dev/null
do $$ begin assert t_act(t_ep('a1')) = 'ok', '2 activar'; end $$;
reset role; select t_como('') \g /dev/null
set role anon; do $$ begin assert t_pide('10') = 'ok', '2 pedido sin llave'; end $$; reset role;
do $$ begin
  assert public.aviso_llave(null, null, 'https://p/avisar') is null, '2 sin llave';
  assert public.aviso_llave('PUB', '{"d":"x"}', 'https://p/avisar')->>'publica' = 'PUB' and public.aviso_llave('OTRA', '{}', 'https://p/avisar')->>'publica' = 'PUB', '2 la llave no se reemplaza';
end $$;
set client_min_messages = error;
set role anon; do $$ begin assert t_pide('11') = 'ok', '2 pedido sin pg_net'; end $$; reset role;
reset client_min_messages;
create schema net; create table net.cola(i serial, url text, body jsonb);
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000) returns bigint language sql as $$ insert into net.cola(url, body) values ($1, $2) returning i $$;

-- 3. solo direcciones de servicios de avisos y llaves con forma válida
set role authenticated; select t_como('c1') \g /dev/null
do $$ declare e text; begin
  foreach e in array array['http://fcm.googleapis.com/x', 'https://malo.cl/x', 'https://fcm.googleapis.com.malo.cl/x', 'https://127.0.0.1/x', 'https://xpush.apple.com/x', 'https://fcm.googleapis.com', 'https://a@fcm.googleapis.com/x', 'https://fcm.googleapis.com:99/x', E'https://fcm.googleapis.com/x\ny', 'https://fcm.googleapis.com/' || repeat('x', 1000)] loop
    assert t_act(e) = '23514', '3 ' || left(e, 60); end loop;
  assert t_err(format('select public.aviso_activar(%L, ''corta'', repeat(''B'', 22))', t_ep('z1'))) = '23514', '3 llave';
  assert t_act('https://web.push.apple.com/abc') = 'ok' and t_act('https://wns2-by3p.notify.windows.com/w/?token=1') = 'ok' and t_act('https://updates.push.services.mozilla.com/wpush/v2/1') = 'ok', '3 válidas';
  perform public.aviso_quitar(q.v) from unnest(array['https://web.push.apple.com/abc', 'https://wns2-by3p.notify.windows.com/w/?token=1', 'https://updates.push.services.mozilla.com/wpush/v2/1']) q(v);
  assert t_act(t_ep('c1')) = 'ok', '3 ventas';
end $$;
select t_como('b1') \g /dev/null
do $$ begin assert t_act(t_ep('b1')) = 'ok', '3 bodega'; end $$;
select t_como('f1') \g /dev/null
do $$ begin assert t_act(t_ep('f1')) = 'ok', '3 otra empresa'; end $$;
reset role; select t_como('') \g /dev/null

-- 4. un pedido avisa una sola vez, solo a administradores y vendedores de esa empresa
set role anon; do $$ begin assert t_pide('12') = 'ok' and t_pide('12') = 'ok', '4 pedido repetido'; end $$; reset role;
do $$ declare d jsonb; begin
  assert (select count(*) = 1 and min(url) = 'https://p/avisar' and min(body::text) = jsonb_build_object('id', t_u('12'))::text from net.cola), '4 una llamada, sin datos del pedido';
  set local role service_role; d := public.aviso_tomar(t_u('12'));
  assert t_eq(d) = 'a1,c1' and d->>'cliente' = 'Almacén Sol' and d->>'neto' = '2000' and d->>'n' = '1' and d->>'tipo' = 'pedido' and d->>'empresa' = 'Distribuidora Uno', '4 ' || d::text;
  assert (select string_agg(right(e->>'endpoint', 2) || (e->>'varias'), ',' order by e->>'endpoint') from jsonb_array_elements(d->'equipos') e) = 'a1true,c1false', '4 varias empresas';
  assert public.aviso_tomar(t_u('12')) is null and public.aviso_tomar(t_u('77')) is null and public.aviso_tomar(null) is null, '4 una sola vez';
  reset role;
end $$;

-- 5. deja de avisar al cerrar la sesión, al vencer, al salir del equipo o al pasar a bodega
delete from auth.sessions where id = t_u('a1');
set role anon; do $$ begin assert t_pide('13') = 'ok', '5'; end $$; reset role;
do $$ begin assert t_eq(public.aviso_tomar(t_u('13'))) = 'c1', '5 sesión cerrada'; end $$;
update auth.sessions set not_after = now() - interval '1 minute' where id = t_u('c1');
update public.pedidos_enlace set estado = 'rechazado';
set role anon; do $$ begin assert t_pide('14') = 'ok', '5'; end $$; reset role;
do $$ begin assert t_eq(public.aviso_tomar(t_u('14'))) = '', '5 sesión vencida'; end $$;
update auth.sessions set not_after = null; update public.miembros set rol = 'bodega' where user_id = t_u('c1');
delete from net.cola; set role anon; do $$ begin assert t_pide('15') = 'ok', '5'; end $$; reset role;
do $$ begin assert t_eq(public.aviso_tomar(t_u('15'))) = '', '5 pasó a bodega'; end $$;
update public.miembros set rol = 'ventas' where user_id = t_u('c1');
-- un pedido viejo o ya resuelto no avisa
update public.pedidos_enlace set avisado = null, creado = now() - interval '2 hours' where id = t_u('15');
do $$ begin assert public.aviso_tomar(t_u('15')) is null and public.aviso_tomar(t_u('11')) is null, '5 viejo o resuelto'; end $$;

-- 6. aviso de prueba: solo al propio equipo, con pausa entre uno y otro, y una sola vez
delete from net.cola; set role authenticated; select t_como('c1') \g /dev/null
do $$ begin
  assert t_err(format('select public.aviso_probar(%L)', t_ep('f1'))) = 'RU404', '6 equipo ajeno';
  assert t_err(format('select public.aviso_probar(%L)', t_ep('c1'))) = 'ok' and t_err(format('select public.aviso_probar(%L)', t_ep('c1'))) = 'RU429', '6 pausa';
end $$;
reset role;
do $$ declare t uuid; d jsonb; begin
  select (body->>'id')::uuid into strict t from net.cola; d := public.aviso_tomar(t);
  assert d->>'tipo' = 'prueba' and t_eq(d) = 'c1' and public.aviso_tomar(t) is null, '6 prueba';
end $$;

-- 7. cambio de persona en el mismo equipo, quitar solo lo propio, tope de 10 y olvidar
set role authenticated; select t_como('f1') \g /dev/null
do $$ begin
  perform public.aviso_quitar(t_ep('c1')); assert t_act(t_ep('b1')) = 'ok', '7 cambia de persona';
  for i in 10..25 loop assert t_act(t_ep(i::text)) = 'ok', '7 varios'; end loop;
end $$;
reset role;
do $$ begin
  assert (select user_id from privado.avisos where endpoint = t_ep('c1')) = t_u('c1'), '7 no quita lo ajeno';
  assert (select count(*) from privado.avisos where user_id = t_u('b1')) = 0 and (select count(*) from privado.avisos where user_id = t_u('f1')) = 10, '7 tope';
  perform public.aviso_olvidar(array[t_ep('c1')]); assert not exists (select 1 from privado.avisos where endpoint = t_ep('c1')), '7 olvidar';
end $$;

-- 8. con dos pasos: sin el código no se activa ni se prueba
insert into auth.mfa_factors(user_id, status) values (t_u('f1'), 'verified');
set role authenticated;
do $$ begin assert t_act(t_ep('f9')) = 'RU401' and t_err(format('select public.aviso_probar(%L)', t_ep('b1'))) = 'RU401', '8 dos pasos'; end $$;
reset role;
\echo avisos: OK
