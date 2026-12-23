#!/usr/bin/env bash
# Aplica permisos NTFS a una carpeta compartida desde Linux, sin abrir Windows:
#   Domain Admins  control total
#   <grupo>        modificar (leer, escribir y borrar, pero no cambiar permisos)
#   resto          sin acceso
#
# Uso: sudo ./set-share-acl.sh /srv/nas trollers
set -euo pipefail

DIR="${1:?Uso: $0 <carpeta> <grupo del dominio>}"
GROUP="${2:?Falta el grupo del dominio}"

sid="$(samba-tool group show "$GROUP" --attributes=objectSid | awk '/^objectSid:/ {print $2}')"
if [ -z "$sid" ]; then
    echo "No encuentro el grupo $GROUP" >&2
    exit 1
fi

install -d -m 770 "$DIR"
# SDDL: P = no hereda; OICI = vale para subcarpetas y ficheros; FA = control
# total; 0x1301bf = modificar; SY = SYSTEM; DA = Domain Admins.
samba-tool ntacl set "O:DAG:DAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;DA)(A;OICI;0x1301bf;;;$sid)" "$DIR"
echo "Permisos aplicados: $GROUP puede modificar $DIR"
