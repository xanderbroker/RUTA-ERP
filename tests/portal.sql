-- Portal con enlace privado (docs/migraciones/2026-12-31-portal-con-enlace.sql): se prueba docs/esquema-base.sql completo en un Postgres vacío.
-- Uso (desde la raíz del repo):  createdb ruta_prueba && psql -v ON_ERROR_STOP=1 -q -d ruta_prueba -f tests/portal.sql
-- Termina con «portal: OK».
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
create function public.t_u(x text) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000000000' || x)::uuid $$;
create function public.t_como(x text) returns void language sql as $$ select set_config('request.jwt.claims', case when x = '' then '' else jsonb_build_object('sub', public.t_u(x), 'aal', 'aal1')::text end, false) $$;
create function public.t_err(q text) returns text language plpgsql as $$ begin execute q; return 'ok'; exception when others then if sqlstate not like 'RU%' and sqlstate not in ('42501','22023','23505') then raise notice '% % %', sqlstate, sqlerrm, q; end if; return sqlstate; end $$;
insert into auth.users(id) select t_u(x) from unnest(array['a1','b1','c1','f1','d1']) x;
insert into public.empresas(id, nombre, plan) values (t_u('01'), 'Distribuidora Uno', 'empresa'), (t_u('02'), 'Distribuidora Dos', 'empresa');
insert into public.miembros(empresa_id, user_id, email, rol) values (t_u('01'), t_u('a1'), 'a', 'admin'), (t_u('01'), t_u('b1'), 'b', 'bodega'), (t_u('01'), t_u('c1'), 'c', 'ventas'), (t_u('02'), t_u('f1'), 'f', 'admin');
insert into public.datos(empresa_id, data) values (t_u('02'), '{"cli":{"1":{"n":"Ajeno"}},"mats":[]}'), (t_u('01'), $j${
 "cfg":{"rs":"","tel":"9 1111 2222","rut":"76.111.111-1","listas":{"L1":{"n":"Mayorista","p":{"P2":900.4,"P3":0}}}},
 "cli":{"1":{"n":"Almacén Sol","rut":"9.999.999-9","desc":15,"lim":777777},"2":{"n":"Minimarket Luna","desc":10,"lp":"L1"}},
 "mats":[{"m":"P1","d":"Arroz","cont":"12 x 1 kg","um":"CJ","pr":1150,"cost":801,"min":5,"prov":"9"},{"m":"P2","d":"Aceite","um":"CJ","pr":2000,"cost":1501,"min":1,"lot":true},
  {"m":"P3","d":"Fideos","um":"UN","pr":"1000","min":0},{"m":"P4","d":"Sin precio","um":"UN","pr":0},{"m":"P5","d":"Raro","um":"UN","pr":{"x":1}}],
 "st":{"P1":{"0001":10,"0002":2},"P2":{"0001":6},"P3":{"0001":0}},"lot":{"P2":{"0001":[{"l":"V","v":"2020-01-01","q":4},{"l":"B","v":"2999-01-01","q":2}]}},
 "va":[{"n":"10","cli":"2","pos":[{"m":"P1","q":5,"conf":5}]}],"en":[{"n":"80","pos":[{"m":"P1","q":3}]},{"n":"81","sm":"49","pos":[{"m":"P1","q":100}]}],
 "fac":[{"cli":"1","m":555555}]}$j$);
create table public.t_enl(k text primary key, t text); grant all on public.t_enl to authenticated, anon;

-- 1. sin cuenta: nada más que las dos funciones, y solo con la clave
set role anon; select t_como('') \g /dev/null
do $$ begin
  assert t_err('select * from public.pedidos_enlace') = '42501' and t_err('select * from privado.enlaces') = '42501' and t_err('select privado.portal_abrir(''x'')') = '42501', '1 tablas';
  assert t_err('select public.enlaces_ver(t_u(''01''))') = '42501' and t_err('select public.enlace_crear(t_u(''01''),''1'')') = '42501' and t_err('select public.pedido_resolver(t_u(''99''),true)') = '42501', '1 funciones del equipo';
  assert t_err('select public.portal_ver(null)') = 'RU404' and t_err('select public.portal_ver('''')') = 'RU404' and t_err('select public.portal_ver(repeat(''A'',22))') = 'RU404' and t_err('select public.portal_ver(''%'')') = 'RU404', '1 claves falsas';
end $$;
reset role; set role authenticated;
do $$ declare t text; begin
  -- 2. quién administra los enlaces
  perform t_como('b1'); assert t_err('select public.enlace_crear(t_u(''01''),''1'')') = '42501' and t_err('select * from public.enlaces_ver(t_u(''01''))') = '42501' and t_err('select public.enlace_anular(t_u(''01''),''1'')') = '42501', '2 bodega no';
  perform t_como('f1'); assert t_err('select public.enlace_crear(t_u(''01''),''1'')') = '42501' and t_err('select * from public.enlaces_ver(t_u(''01''))') = '42501' and t_err('select public.enlace_anular(t_u(''01''),''1'')') = '42501', '2 otra empresa no';
  perform t_como('c1'); insert into t_enl values ('1', public.enlace_crear(t_u('01'), '1')), ('2', public.enlace_crear(t_u('01'), '2'));
  assert (select count(distinct x.t) from t_enl x) = 2 and (select bool_and(x.t ~ '^[A-Za-z0-9_-]{22}$') from t_enl x), '2 claves distintas';
  assert public.enlace_crear(t_u('01'), '1') = (select x.t from t_enl x where k = '1'), '2 pedirlo de nuevo devuelve el mismo';
  assert t_err('select public.enlace_crear(t_u(''01''),''77'')') = 'RU404', '2 cliente que no existe';
  assert t_err('insert into public.pedidos_enlace(id,empresa_id,cli,items,neto) values (gen_random_uuid(),t_u(''01''),''1'',''[]'',1)') = '42501' and t_err('update public.pedidos_enlace set estado=''nuevo''') = '42501' and t_err('delete from public.pedidos_enlace') = '42501', '2 la tabla no se escribe directo';
