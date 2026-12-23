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
    # Tras una avería, el kernel dice "recover" un instante aunque no haya disco
    # de repuesto. Solo se está reconstruyendo si hay uno que aún no está al día.
    elif [ "$action" = recover ] && grep -qs spare "$md"/dev-*/state; then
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
