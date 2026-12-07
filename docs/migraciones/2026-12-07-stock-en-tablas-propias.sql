-- Movimientos de bodega y stock en tablas propias, empresa por empresa.
-- PREPARADA, NO APLICADA. Probada en un Postgres 16 local con tests/stock-tablas.sql.
--
-- Por qué:
--   Hoy cada empresa guarda todo en datos.data (un solo JSON con versión). Con muchos movimientos (data.docs) el JSON
--   crece (≈ 0,3 MB por cada 1.000 movimientos) y cada guardado lo manda completo. Con ~30.000 movimientos la
--   revisión del stock tarda ~0,5 s y dos personas que despachan a la vez chocan seguido (RU409 «conflicto»).
--
-- Qué hace:
--   * public.mov_bodega: un registro por movimiento (el mismo objeto que hoy va en data.docs).
--   * public.stock: cantidad por producto y bodega (lo que hoy es data.st).
--   * public.empresas.stock_tablas: interruptor por empresa. En false (por defecto) NADA cambia: guardar_datos sigue
--     validando data.docs y data.st con privado.revisar_stock.
--   * Con el interruptor en true:
--       - registrar_movimientos inserta movimientos y mueve el stock en la misma transacción. Una salida que dejaría
--         stock negativo se rechaza (RU409 «no_alcanza»): dos despachos simultáneos ya no pueden sacar lo mismo.
--       - editar_movimiento cambia datos de un movimiento (texto, referencias), nunca su efecto en stock
--         (mismo criterio que privado.mov_fijo).
--       - guardar_datos ignora docs y st del JSON: ya no se pueden pisar desde el navegador.
--   * migrar_stock_a_tablas / volver_stock_a_datos: pasan una empresa de un modo al otro sin perder datos.
--
-- Qué queda igual:
--   * Modo demo (localStorage) y empresas sin el interruptor: sin cambios.
--   * Lotes (data.lot), reservas y el resto del JSON siguen en datos.data. Pasar los lotes a tabla es una segunda etapa.
--   * Validaciones de guardar_datos: RU409 conflicto, RU403 permisos, RU402 plan vencido, historial, remE, recv, mats.
--
-- Cómo se activa (por empresa, cuando la app ya trae la adaptación descrita al final):
--   select public.migrar_stock_a_tablas('<empresa>');   -- como administrador de esa empresa
-- Vuelta atrás:
--   select public.volver_stock_a_datos('<empresa>');

-- 1. interruptor por empresa (los clientes solo pueden actualizar empresas.nombre: no lo pueden cambiar)
alter table public.empresas add column if not exists stock_tablas boolean not null default false;

-- 2. tablas
create table if not exists public.mov_bodega (
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  n text not null,
  f date,
  doc jsonb not null check (jsonb_typeof(doc) = 'object' and jsonb_typeof(doc->'pos') = 'array'),
  creado timestamptz not null default now(),
  creado_por uuid,
  primary key (empresa_id, n)
);
create index if not exists mov_bodega_fecha on public.mov_bodega (empresa_id, f desc, creado desc);

create table if not exists public.stock (
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  m text not null,
  a text not null,
  q numeric not null default 0,
  primary key (empresa_id, m, a)
);

alter table public.mov_bodega enable row level security;
alter table public.stock enable row level security;
revoke all on public.mov_bodega, public.stock from anon, authenticated;
grant select on public.mov_bodega, public.stock to authenticated;

drop policy if exists miembros_leen on public.mov_bodega;
create policy miembros_leen on public.mov_bodega for select to authenticated
  using (privado.es_miembro(empresa_id));
drop policy if exists miembros_leen on public.stock;
create policy miembros_leen on public.stock for select to authenticated
  using (privado.es_miembro(empresa_id));
-- sin políticas de insert/update/delete: solo se escribe con las funciones de abajo

-- 3. acceso común: miembro, plan vigente y empresa en modo tablas
create or replace function privado.stock_acceso(p_empresa uuid, p_tablas boolean default true)
 returns text
 language plpgsql
 stable
 security definer
 set search_path to ''
