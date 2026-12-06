-- El stock solo cambia por movimientos nuevos, y los movimientos registrados no se borran ni se alteran.
-- Aplicado el 2026-12-06 en el proyecto ruta-erp de Supabase (migración stock_solo_por_movimientos).
--
-- Cada empresa guarda su estado completo en datos.data, con número de versión: si dos personas guardan a la vez, la segunda
-- recibe «conflicto» y no pisa a la primera. Pero un navegador podía guardar encima una versión vieja sin conflicto
-- (por ejemplo, con «Usar la copia anterior»): los despachos y entradas que otra persona registró entremedio desaparecían
-- y el stock volvía a un número que ya no era real.
--
-- Ahora guardar_datos revisa, para todos los roles:
-- * movimientos: cada movimiento de bodega (data.docs) que ya estaba sigue estando, con las mismas líneas
--   (clase de movimiento, producto, bodegas y cantidad).
-- * stock: para cada producto y bodega, lo que cambió data.st es exactamente lo que suman los movimientos nuevos.
-- Si no se cumple, no se guarda (RU403 «sin_permiso:movimientos» o «sin_permiso:stock»).

-- efecto de cada línea de movimiento en el stock, igual que aplicar() en la app (BW: signo de cada clase de movimiento)
create or replace function privado.mov_stock(docs jsonb)
 returns table(m text, a text, q numeric)
 language sql
 immutable
 set search_path to ''
as $function$
  with pos as (
    select p from jsonb_array_elements(case when jsonb_typeof(docs) = 'array' then docs else '[]'::jsonb end) d,
      jsonb_array_elements(case when jsonb_typeof(d->'pos') = 'array' then d->'pos' else '[]'::jsonb end) p
    where jsonb_typeof(p->'q') = 'number')
  select p->>'m', p->>'a',
    case when p->>'bw' in ('311', '312') then -1
         when p->>'bw' in ('561', '101', '501', '552', '701', '602', '651') then 1
         when p->>'bw' in ('562', '102', '502', '551', '702', '601', '652') then -1
         else 0 end * (p->>'q')::numeric
  from pos
  union all
  select p->>'m', p->>'a2', (p->>'q')::numeric from pos where p->>'bw' in ('311', '312') $function$;

-- lo que no puede cambiar de un movimiento ya registrado
create or replace function privado.mov_fijo(d jsonb)
 returns jsonb
 language sql
 immutable
 set search_path to ''
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('bw', p->'bw', 'm', p->'m', 'a', p->'a', 'a2', p->'a2', 'q', p->'q') order by i), '[]'::jsonb)
  from jsonb_array_elements(case when jsonb_typeof(d->'pos') = 'array' then d->'pos' else '[]'::jsonb end) with ordinality t(p, i) $function$;

-- null si el paso de o a n respeta los movimientos; si no, 'movimientos' o 'stock'
create or replace function privado.revisar_stock(o jsonb, n jsonb)
 returns text
 language plpgsql
 immutable
 set search_path to ''
as $function$
declare od jsonb := case when jsonb_typeof(o->'docs') = 'array' then o->'docs' else '[]'::jsonb end;
        nd jsonb := case when jsonb_typeof(n->'docs') = 'array' then n->'docs' else '[]'::jsonb end;
begin
  if o is null then return null; end if;
  if exists (
    select 1 from jsonb_array_elements(od) a(v)
    left join jsonb_array_elements(nd) b(v) on b.v->>'n' = a.v->>'n'
    where b.v is null or ((a.v->'pos') is distinct from (b.v->'pos') and privado.mov_fijo(a.v) is distinct from privado.mov_fijo(b.v))) then
    return 'movimientos';
  end if;
  if exists (
    select 1 from (
      select x.m, x.a, sum(x.q) q from (
        select s.key m, t.key a, (t.value)::numeric q
          from jsonb_each(case when jsonb_typeof(n->'st') = 'object' then n->'st' else '{}'::jsonb end) s,
               jsonb_each(case when jsonb_typeof(s.value) = 'object' then s.value else '{}'::jsonb end) t
          where jsonb_typeof(t.value) = 'number'
        union all
        select s.key, t.key, -(t.value)::numeric
          from jsonb_each(case when jsonb_typeof(o->'st') = 'object' then o->'st' else '{}'::jsonb end) s,
               jsonb_each(case when jsonb_typeof(s.value) = 'object' then s.value else '{}'::jsonb end) t
          where jsonb_typeof(t.value) = 'number'
        union all
        select k.m, k.a, -k.q from privado.mov_stock(
          (select coalesce(jsonb_agg(v), '[]'::jsonb) from jsonb_array_elements(nd) v
            where v->>'n' not in (select w->>'n' from jsonb_array_elements(od) w where w->>'n' is not null))) k
      ) x group by x.m, x.a) y
    where abs(y.q) > 0.000001) then
    return 'stock';
  end if;
  return null;
end $function$;

-- igual a la versión anterior, salvo el bloque marcado «stock»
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
    if v_bad is null and privado.mats_fijos(o) is distinct from privado.mats_fijos(p_data) then v_bad := 'mats'; end if;
    if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  end if;
  return query update public.datos d set data = p_data, version = d.version + 1, updated_at = now(), updated_by = auth.uid()
    where d.empresa_id = p_empresa and d.version = p_version returning d.version, d.updated_at;
  if not found then raise exception 'conflicto' using errcode = 'RU409'; end if;
end $function$;
