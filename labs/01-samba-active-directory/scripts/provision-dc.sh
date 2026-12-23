#!/usr/bin/env bash
# Convierte un Ubuntu Server 24.04 recién instalado en controlador de dominio
# Active Directory con Samba. Se niega a continuar si ya hay un dominio.
#
# Uso: sudo ./provision-dc.sh domain.env
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Ejecuta con sudo" >&2
    exit 1
fi
# shellcheck source=/dev/null
source "${1:?Uso: $0 domain.env}"
: "${DC_HOST:?}" "${DC_IP:?}" "${DC_IFACE:?}" "${REALM:?}" "${NETBIOS:?}" "${LAN:?}" "${DNS_FORWARDER:?}"
DOMAIN="${REALM,,}"

if [ -e /var/lib/samba/private/sam.ldb ] && samba-tool domain info 127.0.0.1 > /dev/null 2>&1; then
    echo "Este equipo ya es un controlador de dominio. No continúo." >&2
    exit 1
fi
if ! ip -4 addr show dev "$DC_IFACE" | grep -qF "inet $DC_IP/"; then
    echo "La interfaz $DC_IFACE no tiene la IP $DC_IP" >&2
    exit 1
fi

echo "== Paquetes"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# python3-setproctitle hace que samba-tool oculte las contraseñas en "ps".
apt-get install -y -qq acl attr samba samba-ad-dc samba-ad-provision samba-dsdb-modules \
    samba-vfs-modules smbclient winbind krb5-user bind9-dnsutils chrony python3-setproctitle

echo "== Nombre del equipo"
hostnamectl set-hostname "$DC_HOST"
sed -i '/^127\.0\.1\.1/d' /etc/hosts
if ! grep -qF " $DC_HOST.$DOMAIN " /etc/hosts; then
    echo "$DC_IP $DC_HOST.$DOMAIN $DC_HOST" >> /etc/hosts
fi

echo "== Dominio $REALM"
systemctl disable --now smbd nmbd winbind
# Al instalarse, Samba arranca como servidor normal y guarda en caché que algunos
# SID no existen. Sin esto, las sesiones SMB fallan con NT_STATUS_INVALID_SID
# hasta que la caché caduca, unos dos minutos después.
net cache flush
if [ -e /etc/samba/smb.conf ]; then
    mv /etc/samba/smb.conf "/etc/samba/smb.conf.orig.$(date +%s)"
fi
# Sin --adminpass, Samba pone una contraseña aleatoria. La definitiva se pide al
# final por teclado, para que no aparezca en el historial ni en la lista de procesos.
# Sin --function-level, el dominio se quedaría en el nivel de Windows 2008 R2.
samba-tool domain provision \
    --realm="$REALM" --domain="$NETBIOS" --host-name="$DC_HOST" --host-ip="$DC_IP" \
    --server-role=dc --dns-backend=SAMBA_INTERNAL --use-rfc2307 \
    --function-level=2016 --option="ad dc functional level = 2016" \
    --option="dns forwarder = $DNS_FORWARDER" \
    --option="interfaces = lo $DC_IFACE" --option="bind interfaces only = yes" \
    > /dev/null
cp /var/lib/samba/private/krb5.conf /etc/krb5.conf

echo "== DNS: a partir de aquí responde Samba"
systemctl disable --now systemd-resolved
rm -f /etc/resolv.conf
printf 'nameserver %s\nsearch %s\n' "$DC_IP" "$DOMAIN" > /etc/resolv.conf

echo "== Hora: Kerberos rechaza diferencias de más de 5 minutos"
install -d -o root -g _chrony -m 750 /var/lib/samba/ntp_signd
cat > /etc/chrony/conf.d/samba-ad.conf << CHRONY
allow $LAN
ntpsigndsocket /var/lib/samba/ntp_signd
CHRONY
systemctl restart chrony

systemctl unmask samba-ad-dc
systemctl enable --now samba-ad-dc

echo "== Contraseña de Administrator"
if ! samba-tool user setpassword administrator; then
    echo "No se ha cambiado. Repite: sudo samba-tool user setpassword administrator" >&2
    exit 1
fi
echo "Listo. Comprueba el dominio con: sudo ./verify-dc.sh $1"
