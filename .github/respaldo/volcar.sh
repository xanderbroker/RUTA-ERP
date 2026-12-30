#!/usr/bin/env bash
# Vuelca la base de datos de Ruta a una carpeta. La conexión llega en las variables PG* (PGHOST, PGUSER, PGPASSWORD…).
# Uso: volcar.sh CARPETA
# No imprime datos ni conteos: los registros de GitHub Actions de un repositorio público los puede leer cualquiera.
set -euo pipefail
S=$1; mkdir -p "$S"
# esquemas propios (estructura, permisos y datos) y las cuentas de usuario (solo datos)
pg_dump --schema=public --schema=privado --no-owner -f "$S/esquemas.sql"
pg_dump --data-only --table=auth.users --table=auth.identities -f "$S/auth.sql"
# tablas que avisan cambios en vivo: pg_dump no las incluye cuando se piden esquemas sueltos
psql -XAtq -v ON_ERROR_STOP=1 -o "$S/envivo.sql" -c "select format('alter publication supabase_realtime add table %I.%I;', schemaname, tablename) from pg_publication_tables where pubname = 'supabase_realtime' and schemaname in ('public','privado') order by 1"
# cuántas filas tiene cada tabla, para comprobar la restauración
psql -XAtq -v ON_ERROR_STOP=1 -o "$S/filas.txt" <<'SQL'
select format('select %L, count(*) from %I.%I;', schemaname || '.' || tablename, schemaname, tablename)
from pg_tables where schemaname in ('public','privado') or (schemaname = 'auth' and tablename in ('users','identities')) order by schemaname, tablename
\gexec
SQL
# huella de permisos y reglas (sin datos), para comparar al restaurar
psql -XAtq -v ON_ERROR_STOP=1 -o "$S/permisos.txt" -f "$(dirname "$0")/permisos.sql"
# comprobar que trae lo esencial
grep -q "CREATE TABLE public.datos" "$S/esquemas.sql" || { echo "::error::El volcado no trae la tabla public.datos"; exit 1; }
grep -q "COPY auth.users" "$S/auth.sql" || { echo "::error::El volcado no trae auth.users"; exit 1; }
grep -q "^public.datos|" "$S/filas.txt" || { echo "::error::No se pudieron contar las filas"; exit 1; }
grep -q "^funcion " "$S/permisos.txt" || { echo "::error::No se pudieron leer los permisos"; exit 1; }
