-- ajustes: la política de lectura exponía TODAS las claves a cualquier usuario autenticado (using(true)).
-- Hoy solo existe 'pago' (datos de pago del vendedor Ruta, lectura pública intencional), pero cualquier clave
-- futura quedaría visible entre empresas. Se restringe la lectura a la clave 'pago'.
-- APLICADA en producción el 2026-12-29.
drop policy if exists "leer ajustes" on public.ajustes;
create policy "leer ajustes" on public.ajustes as permissive for select to authenticated using (clave = 'pago');
