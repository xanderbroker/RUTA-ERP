-- Mora: si el pago vence, la empresa sigue pudiendo guardar 10 días corridos más (términos y condiciones, punto 5).
-- Pasado ese plazo queda en solo lectura. La prueba gratis no tiene gracia.
-- La función sii (timbrar) y la app (SUS en app.html) usan el mismo plazo.
create or replace function privado.empresa_activa(e uuid)
 returns boolean
 language sql
 stable security definer
 set search_path to ''
as $function$
  select exists(select 1 from public.empresas x where x.id = e and (x.prueba_hasta >= now() or coalesce(x.pagado_hasta, '-infinity') + interval '10 days' >= now())) $function$;
