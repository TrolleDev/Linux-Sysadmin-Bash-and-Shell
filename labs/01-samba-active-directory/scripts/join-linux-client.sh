#!/usr/bin/env bash
# Une un Ubuntu 24.04 al dominio con winbind. Después, los usuarios del dominio
# inician sesión en él con su contraseña de siempre y su carpeta personal se
# crea sola la primera vez.
#
# Uso: sudo ./join-linux-client.sh domain.env
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Ejecuta con sudo" >&2
    exit 1
fi
# shellcheck source=/dev/null
source "${1:?Uso: $0 domain.env}"
DOMAIN="${REALM,,}"

echo "== Paquetes"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq samba winbind libnss-winbind libpam-winbind krb5-user bind9-dnsutils

if ! host -t SRV "_ldap._tcp.$DOMAIN" > /dev/null; then
    echo "No encuentro el dominio $DOMAIN. Este equipo debe usar $DC_IP como DNS." >&2
    exit 1
fi

echo "== Configuración"
cat > /etc/krb5.conf << KRB5
[libdefaults]
    default_realm = $REALM
    dns_lookup_kdc = true
    dns_lookup_realm = false
KRB5
if [ -e /etc/samba/smb.conf ]; then
    mv /etc/samba/smb.conf "/etc/samba/smb.conf.orig.$(date +%s)"
fi
# El backend "rid" calcula el mismo UID para cada usuario en todos los clientes.
cat > /etc/samba/smb.conf << SMB
[global]
    workgroup = $NETBIOS
    realm = $REALM
    security = ads
    kerberos method = secrets and keytab
    idmap config * : backend = tdb
    idmap config * : range = 3000-7999
    idmap config $NETBIOS : backend = rid
    idmap config $NETBIOS : range = 10000-999999
    winbind use default domain = yes
    template shell = /bin/bash
    template homedir = /home/%U
SMB
for db in passwd group; do
    if ! grep -q "^$db:.*winbind" /etc/nsswitch.conf; then
        sed -i "/^$db:/ s/\$/ winbind/" /etc/nsswitch.conf
    fi
done
pam-auth-update --enable winbind mkhomedir

echo "== Unión al dominio (pide la contraseña de Administrator)"
net ads join -U administrator
systemctl enable winbind
systemctl restart winbind
echo "Listo. Prueba con: getent passwd <usuario del dominio>"
