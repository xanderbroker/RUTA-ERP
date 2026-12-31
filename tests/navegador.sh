#!/usr/bin/env bash
# Corre todos los grupos de tests/run.js, varios a la vez. Muestra lo que falló y un resumen; sale con error si algo falla.
# Uso:  tests/navegador.sh [cuántos a la vez, 4 si no se dice]
set -uo pipefail
cd "$(dirname "$0")/.."; T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
grupos=$(node tests/run.js --grupos) || exit 1
xargs -P "${1:-4}" -I{} sh -c 'node tests/run.js "$1" > "$2/$1" 2>&1; echo $? > "$2/$1.cod"' _ {} "$T" <<< "$grupos"
mal=0
for g in $grupos; do
  if [ "$(cat "$T/$g.cod" 2>/dev/null)" = 0 ] && grep -q "pruebas pasan" "$T/$g"; then echo "PASA  · $g · $(tail -1 "$T/$g")"
  else mal=1; echo "FALLA · $g"; grep -E '^FALLA' "$T/$g" | cut -c1-600 || tail -15 "$T/$g"; fi
done
exit $mal
