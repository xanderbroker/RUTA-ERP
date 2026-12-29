-- Guardado: movimientos, historial y documentos electrónicos con forma válida, y documentos electrónicos según el rol.
-- APLICADA en producción el 2026-12-29. Probada en un Postgres 16 local con tests/guardar-datos.sql
-- y verificada en vivo (funciones puras, sin tocar datos; los datos existentes pasan la validación).
--
-- Por qué:
--   * Lo que se agrega a movimientos e historial queda para siempre: conviene revisarlo antes de guardarlo.
--   * Las reglas por rol también deben cubrir los documentos electrónicos.
--
-- Qué cambia en guardar_datos (firma, permisos de ejecución y demás reglas quedan igual):
--   * versión: se compara primero y con la fila bloqueada. Quien guarda sobre una versión vieja recibe siempre «conflicto»
--     (RU409), no un error de permisos.
--   * forma: movimientos nuevos (número de texto sin repetir, fecha y líneas con producto, bodega y cantidad), historial nuevo y
--     documentos electrónicos nuevos. Si no, 22023 «datos_invalidos:<sección>». Lo que ya estaba guardado no se vuelve a revisar.
--   * stock: toda hoja de st debe ser numérica — TODOS los roles.
--   * secciones de configuración (cfg,emp,prov,alm,bank,integ,ven,sii + cli/cot/fac o pc según rol): un no-admin tampoco puede CREARLAS si faltan
--   * secciones contables (asi,fp,af,pres,cierre,cierreH,cc,ctas,bh): un no-admin no puede MODIFICAR las ya registradas (sí enviar los vacíos por defecto).
--     (vacio() no siembra sii/ven, así que deben quedar también protegidas contra su creación por no-admin).
--   * dtenv: solo el administrador.
--   * dte: quien no es administrador no quita ni altera documentos; solo completa el timbre de los que están en borrador.
--     Bodega agrega guías de despacho; ventas, además, facturas y notas. Siempre unidos a un despacho o factura que exista.
--
-- La app funciona con la versión anterior y con esta. Se puede aplicar en cualquier momento.
-- OJO: 2026-12-07-stock-en-tablas-propias.sql (tampoco aplicada) también redefine guardar_datos. Si se aplica después de esta,
-- hay que agregarle antes las llamadas marcadas «forma» y «dte» y la comparación de versión; si no, estas reglas se pierden.
-- Vuelta atrás: volver a ejecutar guardar_datos de 2026-12-06-stock-solo-por-movimientos.sql con la línea «recv» de
-- 2026-12-06-recibidos-solo-admin.sql (las funciones privado.* de abajo quedan sin uso).

create or replace function privado.lista(v jsonb)
 returns jsonb language sql immutable set search_path to ''
as $function$ select case when jsonb_typeof(v) = 'array' then v else '[]'::jsonb end $function$;

-- null si lo que se agrega a movimientos, historial y documentos electrónicos tiene la forma que espera la app
create or replace function privado.revisar_forma(o jsonb, n jsonb)
 returns text
 language plpgsql
 immutable
 set search_path to ''
