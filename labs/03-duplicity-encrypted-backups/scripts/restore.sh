#!/usr/bin/env bash
# Restaura un fichero o una carpeta en una ruta NUEVA: nunca pisa el original.
# Se ejecuta en el equipo que guarda la clave GPG privada.
#
# Uso: ./restore.sh <ruta dentro de la copia> <destino nuevo> [antigüedad] [fichero.env]
#   ./restore.sh nginx/access.log /tmp/access.log        última copia
#   ./restore.sh nginx/access.log /tmp/access.log 3D     como estaba hace 3 días
set -euo pipefail

ITEM="${1:?Uso: $0 <ruta dentro de la copia> <destino nuevo> [antigüedad] [fichero.env]}"
OUTPUT="${2:?Falta el destino}"
WHEN="${3:-now}"
# shellcheck source=/dev/null
source "${4:-/etc/encrypted-backup.env}"
: "${TARGET:?}"

if [ -e "$OUTPUT" ]; then
    echo "$OUTPUT ya existe. Elige otra ruta para no perder nada." >&2
    exit 1
fi
if ! duplicity restore --time "$WHEN" --path-to-restore "$ITEM" "$TARGET" "$OUTPUT"; then
    # Duplicity crea el destino antes de descifrar. Se quita solo si está vacío,
    # para poder reintentar tras una errata en la ruta o en la contraseña.
    rmdir "$OUTPUT" 2> /dev/null || true
    echo "No se ha podido restaurar $ITEM" >&2
    exit 1
fi
echo "Restaurado en $OUTPUT"
