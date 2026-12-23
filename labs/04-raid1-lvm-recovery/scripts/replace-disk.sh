#!/usr/bin/env bash
# Sustituye el disco averiado de un RAID 1 sin parar el servicio.
# Prepara el disco nuevo antes de tocar el RAID, y se niega a retirar el único
# disco que conserva los datos.
#
# Uso: sudo ./replace-disk.sh <raid> <partición averiada> <disco nuevo>
#   sudo ./replace-disk.sh /dev/md0 /dev/sda1 /dev/sdc
set -euo pipefail

if [ "$#" -ne 3 ] || [ "$(id -u)" -ne 0 ]; then
    echo "Uso: sudo $0 <raid> <partición averiada> <disco nuevo>" >&2
    exit 1
fi
ARRAY="$1" FAILED="$2" NEW_DISK="$3"
MD="/sys/block/$(basename "$(readlink -f "$ARRAY")")/md"

if [ ! -d "$MD" ]; then
    echo "$ARRAY no es un RAID activo" >&2
    exit 1
fi

# Busca otro disco sano: será el origen de la reconstrucción.
healthy=""
for dev in "$MD"/dev-*; do
    part="/dev/$(basename "$dev" | sed 's/^dev-//')"
    if [ "$part" != "$(readlink -f "$FAILED")" ] && [ "$(cat "$dev/state")" = in_sync ]; then
        healthy="$part"
    fi
done
if [ -z "$healthy" ]; then
    echo "$FAILED es el único disco sano de $ARRAY. Si lo retiras, pierdes los datos." >&2
    exit 1
fi
if [ ! -b "$NEW_DISK" ] || [ "$(lsblk -nro NAME "$NEW_DISK" | wc -l)" -ne 1 ] || [ -n "$(wipefs -n "$NEW_DISK")" ]; then
    echo "$NEW_DISK no es un disco vacío. No lo toco." >&2
    exit 1
fi

lsblk -do NAME,SIZE,MODEL "$NEW_DISK"
read -r -p "Se retirará $FAILED y se usará este disco. Escribe SUSTITUIR para continuar: " answer
if [ "$answer" != SUSTITUIR ]; then
    echo "Cancelado"
    exit 1
fi

# Copia el particionado del disco sano, con identificadores nuevos, antes de
# tocar el RAID. lsblk necesita -d: sin él, también lista el RAID y LVM.
healthy_disk="/dev/$(lsblk -dno PKNAME "$healthy")"
layout="$(sfdisk --dump "$healthy_disk" | sed -E '/^(label-id|device|last-lba):/d; s/, uuid=[^,]+//')"
if ! sfdisk --quiet "$NEW_DISK" <<< "$layout"; then
    echo "El particionado de $healthy_disk no cabe en $NEW_DISK. No he tocado el RAID." >&2
    exit 1
fi
udevadm settle
suffix="${healthy#"$healthy_disk"}"
case "$NEW_DISK" in *[0-9]) new_part="${NEW_DISK}p${suffix#p}" ;; *) new_part="$NEW_DISK${suffix#p}" ;; esac

if [ -e "$MD/dev-$(basename "$(readlink -f "$FAILED")")" ]; then
    mdadm "$ARRAY" --fail "$FAILED"
    mdadm "$ARRAY" --remove "$FAILED"
fi
mdadm "$ARRAY" --add "$new_part"

echo "Reconstruyendo. El servicio sigue funcionando; puedes ver el avance en /proc/mdstat"
mdadm --wait "$ARRAY" || true
grep -A1 "^$(basename "$(readlink -f "$ARRAY")") " /proc/mdstat

echo "Si el equipo arranca desde este RAID, instala también el gestor de arranque:"
echo "  sudo grub-install $NEW_DISK"
