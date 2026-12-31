-- Portal de clientes con enlace privado: cada cliente de una distribuidora abre su enlace, ve los productos con su precio y manda un pedido.
-- APLICADA en producción el 2026-12-31. Probada con tests/portal.sql y en vivo con una empresa inventada que se deshizo.
-- El enlace lleva una clave al azar que no se puede adivinar. Quien no tiene cuenta solo puede llamar a portal_ver y portal_pedir, y siempre con esa clave.
-- El pedido llega a «pedidos_enlace» y no toca el stock ni los datos de la empresa: entra a Pedidos solo cuando alguien del equipo lo confirma en la app.
begin;

create table privado.enlaces (
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  cli text not null check (char_length(cli) between 1 and 40),
  token text not null unique check (token ~ '^[A-Za-z0-9_-]{22}$'),
  nombre text not null, -- el nombre del cliente al crear el enlace: si ese número pasa a ser otro cliente, el enlace deja de servir
  creado timestamptz not null default now(),
  creado_por uuid references auth.users(id) on delete set null,
  ultimo timestamptz,
  dia date not null default current_date,
  vistas integer not null default 0,
  primary key (empresa_id, cli)
);
create index enlaces_creado_por on privado.enlaces (creado_por);
alter table privado.enlaces enable row level security;
revoke all on privado.enlaces from public, anon, authenticated, service_role;

create table public.pedidos_enlace (
  id uuid primary key,
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  cli text not null,
  items jsonb not null check (jsonb_typeof(items) = 'array'),
  nota text not null default '' check (char_length(nota) <= 300),
  neto bigint not null check (neto > 0),
  estado text not null default 'nuevo' check (estado in ('nuevo', 'confirmado', 'rechazado')),
  pedido text check (char_length(pedido) <= 40),
  creado timestamptz not null default now(),
  resuelto timestamptz,
  resuelto_por uuid references auth.users(id) on delete set null
);
create index pedidos_enlace_lista on public.pedidos_enlace (empresa_id, cli, creado desc);
create index pedidos_enlace_resuelto_por on public.pedidos_enlace (resuelto_por);
alter table public.pedidos_enlace enable row level security;
revoke all on public.pedidos_enlace from public, anon, authenticated, service_role;