as $function$
declare v_rol text; v_tab boolean;
begin
  select m.rol into v_rol from public.miembros m where m.empresa_id = p_empresa and m.user_id = auth.uid();
  if v_rol is null then raise exception 'sin_acceso' using errcode = '42501'; end if;
  if not privado.empresa_activa(p_empresa) and not privado.es_dueno() then raise exception 'vencida' using errcode = 'RU402'; end if;
  select e.stock_tablas into v_tab from public.empresas e where e.id = p_empresa;
  if p_tablas and not coalesce(v_tab, false) then raise exception 'stock_en_datos' using errcode = 'RU403'; end if;
  return v_rol;
end $function$;

-- 4. registrar movimientos nuevos (todos los roles, como hoy). Reintentar el mismo movimiento no lo duplica.
create or replace function public.registrar_movimientos(p_empresa uuid, p_docs jsonb)
 returns table(m text, a text, q numeric)
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare d jsonb; v_old jsonb; nuevos jsonb := '[]'::jsonb; v_bad text;
begin
  perform privado.stock_acceso(p_empresa);
  if jsonb_typeof(p_docs) <> 'array' or jsonb_array_length(p_docs) = 0 or jsonb_array_length(p_docs) > 200 then
    raise exception 'datos_invalidos' using errcode = '22023';
  end if;
  for d in select v from jsonb_array_elements(p_docs) v loop
    if jsonb_typeof(d) <> 'object' or coalesce(d->>'n', '') = '' or jsonb_typeof(d->'pos') <> 'array' then
      raise exception 'datos_invalidos' using errcode = '22023';
    end if;
    select b.doc into v_old from public.mov_bodega b where b.empresa_id = p_empresa and b.n = d->>'n' for update;
    if v_old is not null then
      -- mismo número: si es el mismo movimiento es un reintento; si no, otro usuario ya usó ese número
      if privado.mov_fijo(v_old) is distinct from privado.mov_fijo(d) then raise exception 'conflicto' using errcode = 'RU409'; end if;
      continue;
    end if;
    begin
      insert into public.mov_bodega (empresa_id, n, f, doc, creado_por)
        values (p_empresa, d->>'n', case when d->>'f' ~ '^\d{4}-\d{2}-\d{2}$' then (d->>'f')::date end, d, auth.uid());
    exception when unique_violation then raise exception 'conflicto' using errcode = 'RU409';
    end;
    nuevos := nuevos || jsonb_build_array(d);
  end loop;
  -- stock: suma de las líneas nuevas, en orden fijo de filas para no trabarse con otro registro simultáneo
  insert into public.stock as s (empresa_id, m, a, q)
    select p_empresa, k.m, k.a, sum(k.q) from privado.mov_stock(nuevos) k
    where k.m is not null and k.a is not null group by k.m, k.a order by k.m, k.a
  on conflict on constraint stock_pkey do update set q = s.q + excluded.q;
  select x.m || ' / ' || x.a into v_bad from public.stock x
    join (select distinct k.m, k.a from privado.mov_stock(nuevos) k where k.q < 0) y on y.m = x.m and y.a = x.a
    where x.empresa_id = p_empresa and x.q < -0.000001 limit 1;
  if v_bad is not null then raise exception 'no_alcanza:%', v_bad using errcode = 'RU409'; end if;
  return query select x.m, x.a, x.q from public.stock x
    join (select distinct k.m, k.a from privado.mov_stock(nuevos) k) y on y.m = x.m and y.a = x.a
    where x.empresa_id = p_empresa;
end $function$;

-- 5. editar un movimiento ya registrado: todo menos su efecto en stock
create or replace function public.editar_movimiento(p_empresa uuid, p_doc jsonb)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_old jsonb;
begin
  perform privado.stock_acceso(p_empresa);
  if jsonb_typeof(p_doc) <> 'object' or coalesce(p_doc->>'n', '') = '' then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  select b.doc into v_old from public.mov_bodega b where b.empresa_id = p_empresa and b.n = p_doc->>'n' for update;
  if v_old is null then raise exception 'no_existe' using errcode = 'P0002'; end if;
  if privado.mov_fijo(v_old) is distinct from privado.mov_fijo(p_doc) then raise exception 'sin_permiso:movimientos' using errcode = 'RU403'; end if;
  update public.mov_bodega b set doc = p_doc where b.empresa_id = p_empresa and b.n = p_doc->>'n';
