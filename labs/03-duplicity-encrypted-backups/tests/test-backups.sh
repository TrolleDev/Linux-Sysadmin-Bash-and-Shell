#!/usr/bin/env bash
# Simula tres equipos con carpetas distintas y un servidor SFTP real:
#   servidor  hace las copias y solo tiene la clave GPG pública
#   destino   sshd temporal en 127.0.0.1 que guarda los ficheros cifrados
#   admin     restaura, y es el único con la clave GPG privada
#
# Uso: ./test-backups.sh
set -euo pipefail

LAB="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../../../tests/lib.sh
source "$LAB/../../tests/lib.sh"
TMP="$(mktemp -d)"
# Un puerto libre, para no chocar con otro servicio del equipo.
PORT="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
SERVER="$TMP/server" ADMIN="$TMP/admin" STORE="$TMP/store" DATA="$TMP/server/data"

cleanup() {
    if [ -f "$TMP/sshd.pid" ]; then kill "$(cat "$TMP/sshd.pid")" 2> /dev/null || true; fi
    for home in "$SERVER" "$ADMIN"; do GNUPGHOME="$home/keyring" gpgconf --kill all 2> /dev/null || true; done
    rm -rf "$TMP"
}
trap cleanup EXIT
mkdir -p "$DATA/sub" "$STORE" "$SERVER/.ssh" "$ADMIN/.ssh"
# No se llaman .gnupg a propósito: con la carpeta por defecto, GPG usaría el
# agente que ya tenga abierto el usuario, que no conoce estas claves.
mkdir -m 700 "$SERVER/keyring" "$ADMIN/keyring"

# Servidor SFTP con una clave SSH para cada equipo.
ssh-keygen -q -t ed25519 -N '' -f "$TMP/hostkey"
for home in "$SERVER" "$ADMIN"; do
    ssh-keygen -q -t ed25519 -N '' -f "$home/.ssh/id_ed25519"
    cat "$home/.ssh/id_ed25519.pub" >> "$TMP/authorized_keys"
    echo "[127.0.0.1]:$PORT $(cut -d' ' -f1,2 "$TMP/hostkey.pub")" > "$home/.ssh/known_hosts"
done
cat > "$TMP/sshd_config" << CONF
Port $PORT
ListenAddress 127.0.0.1
HostKey $TMP/hostkey
PidFile $TMP/sshd.pid
AuthorizedKeysFile $TMP/authorized_keys
PasswordAuthentication no
KbdInteractiveAuthentication no
StrictModes no
ForceCommand internal-sftp
Subsystem sftp internal-sftp
CONF
if [ "$(id -u)" -eq 0 ]; then mkdir -p /run/sshd; fi
"$(command -v sshd)" -f "$TMP/sshd_config" -E "$TMP/sshd.log"

# La pareja de claves se crea en admin; al servidor solo va la pública.
export PASSPHRASE="solo-para-esta-prueba"
GNUPGHOME="$ADMIN/keyring" gpg --batch --quiet --pinentry-mode loopback --passphrase "$PASSPHRASE" \
    --quick-generate-key "Copias <copias@example.com>" default default never 2> /dev/null
key="$(GNUPGHOME="$ADMIN/keyring" gpg --list-keys --with-colons 2> /dev/null | awk -F: '/^fpr/ {print $10; exit}')"
GNUPGHOME="$ADMIN/keyring" gpg --armor --export "$key" | GNUPGHOME="$SERVER/keyring" gpg --quiet --import 2> /dev/null

cat > "$TMP/backup.env" << ENV
SOURCE=$DATA
TARGET=sftp://$(id -un)@127.0.0.1:$PORT/$STORE
GPG_KEY=$key
FULL_EVERY=7D
KEEP=1M
ENV
backup() { env -u PASSPHRASE HOME="$SERVER" GNUPGHOME="$SERVER/keyring" "$LAB/scripts/backup.sh" "$TMP/backup.env" < /dev/null; }
restore() { HOME="$ADMIN" GNUPGHOME="$ADMIN/keyring" "$LAB/scripts/restore.sh" "$1" "$2" "${3:-now}" "$TMP/backup.env" < /dev/null; }

echo "DATO-SECRETO versión 1" > "$DATA/informe.txt"
head -c 1M /dev/urandom > "$DATA/sub/datos.bin"
checksum="$(sha256sum < "$DATA/sub/datos.bin")"

section "Servidor: copias solo con la clave pública"
check_fails "no tiene ninguna clave privada" sh -c "GNUPGHOME=$SERVER/keyring gpg --list-secret-keys 2> /dev/null | grep ."
check "primera copia" backup
first="$(date +%s)"
sleep 1
echo "DATO-SECRETO versión 2" > "$DATA/informe.txt"
check "segunda copia" backup
check "la primera es completa" sh -c "ls $STORE/duplicity-full.*.difftar.gpg"
check "la segunda es incremental" sh -c "ls $STORE/duplicity-inc.*.difftar.gpg"

section "Destino: no puede leer nada"
check_output "ha recibido las copias" "duplicity-full" ls "$STORE"
check_fails "no hay ningún fichero sin cifrar" sh -c "find $STORE -type f ! -name '*.gpg' | grep ."
check_fails "el dato secreto no aparece" grep -rqa "DATO-SECRETO" "$STORE"

section "Desastre: el servidor pierde sus datos"
rm -rf "$DATA"
check "admin restaura el informe" restore informe.txt "$TMP/ultima"
check_output "es la última versión" "versión 2" cat "$TMP/ultima"
check "admin restaura la versión anterior" restore informe.txt "$TMP/anterior" "$first"
check_output "es la primera versión" "versión 1" cat "$TMP/anterior"
check "admin restaura una carpeta" restore sub "$TMP/carpeta"
check_output "idéntica byte a byte" "$checksum" sh -c "sha256sum < $TMP/carpeta/datos.bin"
check_output "no pisa un fichero que ya existe" "ya existe" restore informe.txt "$TMP/ultima"
check_fails "con una errata en la ruta, falla" restore informe.tx "$TMP/reintento"
check "y se puede reintentar en el mismo destino" restore informe.txt "$TMP/reintento"

section "Un intruso en el servidor"
check_fails "no puede descifrar las copias" sh -c \
    "GNUPGHOME=$SERVER/keyring gpg --batch --pinentry-mode loopback --passphrase x -d $STORE/duplicity-full.*.vol1.difftar.gpg"
check_output "no consigue consola en el destino" "sftp connections only" timeout 5 ssh -F none -p "$PORT" -i "$SERVER/.ssh/id_ed25519" \
    -o UserKnownHostsFile="$SERVER/.ssh/known_hosts" -o BatchMode=yes 127.0.0.1 id

summary