-- administradores y vendedores: bodega no ve precios
CREATE OR REPLACE FUNCTION privado.es_ventas(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists(select 1 from public.miembros m where m.empresa_id = e and m.user_id = (select auth.uid()) and m.rol in ('admin', 'ventas')) and (select privado.sesion_ok()) $function$
;
revoke all on function privado.es_ventas(uuid) from public, anon, authenticated, service_role;
grant execute on function privado.es_ventas(uuid) to authenticated, service_role;

create policy "ventas ve los pedidos por enlace" on public.pedidos_enlace as PERMISSIVE for SELECT to authenticated using (privado.es_ventas(empresa_id));
create policy "pide el segundo paso" on public.pedidos_enlace as RESTRICTIVE for ALL to authenticated using ((select privado.sesion_ok())) with check ((select privado.sesion_ok()));
grant SELECT on public.pedidos_enlace to authenticated;
grant all on public.pedidos_enlace to service_role;

-- número guardado como número o como texto; lo que no es número vale 0
CREATE OR REPLACE FUNCTION privado.num(v jsonb)
 RETURNS double precision
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case when jsonb_typeof(v) = 'number' or (jsonb_typeof(v) = 'string' and (v #>> '{}') ~ '^-?\d{1,15}(\.\d{1,10})?$') then (v #>> '{}')::double precision else 0 end $function$
;

-- lo que ve el cliente: el mismo precio que calcula la app (precio) y si hay stock, sin decir cuánto
CREATE OR REPLACE FUNCTION privado.portal_catalogo(d jsonb, c text)
 RETURNS TABLE(i bigint, m text, nom text, cont text, um text, pr bigint, disp text)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  with cl as (select d->'cli'->c v), lis as (select d->'cfg'->'listas'->(cl.v->>'lp')->'p' p, privado.num(cl.v->'desc') dto from cl),
  ped as (select p->>'m' m, sum(privado.num(p->'conf')) q from jsonb_array_elements(privado.lista(d->'va')) v, jsonb_array_elements(privado.lista(v->'pos')) p group by 1),
  prep as (select p->>'m' m, sum(privado.num(p->'q')) q from jsonb_array_elements(privado.lista(d->'en')) e, jsonb_array_elements(privado.lista(e->'pos')) p
    where coalesce(e->>'sm', '') in ('', 'false') group by 1),
  pr as (select t.i, x, x->>'m' m,
      case when privado.num(lis.p->(x->>'m')) > 0 then floor(privado.num(lis.p->(x->>'m')) + 0.5)
        else floor(privado.num(x->'pr') * (1 - lis.dto / 100) + 0.5) end pr,
      (select coalesce(sum(privado.num(s.value)), 0) from jsonb_each(case when jsonb_typeof(d->'st'->(x->>'m')) = 'object' then d->'st'->(x->>'m') else '{}'::jsonb end) s)
      - case when x->>'lot' = 'true' then (select coalesce(sum(privado.num(l->'q')), 0)
          from jsonb_each(case when jsonb_typeof(d->'lot'->(x->>'m')) = 'object' then d->'lot'->(x->>'m') else '{}'::jsonb end) b, jsonb_array_elements(privado.lista(b.value)) l
          where l->>'v' < to_char(now() at time zone 'America/Santiago', 'YYYY-MM-DD')) else 0 end
      - coalesce((select q from ped where ped.m = x->>'m'), 0) - coalesce((select q from prep where prep.m = x->>'m'), 0) hay
    from jsonb_array_elements(privado.lista(d->'mats')) with ordinality t(x, i), lis where x->>'m' <> '')
  select pr.i, pr.m, left(coalesce(x->>'d', pr.m), 120), left(coalesce(x->>'cont', ''), 60), coalesce(x->>'um', ''), pr.pr::bigint,
    case when hay <= 0 then 'no' when hay < privado.num(x->'min') then 'pocas' else 'si' end
  from pr where pr.pr between 1 and 1000000000 order by pr.i $function$
;

-- comprueba la clave del enlace. Todo lo que no sirve responde igual, para no dar pistas
CREATE OR REPLACE FUNCTION privado.portal_abrir(p_token text, OUT emp uuid, OUT c text, OUT d jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l privado.enlaces; hoy date := (now() at time zone 'America/Santiago')::date;
begin
  if coalesce(p_token, '') !~ '^[A-Za-z0-9_-]{22}$' then raise exception 'enlace_no_vale' using errcode = 'RU404'; end if;
  update privado.enlaces e set vistas = case when e.dia = hoy then e.vistas + 1 else 1 end, dia = hoy, ultimo = now()
    where e.token = p_token and (e.dia <> hoy or e.vistas < 1000) returning * into l;
  if l.token is null then
    if exists (select 1 from privado.enlaces e where e.token = p_token) then raise exception 'muchas_veces' using errcode = 'RU429'; end if;
    raise exception 'enlace_no_vale' using errcode = 'RU404';
  end if;
  select x.data into d from public.datos x where x.empresa_id = l.empresa_id;
  if d is null or (d->'cli'->l.cli->>'n') is distinct from l.nombre then raise exception 'enlace_no_vale' using errcode = 'RU404'; end if;
  if not exists (select 1 from public.empresas e where e.id = l.empresa_id and e.plan in ('empresa', 'corporativo'))
    or not (privado.empresa_activa(l.empresa_id) or exists (select 1 from public.miembros m join public.duenos u on u.user_id = m.user_id where m.empresa_id = l.empresa_id)) then
    raise exception 'pausado' using errcode = 'RU402';
  end if;
  emp := l.empresa_id; c := l.cli;
end $function$
;

CREATE OR REPLACE FUNCTION public.portal_ver(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare emp uuid; c text; d jsonb;
begin
  select a.emp, a.c, a.d into emp, c, d from privado.portal_abrir(p_token) a;
  return jsonb_build_object(
    'empresa', coalesce(nullif(btrim(d->'cfg'->>'rs'), ''), (select e.nombre from public.empresas e where e.id = emp)),
    'tel', coalesce(d->'cfg'->>'tel', ''),
    'cliente', d->'cli'->c->>'n',
    'productos', (select coalesce(jsonb_agg(jsonb_build_object('m', k.m, 'd', k.nom, 'cont', k.cont, 'um', k.um, 'pr', k.pr, 'disp', k.disp) order by k.i), '[]'::jsonb) from privado.portal_catalogo(d, c) k),
    -- el estado sale del pedido real: si el equipo cambió las cantidades al confirmarlo, el cliente ve las nuevas
    'pedidos', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'f', p.creado,
        'est', case when v.o is null then case when p.estado = 'nuevo' then 'nuevo' else 'rechazado' end when coalesce(v.o->>'cancel', '') not in ('', 'false') then 'cancelado'
          when (select bool_and(privado.num(x->'ent') >= privado.num(x->'q')) from jsonb_array_elements(privado.lista(v.o->'pos')) x) then 'despachado' else 'confirmado' end,
        'n', case when v.o is null then null else v.o->>'n' end,
        'items', case when v.o is null then p.items else (select coalesce(jsonb_agg(jsonb_build_object('m', x->>'m', 'q', privado.num(x->'q'), 'pr', privado.num(x->'pr'),
            'd', coalesce((select left(y->>'d', 120) from jsonb_array_elements(privado.lista(d->'mats')) y where y->>'m' = x->>'m' limit 1), 'Producto')) order by i), '[]'::jsonb)
          from jsonb_array_elements(privado.lista(v.o->'pos')) with ordinality t(x, i)) end) order by p.creado desc), '[]'::jsonb)
      from (select * from public.pedidos_enlace q where q.empresa_id = emp and q.cli = c order by q.creado desc limit 10) p
      left join lateral (select o from jsonb_array_elements(privado.lista(d->'va')) o where o->>'pid' = p.id::text and o->>'cli' = c limit 1) v on true));
end $function$
;

CREATE OR REPLACE FUNCTION public.portal_pedir(p_token text, p_id uuid, p_items jsonb, p_nota text, p_neto bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare emp uuid; c text; d jsonb; it jsonb; n int; tot numeric; k int;
begin
  select a.emp, a.c, a.d into emp, c, d from privado.portal_abrir(p_token) a;
  if p_id is null then raise exception 'pedido_invalido' using errcode = '22023'; end if;
  -- si el mismo envío llega dos veces (señal mala, doble toque), queda uno solo
  if exists (select 1 from public.pedidos_enlace p where p.id = p_id and p.empresa_id = emp and p.cli = c) then return jsonb_build_object('id', p_id); end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 200 then raise exception 'pedido_invalido' using errcode = '22023'; end if;
  n := jsonb_array_length(p_items);
  if exists (select 1 from jsonb_array_elements(p_items) x where case when jsonb_typeof(x) = 'object' and jsonb_typeof(x->'m') = 'string' and jsonb_typeof(x->'q') = 'number'
      then (x->>'q')::numeric <> trunc((x->>'q')::numeric) or (x->>'q')::numeric not between 1 and 9999 else true end)
    or (select count(distinct x->>'m') from jsonb_array_elements(p_items) x) <> n then raise exception 'pedido_invalido' using errcode = '22023'; end if;
  -- nombre y precio salen de la base, nunca de lo que manda el celular
  select count(*), jsonb_agg(jsonb_build_object('m', g.m, 'd', g.nom, 'um', g.um, 'q', (x->>'q')::int, 'pr', g.pr) order by t.ord), sum((x->>'q')::numeric * g.pr)
    into k, it, tot from jsonb_array_elements(p_items) with ordinality t(x, ord) join privado.portal_catalogo(d, c) g on g.m = x->>'m';
  if k <> n or tot is distinct from p_neto::numeric then raise exception 'cambio_precio' using errcode = 'RU409'; end if;
  if (select count(*) from public.pedidos_enlace p where p.empresa_id = emp and p.cli = c and p.estado = 'nuevo'
      and not exists (select 1 from jsonb_array_elements(privado.lista(d->'va')) o where o->>'pid' = p.id::text)) >= 5
    or (select count(*) from public.pedidos_enlace p where p.empresa_id = emp and p.cli = c and p.creado > now() - interval '1 day') >= 20 then
    raise exception 'muchos_pedidos' using errcode = 'RU429';
  end if;
  delete from public.pedidos_enlace p where p.empresa_id = emp and p.estado <> 'nuevo' and p.creado < now() - interval '180 days';
  insert into public.pedidos_enlace (id, empresa_id, cli, items, nota, neto) values (p_id, emp, c, it, left(btrim(regexp_replace(coalesce(p_nota, ''), '[[:cntrl:]]+', ' ', 'g')), 300), tot);
  return jsonb_build_object('id', p_id);
end $function$
;

CREATE OR REPLACE FUNCTION public.enlaces_ver(p_empresa uuid)
 RETURNS TABLE(cli text, token text, nombre text, creado timestamp with time zone, ultimo timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_ventas(p_empresa) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  return query select e.cli, e.token, e.nombre, e.creado, e.ultimo from privado.enlaces e where e.empresa_id = p_empresa;
end $function$
;

CREATE OR REPLACE FUNCTION public.enlace_crear(p_empresa uuid, p_cli text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare nom text; t text;
begin
  if not privado.es_ventas(p_empresa) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  if not exists (select 1 from public.empresas e where e.id = p_empresa and e.plan in ('empresa', 'corporativo'))
    or not (privado.empresa_activa(p_empresa) or privado.es_dueno()) then raise exception 'vencida' using errcode = 'RU402'; end if;
  select x.data->'cli'->p_cli->>'n' into nom from public.datos x where x.empresa_id = p_empresa;
  if nom is null then raise exception 'cliente_no_guardado' using errcode = 'RU404'; end if;
  -- 122 bits al azar: no se puede adivinar
  t := rtrim(translate(encode(decode(replace(gen_random_uuid()::text, '-', ''), 'hex'), 'base64'), '+/', '-_'), '=');
  insert into privado.enlaces as e (empresa_id, cli, token, nombre, creado_por) values (p_empresa, p_cli, t, nom, auth.uid())
    on conflict (empresa_id, cli) do update set token = case when e.nombre = excluded.nombre then e.token else excluded.token end, nombre = excluded.nombre
    returning e.token into t;
  return t;
end $function$
;

CREATE OR REPLACE FUNCTION public.enlace_anular(p_empresa uuid, p_cli text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not privado.es_ventas(p_empresa) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  delete from privado.enlaces e where e.empresa_id = p_empresa and e.cli = p_cli;
end $function$
;

-- cierra un pedido por enlace. «Confirmado» solo si ya está guardado en los pedidos de la empresa; «rechazado» solo si no lo está
CREATE OR REPLACE FUNCTION public.pedido_resolver(p_id uuid, p_rechazar boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.pedidos_enlace; num text;
begin
  select * into r from public.pedidos_enlace p where p.id = p_id for update;
  if r.id is null or not privado.es_ventas(r.empresa_id) then raise exception 'sin_permiso' using errcode = '42501'; end if;
  select o->>'n' into num from public.datos x, jsonb_array_elements(privado.lista(x.data->'va')) o where x.empresa_id = r.empresa_id and o->>'pid' = p_id::text limit 1;
  if num is null and (not coalesce(p_rechazar, false) or r.estado <> 'nuevo') then return r.estado; end if;
  update public.pedidos_enlace p set estado = case when num is null then 'rechazado' else 'confirmado' end, pedido = left(num, 40), resuelto = coalesce(p.resuelto, now()), resuelto_por = coalesce(p.resuelto_por, auth.uid())
    where p.id = p_id returning p.estado into r.estado;
  return r.estado;
end $function$
;

revoke all on function privado.num(jsonb) from public, anon, authenticated, service_role;
revoke all on function privado.portal_catalogo(jsonb, text) from public, anon, authenticated, service_role;
revoke all on function privado.portal_abrir(text) from public, anon, authenticated, service_role;
revoke all on function public.portal_ver(text) from public, anon, authenticated, service_role;
revoke all on function public.portal_pedir(text, uuid, jsonb, text, bigint) from public, anon, authenticated, service_role;
revoke all on function public.enlaces_ver(uuid) from public, anon, authenticated, service_role;
revoke all on function public.enlace_crear(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.enlace_anular(uuid, text) from public, anon, authenticated, service_role;
revoke all on function public.pedido_resolver(uuid, boolean) from public, anon, authenticated, service_role;
-- las únicas dos que se pueden llamar sin cuenta
grant execute on function public.portal_ver(text) to anon, authenticated, service_role;
grant execute on function public.portal_pedir(text, uuid, jsonb, text, bigint) to anon, authenticated, service_role;
grant execute on function public.enlaces_ver(uuid) to authenticated, service_role;
grant execute on function public.enlace_crear(uuid, text) to authenticated, service_role;
grant execute on function public.enlace_anular(uuid, text) to authenticated, service_role;
grant execute on function public.pedido_resolver(uuid, boolean) to authenticated, service_role;

-- avisa al equipo en vivo cuando llega un pedido
do $$ begin if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then alter publication supabase_realtime add table public.pedidos_enlace; end if; end $$;

commit;