as $function$
declare k text; od jsonb; nd jsonb; ol int;
begin
  foreach k in array array['docs','log','dte','dtenv'] loop
    if n ? k and jsonb_typeof(n->k) not in ('array', 'null') then return k; end if;
  end loop;
  -- movimientos
  od := privado.lista(o->'docs'); nd := privado.lista(n->'docs');
  if (select count(*) - count(distinct v->>'n') from jsonb_array_elements(nd) v)
   > (select count(*) - count(distinct v->>'n') from jsonb_array_elements(od) v) then return 'docs'; end if;
  if exists (
    select 1 from jsonb_array_elements(nd) v
    where v->>'n' is not null
      and v->>'n' not in (select w->>'n' from jsonb_array_elements(od) w where w->>'n' is not null)
      and (jsonb_typeof(v->'n') <> 'string' or (v->>'n') !~ '^[^<>"]{1,40}$'
        or coalesce(v->>'f', '') !~ '^\d{4}-\d{2}-\d{2}$'
        or jsonb_array_length(privado.lista(v->'pos')) = 0
        or exists (
          select 1 from jsonb_array_elements(privado.lista(v->'pos')) p
          where jsonb_typeof(p) <> 'object'
            or coalesce(jsonb_typeof(p->'m'), '') <> 'string' or p->>'m' = ''
            or coalesce(jsonb_typeof(p->'a'), '') <> 'string' or p->>'a' = ''
            or coalesce(p->>'bw', '') not in ('561','101','501','552','701','602','651','562','102','502','551','702','601','652','311','312')
            or (p->>'bw' in ('311', '312') and coalesce(p->>'a2', '') = '')
            or case when jsonb_typeof(p->'q') = 'number' then (p->>'q')::numeric < 0 or (p->>'q')::numeric > 1e12 else true end))) then
    return 'docs';
  end if;
  -- historial: se agrega al final
  ol := jsonb_array_length(privado.lista(o->'log'));
  if exists (
    select 1 from jsonb_array_elements(privado.lista(n->'log')) with ordinality t(v, i)
    where i > ol and (jsonb_typeof(v) <> 'object' or length(v::text) > 8000
      or coalesce(jsonb_typeof(v->'t'), '') <> 'string' or coalesce(jsonb_typeof(v->'u'), '') <> 'string'
      or coalesce(v->>'f', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(v->>'h', '') !~ '^\d{1,2}:\d{2}')) then
    return 'log';
  end if;
  -- documentos electrónicos: se agregan al final
  ol := jsonb_array_length(privado.lista(o->'dte'));
  if exists (
    select 1 from jsonb_array_elements(privado.lista(n->'dte')) with ordinality t(v, i)
    where i > ol and (jsonb_typeof(v) <> 'object' or coalesce(jsonb_typeof(v->'td'), '') <> 'number'
      or coalesce(jsonb_typeof(v->'f'), '') <> 'number' or coalesce(jsonb_typeof(v->'est'), '') <> 'string')) then
    return 'dte';
  end if;
  -- stock: toda hoja de st debe ser un número (así el control de respaldo por movimientos de revisar_stock no se puede eludir)
  if n ? 'st' and jsonb_typeof(n->'st') <> 'object' then return 'st'; end if;
  if exists (
    select 1 from jsonb_each(case when jsonb_typeof(n->'st') = 'object' then n->'st' else '{}'::jsonb end) s
    where jsonb_typeof(s.value) <> 'object'
       or exists (select 1 from jsonb_each(s.value) t where jsonb_typeof(t.value) <> 'number')) then
    return 'st';
  end if;
  return null;
end $function$;

-- lo que no cambia de un documento electrónico mientras se timbra: todo, salvo el timbre y el folio
create or replace function privado.dte_fijo(v jsonb)
 returns jsonb
 language sql
 immutable
 set search_path to ''
as $function$
  select (v - 'est' - 'ted' - 'ts' - 'tsT' - 'err' - 'f' - 'd') || jsonb_build_object('d',
    case when jsonb_typeof(v->'d') = 'object' then ((v->'d') - 'folio' - 'refs') || jsonb_build_object('refs',
      (select coalesce(jsonb_agg(case when jsonb_typeof(r) = 'object' then r - 'folio' else r end order by i), '[]'::jsonb)
         from jsonb_array_elements(privado.lista(v->'d'->'refs')) with ordinality t(r, i)))
    else v->'d' end) $function$;

-- null si quien no es administrador puede dejar así los documentos electrónicos
create or replace function privado.revisar_dte(rol text, o jsonb, n jsonb)
 returns text
 language plpgsql
 immutable
 set search_path to ''
as $function$
declare od jsonb := privado.lista(o->'dte'); nd jsonb := privado.lista(n->'dte'); ol int := jsonb_array_length(privado.lista(o->'dte'));
begin
  if privado.lista(o->'dtenv') <> privado.lista(n->'dtenv') then return 'dtenv'; end if;
  if od = nd then return null; end if;
  -- los que ya estaban
  if exists (
    select 1 from jsonb_array_elements(od) with ordinality a(v, i)
    left join jsonb_array_elements(nd) with ordinality b(v, i) using (i)
    where b.v is null or (a.v <> b.v and (
      a.v->>'est' is distinct from 'borrador'
      or coalesce(b.v->>'est', '') not in ('borrador', 'timbrado')
      or privado.dte_fijo(a.v) <> privado.dte_fijo(b.v)))) then
    return 'dte';
  end if;
  -- los nuevos
  if exists (
    select 1 from jsonb_array_elements(nd) with ordinality b(v, i)
    where i > ol and not coalesce(
      v->>'est' in ('borrador', 'timbrado')
      and case v->>'k'
        when 'en' then v->>'td' = '52' and rol in ('bodega', 'ventas')
          and exists (select 1 from jsonb_array_elements(privado.lista(n->'en')) e where e->>'n' = v->>'n')
        when 'fac' then v->>'td' in ('33', '56', '61') and rol = 'ventas'
          and exists (select 1 from jsonb_array_elements(privado.lista(n->'fac')) e where e->>'n' = v->>'n')
        else false end, false)) then
    return 'dte';
  end if;
  return null;
end $function$;

revoke execute on function privado.lista(jsonb), privado.revisar_forma(jsonb, jsonb), privado.dte_fijo(jsonb), privado.revisar_dte(text, jsonb, jsonb) from public;

-- igual a la versión anterior, salvo lo marcado «versión», «forma» y «dte»
create or replace function public.guardar_datos(p_empresa uuid, p_data jsonb, p_version bigint)
 returns table(version bigint, updated_at timestamp with time zone)
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_rol text; o jsonb; k text; v_bad text; secciones text[]; v_ver bigint;
begin
  select m.rol into v_rol from public.miembros m where m.empresa_id = p_empresa and m.user_id = auth.uid();
  if v_rol is null then raise exception 'sin_acceso' using errcode = '42501'; end if;
  if not privado.empresa_activa(p_empresa) and not privado.es_dueno() then raise exception 'vencida' using errcode = 'RU402'; end if;
  if jsonb_typeof(p_data) is distinct from 'object' then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  p_data := p_data - 'trab' - 'liq' - 'remT';
  p_data := privado.sin_llaves(p_data); -- llaves
  -- versión: primero, y con la fila bloqueada hasta terminar
  select d.data, d.version into o, v_ver from public.datos d where d.empresa_id = p_empresa for update;
  if v_ver is distinct from p_version or v_ver is null then raise exception 'conflicto' using errcode = 'RU409'; end if;
  -- forma: lo que se agrega y después no se puede corregir
  v_bad := privado.revisar_forma(o, p_data);
  if v_bad is not null then raise exception 'datos_invalidos:%', v_bad using errcode = '22023'; end if;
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
      if (o->k) is distinct from (p_data->k) then v_bad := k; exit; end if; -- estricto: ni crear ni cambiar
    end loop;
    -- contabilidad: un no-admin NO puede modificar secciones contables ya registradas (los libros).
    -- Guarda `is not null` a propósito: finPrep() del cliente agrega estas secciones vacías al cargar y vacio() no las
    -- siembra, así que el primer guardado legítimo de bodega/ventas en una empresa nueva debe poder enviar los vacíos
    -- por defecto; lo que se impide es alterar contabilidad existente. (Los escritores de estas secciones en la app
    -- están todos tras ROLE()==='admin'.)
    if v_bad is null then
      foreach k in array array['asi','fp','af','pres','cierre','cierreH','cc','ctas','bh'] loop
        if (o->k) is not null and (o->k) is distinct from (p_data->k) then v_bad := k; exit; end if;
      end loop;
    end if;
    -- remE: estricto, tampoco se puede crear si no existía
    if v_bad is null and (o->'remE') is distinct from (p_data->'remE') then v_bad := 'remE'; end if;
    if v_bad is null and (o->'recv') is distinct from (p_data->'recv') then v_bad := 'recv'; end if; -- recv
    if v_bad is null and privado.mats_fijos(o) is distinct from privado.mats_fijos(p_data) then v_bad := 'mats'; end if;
    if v_bad is null then v_bad := privado.revisar_dte(v_rol, o, p_data); end if; -- dte
    if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  end if;
  return query update public.datos d set data = p_data, version = d.version + 1, updated_at = now(), updated_by = auth.uid()
    where d.empresa_id = p_empresa and d.version = p_version returning d.version, d.updated_at;
  if not found then raise exception 'conflicto' using errcode = 'RU409'; end if;
end $function$;
