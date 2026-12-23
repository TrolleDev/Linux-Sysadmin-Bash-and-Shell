# 03 · Copias cifradas con Duplicity

Copias nocturnas completas e incrementales, cifradas con GPG y enviadas por SFTP. Una copia solo sirve si se puede restaurar, así que la prueba **borra los datos y los recupera**.

```mermaid
flowchart LR
    S["Servidor<br/>solo clave pública"] -->|"SFTP, cifrado con GPG"| B[("Destino<br/>no puede leer nada")]
    B -->|"restaurar"| A["Equipo de administración<br/>clave privada"]
```

La idea central es **separar las claves**. El servidor puede crear copias, pero no leerlas. Quien lo ataque no accede a los datos antiguos, y quien robe el disco de copias solo encuentra ficheros cifrados.

## Contenido

| Fichero | Función |
|---|---|
| [`scripts/backup.sh`](scripts/backup.sh) | Copia completa semanal, incremental a diario y borrado de las caducadas |
| [`scripts/restore.sh`](scripts/restore.sh) | Recupera un fichero o carpeta, de hoy o de hace días, sin pisar nada |
| [`config/encrypted-backup.timer`](config/encrypted-backup.timer) | Programación nocturna con systemd |
| [`config/sshd-backup.conf`](config/sshd-backup.conf) | Usuario del destino limitado a transferir ficheros |
| [`config/backup.env.example`](config/backup.env.example) | Origen, destino, clave y caducidad |

## Puesta en marcha

**1. En el equipo de administración**, crea las claves y exporta la pública:

```bash
gpg --quick-generate-key "Copias <copias@example.com>" default default never
gpg --armor --export copias@example.com > copias.pub
gpg --armor --export-secret-keys copias@example.com > copias.key   # guárdala fuera de línea
```

> [!IMPORTANT]
> Sin la clave privada y su contraseña, las copias no se pueden recuperar. Guarda un duplicado fuera de estos equipos.

**2. En el servidor**, importa solo la clave pública y crea una clave SSH para la copia:

```bash
sudo apt install duplicity python3-paramiko
sudo -H gpg --import copias.pub
sudo -H ssh-keygen -t ed25519 -N ""
sudo cat /root/.ssh/id_ed25519.pub      # la necesitas en el paso 3
```

**3. En el destino**, crea un usuario que solo pueda transferir ficheros:

```bash
sudo adduser --disabled-password --gecos "" duplicity
sudo install -d -m 700 -o duplicity -g duplicity /home/duplicity/.ssh
echo "PEGA_AQUI_LA_CLAVE_SSH" | sudo tee -a /home/duplicity/.ssh/authorized_keys
sudo cp config/sshd-backup.conf /etc/ssh/sshd_config.d/50-backup.conf
sudo sshd -t && sudo systemctl reload ssh
```

**4. En el servidor**, instala y programa la copia:

```bash
sudo -H sftp duplicity@192.168.30.20 <<< ls      # acepta la huella del destino
sudo install -m 600 config/backup.env.example /etc/encrypted-backup.env
sudo nano /etc/encrypted-backup.env
sudo install -m 755 scripts/backup.sh /usr/local/sbin/
sudo cp config/encrypted-backup.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now encrypted-backup.timer
sudo systemctl start encrypted-backup && journalctl -u encrypted-backup -n 30
```

**Restaurar**, desde el equipo de administración. Necesita el mismo fichero de configuración y una clave SSH autorizada en el destino:

```bash
scripts/restore.sh nginx/access.log /tmp/access.log              # última copia
scripts/restore.sh nginx/access.log /tmp/access-ayer.log 1D      # como estaba ayer
```

## El laboratorio original

Copia de 809 MB de `/var/log`. La completa ocupó 16 MB, y la incremental, con 7 ficheros cambiados, tardó 0,19 segundos:

| | |
|---|---|
| ![Copia completa cifrada en el destino](img/remote-files.png)<br>**Copia completa** en el servidor remoto | ![Copia incremental](img/incremental-run.png)<br>**Incremental:** solo lo que ha cambiado |

![Cadena de copias incrementales en el destino](img/incrementals.png)

## Decisiones técnicas

| Decisión | Motivo |
|---|---|
| Clave privada fuera del servidor | En mi primera versión estaba en el mismo equipo que se copiaba: quien entrara podía leer todo el historial |
| Un solo script con `--full-if-older-than` | Antes, dos tareas de cron separadas hacían completa e incremental el mismo día |
| systemd en vez de cron | Si el equipo estaba apagado a las 3:00, hace la copia al arrancar, y todo queda en `journalctl` |
| `internal-sftp` forzado | La clave SSH del servidor no da una consola en el destino |
| `restore.sh` exige una ruta nueva | En una emergencia es fácil sobrescribir la única versión buena |

## Problemas conocidos y su solución

| Síntoma | Causa | Solución |
|---|---|---|
| No se puede entrar con el usuario `backup` | Debian y Ubuntu ya lo traen, sin contraseña ni consola | Crear uno propio, `duplicity` |
| `--file-to-restore was changed in 2.0.0` ([captura](img/restore-option-error.png)) | Duplicity 2 cambió el nombre de la opción | `--path-to-restore` |
| Las copias antiguas no se borran nunca | `remove-older-than` solo las enseña | Añadir `--force` |
| La tarea nocturna se queda pidiendo una contraseña | Duplicity 2.1 la pide en `remove-older-than` aunque no la use | `PASSPHRASE` vacía en `backup.sh` |
| `No secret key` tras perder `/root/.cache/duplicity` | Duplicity necesita descifrar su índice, y el servidor no tiene la clave privada | Cambiar `TARGET` a una carpeta nueva: empieza con una copia completa y las antiguas siguen siendo restaurables |

## Cómo se comprueba

`make test-backups` usa un servidor SFTP real y claves separadas. Hace dos copias, borra los datos, los recupera y se pone en el lugar de un intruso.

<p align="center"><img src="img/test-output.png" width="620" alt="Salida de la prueba de copias"></p>

## Límites

- El servidor puede **borrar** sus copias, aunque no leerlas. Contra ransomware, el destino necesita además instantáneas o almacenamiento inmutable.
- La prueba automática ejecuta `backup.sh` directamente. El servicio y el temporizador de systemd se comprobaron aparte, siguiendo esta guía en un Ubuntu 24.04 limpio.
