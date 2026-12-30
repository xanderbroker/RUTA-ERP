#!/usr/bin/env bash
# Restaura un respaldo ya abierto (docs/respaldos.md) en un proyecto de Supabase NUEVO y vacío. La conexión llega en las variables PG*.
# Uso: restaurar.sh CARPETA
set -euo pipefail
S=$1; q() { psql -Xq -v ON_ERROR_STOP=1 "$@"; }
[ "$(q -At -c "select to_regclass('public.datos') is null and not exists (select 1 from auth.users)")" = t ] ||
  { echo "Este proyecto ya tiene datos: restaura solo en uno nuevo y vacío. No se cambió nada."; exit 1; }
T=$(mktemp); trap 'rm -f "$T"' EXIT
# el esquema public ya existe en todo proyecto, y los permisos por defecto de supabase_admin los pone Supabase (postgres no puede cambiarlos)
sed -E -e 's/^CREATE SCHEMA public;/-- &/' -e 's/^ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin /-- &/' "$S/esquemas.sql" > "$T"
# primero las cuentas y después los datos, que apuntan a ellas
q --single-transaction -o /dev/null -c 'SET session_replication_role = replica' -f "$S/auth.sql"
q --single-transaction -o /dev/null -f "$T"
q --single-transaction -f "$S/envivo.sql"
# comprobar que llegaron todas las filas
mal=0
while IFS='|' read -r t n; do
  h=$(q -At -c "select count(*) from $t"); [ "$h" = "$n" ] || { echo "DISTINTO $t: respaldo $n, restaurado $h"; mal=1; }
done < "$S/filas.txt"
[ $mal = 0 ] && echo "Restaurado: $(wc -l < "$S/filas.txt") tablas con todas sus filas."
exit $mal
