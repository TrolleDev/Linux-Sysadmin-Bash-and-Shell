#!/usr/bin/env bash
# Reproduce una avería completa con discos virtuales: crea el RAID, rompe un
# disco, sigue escribiendo, lo sustituye y comprueba los datos.
# Solo usa ficheros temporales conectados como loop: no toca discos reales.
#
# Uso: sudo ./test-raid.sh
set -euo pipefail

LAB="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../../../tests/lib.sh
source "$LAB/../../tests/lib.sh"
TMP="$(mktemp -d)"
VG="labraid$$"
ARRAY="/dev/md/$VG"
MOUNT="$TMP/mnt"
LOOPS=()

if [ "$(id -u)" -ne 0 ]; then
    echo "Hace falta root" >&2
    exit 2
fi
modprobe raid1 2> /dev/null || true
if ! grep -q raid1 /proc/mdstat 2> /dev/null; then
    echo "Este kernel no tiene RAID 1. En Ubuntu: apt install linux-modules-extra-\$(uname -r)" >&2
    exit 2
fi

cleanup() {
    if mountpoint -q "$MOUNT"; then umount "$MOUNT"; fi
    vgchange -qq -an "$VG" 2> /dev/null || true
    if [ -e "$ARRAY" ]; then mdadm --quiet --stop "$ARRAY" || true; fi
    for loop in "${LOOPS[@]}"; do losetup -d "$loop" 2> /dev/null || true; done
    rm -rf "$TMP"
}
trap cleanup EXIT

# create-array.sh guarda el RAID en mdadm.conf y en el initramfs. En la prueba
# van a un fichero temporal, para no cambiar el equipo.
export MDADM_CONF="$TMP/mdadm.conf"
mkdir "$TMP/bin" "$MOUNT"
printf '#!/bin/sh\necho initramfs actualizado\n' > "$TMP/bin/update-initramfs"
chmod +x "$TMP/bin/update-initramfs"
export PATH="$TMP/bin:$PATH"

new_disk() { # deja la ruta del disco nuevo en $DISK
    truncate -s "${2:-200M}" "$TMP/$1.img"
    DISK="$(losetup -P -f --show "$TMP/$1.img")"
    LOOPS+=("$DISK")
}
new_disk one && ONE="$DISK"
new_disk two && TWO="$DISK"
new_disk three && THREE="$DISK"
new_disk small 50M && SMALL="$DISK"
new_disk used && USED="$DISK"
mkfs.ext4 -q "$USED"
array_state() { grep -A1 "^$(basename "$(readlink -f "$ARRAY")") " /proc/mdstat; }
digest() { sha256sum < "$MOUNT/$1"; }

section "create-array.sh"
create() { "$LAB/scripts/create-array.sh" "$1" "$2" "$VG" data 100M <<< "$3"; }
check_output "rechaza un disco con datos" "No lo toco" create "$ONE" "$USED" BORRAR
check_output "rechaza el mismo disco dos veces" "mismo disco" create "$ONE" "$ONE" BORRAR
check_output "sin confirmación no hace nada" "Cancelado" create "$ONE" "$TWO" no
check "crea el RAID 1 con LVM y ext4" create "$ONE" "$TWO" BORRAR
mdadm --quiet --wait "$ARRAY" || true
check_output "los dos discos están activos" "[UU]" array_state
check_output "queda guardado en mdadm.conf" "$VG" cat "$MDADM_CONF"
check "check-array.sh: correcto" "$LAB/scripts/check-array.sh"
mount "/dev/$VG/data" "$MOUNT"
head -c 20M /dev/urandom > "$MOUNT/antes.bin"
before="$(digest antes.bin)"

section "Avería: se rompe un disco"
mdadm --quiet "$ARRAY" --fail "${ONE}p1"
check_output "el RAID sigue con un disco" "[_U]" array_state
check_output "check-array.sh avisa" "DEGRADADO" "$LAB/scripts/check-array.sh"
check_fails "y termina con error, para monitorización" "$LAB/scripts/check-array.sh"
head -c 5M /dev/urandom > "$MOUNT/durante.bin"
sync
during="$(digest durante.bin)"
pass "se puede seguir escribiendo"

section "replace-disk.sh"
replace() { "$LAB/scripts/replace-disk.sh" "$ARRAY" "$1" "$2" <<< SUSTITUIR; }
check_output "se niega a retirar el único disco sano" "pierdes los datos" replace "${TWO}p1" "$THREE"
check_output "rechaza un disco más pequeño" "no cabe" replace "${ONE}p1" "$SMALL"
check_output "sin haber tocado el RAID" "[_U]" array_state
check "sustituye el disco con el volumen montado" replace "${ONE}p1" "$THREE"
check_output "los dos discos están activos otra vez" "[UU]" array_state
check "check-array.sh: correcto" "$LAB/scripts/check-array.sh"

section "Prueba definitiva: arrancar solo con el disco nuevo"
umount "$MOUNT"
vgchange -qq -an "$VG"
mdadm --quiet --stop "$ARRAY"
mdadm --quiet --assemble --run "$ARRAY" "${THREE}p1"
vgchange -qq -ay "$VG"
mount "/dev/$VG/data" "$MOUNT"
check_output "los datos de antes de la avería están intactos" "$before" digest antes.bin
check_output "los escritos durante la avería, también" "$during" digest durante.bin

summary