end $$;
reset role; set role anon;
do $$ declare v jsonb; w jsonb; begin
  perform t_como('');
  -- 3. cada cliente ve su precio y nada que no le corresponda
  v := public.portal_ver((select t from t_enl where k = '1')); w := public.portal_ver((select t from t_enl where k = '2'));
  assert v->>'empresa' = 'Distribuidora Uno' and v->>'cliente' = 'Almacén Sol', '3 nombres';
  assert (select string_agg(x->>'m' || ':' || (x->>'pr') || ':' || (x->>'disp'), ' ' order by x->>'m') from jsonb_array_elements(v->'productos') x) = 'P1:978:pocas P2:1700:si P3:850:no', '3 precios 1 ' || (v->'productos')::text;
  assert (select string_agg(x->>'m' || ':' || (x->>'pr'), ' ' order by x->>'m') from jsonb_array_elements(w->'productos') x) = 'P1:1035 P2:900 P3:900', '3 precios 2 ' || (w->'productos')::text;
  assert v::text !~ '801|1501|777777|555555|Luna|76\.111|9\.999|"min"|"cost"|"prov"|Mayorista', '3 no muestra costos, deudas, RUT ni a otros clientes';
  -- 4. pedir: el precio lo pone la base
  assert t_err(format('select public.portal_pedir(%L, t_u(''51''), ''[{"m":"P1","q":2,"pr":1}]'', '''', 2)', (select t from t_enl where k = '1'))) = 'RU409', '4 no acepta un precio inventado';
  perform public.portal_pedir((select t from t_enl where k = '1'), t_u('51'), '[{"m":"P1","q":2,"d":"<b>x</b>"},{"m":"P3","q":1}]', E'  Dejar en\nel portón  ' || repeat('x', 400), 2806);
  perform public.portal_pedir((select t from t_enl where k = '1'), t_u('51'), '[{"m":"P1","q":2},{"m":"P3","q":1}]', '', 2806); -- repetido: queda uno
  -- 5. pedidos mal hechos
  assert (select bool_and(t_err(format('select public.portal_pedir(%L, gen_random_uuid(), %L, '''', 978)', (select t from t_enl where k = '1'), x)) in ('22023', 'RU409')) from unnest(array[
    '[]', '{}', 'null', '[1]', '[{"m":"P1"}]', '[{"m":"P1","q":0}]', '[{"m":"P1","q":-1}]', '[{"m":"P1","q":1.5}]', '[{"m":"P1","q":"1"}]', '[{"m":"P1","q":10000}]', '[{"m":"P1","q":1},{"m":"P1","q":1}]', '[{"m":"NO","q":1}]', '[{"m":"P4","q":1}]']) x), '5 pedidos inválidos';
  -- 6. otro cliente no ve el pedido, ni puede reutilizar su número
  assert (public.portal_ver((select t from t_enl where k = '1'))->'pedidos'->0->>'est') = 'nuevo' and jsonb_array_length(public.portal_ver((select t from t_enl where k = '2'))->'pedidos') = 0, '6 pedidos propios';
  assert t_err(format('select public.portal_pedir(%L, t_u(''51''), ''[{"m":"P1","q":1}]'', '''', 1035)', (select t from t_enl where k = '2'))) = '23505', '6 número ajeno';
  -- 7. tope de pedidos sin confirmar
  for i in 52..55 loop perform public.portal_pedir((select t from t_enl where k = '1'), t_u(i::text), '[{"m":"P1","q":1}]', null, 978); end loop;
  assert t_err(format('select public.portal_pedir(%L, t_u(''56''), ''[{"m":"P1","q":1}]'', '''', 978)', (select t from t_enl where k = '1'))) = 'RU429', '7 tope';
