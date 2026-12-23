#!/usr/bin/env bash
# Copia cifrada con Duplicity: completa cada cierto tiempo e incremental el
# resto de los días. Después borra las copias que ya han caducado.
#
# Este equipo solo necesita la clave GPG pública. Quien lo comprometa no podrá
# leer las copias, porque la clave privada está en otro sitio.
#
# Uso: sudo ./backup.sh [fichero.env]   (por defecto /etc/encrypted-backup.env)
set -euo pipefail

# shellcheck source=/dev/null
source "${1:-/etc/encrypted-backup.env}"
: "${SOURCE:?}" "${TARGET:?}" "${GPG_KEY:?}" "${FULL_EVERY:?}" "${KEEP:?}"

# Duplicity 2.x pide la contraseña de la clave al ejecutar remove-older-than,
# aunque para cifrar y borrar no hace falta. Vacía, la tarea no se queda esperando.
export PASSPHRASE=""

# trust-model always: la clave se elige por su huella completa, así que no hace
# falta firmarla antes en el anillo de claves de este equipo.
duplicity incremental --full-if-older-than "$FULL_EVERY" \
    --encrypt-key "$GPG_KEY" --gpg-options "--trust-model always" \
    "$SOURCE" "$TARGET"

# Sin --force, remove-older-than solo enseña lo que borraría.
duplicity remove-older-than "$KEEP" --force "$TARGET"
duplicity collection-status "$TARGET"
