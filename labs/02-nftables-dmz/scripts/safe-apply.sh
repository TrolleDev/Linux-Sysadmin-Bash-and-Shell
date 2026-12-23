#!/usr/bin/env bash
# Aplica un nftables.conf en un router remoto sin riesgo de quedarse fuera:
#   1. valida la sintaxis
#   2. guarda las reglas actuales y aplica las nuevas
#   3. si no confirmas a tiempo, o se corta la sesión, vuelve a las anteriores
#
# Uso: sudo ./safe-apply.sh nftables.conf [segundos]
set -euo pipefail

NEW="${1:?Uso: $0 <nftables.conf> [segundos]}"
TIMEOUT="${2:-60}"
TARGET="${TARGET:-/etc/nftables.conf}"

if [ "$(id -u)" -ne 0 ]; then
    echo "Ejecuta con sudo" >&2
    exit 1
fi

if ! nft -c -f "$NEW"; then
    echo "El fichero tiene errores. No se ha cambiado nada." >&2
    exit 1
fi

previous="$(mktemp)"
confirmed=no
finish() {
    if [ "$confirmed" = no ]; then
        nft -f "$previous"
        echo "Sin confirmar: he restaurado las reglas anteriores."
    fi
    rm -f "$previous"
}
{
    echo "flush ruleset"
    nft list ruleset
} > "$previous"
# HUP llega cuando se corta la conexión SSH.
trap finish EXIT
trap 'exit 1' HUP INT TERM

nft -f "$NEW"
echo "Reglas aplicadas. Abre OTRA sesión SSH para comprobar que puedes entrar:"
echo "la actual sigue viva aunque las reglas nuevas bloqueen conexiones."
if ! read -r -t "$TIMEOUT" -p "Escribe SI para conservarlas ($TIMEOUT s): " answer || [ "$answer" != SI ]; then
    echo
    exit 1
fi

install -m 644 "$NEW" "$TARGET"
confirmed=yes
echo "Guardado en $TARGET. Para que cargue al arrancar: systemctl enable nftables"
