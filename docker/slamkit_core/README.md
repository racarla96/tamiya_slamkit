# slamkit_core (contenedor)

Imagen Ubuntu 20.04 con el núcleo licenciado de SLAMKit (`slamwared`,
`slamware_agent`, `slamware_update_server`). Para el modo heredado
`ODOM_BRIDGE=ros1` incluye además ROS 1 Noetic + `slamware_ros_bridge`
ROS 1 + ROS 2 Foxy + `ros1_bridge`.

## Build

Con `docker compose build` desde la raíz del repo (contexto = raíz;
`Dockerfile.dockerignore` deja pasar solo el `.deb`, el tarball del bridge
y `entrypoint.sh`). Los paquetes se eligen con `.env` (ver
`.env.example`): por defecto los x86_64 de `docs/slamkit/`; en la Pi,
`PKG_DIR=docs/slamkit-arm64` y los nombres aarch64.

## Arranque (`entrypoint.sh`)

1. **Middleware de odometría** (`ODOM_BRIDGE`):
   - `host` (por defecto): espera a que el nodo ROS 2 del host
     `slamware_ros2_bridge` abra `127.0.0.1:9310`. `slamwared` se cae
     (segfault tras "connect to sdp failed") si arranca sin él.
   - `ros1`: roscore + `slamware_ros_bridge` ROS 1 dentro del contenedor
     (+ `ros1_bridge` Foxy si `ROS1_BRIDGE=1`). No sirve con un host Jazzy:
     el `ros1_bridge` de Foxy hace segfault al descubrir participantes DDS
     de Jazzy.
2. **Config**: copia `config/slamware_customized.json` (montado en
   `/opt/tamiya/`) a `/etc/customized/customized.user.conf`; `check_hw.sh`
   lo pasa a `/etc/customized.conf`. Es exactamente lo que hace
   `cube_config_ops.sh set` cuando RoboStudio sube un `cube_cfg_dat`, así que
   ese paso manual ya no hace falta.
3. `update_server` (`:80`). El `.deb` instala el binario como
   `slamware_update_server.new` y `pre_update_server.sh` lo renombra.
4. `slamwared` (`:1445`, log a stdout con `-co`; `SLAMWARED_CONSOLE_LOG=0`
   lo quita) y `slamware_agent`.

Si cualquiera de los procesos termina, el entrypoint dice cuál y sale;
docker lo reinicia (`restart: unless-stopped`). Si el bridge del host se
para, `slamwared` no se cae: reintenta y se reconecta cuando vuelve.

## Lo que se verificó con el hardware (PC x86_64)

- La tarjeta de licencia responde por el canal `slamware-core`
  (`slamware_cp0_console -c slamware-core status`: hw 0.2, licencia
  `map_size-4`) con `privileged` + `/dev/bus/usb` montado.
- `slamwared` identifica el C1 como `A4M1`, firmware 101, a 460800 baudios.
  El primer "ramp up" del motor falla siempre una vez y al segundo intento
  arranca (unos 6 s); es normal.
- `/etc/sdp_ref.json` va cifrado; el aviso "Failed to parse config file" es
  normal.
- `check_hw.sh` avisa "No token in cp0" y "unknown base hw version": no
  impiden arrancar.

## Puertos (red host)

- `1445/tcp`: API de `slamwared` (`slamware_ros_sdk`, RoboStudio).
- `80/tcp`: `slamware_update_server` (RoboStudio, firmware).
- `9310/tcp`: lo abre el **host** (`slamware_ros2_bridge`), no el contenedor.
