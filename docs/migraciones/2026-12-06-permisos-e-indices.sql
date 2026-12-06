-- Permisos sobrantes e índices de claves foráneas.
-- Aplicado el 2026-12-06 en el proyecto ruta-erp de Supabase (migración permisos_e_indices).
--
-- 1) dte_xml guarda el XML firmado de cada documento tributario: debe ser inmutable. La app solo inserta y lee.
--    RLS ya bloqueaba UPDATE/DELETE (no hay políticas), pero TRUNCATE no pasa por RLS: se quitan los permisos
--    que no se usan, y todos los de anon (sin sesión no hay nada que hacer aquí).
-- 2) ruta_datos (formato antiguo, una fila por usuario) solo la usa iniciar_cuenta para migrar: se quitan
--    TRUNCATE, TRIGGER y REFERENCES. Se mantienen SELECT/INSERT/UPDATE/DELETE, cubiertos por sus políticas.
-- 3) Índices para las 5 claves foráneas sin índice que marcó el asesor de rendimiento de Supabase.

revoke all on table public.dte_xml from anon;
revoke update, delete, truncate, trigger, references on table public.dte_xml from authenticated;

revoke all on table public.ruta_datos from anon;
revoke truncate, trigger, references on table public.ruta_datos from authenticated;

create index if not exists datos_updated_by_idx on public.datos (updated_by);
create index if not exists empresas_creada_por_idx on public.empresas (creada_por);
create index if not exists invitaciones_invitado_por_idx on public.invitaciones (invitado_por);
create index if not exists remuneraciones_updated_by_idx on public.remuneraciones (updated_by);
create index if not exists solicitudes_user_id_idx on public.solicitudes (user_id);
