-- Llaves de los CAF en el servidor y folios únicos.
-- Aplicado el 2026-12-06 en el proyecto ruta-erp de Supabase (migración caf_en_servidor_y_folios).
--
-- Antes: la llave privada de cada CAF (RSASK) viajaba dentro del JSON compartido de la empresa (datos.data.sii.caf[].pem),
-- que leen todos los miembros (también bodega y ventas) y que queda copiado en cada navegador. Y el folio lo elegía cada
-- navegador (el mayor + 1): dos personas emitiendo a la vez podían timbrar dos documentos distintos con el mismo folio.
--
-- Ahora:
-- * caf_llaves guarda la llave de cada rango de folios. Nadie la lee desde la app: solo la función «sii» (clave de servidor).
--   Los miembros ven solo qué rangos hay (columnas sin la llave).
-- * El timbre (TED) lo firma la función «sii». Antes de firmar, reservar_folio anota el folio con la huella (SHA-1) del
--   timbre. Si ese folio ya se usó para otro documento, no se firma: el navegador toma el siguiente libre (folio_libre).
--   Así un folio nunca queda en dos documentos distintos.
-- * guardar_datos y crear_empresa quitan cualquier «pem» que llegue en sii.caf: la llave nunca queda en el JSON compartido.

create table public.caf_llaves (
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  td smallint not null check (td = any (array[33, 34, 39, 41, 46, 52, 56, 61])),
  desde bigint not null check (desde > 0),
  hasta bigint not null,
  rsask text not null check (char_length(rsask) < 4000),
  modulo text not null check (char_length(modulo) < 1000),
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  primary key (empresa_id, td, desde),
  check (hasta >= desde)
);
comment on table public.caf_llaves is 'Llaves privadas (RSASK) de los CAF del SII. Solo las lee la función sii con la clave de servidor.';
alter table public.caf_llaves enable row level security;
revoke all on table public.caf_llaves from anon, authenticated;
grant select (empresa_id, td, desde, hasta, created_at) on table public.caf_llaves to authenticated;
create policy "miembros ven sus rangos de folios" on public.caf_llaves for select to authenticated using (privado.es_miembro(empresa_id));
create index caf_llaves_created_by_idx on public.caf_llaves (created_by);

create table public.folios (
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  td smallint not null,
  folio bigint not null check (folio > 0),
  dd_sha1 text not null check (char_length(dd_sha1) = 40),
  user_id uuid references auth.users(id),
  created_at timestamptz not null default now(),
  primary key (empresa_id, td, folio)
);
comment on table public.folios is 'Folios timbrados: cada folio queda unido a un solo timbre (huella SHA-1 del DD firmado).';
alter table public.folios enable row level security;
revoke all on table public.folios from anon, authenticated;
grant select on table public.folios to authenticated;
create policy "miembros ven sus folios" on public.folios for select to authenticated using (privado.es_miembro(empresa_id));
create index folios_user_id_idx on public.folios (user_id);

-- 'ok': el folio queda para este timbre (o ya era de este mismo timbre); 'usado': es de otro documento; 'sin_caf': no hay llave
create function public.reservar_folio(p_empresa uuid, p_td smallint, p_folio bigint, p_hash text, p_user uuid)
 returns text
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare h text;
begin
  if not exists (select 1 from public.caf_llaves c where c.empresa_id = p_empresa and c.td = p_td and p_folio between c.desde and c.hasta) then
    return 'sin_caf';
  end if;
  insert into public.folios(empresa_id, td, folio, dd_sha1, user_id) values (p_empresa, p_td, p_folio, p_hash, p_user)
    on conflict (empresa_id, td, folio) do nothing;
  if found then return 'ok'; end if;
  select f.dd_sha1 into h from public.folios f where f.empresa_id = p_empresa and f.td = p_td and f.folio = p_folio;
  return case when h = p_hash then 'ok' else 'usado' end;
end $function$;

-- el siguiente folio sin usar dentro de los rangos cargados; null si se acabaron
create function public.folio_libre(p_empresa uuid, p_td smallint)
 returns bigint
 language sql
 stable
 security definer
 set search_path to ''
as $function$
  select min(x) from (
    select greatest(c.desde, coalesce((select max(f.folio) from public.folios f where f.empresa_id = p_empresa and f.td = p_td and f.folio between c.desde and c.hasta), c.desde - 1) + 1) x, c.hasta
    from public.caf_llaves c where c.empresa_id = p_empresa and c.td = p_td) s
  where x <= hasta $function$;

revoke execute on function public.reservar_folio(uuid, smallint, bigint, text, uuid) from public, anon, authenticated;
revoke execute on function public.folio_libre(uuid, smallint) from public, anon, authenticated;
grant execute on function public.reservar_folio(uuid, smallint, bigint, text, uuid) to service_role;
grant execute on function public.folio_libre(uuid, smallint) to service_role;

-- quita la llave privada de los CAF del JSON compartido
create function privado.sin_llaves(d jsonb)
 returns jsonb
 language sql
 immutable
 set search_path to ''
as $function$
  select case when jsonb_typeof(d->'sii'->'caf') = 'array' then
    jsonb_set(d, '{sii,caf}', (select coalesce(jsonb_agg(case when jsonb_typeof(c) = 'object' then c - 'pem' else c end order by i), '[]'::jsonb)
      from jsonb_array_elements(d->'sii'->'caf') with ordinality t(c, i)))
  else d end $function$;

-- igual a la versión anterior, salvo la línea marcada «llaves»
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

-- igual a la versión anterior, salvo la línea marcada «llaves»
create or replace function public.crear_empresa(p_nombre text, p_data jsonb)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare uid uuid := auth.uid(); v_email text; v_id uuid;
begin
  if uid is null then raise exception 'sin_sesion' using errcode = '42501'; end if;
  if (select count(*) from public.empresas where creada_por = uid) >= 10 then raise exception 'limite_empresas' using errcode = 'RU002'; end if;
  select email into v_email from auth.users where id = uid;
  insert into public.empresas(nombre, creada_por) values (left(coalesce(nullif(trim(p_nombre),''),'Mi empresa'),80), uid) returning id into v_id;
  insert into public.miembros(empresa_id, user_id, email, rol) values (v_id, uid, lower(v_email), 'admin');
  insert into public.datos(empresa_id, data, version, updated_by) values (v_id, privado.sin_llaves(coalesce(p_data,'{}'::jsonb)), 1, uid); -- llaves
  return v_id;
end $function$;
