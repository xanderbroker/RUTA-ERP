-- Verificación en dos pasos: la base de datos exige el código a quien lo activó.
-- APLICADA en producción el 2026-12-31. Probada con tests/segundo-paso.sql y en vivo con una cuenta inventada que se deshizo.
-- Es voluntaria: a quien no la activa no le cambia nada. Quien la activa y entra solo con su contraseña no lee ni guarda nada
-- hasta escribir el código de su celular (nivel «aal2» de la sesión en Supabase Auth).
-- La app reconoce el error RU401 y pide el código.
-- Al volver atrás: quitar las 12 políticas «pide el segundo paso» y volver a crear las funciones de la versión anterior de docs/esquema-base.sql.
begin;

CREATE OR REPLACE FUNCTION privado.sesion_ok()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce((select auth.jwt())->>'aal', 'aal1') = 'aal2'
    or not exists(select 1 from auth.mfa_factors f where f.user_id = (select auth.uid()) and f.status = 'verified') $function$
;
revoke all on function privado.sesion_ok() from public, anon, authenticated, service_role;
grant execute on function privado.sesion_ok() to authenticated, service_role;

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

CREATE OR REPLACE FUNCTION public.mi_nombre(p_nombre text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  update public.miembros set nombre = left(nullif(trim(p_nombre),''),60) where user_id = (select auth.uid()) and (select privado.sesion_ok()) $function$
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

commit;
