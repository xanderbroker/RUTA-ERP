-- Remuneraciones fuera del JSON compartido de la empresa (prioridad P0 del plan Corporativo).
-- Aplicado el 2026-12-02 en el proyecto ruta-erp de Supabase (migración remuneraciones_privadas).
-- Pruebas hechas en una transacción que se deshizo al final:
--   admin guarda y lee su fila; guardar_datos descarta trab/liq/remT (0 sueldos en datos);
--   un usuario que no es admin de la empresa ve 0 filas y recibe sin_acceso al guardar;
--   insert directo bloqueado; rol anónimo bloqueado.

begin;

create table if not exists public.remuneraciones (
  empresa_id uuid primary key references public.empresas(id) on delete cascade,
  data jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object' and pg_column_size(data) < 5000000),
  version bigint not null default 1,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);
alter table public.remuneraciones enable row level security;
revoke all on public.remuneraciones from anon;
revoke insert, update, delete, truncate on public.remuneraciones from authenticated;
grant select on public.remuneraciones to authenticated;
create policy "solo admin lee remuneraciones" on public.remuneraciones
  for select to authenticated using (privado.es_admin(empresa_id));

-- guardar_remuneraciones(p_empresa, p_data, p_version): solo admin de la empresa, empresa activa (o dueño de Ruta),
-- p_version = 0 crea la fila; si no, actualiza solo si la versión coincide (si no: conflicto RU409).
-- guardar_datos: igual que antes, más la línea  p_data := p_data - 'trab' - 'liq' - 'remT';
-- (el texto completo de ambas funciones está en la migración remuneraciones_privadas de Supabase).

commit;
