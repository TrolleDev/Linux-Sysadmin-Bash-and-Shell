<div align="center">

# 🐧 Linux SysAdmin Infrastructure in Bash and Shell

**Cuatro laboratorios de infraestructura Linux, automatizados en Bash y probados contra servicios reales**

Prácticas del ciclo de ASIR que monté y documenté en máquinas virtuales

[![CI](https://github.com/TrolleDev/Linux-Sysadmin-Bash/actions/workflows/ci.yml/badge.svg)](https://github.com/TrolleDev/Linux-Sysadmin-Bash/actions/workflows/ci.yml)
![Bash](https://img.shields.io/badge/Bash-5-4EAA25?logo=gnubash&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04-E95420?logo=ubuntu&logoColor=white)
![Debian](https://img.shields.io/badge/Debian-router-A81D33?logo=debian&logoColor=white)
[![Licencia MIT](https://img.shields.io/badge/licencia-MIT-blue)](LICENSE)

[English version](README.en.md)

<img src="assets/architecture.png" alt="Internet, router nftables, LAN con Samba AD, copias cifradas y RAID 1, y DMZ con los servicios publicados">

</div>

## ¿Qué problema resuelve?

Una pequeña empresa necesita cuatro cosas de sus sistemas: que cada persona entre con su cuenta, que un ataque desde Internet no llegue a la red interna, que los datos se puedan recuperar y que un disco roto no pare el trabajo. Cada laboratorio resuelve una con software libre.

| | Laboratorio | Qué demuestra | Tecnologías | Pruebas |
|:---:|---|---|---|:---:|
| **01** | [**Active Directory con Samba**](labs/01-samba-active-directory) | Dominio para Windows y Linux, altas masivas, GPO y NAS con permisos por grupo | Samba, Kerberos, LDAP, DNS, winbind | 22 |
| **02** | [**DMZ con nftables**](labs/02-nftables-dmz) | Router con tres redes, y cambios de cortafuegos que se deshacen solos si pierdes el acceso | nftables, SNAT, DNAT | 22 |
| **03** | [**Copias cifradas**](labs/03-duplicity-encrypted-backups) | El servidor crea copias que él mismo no puede leer, y se restauran tras un desastre | Duplicity, GPG, SFTP, systemd | 19 |
| **04** | [**RAID 1 + LVM**](labs/04-raid1-lvm-recovery) | Avería de un disco y sustitución en caliente sin perder datos | mdadm, LVM, ext4 | 19 |

## Se prueba de verdad

Las pruebas no revisan el texto de los ficheros: **levantan los servicios y los usan**. Esta crea un controlador de dominio, une un segundo equipo e intenta entrar en el NAS con y sin permiso:

<p align="center"><img src="assets/demo-domain.gif" width="760" alt="Prueba completa del dominio: servidor, cliente, inicio de sesión y permisos"></p>

También está comprobado que detectan errores: fallan con los permisos abiertos, con el cortafuegos sin su política de bloqueo, con las copias sin cifrar o si el disco nuevo no llega a entrar en el RAID.

```bash
git clone https://github.com/TrolleDev/Linux-Sysadmin-Bash.git
cd Linux-Sysadmin-Bash
make                # lista de órdenes
make test-samba     # necesita Docker
make test-dmz       # necesita root
make test-backups   # necesita duplicity, python3-paramiko y openssh-server
make test-raid      # necesita root, mdadm, lvm2 y un kernel con RAID 1
```

Las pruebas trabajan con contenedores, espacios de red y discos virtuales temporales. No cambian la configuración de tu equipo. GitHub Actions ejecuta los cuatro laboratorios en cada cambio.

## De práctica a algo mantenible

Empecé estos laboratorios a mano, en VirtualBox, durante el ciclo de Administración de Sistemas Informáticos en Red (ASIR). Después los revisé con otra pregunta: *¿lo pondría en una empresa?*

| | Primera versión | Ahora |
|---|---|---|
| **Copias** | La clave para descifrar estaba en el servidor copiado | El servidor solo tiene la clave pública |
| **Cortafuegos** | El router aceptaba cualquier conexión de Internet | Todo bloqueado salvo lo necesario |
| **DMZ** | También se publicaba una web de la red interna | Solo se publican servidores de la DMZ |
| **Dominio** | Nivel de Windows 2008 R2, sin saberlo | Nivel 2016, y una prueba que lo vigila |
| **RAID** | Había que apagar la máquina para cambiar el disco | Se sustituye con el servicio en marcha |

Cada guía explica sus **decisiones técnicas**, los **problemas conocidos** y sus **límites**, es decir, lo que faltaría para producción.

## Cómo están hechos los scripts

- **Fallan pronto:** `set -euo pipefail` y comprobaciones antes de cambiar nada.
- **Son prudentes:** no pisan ficheros, no usan discos con datos y no repiten un dominio que ya existe.
- **No guardan secretos:** la configuración real va en ficheros `.env` que Git ignora.
- **Pasan ShellCheck y shfmt** en cada cambio.

## Estructura

```text
├── labs/
│   ├── 01-samba-active-directory/
│   ├── 02-nftables-dmz/
│   ├── 03-duplicity-encrypted-backups/
│   └── 04-raid1-lvm-recovery/
├── tests/          funciones comunes de las pruebas
└── Makefile        make lint, make test
```

Cada laboratorio tiene su guía (`README.md`), los scripts, la configuración de ejemplo, una prueba de extremo a extremo y las capturas.

## Sobre este proyecto

Realicé estos laboratorios durante mi formación en **ASIR** y en un **Curso de Ciberseguridad Ofensiva y Defensiva**, con ayuda de documentación oficial y vídeos de YouTube. Las capturas son de mis propias máquinas virtuales.

## Autor

**Lucas Trolle Valle** — SysAdmin · Cloud & DevOps · Ciberseguridad · [@TrolleDev](https://github.com/TrolleDev)

Otro proyecto: [TFG-Servidor-MCP](https://github.com/TrolleDev/TFG-Servidor-MCP)

Licencia [MIT](LICENSE).
