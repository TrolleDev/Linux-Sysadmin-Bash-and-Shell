# Ubuntu Server 24.04 con systemd para probar los scripts como en un servidor.
# Los paquetes vienen instalados y se quitan los repositorios: así la prueba
# tarda menos y no depende de la red.
FROM ubuntu:24.04
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        systemd systemd-sysv systemd-resolved dbus iproute2 openssl ca-certificates \
        acl attr samba samba-ad-dc samba-ad-provision samba-dsdb-modules samba-vfs-modules \
        smbclient winbind libnss-winbind libpam-winbind krb5-user bind9-dnsutils chrony \
        python3-setproctitle \
    && rm -rf /var/lib/apt/lists/* /etc/apt/sources.list.d/*
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
