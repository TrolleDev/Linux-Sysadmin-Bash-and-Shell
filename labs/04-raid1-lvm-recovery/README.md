# 04 · RAID 1 + LVM: romper un disco y recuperarlo

Montar un RAID es la parte fácil. Este laboratorio trata la otra: detectar que un disco ha fallado, sustituirlo **con el servicio en marcha** y demostrar que no se ha perdido nada.

```mermaid
flowchart LR
    A["sdb1<br/>averiado"] -. "se retira" .-x M
    B["sdc1<br/>sano"] --> M["RAID 1<br/>mdadm"]
    N["sdd1<br/>nuevo"] -->|"se reconstruye"| M
    M --> P["LVM<br/>data-vg"] --> V["ext4<br/>siempre montado"]
```

## Contenido

| Script | Función |
|---|---|
| [`create-array.sh`](scripts/create-array.sh) | RAID 1 con LVM y ext4 sobre dos discos vacíos |
| [`check-array.sh`](scripts/check-array.sh) | Estado del RAID con códigos de salida de Nagios |
| [`replace-disk.sh`](scripts/replace-disk.sh) | Sustituye el disco averiado sin desmontar nada |

Los scripts trabajan con discos, así que son desconfiados a propósito. Se niegan a usar un disco con datos o particiones, piden escribir una palabra completa para confirmar y **no retiran nunca el último disco sano**.

## Puesta en marcha

```bash
sudo scripts/create-array.sh /dev/sdb /dev/sdc data-vg data 18G
sudo mkdir -p /srv/data && sudo mount /dev/data-vg/data /srv/data
scripts/check-array.sh
```

Cuando falle un disco:

```bash
scripts/check-array.sh                                       # DEGRADADO: faltan 1 discos
sudo scripts/replace-disk.sh /dev/md/data-vg /dev/sdb1 /dev/sdd
```

| `check-array.sh` termina con | Significado | Qué hacer |
|:---:|---|---|
| `0` | Correcto | Nada |
| `1` | Reconstruyendo | Esperar |
| `2` | Degradado | Cambiar el disco cuanto antes: ya no hay redundancia |
| `3` | No hay RAID | Revisar la configuración |

## El laboratorio original

Debian instalado directamente sobre el RAID, con `/` y swap en LVM:

<p align="center"><img src="img/installer-raid-lvm.png" width="640" alt="Particionado de Debian con RAID 1 y LVM"></p>

| 1. Los dos discos activos | 2. Uno falla y el sistema sigue |
|---|---|
| ![mdstat con UU](img/mdstat-ok.png) | ![mdadm con un disco averiado](img/degraded.png) |

Y al añadir el disco nuevo, `mdadm` empieza a reconstruir:

![mdadm añade el disco nuevo](img/add-disk.png)

Entonces apagué la máquina para cambiar el disco. `replace-disk.sh` hace la misma sustitución **sin parar el servicio**.

## Decisiones técnicas

| Decisión | Motivo |
|---|---|
| LVM encima del RAID, y no al revés | El RAID protege todos los volúmenes a la vez, y LVM permite ampliarlos después |
| Preparar el disco nuevo antes de tocar el RAID | Si es demasiado pequeño, el script falla con el RAID todavía intacto |
| Bitmap interno | Tras un corte de luz se resincroniza solo lo pendiente, no el disco entero |
| Particiones GPT en lugar de discos enteros | Queda claro para qué se usa cada disco y otras herramientas no lo ven como vacío |
| `nofail` en `/etc/fstab` | El servidor arranca aunque el RAID de datos tenga un problema |

## Problemas conocidos y su solución

| Síntoma | Causa | Solución |
|---|---|---|
| Al reiniciar, `/dev/md0` pasa a llamarse `/dev/md127` | El RAID no está en `mdadm.conf` ni en el initramfs | `create-array.sh` lo guarda en los dos y usa un nombre fijo, `/dev/md/data-vg` |
| Falla el disco de arranque y el equipo no inicia | GRUB solo estaba en uno de los dos discos | `grub-install` en **ambos**. `replace-disk.sh` lo recuerda al terminar |
| `sfdisk: /dev/loop1p1: does not contain a recognized partition table` al sustituir | `lsblk -no PKNAME` devuelve primero lo que cuelga de la partición (el RAID), no su disco | `lsblk -dno PKNAME`. Lo descubrió la prueba automática |
| El RAID llevaba semanas degradado y nadie lo sabía | Con un disco menos todo sigue funcionando igual | Monitorizar `check-array.sh` |

## Cómo se comprueba

`make test-raid` usa discos virtuales. Rompe uno, sigue escribiendo, lo sustituye y, como prueba definitiva, **arranca el RAID solo con el disco nuevo** y compara los datos byte a byte.

<p align="center"><img src="img/test-output.png" width="620" alt="Salida de la prueba de RAID"></p>

## Límites

- **Un RAID no es una copia de seguridad:** un borrado se replica al instante en los dos discos. Para eso está el [laboratorio 03](../03-duplicity-encrypted-backups).
- La prueba usa discos virtuales. No cubre el cambio físico ni el arranque con GRUB.
