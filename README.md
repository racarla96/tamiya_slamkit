# tamiya_slamkit

Integración de la solución de mapeo y localización **SLAMKit** de SLAMTEC
(RPLIDAR C1 + tarjeta de licencia + software licenciado `slamware`) en un
chasis Tamiya, con destino de ejecución una **Raspberry Pi 5 (Ubuntu 24.04
aarch64, ROS 2 Jazzy)**.

## Por qué hay un contenedor Docker con ROS 1 dentro de un proyecto ROS 2

El núcleo SLAM de SLAMKit (`slamwared`) es software cerrado de SLAMTEC,
soportado oficialmente solo en Ubuntu 18.04/20.04, y solo acepta la
odometría de entrada a través de un paquete ROS 1 (`slamware_ros_bridge`,
catkin/roscpp). No existe ninguna vía documentada (C++ SDK, Restful API)
para dársela sin pasar por ese topic ROS 1 `/odom`.

En cambio, la **salida** de SLAMKit (mapa, pose, scan) sí tiene un SDK
ROS 2 nativo oficial: `slamware_ros_sdk` (paquete `ament_cmake`/`rclcpp`).

Arquitectura resultante:

```
┌─────────────────────────────── Raspberry Pi 5 · Ubuntu 24.04 ───────────────────────────────┐
│                                                                                                │
│  ┌─ ROS 2 Jazzy (nativo, host) ───────────┐        ┌─ Docker: Ubuntu 20.04 ──────────────┐    │
│  │                                         │        │                                      │    │
│  │  nodo/driver odometría Tamiya           │        │  roscore (ROS1 Noetic)               │    │
│  │   └─ publica /odom (nav_msgs/Odometry) ─┼───DDS──┼─▶ ROS2 Foxy ──▶ ros1_bridge ──▶ /odom │    │
│  │                                         │ (mismo │        │                              │    │
│  │  slamware_ros_sdk_server_node           │ dominio│        ▼                              │    │
│  │   └─ TCP 127.0.0.1:1445 ────────────────┼───DDS──┼──── slamware_ros_bridge (ROS1)        │    │
│  │   └─▶ /scan, /slamware_map,             │        │        │                              │    │
│  │       /map_metadata, /robot_pose, ...   │        │        ▼                              │    │
│  │                                         │        │     slamwared (núcleo SLAM, licenciado)│   │
│  └─────────────────────────────────────────┘        │        ▲                              │    │
│                                                      │        └── RPLIDAR C1 (serie/USB,     │    │
│                                                      │             passthrough de dispositivo)│    │
│                                                      └──────────────────────────────────────┘    │
└────────────────────────────────────────────────────────────────────────────────────────────────┘
```

El contenedor expone **un único punto de contacto** hacia el host: el
puerto TCP 1445 de `slamwared` (vía `network_mode: host`). La odometría
entra al contenedor como tráfico DDS normal (ROS2 Foxy dentro del
contenedor, mismo `ROS_DOMAIN_ID`/RMW que el host Jazzy — Foxy/Jazzy
interoperan a nivel de wire format para mensajes estables como
`nav_msgs/Odometry`), y de ahí el `ros1_bridge` (combinación
oficialmente soportada Foxy↔Noetic) la vuelca al `/odom` ROS1 que
necesita `slamware_ros_bridge`.

## Estructura del repositorio

| Ruta | Contenido |
|---|---|
| `docs/rplidar-c1/` | Datasheet, manual y protocolo del RPLIDAR C1 |
| `docs/slamkit/` | Paquetes y documentación de SLAMKit en **x86_64** (referencia, no se despliega) |
| `docs/slamkit-arm64/` | Paquetes de SLAMKit en **aarch64** (los que realmente se usan en la Pi 5) |
| `docker/slamkit_core/` | Imagen del contenedor ROS1 Noetic + Foxy + `slamwared` + `slamware_ros_bridge` |
| `docker-compose.yml` | Orquestación del contenedor (passthrough del lidar, red host) |
| `ros2_ws/src/slamware_ros_sdk/` | SDK oficial ROS2 de SLAMTEC (output), compilado nativo en la Pi |
| `ros2_ws/src/tamiya_slamkit_bringup/` | Paquete propio: launch files, parámetros, TFs estáticos |
| `scripts/` | Checklist de descargas, arranque combinado |

> Nota de licencia: `docs/slamkit*` contiene binarios con licencia de
> SLAMTEC (no de este proyecto). Se incluyen en el repo por decisión del
> propietario del proyecto; revisa los términos de SLAMTEC antes de
> redistribuir.

## Estado

Repositorio en construcción — ver el resto de carpetas a medida que se
vayan añadiendo (Dockerfile, launch files, workspace ROS2).
