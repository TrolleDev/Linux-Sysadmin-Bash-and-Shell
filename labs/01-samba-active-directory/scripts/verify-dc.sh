#!/usr/bin/env bash
# Comprueba que el controlador de dominio da todos sus servicios.
# Termina con error si algo falla, así que sirve también para monitorización.
#
# Uso: sudo ./verify-dc.sh domain.env
set -euo pipefail

# shellcheck source=/dev/null
source "${1:?Uso: $0 domain.env}"
DOMAIN="${REALM,,}"
FQDN="$DC_HOST.$DOMAIN"
failures=0

# expect <descripción> <texto esperado> <orden...>
expect() {
    local desc="$1" expected="$2" out
    shift 2
    out="$("$@" 2>&1)" || true
    if grep -qiF -- "$expected" <<< "$out"; then
        echo "  OK     $desc"
    else
        echo "  FALLO  $desc"
        head -4 <<< "$out"
        failures=$((failures + 1))
    fi
}

expect "DNS       el servidor resuelve su nombre" "$DC_IP" host -t A "$FQDN" "$DC_IP"
expect "DNS       SRV de Kerberos, puerto 88" " 88 $FQDN" host -t SRV "_kerberos._udp.$DOMAIN" "$DC_IP"
expect "DNS       SRV de LDAP, puerto 389" " 389 $FQDN" host -t SRV "_ldap._tcp.$DOMAIN" "$DC_IP"
expect "SMB       recurso sysvol (plantillas GPO)" "sysvol" smbclient -N -L "$FQDN"
expect "SMB       recurso netlogon" "netlogon" smbclient -N -L "$FQDN"
expect "Dominio   nivel funcional 2016" "Domain function level: (Windows) 2016" samba-tool domain level show
expect "Dominio   base de datos sin errores" "(0 errors)" samba-tool dbcheck --cross-ncs
expect "Servicio  arranca con el sistema" "enabled" systemctl is-enabled samba-ad-dc

if [ "$failures" -gt 0 ]; then
    echo "Comprobaciones con fallo: $failures"
    exit 1
fi
echo "Dominio $REALM operativo"
