-- usuario_por_correo lee auth.users por correo (id, created_at, last_sign_in_at) y es SECURITY DEFINER.
-- En producción ya está restringida a service_role (la usa la edge function «invitar»), pero no había
-- ninguna migración que lo garantizara: en Postgres las funciones nacen con EXECUTE para PUBLIC, así que
-- un rebuild desde cero podría exponerla por PostgREST y permitir enumerar cuentas. Se deja explícito.
revoke execute on function public.usuario_por_correo(text) from public, anon, authenticated;
revoke execute on function privado.usuario_por_correo(text) from public, anon, authenticated;
grant execute on function public.usuario_por_correo(text) to service_role;
grant execute on function privado.usuario_por_correo(text) to service_role;
