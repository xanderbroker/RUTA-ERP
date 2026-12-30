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
# un proyecto nuevo abre a todos cada tabla y función que se crea; se quita antes de cargar para que queden
# solo los permisos del respaldo (que al final trae también los permisos por defecto del original)
q --single-transaction -o /dev/null -c "do \$\$ declare t text; begin foreach t in array array['tables','functions','sequences'] loop execute format('alter default privileges for role postgres in schema public revoke all on %s from anon, authenticated, service_role', t); end loop; end \$\$" -f "$T"
q --single-transaction -f "$S/envivo.sql"
# comprobar que llegaron todas las filas
mal=0
while IFS='|' read -r t n; do
  h=$(q -At -c "select count(*) from $t"); [ "$h" = "$n" ] || { echo "DISTINTO $t: respaldo $n, restaurado $h"; mal=1; }
done < "$S/filas.txt"
# comprobar que los permisos y las reglas quedaron como en el original
[ "$(q -At -f "$(dirname "$0")/permisos.sql")" = "$(cat "$S/permisos.txt")" ] || { echo "DISTINTOS los permisos: no uses este proyecto hasta revisarlos"; mal=1; }
[ $mal = 0 ] && echo "Restaurado: $(wc -l < "$S/filas.txt") tablas con todas sus filas y los mismos permisos."
exit $mal
