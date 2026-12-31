-- Verificación en dos pasos (docs/migraciones/2026-12-31-segundo-paso.sql): se prueba docs/esquema-base.sql completo en un Postgres vacío.
-- Uso (desde la raíz del repo):  createdb ruta_prueba && psql -v ON_ERROR_STOP=1 -q -d ruta_prueba -f tests/segundo-paso.sql
-- Quien activó los dos pasos y entra solo con contraseña no lee ni cambia nada; con el código, o si no los activó, todo sigue igual.
-- Termina con «segundo-paso: OK».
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

-- a: activó los dos pasos · b: empezó y no terminó (no cuenta) · c: no los activó
insert into auth.users(id, email, email_confirmed_at) select ('00000000-0000-0000-0000-0000000000' || x || '1')::uuid, x || '@ejemplo.cl', now() from unnest(array['a','b','c']) x;
insert into auth.mfa_factors(user_id, status) values ('00000000-0000-0000-0000-0000000000a1', 'verified'), ('00000000-0000-0000-0000-0000000000b1', 'unverified');
insert into public.empresas(id, nombre) select ('00000000-0000-0000-0000-0000000000' || x || 'e')::uuid, 'Empresa ' || x from unnest(array['a','b','c']) x;
insert into public.miembros(empresa_id, user_id, email, rol) select ('00000000-0000-0000-0000-0000000000' || x || 'e')::uuid, ('00000000-0000-0000-0000-0000000000' || x || '1')::uuid, x || '@ejemplo.cl', 'admin' from unnest(array['a','b','c']) x;
insert into public.duenos(user_id) select id from auth.users;
insert into public.datos(empresa_id, data) select id, '{"log":[],"mats":[],"docs":[],"st":{}}' from public.empresas;
insert into public.remuneraciones(empresa_id, data) select id, '{}' from public.empresas;
insert into public.ajustes(clave, valor) values ('pago', 'x');
insert into public.ruta_datos(user_id, empresa, data) select id, 'z', '{}' from auth.users;
grant execute on function pg_catalog.set_config(text, text, boolean) to authenticated;

create function public.t_como(x text, nivel text) returns void language sql as $$ select set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object('sub', '00000000-0000-0000-0000-0000000000' || x || '1', 'aal', nivel))::text, false) $$;
create function public.t_ve() returns text language sql as $$ select concat_ws(',', (select count(*) from public.datos), (select count(*) from public.empresas), (select count(*) from public.miembros), (select count(*) from public.duenos), (select count(*) from public.remuneraciones), (select count(*) from public.ajustes), (select count(*) from public.ruta_datos)) $$;
create function public.t_err(q text) returns text language plpgsql as $$ begin execute q; return 'ok'; exception when others then return sqlstate; end $$;

-- 0. toda tabla de public pide el segundo paso: si se agrega una nueva sin la regla, esto falla
do $$ declare f text; begin
  select string_agg(c.relname, ',') into f from pg_class c where relnamespace = 'public'::regnamespace and relkind = 'r'
    and not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = c.relname and p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.qual like '%sesion_ok%' and p.with_check like '%sesion_ok%');
  assert f is null, '0 tablas sin la regla: ' || f;
end $$;

set role authenticated;
do $$ declare x text; n text; r text; e text; begin
  foreach n in array array['aal1', null] loop
    perform t_como('a', n);
    assert t_ve() = '0,0,0,0,0,0,0', '1 con contraseña sola lee: ' || t_ve();
    e := '''00000000-0000-0000-0000-0000000000ae''';
    r := concat_ws(',', t_err('select public.iniciar_cuenta(''{}'')'), t_err('select public.crear_empresa(''x'', ''{}'')'), t_err('select public.guardar_datos(' || e || ', ''{}'', 1)'), t_err('select public.guardar_remuneraciones(' || e || ', ''{}'', 1)'), t_err('select public.panel_empresas()'), t_err('select public.fijar_ajuste(''pago'', ''y'')'));
    assert r = 'RU401,RU401,RU401,42501,42501,42501', '2 funciones con contraseña sola: ' || r;
    perform public.mi_nombre('Otro');
    update public.empresas set nombre = 'Otra'; delete from public.ruta_datos;
    assert t_err('insert into public.invitaciones(empresa_id, email, rol, invitado_por) values (' || e || ', ''x@ejemplo.cl'', ''admin'', auth.uid())') = '42501', '3 invita con contraseña sola';
    assert t_err('insert into public.solicitudes(empresa_id, plan, user_id) values (' || e || ', ''pro'', auth.uid())') = '42501', '4 pide plan con contraseña sola';
  end loop;
  foreach x in array array['a', 'b', 'c'] loop
    perform t_como(x, case x when 'a' then 'aal2' else 'aal1' end);
    assert t_ve() = '1,1,1,1,1,1,1', '5 ' || x || ' debía ver lo suyo: ' || t_ve();
    assert (select nombre from public.empresas) = 'Empresa ' || x and (select nombre from public.miembros) is null, '6 algo cambió con la contraseña sola';
    r := concat_ws(',', t_err('select public.iniciar_cuenta(''{}'')'), t_err(format('select public.guardar_datos(%L, %L, 1)', '00000000-0000-0000-0000-0000000000' || x || 'e', '{"log":[],"mats":[],"docs":[],"st":{}}')), t_err('select public.mi_nombre(''Ana'')'), t_err('select public.panel_empresas()'));
    assert r = 'ok,ok,ok,ok', '7 ' || x || ' debía poder trabajar: ' || r;
  end loop;
end $$;
reset role;
select 'segundo-paso: OK';
