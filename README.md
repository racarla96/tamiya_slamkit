# tamiya_slamkit

Integración de la solución de mapeo y localización **SLAMKit** de SLAMTEC
(RPLIDAR C1 + tarjeta de licencia + software licenciado `slamware`) en un
chasis Tamiya, con destino de ejecución una **Raspberry Pi 5 (Ubuntu 24.04
aarch64, ROS 2 Jazzy)**.

## Arquitectura

El núcleo SLAM de SLAMKit (`slamwared`) es software cerrado de SLAMTEC,
soportado oficialmente solo en Ubuntu 18.04/20.04: por eso corre en un
contenedor Docker Ubuntu 20.04 (`slamkit_core`, red `host`).

`slamwared` no lee ROS directamente. Recibe la odometría de un "base"
virtual por TCP (`127.0.0.1:9310`, servicio `ctrlbus`) que expone el
middleware `slamware_ros_bridge` de SLAMTEC. El oficial es ROS 1, pero su
código fuente viene en el tarball y aísla ROS en una sola clase, así que
lo hemos portado a **ROS 2 Jazzy nativo** (`slamware_ros2_bridge`). La
salida (mapa, pose, scan) la da el SDK ROS 2 oficial `slamware_ros_sdk`
por TCP `1445`.

```
┌──────────────────────── host · Ubuntu 24.04 · ROS 2 Jazzy ────────────────────────┐
│                                                                                     │
│  driver odometría Tamiya ──/odom──▶ slamware_ros2_bridge ──TCP :9310 (ctrlbus)──┐  │
│                                                                                 │  │
│  slamware_ros_sdk_server_node ◀──────────── TCP :1445 ──────────────────────┐  │  │
│   └─▶ /slamware_ros_sdk_server_node/{map,scan,odom,...}, /robot_pose, /tf   │  │  │
│                                                                             │  ▼  │
│  ┌─ Docker slamkit_core · Ubuntu 20.04 · network_mode: host ───────────────────────┐│
│  │  slamwared (SLAM, licenciado) ◀── RPLIDAR C1 (/dev/rplidar, serie 460800)       ││
│  │      ▲                        ◀── tarjeta de licencia (USB fccf:f100)           ││
│  │  slamware_agent, update_server (:80, RoboStudio)                                ││
│  └──────────────────────────────────────────────────────────────────────────────────┘│
└─────────────────────────────────────────────────────────────────────────────────────┘
```

Por qué no ROS 1 + `ros1_bridge`: era el plan inicial (roscore +
`slamware_ros_bridge` ROS 1 + `ros1_bridge` Foxy dentro del contenedor),
pero el `ros1_bridge` de Foxy se cae (segfault) en cuanto descubre por DDS
cualquier nodo de Jazzy (cambió el formato de descubrimiento a partir de
Iron), así que `/odom` no puede llegar por esa vía. Ese modo sigue en la
imagen como `ODOM_BRIDGE=ros1`, por si se publicara `/odom` desde ROS 1.

## Tutorial

Los pasos son los mismos en el PC de desarrollo (x86_64) y en la
Raspberry Pi 5 (aarch64); donde cambian se indica.

### 0. Requisitos

**Hardware**

- RPLIDAR C1 (USB, chip CP210x `10c4:ea60`).
- Tarjeta de licencia SLAMKit (USB `fccf:f100`, "SLAMTEC SLAMWARELC"),
  montada horizontal y en el eje del robot (manual SLAMKit, sección 3.2).
- En la Pi 5: fuente oficial de 27 W (5 V / 5 A). Con menos, los puertos
  USB limitan la corriente y el motor del lidar puede no arrancar.

**Software del sistema** (Ubuntu 24.04, en el PC y en la Pi):

