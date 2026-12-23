#!/usr/bin/env bash
# Estado de todos los RAID del equipo, con los códigos de salida de Nagios, que
# también entienden Icinga, Zabbix o un simple cron:
#   0 correcto   1 reconstruyendo   2 degradado   3 no hay ningún RAID
#
# Uso: ./check-array.sh
set -euo pipefail
shopt -s nullglob

status=3
for md in /sys/block/md*/md; do
    name="$(basename "$(dirname "$md")")"
    [ -r "$md/degraded" ] || continue
    degraded="$(cat "$md/degraded")"
    action="$(cat "$md/sync_action")"

    if [ "$degraded" -eq 0 ]; then
        code=0 text="correcto"
    elif [ "$action" = recover ]; then
        code=1 text="reconstruyendo ($(cat "$md/sync_completed") sectores)"
    else
        code=2 text="DEGRADADO: faltan $degraded discos"
    fi
    echo "$name ($(cat "$md/level")): $text"

    # Se queda con el estado más grave de todos.
    if [ "$status" -eq 3 ] || [ "$code" -gt "$status" ]; then status="$code"; fi
done

if [ "$status" -eq 3 ]; then echo "No hay ningún RAID"; fi
exit "$status"
