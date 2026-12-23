#!/usr/bin/env bash
# Monta WAN, LAN, DMZ y router con espacios de red de Linux, carga el
# nftables.conf del laboratorio y comprueba qué tráfico pasa y cuál no.
# El cortafuegos del equipo no se toca.
#
# Uso: sudo ./test-dmz.sh [otro-nftables.conf]
set -euo pipefail

LAB="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../../../tests/lib.sh
source "$LAB/../../tests/lib.sh"
CONF="${1:-$LAB/config/nftables.conf}"
ID="dmzlab$$"
ROUTER="$ID-router" WAN="$ID-wan" LAN="$ID-lan" DMZ="$ID-dmz"
TMP="$(mktemp -d)"

if [ "$(id -u)" -ne 0 ]; then
    echo "Hace falta root para crear espacios de red" >&2
    exit 2
fi

cleanup() {
    for ns in "$ROUTER" "$WAN" "$LAN" "$DMZ"; do
        ip netns pids "$ns" 2> /dev/null | xargs -r kill 2> /dev/null || true
        ip netns del "$ns" 2> /dev/null || true
    done
    rm -rf "$TMP"
}
trap cleanup EXIT

inside() {
    local ns="$1"
    shift
    ip netns exec "$ns" "$@"
}

# wire <red> <ip/máscara> <interfaz del router> <ip del router/máscara>
wire() {
    ip link add eth0 netns "$1" type veth peer name "$3" netns "$ROUTER"
    inside "$1" ip addr add "$2" dev eth0
    inside "$1" ip link set eth0 up
    inside "$ROUTER" ip addr add "$4" dev "$3"
    inside "$ROUTER" ip link set "$3" up
}
for ns in "$ROUTER" "$WAN" "$LAN" "$DMZ"; do
    ip netns add "$ns"
    inside "$ns" ip link set lo up
done
wire "$WAN" 203.0.113.10/24 enp0s3 203.0.113.1/24
wire "$LAN" 192.168.30.1/24 enp0s8 192.168.30.12/24
wire "$DMZ" 192.168.31.2/24 enp0s9 192.168.31.1/24
inside "$LAN" ip route add default via 192.168.30.12
inside "$DMZ" ip route add default via 192.168.31.1
# Peor caso: el atacante conoce las redes internas y las enruta por el router.
inside "$WAN" ip route add 192.168.30.0/23 via 203.0.113.1
inside "$ROUTER" sysctl -qw net.ipv4.ip_forward=1
inside "$ROUTER" nft -f "$CONF"

# Servicio de prueba: responde con su nombre y la IP de origen que ve, lo que
# permite comprobar a dónde llega cada conexión y si se ha aplicado NAT.
cat > "$TMP/server.py" << 'PY'
import socketserver, sys, threading
name, ports = sys.argv[1], [int(p) for p in sys.argv[2:]]
class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        self.request.sendall(f"{name} ve a {self.client_address[0]}\n".encode())
class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
for port in ports:
    threading.Thread(target=Server(("0.0.0.0", port), Handler).serve_forever).start()
PY
cat > "$TMP/client.py" << 'PY'
import socket, sys
try:
    with socket.create_connection((sys.argv[1], int(sys.argv[2])), 1) as s:
        s.settimeout(1)
        print(s.recv(100).decode().strip())
except OSError:
    print("bloqueado")
PY
# serve <red> <nombre> <puertos...>
serve() {
    local ns="$1"
    shift
    (exec ip netns exec "$ns" python3 "$TMP/server.py" "$@") &
    disown
    for _ in $(seq 50); do
        if [ "$(inside "$ns" ss -Hltn | wc -l)" -ge "$(($# - 1))" ]; then return; fi
        sleep 0.1
    done
    echo "No arranca el servicio de prueba $1" >&2
    exit 2
}
serve "$DMZ" dmz 22 3306 8080
serve "$LAN" lan 22 445
serve "$WAN" internet 443
serve "$ROUTER" router 22

connect() { inside "$1" python3 "$TMP/client.py" "$2" "$3"; }

section "Tráfico permitido"
check_output "Internet -> router:2222 llega al SSH de la DMZ" "dmz ve a 203.0.113.10" connect "$WAN" 203.0.113.1 2222
check_output "Internet -> router:8080 llega a la web de la DMZ" "dmz ve a 203.0.113.10" connect "$WAN" 203.0.113.1 8080
check_output "LAN -> DMZ" "dmz ve a 192.168.30.1" connect "$LAN" 192.168.31.2 8080
check_output "LAN -> Internet, con la IP pública del router" "internet ve a 203.0.113.1" connect "$LAN" 203.0.113.10 443
check_output "DMZ -> Internet, con la IP pública del router" "internet ve a 203.0.113.1" connect "$DMZ" 203.0.113.10 443
check_output "LAN -> SSH del router" "router ve a 192.168.30.1" connect "$LAN" 192.168.30.12 22

section "Tráfico bloqueado"
check_output "DMZ -> LAN por SSH" bloqueado connect "$DMZ" 192.168.30.1 22
check_output "DMZ -> LAN por SMB" bloqueado connect "$DMZ" 192.168.30.1 445
check_output "DMZ -> SSH del router" bloqueado connect "$DMZ" 192.168.31.1 22
check_output "Internet -> SSH del router" bloqueado connect "$WAN" 203.0.113.1 22
check_output "Internet -> puerto sin publicar (3306)" bloqueado connect "$WAN" 203.0.113.1 3306
check_output "Internet -> IP interna de la DMZ, sin DNAT" bloqueado connect "$WAN" 192.168.31.2 3306
check_output "Internet -> IP interna de la LAN" bloqueado connect "$WAN" 192.168.30.1 445

section "safe-apply.sh: cambios sin quedarse fuera"
export TARGET="$TMP/nftables.conf"
apply() { inside "$ROUTER" "$LAB/scripts/safe-apply.sh" "$@"; }
rules() { inside "$ROUTER" nft -s list ruleset; }
# nft reescribe algunas reglas al recargarlas (une 30.0/24 y 31.0/24 en 30.0/23).
# Se recargan una vez antes de comparar para partir de la forma definitiva.
{
    echo "flush ruleset"
    rules
} > "$TMP/normalized.conf"
inside "$ROUTER" nft -f "$TMP/normalized.conf"
before="$(rules)"
printf 'flush ruleset\ntable inet t {\n chain input {\n  type filter hook input priority 0; policy drop;\n }\n}\n' > "$TMP/lockout.conf"
echo 'table inet t { chain input { ct state newaccept } }' > "$TMP/typo.conf"
same_rules() { [ "$(rules)" = "$before" ]; }

check_output "un fichero con erratas no se aplica" "No se ha cambiado nada" apply "$TMP/typo.conf" < /dev/null
check "las reglas siguen igual" same_rules
check_output "sin confirmación, deshace el cambio" "restaurado" apply "$TMP/lockout.conf" 1 < <(sleep 3)
check "las reglas vuelven a ser las de antes" same_rules
check_fails "y no se guarda nada en disco" test -e "$TARGET"
apply "$TMP/lockout.conf" 30 > /dev/null 2>&1 < <(sleep 5) &
sleep 1
check_fails "mientras espera, las reglas nuevas están puestas" same_rules
inside "$ROUTER" pkill -HUP -f "safe-apply.sh $TMP/lockout.conf" || true
wait "$!" || true
check "si se corta la sesión SSH, también lo deshace" same_rules
check_output "con confirmación, guarda las reglas" "Guardado" apply "$CONF" 5 <<< "SI"
check "el fichero guardado es el aplicado" cmp "$CONF" "$TARGET"

summary