| Qué | Para qué | Cómo |
|---|---|---|
| Ubuntu 24.04 64 bits | Base (en la Pi 5: *Ubuntu Server 24.04 LTS* para Raspberry Pi, arm64) | Raspberry Pi Imager |
| ROS 2 Jazzy (`ros-jazzy-ros-base`) | Bridge de odometría, SDK y bringup | [docs.ros.org/en/jazzy/Installation/Ubuntu-Install-Debs.html](https://docs.ros.org/en/jazzy/Installation/Ubuntu-Install-Debs.html) |
| `ros-dev-tools` (colcon, rosdep) y `build-essential` | Compilar `ros2_ws` | `sudo apt install ros-dev-tools build-essential` |
| `ros-jazzy-tf2-geometry-msgs`, `ros-jazzy-tf2-ros`, `libboost-dev` | Dependencias del SDK (su librería cliente usa `boost/optional.hpp` del sistema) | `sudo apt install ros-jazzy-tf2-geometry-msgs ros-jazzy-tf2-ros libboost-dev` |
| Docker Engine + plugin compose | Contenedor `slamkit_core` | [docs.docker.com/engine/install/ubuntu](https://docs.docker.com/engine/install/ubuntu/) (motor nativo; **no** Docker Desktop, que no comparte red ni USB con el host) |
| Usuario en los grupos `docker` y `dialout` | Usar docker sin sudo y leer el lidar | `sudo usermod -aG docker,dialout $USER` y volver a iniciar sesión |
| `git`, `jq` | Clonar el repo, scripts | `sudo apt install git jq` |
| RViz (opcional) | Ver el mapa. En la Pi mejor no: lánzalo en el PC, misma red y mismo `ROS_DOMAIN_ID` | `sudo apt install ros-jazzy-rviz2` |

**Paquetes de SLAMTEC** (de [slamtec.com/en/support](https://www.slamtec.com/en/support), sección SLAMKit → *SDK and Firmware*):

| Pieza | Botón en la web | PC (x86_64) | Raspberry Pi 5 (aarch64) |
|---|---|---|---|
| Núcleo `slamwared` (`.deb`) | *Developer edition firmware (deb)* | `docs/slamkit/slamware_5.1.1_all_x86_64.deb` ✓ | *aarch64* → `docs/slamkit/slamware_5.1.1_all_aarch64.deb` ✓ |
| Bridge de odometría | *Odom midware (ros bridge)*, GCC9 | `docs/slamkit/slamware_ros_bridge-x86_64-gcc9.tar.gz` ✓ | *aarch64 GCC9* → `docs/slamkit/slamware_ros_bridge-aarch64-gcc9.tar.gz` ✓ |
| SDK ROS 2 (fuentes) | *SDK (GCC 9)* → *x86_64_ros2* | `docs/slamkit/slamware_ros2_sdk_linux-x86_64-gcc9.tar.gz` ✓ | el mismo de x86_64 (solo se usan sus fuentes) |
| Librerías del SDK para aarch64 | *SDK (GCC 9)* → *aarch64_ros* | — | `docs/slamkit/slamware_ros_sdk_linux-aarch64-gcc9.tar.gz` ✓ |

SLAMTEC no publica SDK ROS 2 para aarch64. No hace falta:
`slamware_ros_sdk` (ROS 2) es código fuente, y lo único binario son las
librerías estáticas de `slamware_sdk`, que vienen para aarch64 en el SDK
ROS 1 (*aarch64_ros*), misma versión (rpos 5.1.1-rtm). En una máquina
aarch64, `scripts/setup_ros2_ws.sh` combina ambos automáticamente.

Si los nombres reales de los ficheros no coinciden, ajústalos en `.env`
(paso 2; `SLAMWARE_DEB`, `ROS_BRIDGE_TARBALL`) o en las variables
`ROS2_SDK_TARBALL` / `SDK_LIBS_TARBALL` / `ROS_BRIDGE_TARBALL` de
`scripts/setup_ros2_ws.sh`.

### 1. Clonar

```bash
git clone -b Jazzy https://github.com/racarla96/tamiya_slamkit.git
cd tamiya_slamkit
```

### 2. Configurar `.env`

```bash
cp .env.example .env
```

- **PC:** los valores por defecto ya apuntan a `docs/slamkit/` (x86_64).
- **Pi 5:** cambia `SLAMWARE_DEB` y `ROS_BRIDGE_TARBALL` por las líneas
  aarch64 comentadas en el mismo fichero.

Dispositivo del lidar (`RPLIDAR_DEVICE`), elige una opción:

- Sin sudo: la ruta estable por número de serie,
  `ls /dev/serial/by-id/` y copia la de `Silicon_Labs_CP2102N...`.
- Con sudo: `scripts/install_udev_rules.sh` crea `/dev/rplidar` (valor por
  defecto de `RPLIDAR_DEVICE`).

### 3. Configurar el lidar

Edita `config/slamware_customized.json` si hace falta (se aplica en cada
arranque del contenedor; no hace falta RoboStudio):

- `lidar.config.baudrate`: 460800 para el C1 (manual SLAMKit, sección 3.3.3).
- `lidar.aperture`: sectores útiles en radianes (`start`, `size`) para
  ignorar los soportes del chasis. Por defecto 270° centrados al frente.
- `lidar.installation_pose`: `x`, `y` (m) y `yaw` (rad) del lidar respecto
  al centro de la odometría (x hacia delante, y a la izquierda). Usa los
  mismos valores en `laser_x`, `laser_y` y `laser_yaw` del launch (paso 6).

### 4. Construir y arrancar el contenedor

```bash
docker compose up -d --build
docker logs -f slamkit_core
```

La primera vez tarda (descarga ROS 1/Foxy para el modo heredado; en la Pi,
más). El contenedor se queda en
`esperando al ctrlbus en 127.0.0.1:9310` hasta que arranques el paso 6:
`slamwared` necesita que el bridge de odometría exista antes que él.
Arranca solo en cada inicio del sistema (`restart: unless-stopped`). Puede
quedarse en marcha entre pruebas: si paras el launch con Ctrl+C, `slamwared`
espera y se reconecta solo al volver a lanzarlo. Para pararlo del todo,
`docker compose stop` (o `docker compose down`, que además borra el
contenedor; el mapa en memoria se pierde en ambos casos).

### 5. Compilar el workspace ROS 2

```bash
scripts/setup_ros2_ws.sh      # extrae el código de SLAMTEC según la arquitectura y lo parchea para Jazzy
cd ros2_ws
source /opt/ros/jazzy/setup.bash
colcon build --symlink-install --cmake-args -DCMAKE_BUILD_TYPE=Release
source install/setup.bash
```

En la Pi 5, si se queda sin memoria al compilar, añade
`--parallel-workers 1` a `colcon build`.

### 6. Lanzar

Prueba en la mesa, sin chasis (odometría falsa de robot quieto):

```bash
ros2 launch tamiya_slamkit_bringup slamkit.launch.py fake_odom:=true rviz:=true
```

Con el chasis, cuando haya driver de odometría (ver paso 8):

```bash
ros2 launch tamiya_slamkit_bringup slamkit.launch.py laser_x:=0.10 laser_yaw:=0.0
```

El launch levanta el bridge de odometría (`slamware_ros2_bridge`, TCP 9310),
el SDK (`slamware_ros_sdk_server_node`, conecta a `slamwared` en 1445), el
TF estático `base_link → laser` y, opcionalmente, `fake_odom` y RViz.

### 7. Comprobar que funciona

En `docker logs slamkit_core` debe aparecer `ctrlbus disponible`,
`Connected to A4M1` (así se identifica el C1) y ningún `Crashed`. El
primer `RPLIDAR cannot rampup(1/3)` es normal: al segundo intento arranca.

En ROS 2:

| Topic | Frecuencia esperada |
|---|---|
| `/slamware_ros_sdk_server_node/scan` | ~10 Hz |
| `/robot_pose` | ~20 Hz |
| `/slamware_ros_sdk_server_node/map` | ~5 Hz |
| `/odom` (entrada) | > 20 Hz |

En RViz, marco fijo `slamware_map` (ya viene en `rviz/slamkit.rviz`).

### 8. Odometría del chasis

`slamwared` necesita `nav_msgs/Odometry` **acumulada** en `/odom` a más de
20 Hz, con el origen en el centro de odometría (manual SLAMKit, sección
3.3.1). Lánzalo sin `fake_odom`. El topic y el modo (acumulada o
incremental, `geometry_msgs/Vector3Stamped`) se cambian en
`ros2_ws/src/slamware_ros2_bridge/config/slamware_ros2_bridge.yaml`.

Cuando `slamwared` quiere mover el robot (p. ej. con `move_to` del SDK)
publica en `/slamware/cmd_vel`, no en `/cmd_vel`, para no pisar la
teleoperación.

### Problemas frecuentes

- **El contenedor se reinicia en bucle con `Crashed: signal 11`:**
  `slamwared` arrancó sin el bridge. Comprueba que el launch del paso 6 está
  corriendo y que nada más ocupa el puerto 9310 (`ss -ltnp | grep 9310`).
- **`Cannot bind the server ... port`** en el bridge: hay otro bridge
  corriendo (otro launch abierto).
- **No aparece el lidar:** `ls -l` del `RPLIDAR_DEVICE` de `.env`; con la
  ruta `by-id`, el número de serie es el de tu lidar.
- **La licencia no responde:**
  `docker exec slamkit_core slamware_cp0_console -c slamware-core status`
  debe mostrar `Licensed Features`.

## Estructura del repositorio

| Ruta | Contenido |
|---|---|
| `docs/rplidar-c1/` | Datasheet, manual y protocolo del RPLIDAR C1 |
| `docs/slamkit/` | Paquetes y documentación de SLAMKit, x86_64 (PC) y aarch64 (Pi 5) |
| `docker/slamkit_core/` | Imagen del contenedor: `slamwared` + agent + update_server (y ROS1/Foxy para el modo `ODOM_BRIDGE=ros1`) |
| `docker-compose.yml`, `.env.example` | Orquestación del contenedor (lidar, tarjeta de licencia, red host) |
| `config/slamware_customized.json` | Config de `slamwared` (lidar y base), sustituye al paso de RoboStudio |
| `ros2_ws/src/slamware_ros2_bridge/` | Puerto propio a ROS 2 del bridge de odometría de SLAMTEC (`vendor/` lo genera el script) |
| `ros2_ws/src/tamiya_slamkit_bringup/` | Paquete propio: launch, TF del lidar, `fake_odom`, RViz |
| `ros2_ws/src/slamware_ros_sdk/`, `slamware_sdk/` | SDK ROS 2 de SLAMTEC (no versionado, lo extrae y parchea `scripts/setup_ros2_ws.sh`) |
| `scripts/` | `setup_ros2_ws.sh` (extrae + parchea código de SLAMTEC para Jazzy), `install_udev_rules.sh` |
| `udev/` | Regla `/dev/rplidar` para el host |

> Nota de licencia: `docs/slamkit*` contiene binarios con licencia de
> SLAMTEC (no de este proyecto). Se incluyen en el repo por decisión del
> propietario del proyecto; revisa los términos de SLAMTEC antes de
> redistribuir.

## Estado

- PC x86_64 (Ubuntu 24.04, Jazzy): funcionando de extremo a extremo con
  `fake_odom` (slamwared ve licencia y lidar; llegan mapa, scan y pose a
  ROS 2).
- Raspberry Pi 5: todos los paquetes aarch64 están en `docs/slamkit/`.
  Verificado en emulación arm64 (qemu) desde el PC: la imagen
  `slamkit_core` se construye y `slamwared` aarch64 arranca, y `ros2_ws`
  compila entero. Falta probarlo en la Pi real con el hardware.
- Pendiente: driver de odometría real del chasis Tamiya (> 20 Hz,
  `nav_msgs/Odometry` acumulada en `/odom`).
