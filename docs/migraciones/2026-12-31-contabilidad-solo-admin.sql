-- Contabilidad: quien no es administrador tampoco puede CREAR una sección contable que falta.
-- APLICADA en producción el 2026-12-31. Probada con tests/guardar-datos.sql y en vivo con una empresa inventada que se deshizo.
--
-- Hasta ahora guardar_datos impedía que bodega o ventas cambiaran la contabilidad ya registrada
-- (asi, fp, af, pres, cierre, cierreH, cc, ctas, bh), pero no que llegara una sección que la empresa aún no tenía.
--
-- Qué cambia: si la sección falta en la empresa y guarda alguien que no es administrador, no se guarda. Se quita en vez de
-- rechazar todo, porque la app (finPrep) agrega estas secciones vacías al cargar y en una empresa nueva igual llegarían:
-- el resto de su trabajo se guarda con normalidad. Las crea el primer guardado de un administrador.
-- Lo demás es igual a la versión vigente: firma, permisos de ejecución y las otras reglas.
--
-- La app funciona con la versión anterior y con esta.
-- Vuelta atrás: volver a ejecutar guardar_datos de 2026-12-29-guardado-valida-movimientos-y-dte.sql.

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
end $function$;
