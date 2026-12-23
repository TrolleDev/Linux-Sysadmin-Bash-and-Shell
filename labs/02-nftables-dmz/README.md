# 02 · Router y DMZ con nftables

Un Debian con tres interfaces separa Internet, la red interna y una DMZ para los servicios publicados. Si atacan un servidor de la DMZ, el atacante **no puede saltar a la red interna**.

```mermaid
flowchart LR
    I(("Internet")) -->|"DNAT 2222, 3000, 8000, 8080, 8888"| R
    R["Router Debian<br/>nftables"] --> D["DMZ<br/>192.168.31.0/24"]
    L["LAN<br/>192.168.30.0/24"] -->|"SNAT"| R
    D -. "bloqueado y registrado" .-x L
    I -. "bloqueado" .-x L
```

| Origen ↓ / Destino → | Internet | LAN | DMZ | SSH del router |
|---|:---:|:---:|:---:|:---:|
| **Internet** | – | ❌ | Solo puertos publicados | ❌ |
| **LAN** | ✅ | – | ✅ | ✅ |
| **DMZ** | ✅ | ❌ | – | ❌ |

## Contenido

| Fichero | Función |
|---|---|
| [`config/nftables.conf`](config/nftables.conf) | Las reglas: NAT y filtrado con política de denegar por defecto |
| [`config/interfaces.example`](config/interfaces.example) | Las tres interfaces del router |
| [`config/99-router.conf`](config/99-router.conf) | Activa el reenvío de paquetes |
| [`scripts/safe-apply.sh`](scripts/safe-apply.sh) | Aplica las reglas y **las deshace si pierdes el acceso** |

## Puesta en marcha

Ajusta los nombres de las interfaces al principio de `nftables.conf` y ejecuta en el router:

```bash
sudo cp config/99-router.conf /etc/sysctl.d/ && sudo sysctl --system
sudo scripts/safe-apply.sh config/nftables.conf
sudo systemctl enable nftables
```

### Cambiar un cortafuegos a distancia sin quedarse fuera

Un error en las reglas de un router remoto te deja sin SSH para arreglarlo. `safe-apply.sh` lo evita:

```mermaid
flowchart LR
    A["Validar sintaxis"] -->|"error"| X["No cambia nada"]
    A -->|"correcta"| B["Guardar reglas<br/>y aplicar las nuevas"]
    B --> C{"¿Confirmas<br/>en 60 s?"}
    C -->|"SI"| D["Guardar en /etc/nftables.conf"]
    C -->|"no, o se corta SSH"| E["Restaurar las anteriores"]
```

## El laboratorio original

| | |
|---|---|
| ![Interfaces del router Debian](img/router-interfaces.png)<br>**Router:** interfaces LAN y DMZ | ![Netplan del servidor en la DMZ](img/netplan-dmz.png)<br>**Servidor de la DMZ:** su salida es el router |

SSH desde fuera al puerto 2222 del router, que llega al servidor de la DMZ:

![SSH a través de DNAT](img/ssh-through-dnat.png)

## Decisiones técnicas

| Decisión | Motivo |
|---|---|
| `policy drop` también en `input` | En mi primera versión, el propio router aceptaba todo desde Internet |
| `ct status dnat accept` en vez de una regla por puerto | Antes, publicar un puerto exigía tocar dos sitios y era fácil olvidar uno. Ahora se hace solo en `prerouting` |
| Solo se publica la DMZ | Al principio también publicaba una web de la LAN, lo que anulaba la separación |
| Registrar los intentos de DMZ → LAN | Es tráfico que nunca debería existir: puede delatar un servidor comprometido. El límite evita llenar el disco |
| Tabla `inet` para filtrar | La política de denegar cubre también IPv6 |

## Problemas conocidos y su solución

| Síntoma | Causa | Solución |
|---|---|---|
| nftables no carga después de un cambio | `ct state newaccept`: faltaba un espacio | Validar siempre con `nft -c -f`; `safe-apply.sh` ya lo hace |
| Docker deja de tener red | `flush ruleset` borra también las reglas de Docker | No usar este fichero en un equipo con Docker |
| La sesión SSH sigue viva, pero no se puede abrir otra | Las conexiones establecidas se mantienen aunque las reglas nuevas bloqueen | Comprobar siempre desde una sesión **nueva** antes de confirmar |

## Cómo se comprueba

`make test-dmz` crea Internet, el router, la LAN y la DMZ dentro de un solo Linux, sin máquinas virtuales, y prueba cada caso de la tabla. Incluye el peor escenario: un atacante que conoce las IP internas y las enruta por el router.

<p align="center"><img src="img/test-output.png" width="620" alt="Salida de la prueba de la DMZ"></p>

## Límites

- No publica servicios por IPv6.
- Filtra por red y puerto, pero no inspecciona el contenido. Para eso haría falta un IDS como Suricata.
