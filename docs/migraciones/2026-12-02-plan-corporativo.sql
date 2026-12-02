-- Habilita el plan "corporativo" en la base de datos de Ruta (Supabase).
-- Sin esto, la base rechaza el plan nuevo al pedirlo o al asignarlo.
-- Aplicado el 2026-12-02 en el proyecto ruta-erp de Supabase (migración plan_corporativo).

begin;

alter table public.empresas drop constraint empresas_plan_check;
alter table public.empresas add constraint empresas_plan_check
  check (plan = any (array['basico','pro','empresa','corporativo']));

alter table public.solicitudes drop constraint solicitudes_plan_check;
alter table public.solicitudes add constraint solicitudes_plan_check
  check (plan = any (array['basico','pro','empresa','corporativo']));

create or replace function public.fijar_plan(p_empresa uuid, p_plan text, p_meses integer)
 returns void
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if not privado.es_dueno() then raise exception 'sin_permiso' using errcode = '42501'; end if;
  if p_plan not in ('basico','pro','empresa','corporativo') or p_meses not between 0 and 24 then raise exception 'datos_invalidos' using errcode = '22023'; end if;
  update public.empresas set plan = p_plan,
    pagado_hasta = case when p_meses = 0 then pagado_hasta else greatest(now(), coalesce(pagado_hasta, now())) + make_interval(months => p_meses) end
  where id = p_empresa;
  update public.solicitudes set atendida = true where empresa_id = p_empresa and not atendida;
end $function$;

commit;