end $$;
reset role; set role authenticated;
do $$ declare r record; begin
  -- 8. quién ve y resuelve los pedidos
  perform t_como('b1'); assert (select count(*) from public.pedidos_enlace) = 0 and t_err('select public.pedido_resolver(t_u(''51''),true)') = '42501', '8 bodega';
  perform t_como('f1'); assert (select count(*) from public.pedidos_enlace) = 0 and t_err('select public.pedido_resolver(t_u(''51''),true)') = '42501', '8 otra empresa';
  perform t_como('c1'); select * into r from public.pedidos_enlace where id = t_u('51');
  assert (select count(*) from public.pedidos_enlace) = 5 and r.neto = 2806 and r.nota like 'Dejar en el portón%' and char_length(r.nota) = 300 and r.items->0->>'d' = 'Arroz' and r.items->0->>'pr' = '978', '8 ventas ' || r::text;
  assert public.pedido_resolver(t_u('51'), false) = 'nuevo', '8 no se confirma si no está en los pedidos';
  assert public.pedido_resolver(t_u('52'), true) = 'rechazado', '8 rechazar';
end $$;
reset role;
-- 9. confirmado: el cliente ve lo que quedó en el pedido real, y ya no se puede rechazar
update public.datos set data = jsonb_set(data, '{va}', (data->'va') || jsonb_build_array(jsonb_build_object('n', '11', 'cli', '1', 'pid', t_u('51'), 'pos', '[{"m":"P1","q":1,"pr":977,"ent":0}]'::jsonb))) where empresa_id = t_u('01');
set role authenticated;
do $$ begin perform t_como('a1');
  assert public.pedido_resolver(t_u('51'), true) = 'confirmado', '9 confirmado gana';
  assert (select pedido from public.pedidos_enlace where id = t_u('51')) = '11', '9 número de pedido';
end $$;
reset role; set role anon;
do $$ declare v jsonb; begin perform t_como('');
  v := public.portal_ver((select t from t_enl where k = '1'))->'pedidos';
  assert (select string_agg(x->>'est', ',' order by x->>'id') from jsonb_array_elements(v) x) = 'confirmado,rechazado,nuevo,nuevo,nuevo', '9 estados ' || v::text;
  assert (select x->'items' from jsonb_array_elements(v) x where x->>'n' = '11') @> '[{"m":"P1","q":1,"d":"Arroz"}]' and (select jsonb_array_length(x->'items') from jsonb_array_elements(v) x where x->>'n' = '11') = 1, '9 cantidades reales';
end $$;
reset role;
-- 10. cuándo deja de servir un enlace
do $$ declare t1 text := (select t from t_enl where k = '1'); t2 text := (select t from t_enl where k = '2'); q text; begin
  q := format('select public.portal_ver(%L)', t1);
  update public.empresas set plan = 'pro' where id = t_u('01'); assert t_err(q) = 'RU402', '10 plan sin portal';
  update public.empresas set plan = 'empresa', prueba_hasta = now() - interval '1 day' where id = t_u('01'); assert t_err(q) = 'RU402', '10 vencida';
  perform t_como('c1'); assert t_err('select public.enlace_crear(t_u(''01''),''1'')') = 'RU402', '10 vencida no crea';
  update public.empresas set prueba_hasta = now() + interval '1 day' where id = t_u('01'); assert t_err(q) = 'ok', '10 vuelve';
  update public.datos set data = jsonb_set(data, '{cli,1,n}', '"Otro cliente"') where empresa_id = t_u('01'); assert t_err(q) = 'RU404', '10 el número pasó a otro cliente';
  assert public.enlace_crear(t_u('01'), '1') <> t1 and t_err(q) = 'RU404', '10 clave nueva para el otro cliente';
  perform public.enlace_anular(t_u('01'), '2'); assert t_err(format('select public.portal_ver(%L)', t2)) = 'RU404', '10 anulado';
  select e.token into t1 from privado.enlaces e where e.cli = '1'; update privado.enlaces set vistas = 1000, dia = (now() at time zone 'America/Santiago')::date;
  assert t_err(format('select public.portal_ver(%L)', t1)) = 'RU429', '10 tope de visitas al día';
  update privado.enlaces set dia = dia - 1; assert t_err(format('select public.portal_ver(%L)', t1)) = 'ok', '10 al otro día sigue';
  -- 11. con los dos pasos activados y sin el código, nada
  insert into auth.mfa_factors(user_id, status) values (t_u('c1'), 'verified');
  assert t_err('select * from public.enlaces_ver(t_u(''01''))') = '42501' and t_err('select public.pedido_resolver(t_u(''53''),true)') = '42501', '11 falta el código';
end $$;
set role authenticated; do $$ begin assert (select count(*) from public.pedidos_enlace) = 0, '11 tabla'; end $$; reset role;
select 'portal: OK';
