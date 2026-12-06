-- Documentos recibidos de proveedores: solo los administradores los cambian.
-- Aplicado el 2026-12-06 en el proyecto ruta-erp de Supabase (migración recibidos_solo_admin).
--
-- data.recv guarda las facturas de proveedores con su aceptación o reclamo (que también queda registrado en el SII).
-- La app solo deja hacerlo a administradores, pero guardar_datos no lo revisaba: alguien de bodega o ventas podía
-- cambiar un reclamo por una aceptación desde su navegador. Ahora recv es estricto como remE: quien no es administrador
-- no lo cambia ni lo crea.

-- igual a la versión anterior, salvo la línea marcada «recv»
create or replace function public.guardar_datos(p_empresa uuid, p_data jsonb, p_version bigint)
 returns table(version bigint, updated_at timestamp with time zone)
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_rol text; o jsonb; k text; v_bad text; secciones text[];
begin
  select m.rol into v_rol from public.miembros m where m.empresa_id = p_empresa and m.user_id = auth.uid();
  if v_rol is null then raise exception 'sin_acceso' using errcode = '42501'; end if;
  if not privado.empresa_activa(p_empresa) and not privado.es_dueno() then raise exception 'vencida' using errcode = 'RU402'; end if;
  if jsonb_typeof(p_data) <> 'object' then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  p_data := p_data - 'trab' - 'liq' - 'remT';
  p_data := privado.sin_llaves(p_data); -- llaves
  select d.data into o from public.datos d where d.empresa_id = p_empresa;
  if exists (
    select 1 from jsonb_array_elements(case when jsonb_typeof(o->'log') = 'array' then o->'log' else '[]'::jsonb end) with ordinality a(v, i)
    left join jsonb_array_elements(case when jsonb_typeof(p_data->'log') = 'array' then p_data->'log' else '[]'::jsonb end) with ordinality b(v, i) using (i)
    where b.v is null or (a.v - 'k') <> (b.v - 'k')) then
    raise exception 'sin_permiso:historial' using errcode = 'RU403';
  end if;
  -- stock: los movimientos no se borran y el stock solo cambia por movimientos nuevos (todos los roles)
  v_bad := privado.revisar_stock(o, p_data);
  if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  if v_rol <> 'admin' then
    secciones := array['cfg','emp','prov','alm','bank','integ','ven','sii'] || case when v_rol = 'bodega' then array['cli','cot','fac'] else array['pc'] end;
    foreach k in array secciones loop
      if (o->k) is not null and (o->k) is distinct from (p_data->k) then v_bad := k; exit; end if;
    end loop;
    -- remE: estricto, tampoco se puede crear si no existía
    if v_bad is null and (o->'remE') is distinct from (p_data->'remE') then v_bad := 'remE'; end if;
    if v_bad is null and (o->'recv') is distinct from (p_data->'recv') then v_bad := 'recv'; end if; -- recv
    if v_bad is null and privado.mats_fijos(o) is distinct from privado.mats_fijos(p_data) then v_bad := 'mats'; end if;
    if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  end if;
  return query update public.datos d set data = p_data, version = d.version + 1, updated_at = now(), updated_by = auth.uid()
    where d.empresa_id = p_empresa and d.version = p_version returning d.version, d.updated_at;
  if not found then raise exception 'conflicto' using errcode = 'RU409'; end if;
end $function$;