end $function$;

-- 6. pasar una empresa a tablas (administrador). Toma docs y st tal como están y los saca del JSON.
create or replace function public.migrar_stock_a_tablas(p_empresa uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_rol text; o jsonb; v_docs int; v_st int; v_desc int;
begin
  v_rol := privado.stock_acceso(p_empresa, false);
  if v_rol <> 'admin' then raise exception 'sin_permiso:admin' using errcode = 'RU403'; end if;
  select d.data into o from public.datos d where d.empresa_id = p_empresa for update;
  if o is null then raise exception 'no_existe' using errcode = 'P0002'; end if;
  perform 1 from public.empresas e where e.id = p_empresa and not e.stock_tablas for update;
  if not found then raise exception 'ya_en_tablas' using errcode = 'RU409'; end if;
  insert into public.mov_bodega (empresa_id, n, f, doc, creado_por)
    select p_empresa, v->>'n', case when v->>'f' ~ '^\d{4}-\d{2}-\d{2}$' then (v->>'f')::date end, v, auth.uid()
    from jsonb_array_elements(case when jsonb_typeof(o->'docs') = 'array' then o->'docs' else '[]'::jsonb end) v
    where coalesce(v->>'n', '') <> '' and jsonb_typeof(v->'pos') = 'array';
  get diagnostics v_docs = row_count;
  insert into public.stock (empresa_id, m, a, q)
    select p_empresa, s.key, t.key, (t.value)::numeric
    from jsonb_each(case when jsonb_typeof(o->'st') = 'object' then o->'st' else '{}'::jsonb end) s,
         jsonb_each(case when jsonb_typeof(s.value) = 'object' then s.value else '{}'::jsonb end) t
    where jsonb_typeof(t.value) = 'number';
  get diagnostics v_st = row_count;
  -- solo informativo: productos y bodegas donde el stock no es la suma de los movimientos (stock inicial cargado a mano, etc.)
  select count(*) into v_desc from (
    select x.m, x.a from (
      select s.m, s.a, s.q from public.stock s where s.empresa_id = p_empresa
      union all select k.m, k.a, -k.q from privado.mov_stock(o->'docs') k) x
    group by x.m, x.a having abs(sum(x.q)) > 0.000001) z;
  update public.datos d set data = d.data - 'docs' - 'st', version = d.version + 1, updated_at = now(), updated_by = auth.uid()
    where d.empresa_id = p_empresa;
  update public.empresas e set stock_tablas = true where e.id = p_empresa;
  return jsonb_build_object('movimientos', v_docs, 'stock', v_st, 'sin_movimientos_que_lo_expliquen', v_desc);
end $function$;

-- 7. vuelta atrás: devuelve docs y st al JSON y apaga el interruptor
create or replace function public.volver_stock_a_datos(p_empresa uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_rol text; v_docs jsonb; v_st jsonb;
begin
  v_rol := privado.stock_acceso(p_empresa);
  if v_rol <> 'admin' then raise exception 'sin_permiso:admin' using errcode = 'RU403'; end if;
  perform 1 from public.datos d where d.empresa_id = p_empresa for update;
  perform 1 from public.empresas e where e.id = p_empresa for update;
  select coalesce(jsonb_agg(b.doc order by b.creado, b.n), '[]'::jsonb) into v_docs from public.mov_bodega b where b.empresa_id = p_empresa;
  select coalesce(jsonb_object_agg(x.m, x.st), '{}'::jsonb) into v_st
    from (select s.m, jsonb_object_agg(s.a, s.q) st from public.stock s where s.empresa_id = p_empresa group by s.m) x;
  update public.datos d set data = d.data || jsonb_build_object('docs', v_docs, 'st', v_st), version = d.version + 1, updated_at = now(), updated_by = auth.uid()
    where d.empresa_id = p_empresa;
  delete from public.mov_bodega b where b.empresa_id = p_empresa;
  delete from public.stock s where s.empresa_id = p_empresa;
  update public.empresas e set stock_tablas = false where e.id = p_empresa;
  return jsonb_build_object('movimientos', jsonb_array_length(v_docs));
end $function$;

revoke all on function privado.stock_acceso(uuid, boolean) from public, anon, authenticated;
revoke all on function public.registrar_movimientos(uuid, jsonb), public.editar_movimiento(uuid, jsonb),
  public.migrar_stock_a_tablas(uuid), public.volver_stock_a_datos(uuid) from public, anon;
grant execute on function public.registrar_movimientos(uuid, jsonb), public.editar_movimiento(uuid, jsonb),
  public.migrar_stock_a_tablas(uuid), public.volver_stock_a_datos(uuid) to authenticated;

-- 8. guardar_datos: igual a la versión en producción (07-12-2026), salvo el bloque marcado «tablas»
create or replace function public.guardar_datos(p_empresa uuid, p_data jsonb, p_version bigint)
 returns table(version bigint, updated_at timestamp with time zone)
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare v_rol text; o jsonb; k text; v_bad text; secciones text[]; v_tab boolean;
begin
  select m.rol into v_rol from public.miembros m where m.empresa_id = p_empresa and m.user_id = auth.uid();
  if v_rol is null then raise exception 'sin_acceso' using errcode = '42501'; end if;
  if not privado.empresa_activa(p_empresa) and not privado.es_dueno() then raise exception 'vencida' using errcode = 'RU402'; end if;
  if jsonb_typeof(p_data) <> 'object' then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  p_data := p_data - 'trab' - 'liq' - 'remT';
  p_data := privado.sin_llaves(p_data); -- llaves
  -- tablas: si la empresa usa mov_bodega y stock, docs y st del navegador no se guardan
  select e.stock_tablas into v_tab from public.empresas e where e.id = p_empresa;
  if coalesce(v_tab, false) then p_data := p_data - 'docs' - 'st'; end if;
  select d.data into o from public.datos d where d.empresa_id = p_empresa;
  if exists (
    select 1 from jsonb_array_elements(case when jsonb_typeof(o->'log') = 'array' then o->'log' else '[]'::jsonb end) with ordinality a(v, i)
    left join jsonb_array_elements(case when jsonb_typeof(p_data->'log') = 'array' then p_data->'log' else '[]'::jsonb end) with ordinality b(v, i) using (i)
    where b.v is null or (a.v - 'k') <> (b.v - 'k')) then
    raise exception 'sin_permiso:historial' using errcode = 'RU403';
  end if;
  -- stock: los movimientos no se borran y el stock solo cambia por movimientos nuevos (todos los roles)
  if not coalesce(v_tab, false) then
    v_bad := privado.revisar_stock(o, p_data);
    if v_bad is not null then raise exception 'sin_permiso:%', v_bad using errcode = 'RU403'; end if;
  end if;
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

-- Adaptación de la app (siguiente PR, antes de activar a una empresa):
--   1. Al cargar: si empresas.stock_tablas, leer stock (select m, a, q) y armar S.st; leer mov_bodega por páginas
--      (orden f desc, 500 por vez) para S.docs. Kardex e informes piden más páginas al llegar al final.
--   2. registrar(): en vez de S.docs.push + guardar, llamar registrar_movimientos con el movimiento; con la respuesta
--      (stock actual de cada producto y bodega tocados) actualizar S.st. RU409 «no_alcanza» → mensaje «No alcanza…»
--      y recargar el stock. RU409 «conflicto» (número repetido) → pedir el siguiente número y reintentar una vez.
--   3. Anular o editar un movimiento: anular = registrar el movimiento inverso (como hoy); editar texto → editar_movimiento.
--   4. sync: el JSON de guardar_datos sigue igual; el servidor descarta docs y st.
--   5. Modo demo (localStorage ruta-v4-*): sin cambios, sigue con S.docs y S.st locales.
