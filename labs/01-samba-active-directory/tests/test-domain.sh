#!/usr/bin/env bash
# Prueba de extremo a extremo con dos Ubuntu 24.04 con systemd (contenedores):
#   dc       ejecuta provision-dc.sh y se convierte en controlador de dominio
#   cliente  otro equipo de la red, que se une al dominio y usa el NAS
# Todo se borra al terminar. Necesita Docker.
#
# Uso: ./test-domain.sh
set -euo pipefail

LAB="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../../../tests/lib.sh
source "$LAB/../../tests/lib.sh"
IMAGE="samba-lab:test"
ID="adlab$$"
DC="$ID-dc"
CLIENT="$ID-client"
PASSWORD="Lab-$(openssl rand -hex 8)-A1"

cleanup() {
    docker rm -f "$DC" "$CLIENT" > /dev/null 2>&1 || true
    docker network rm "$ID" > /dev/null 2>&1 || true
}
trap cleanup EXIT

on_dc() { docker exec -i "$DC" "$@"; }
on_client() { docker exec -i "$CLIENT" "$@"; }

# start <nombre> <ip> <dns>: arranca un equipo y espera a que systemd termine
start() {
    docker run -d --name "$1" --hostname "${1##*-}" --network "$ID" --ip "$2" --dns "$3" \
        --cap-add SYS_ADMIN --cap-add NET_ADMIN \
        --security-opt seccomp=unconfined --security-opt apparmor=unconfined \
        --cgroupns host -v /sys/fs/cgroup:/sys/fs/cgroup --tmpfs /run --tmpfs /run/lock --tmpfs /tmp \
        -v "$LAB:/lab:ro" "$IMAGE" > /dev/null
    # "degraded" vale: en un contenedor hay unidades que no pueden arrancar.
    timeout 40 docker exec "$1" sh -c \
        'until systemctl is-system-running 2>/dev/null | grep -qE "running|degraded"; do sleep 0.5; done'
    # Docker monta estos ficheros; se sueltan para que se comporten como en un servidor.
    docker exec "$1" sh -c 'for f in /etc/resolv.conf /etc/hosts /etc/hostname; do
        cp "$f" /tmp/f; umount "$f"; install -m 644 /tmp/f "$f"; done'
}

docker image inspect "$IMAGE" > /dev/null 2>&1 || docker build -q -t "$IMAGE" "$LAB/tests"
docker network create --subnet 192.168.30.0/24 --gateway 192.168.30.12 "$ID" > /dev/null
start "$DC" 192.168.30.1 192.168.30.12

section "Servidor: provision-dc.sh"
on_dc sh -c "sed 's/^DC_IFACE=.*/DC_IFACE=eth0/; s/^DNS_FORWARDER=.*/DNS_FORWARDER=192.168.30.12/' \
    /lab/config/domain.env.example > /root/domain.env"
if ! output="$(printf '%s\n%s\n' "$PASSWORD" "$PASSWORD" | on_dc /lab/scripts/provision-dc.sh /root/domain.env 2>&1)"; then
    tail -20 <<< "$output"
    exit 1
fi
pass "termina sin errores"
check_output "se niega a ejecutarse otra vez" "ya es un controlador" on_dc /lab/scripts/provision-dc.sh /root/domain.env
timeout 30 docker exec "$DC" sh -c 'until smbclient -N -L localhost > /dev/null 2>&1; do sleep 0.5; done'
on_dc /lab/scripts/verify-dc.sh /root/domain.env || fail "verify-dc.sh"

section "Servidor: create-users.sh y set-share-acl.sh"
on_dc /lab/scripts/create-users.sh /lab/config/users.csv | sed 's/\(inicial: \).*/\1********/'
check_output "repetirlo no duplica usuarios" "Ya existe:      mike" on_dc /lab/scripts/create-users.sh /lab/config/users.csv
on_dc sh -c 'cat /lab/config/share-nas.conf >> /etc/samba/smb.conf && smbcontrol all reload-config'
check "permisos del NAS aplicados" on_dc /lab/scripts/set-share-acl.sh /srv/nas trollers
for user in bob alice; do
    on_dc samba-tool user setpassword "$user" --newpassword="$PASSWORD" > /dev/null
done

section "Cliente: join-linux-client.sh"
start "$CLIENT" 192.168.30.50 192.168.30.1
on_client sh -c 'printf "nameserver 192.168.30.1\nsearch trolle.lan\n" > /etc/resolv.conf'
on_dc cat /root/domain.env | on_client sh -c 'cat > /root/domain.env'
on_client /lab/scripts/join-linux-client.sh /root/domain.env <<< "$PASSWORD" > /tmp/"$ID".log 2>&1 || {
    tail -20 /tmp/"$ID".log
    exit 1
}
rm -f /tmp/"$ID".log
check_output "el equipo aparece en el dominio" "CLIENT$" on_dc samba-tool computer list
check_output "resuelve usuarios del dominio" "/home/bob:/bin/bash" on_client getent passwd bob
login() { on_client runuser -u nobody -- su - bob -c 'pwd; id -Gn' <<< "$1"; }
check_output "bob inicia sesión y se crea su carpeta" "/home/bob" login "$PASSWORD"
check_output "bob pertenece a trollers también en Linux" "trollers" login "$PASSWORD"
check_output "con otra contraseña no entra" "Authentication failure" login "incorrecta"

section "Cliente: acceso al NAS por la red"
nas() { on_client smbclient //dc.trolle.lan/nas -U "TROLLE/$1%$PASSWORD" -c "$2"; }
on_client sh -c 'echo hola > /tmp/informe.txt'
check "bob (trollers) escribe" nas bob "put /tmp/informe.txt informe.txt"
check_output "bob ve su fichero" "informe.txt" nas bob "ls"
check_output "alice (valle) no entra" "NT_STATUS_ACCESS_DENIED" nas alice "ls"
check "un administrador lee el fichero de bob" nas administrator "get informe.txt /tmp/copia.txt"
check "el contenido es el mismo" on_client cmp /tmp/informe.txt /tmp/copia.txt

summary
