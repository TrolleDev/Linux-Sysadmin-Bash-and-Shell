# 01 · Active Directory con Samba

Un Ubuntu Server hace de controlador de dominio para equipos Windows y Linux: una sola cuenta por persona, políticas de grupo y una carpeta compartida con permisos por grupo. Sin licencias de Windows Server.

<p align="center"><img src="img/windows-login.png" width="640" alt="Windows 11 iniciando sesión en el dominio servido por Samba"></p>

```mermaid
flowchart LR
    W["Windows 11"] -->|"Kerberos · LDAP · GPO"| DC
    L["Ubuntu + winbind"] -->|"Kerberos · LDAP"| DC
    subgraph DC["dc.trolle.lan · 192.168.30.1"]
        S["Samba AD DC<br/>DNS interno"] --- N["NAS<br/>/srv/nas"]
        C["chrony<br/>hora firmada"]
    end
    DC -->|"consultas externas"| F["DNS 1.1.1.1"]
```

## Qué hace cada script

| Script | Se ejecuta en | Función |
|---|---|---|
| [`provision-dc.sh`](scripts/provision-dc.sh) | Servidor | Convierte un Ubuntu limpio en controlador de dominio |
| [`verify-dc.sh`](scripts/verify-dc.sh) | Servidor | Comprueba DNS, SMB, nivel funcional y base de datos. Sirve para monitorizar |
| [`create-users.sh`](scripts/create-users.sh) | Servidor | Alta masiva desde un CSV, repetible sin duplicar |
| [`set-share-acl.sh`](scripts/set-share-acl.sh) | Servidor | Permisos NTFS de la carpeta, sin abrir Windows |
| [`join-linux-client.sh`](scripts/join-linux-client.sh) | Cliente | Une un Ubuntu al dominio con winbind |

## Puesta en marcha

**1. Servidor.** Necesita Ubuntu Server 24.04 con IP fija en la red interna.

```bash
cp config/domain.env.example domain.env && nano domain.env
sudo scripts/provision-dc.sh domain.env     # pide la contraseña de Administrator
sudo scripts/verify-dc.sh domain.env
```

**2. Usuarios y carpeta compartida.**

```bash
sudo scripts/create-users.sh config/users.csv
cat config/share-nas.conf | sudo tee -a /etc/samba/smb.conf
sudo smbcontrol all reload-config
sudo scripts/set-share-acl.sh /srv/nas trollers
```

**3. Cliente Linux.** Su DNS tiene que ser el controlador de dominio.

```bash
sudo scripts/join-linux-client.sh domain.env
getent passwd bob
```

**4. Cliente Windows**, en PowerShell como administrador:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.30.1
Add-Computer -DomainName trolle.lan -Credential TROLLE\administrator -Restart
```

**5. Unidad de red para todos**, desde las herramientas RSAT: *Administración de directivas de grupo → Configuración de usuario → Preferencias → Configuración de Windows → Asignaciones de unidades*.

## Resultado en Windows y Linux

| | |
|---|---|
| ![Usuarios y equipos de Active Directory](img/aduc.png)<br>**RSAT administra Samba** como si fuera un Windows Server | ![Carpetas compartidas vistas desde Windows](img/nas-windows.png)<br>**El NAS**, junto a `sysvol` y `netlogon` |
| ![Permisos de la carpeta para Domain Admins](img/nas-acl.png)<br>**Permisos NTFS** guardados por Samba | ![GPO que asigna la unidad N](img/gpo-drive.png)<br>**GPO** que conecta la unidad `N:` al iniciar sesión |

En Linux, la carpeta personal se crea sola en el primer inicio de sesión:

![bob inicia sesión y se crea /home/TROLLE/bob](img/pam-login.png)

## Decisiones técnicas

| Decisión | Motivo |
|---|---|
| Dominio `trolle.lan` y no `trolle.local` | `.local` lo usa mDNS y provoca fallos de resolución. Las primeras capturas aún muestran `trolle.local` |
| Nivel funcional 2016 indicado a mano | Por defecto, Samba 4.19 crea el dominio en el nivel de Windows 2008 R2 ([captura](img/functional-level.png)) |
| La contraseña se pide por teclado | No queda en el historial, en el script ni en la lista de procesos |
| Contraseñas iniciales aleatorias | Cada usuario debe cambiar la suya al entrar |
| ACL de Windows en vez de `valid users` | Los permisos se gestionan desde Windows o desde Linux, y son los mismos |
| `idmap rid` en los clientes | Cada usuario tiene el mismo UID en todos los equipos Linux |

## Problemas conocidos y su solución

| Síntoma | Causa | Solución |
|---|---|---|
| `NT_STATUS_INVALID_SID` justo después de crear el dominio, y a los dos minutos desaparece | Samba arrancó antes como servidor normal y guardó en caché que algunos SID no existían | `net cache flush` antes de aprovisionar. Ya está en el script |
| El DNS de Samba no arranca | `systemd-resolved` ocupa el puerto 53 | Desactivarlo y escribir un `resolv.conf` fijo |
| Kerberos rechaza a un cliente | Diferencia de hora de más de 5 minutos | chrony con `ntpsigndsocket`, para que Windows acepte la hora |
| `samba-tool domain level show` dice 2008 R2 | Es el valor por defecto | `--function-level=2016` y `ad dc functional level = 2016` |

## Cómo se comprueba

`make test-samba` levanta dos Ubuntu con systemd, ejecuta los scripts tal cual y usa el dominio desde el segundo equipo: inicio de sesión, contraseña incorrecta, y quién puede entrar en el NAS.

<p align="center"><img src="img/test-output.png" width="620" alt="Salida de la prueba del dominio"></p>

## Límites

- **Un solo controlador:** si cae, nadie inicia sesión. En producción harían falta al menos dos.
- **NAS en el propio controlador:** cómodo en un laboratorio. En producción, Samba recomienda un servidor de ficheros aparte.
- **Windows y GPO** los probé a mano en VirtualBox; la prueba automática cubre el servidor y el cliente Linux.
