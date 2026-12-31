#!/usr/bin/env bash
# Pruebas de las reglas de la base de datos (tests/*.sql), cada una en una base vacía.
# Uso (como root, desde la raíz del repo):  PGBIN=/usr/lib/postgresql/17/bin tests/base.sh
# Usa un PostgreSQL temporal en /var/tmp, que se borra al terminar. No se conecta a internet ni a Supabase.
set -euo pipefail
B=${PGBIN:?Falta PGBIN}; cd "$(dirname "$0")/.."; D=$(mktemp -d /var/tmp/ruta-base.XXXX); export PATH="$B:$PATH" PGHOST=$D PGUSER=postgres
fin() { su postgres -c "$B/pg_ctl -D $D/pg -m immediate stop" >/dev/null 2>&1 || true; rm -rf "${D:?}"; }; trap fin EXIT
chown postgres "$D"; chmod 755 "$D"
su postgres -c "$B/initdb -D $D/pg -U postgres -A trust >/dev/null && $B/pg_ctl -D $D/pg -o '-k $D -c listen_addresses= -c fsync=off' -l $D/log -w start >/dev/null"
mal=0
for f in tests/*.sql; do
  n=$(basename "$f" .sql); b=${n//-/_}; createdb "$b"
  # cada archivo termina diciendo «nombre: OK»; si se corta antes, cuenta como falla
  if s=$(psql -Xq -v ON_ERROR_STOP=1 -d "$b" -f "$f" 2>&1) && grep -q "$n: OK" <<< "$s"; then echo "PASA  · $n"; else echo "FALLA · $n"; tail -15 <<< "$s"; mal=1; fi
done
exit $mal
