#!/usr/bin/env bash
# Crea un RAID 1 con dos discos vacíos y pone LVM y ext4 encima.
# Se niega a usar discos que ya tengan particiones o datos.
#
# Uso: sudo ./create-array.sh <disco1> <disco2> <grupo LVM> <volumen> <tamaño>
#   sudo ./create-array.sh /dev/sdb /dev/sdc data-vg data 18G
set -euo pipefail

if [ "$#" -ne 5 ] || [ "$(id -u)" -ne 0 ]; then
    echo "Uso: sudo $0 <disco1> <disco2> <grupo LVM> <volumen> <tamaño>" >&2
    exit 1
fi
DISK1="$1" DISK2="$2" VG="$3" LV="$4" SIZE="$5"
ARRAY="/dev/md/$VG"
MDADM_CONF="${MDADM_CONF:-/etc/mdadm/mdadm.conf}"

# /dev/sdb -> /dev/sdb1, pero /dev/nvme0n1 -> /dev/nvme0n1p1
first_partition() {
    if [[ "$1" == *[0-9] ]]; then echo "${1}p1"; else echo "${1}1"; fi
}

if [ "$(readlink -f "$DISK1")" = "$(readlink -f "$DISK2")" ]; then
    echo "Has indicado dos veces el mismo disco" >&2
    exit 1
fi
for disk in "$DISK1" "$DISK2"; do
    if [ ! -b "$disk" ]; then
        echo "$disk no es un disco" >&2
        exit 1
    fi
    if [ "$(lsblk -nro NAME "$disk" | wc -l)" -ne 1 ] || [ -n "$(wipefs -n "$disk")" ]; then
        echo "$disk tiene particiones o datos. No lo toco:" >&2
        lsblk -f "$disk" >&2
        exit 1
    fi
done

lsblk -do NAME,SIZE,MODEL "$DISK1" "$DISK2"
read -r -p "Se van a usar estos dos discos. Escribe BORRAR para continuar: " answer
if [ "$answer" != BORRAR ]; then
    echo "Cancelado"
    exit 1
fi

for disk in "$DISK1" "$DISK2"; do
    # A19D880F... es el tipo de partición "Linux RAID" en GPT.
    printf 'label: gpt\ntype=A19D880F-05FC-4D3B-A006-743F0F84911E\n' | sfdisk --quiet "$disk"
done
udevadm settle

# El bitmap interno hace que, tras un corte de luz, solo se resincronice lo que
# estaba a medias y no el disco entero.
mdadm --create "$ARRAY" --level=1 --raid-devices=2 --bitmap=internal --homehost=any --run \
    "$(first_partition "$DISK1")" "$(first_partition "$DISK2")"

pvcreate -q "$ARRAY"
vgcreate -q "$VG" "$ARRAY"
lvcreate -q -y -n "$LV" -L "$SIZE" "$VG"
mkfs.ext4 -q "/dev/$VG/$LV"

# Guarda el RAID para que se active al arrancar y conserve su nombre.
mdadm --detail --brief "$ARRAY" >> "$MDADM_CONF"
update-initramfs -u

echo "Listo. Línea para /etc/fstab (nofail: el equipo arranca aunque falle el RAID):"
echo "/dev/$VG/$LV  /srv/$LV  ext4  defaults,nofail  0  2"
