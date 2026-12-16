#!/usr/bin/env bash
# setup_ros2_ws.sh - prepara ros2_ws/src con el codigo del fabricante:
#   - SDK ROS2 oficial de SLAMTEC (slamware_ros_sdk + slamware_sdk), salida
#     de SLAMKit (mapa, pose, scan) -> ros2_ws/src/slamware_ros_sdk, slamware_sdk
#   - fuentes + SDK de slamware_ros_bridge (entrada de odometria), que compila
#     nuestro paquete slamware_ros2_bridge -> ros2_ws/src/slamware_ros2_bridge/vendor
# y lo parchea para compilar en ROS 2 Jazzy (Ubuntu 24.04, GCC 13, C++17,
# glibc >= 2.34).
#
# El tarball oficial esta pensado para Humble/GCC9; en Jazzy falla por:
#   1. tf2_geometry_msgs/tf2_geometry_msgs.h ya no existe (solo .hpp).
#   2. rpos/robot_platforms/slamware_core_platform.h usa una especificacion
#      dinamica de excepciones "throw(A, B)", prohibida en C++17.
#   3. boost/thread/pthread/thread_data.hpp (boost antiguo incluido en el SDK)
#      hace "#if PTHREAD_STACK_MIN > 0", que no compila con glibc >= 2.34
#      (PTHREAD_STACK_MIN pasa a ser una llamada a sysconf).
#
# Uso:  scripts/setup_ros2_ws.sh
#   Elige los tarballs segun la arquitectura (sobrescribibles por entorno):
#     x86_64  -> docs/slamkit/slamware_ros2_sdk_linux-x86_64-gcc9.tar.gz
#                docs/slamkit/slamware_ros_bridge-x86_64-gcc9.tar.gz
#     aarch64 -> docs/slamkit/slamware_ros_bridge-aarch64-gcc9.tar.gz
#                docs/slamkit/slamware_ros_sdk_linux-aarch64-gcc9.tar.gz (libs)
#                + fuentes de docs/slamkit/slamware_ros2_sdk_linux-x86_64-gcc9.tar.gz
#
# Los paquetes del fabricante NO se versionan (ver .gitignore): se regeneran
# con este script. El paquete propio tamiya_slamkit_bringup si se versiona.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="$(uname -m)"
case "$ARCH" in
    x86_64)  PKG_DIR="$REPO/docs/slamkit" ;;
    aarch64) PKG_DIR="$REPO/docs/slamkit" ;;
    *) echo "Arquitectura no soportada: $ARCH" >&2; exit 1 ;;
esac
TGZ="${ROS2_SDK_TARBALL:-$PKG_DIR/slamware_ros2_sdk_linux-${ARCH}-gcc9.tar.gz}"
BRIDGE_TGZ="${ROS_BRIDGE_TARBALL:-$PKG_DIR/slamware_ros_bridge-${ARCH}-gcc9.tar.gz}"
# SLAMTEC solo publica el SDK ROS 2 para x86_64. Su parte propia
# (slamware_ros_sdk) es codigo fuente, igual en cualquier arquitectura; lo
# unico binario son las libs estaticas de slamware_sdk, que si vienen para
# aarch64 en el SDK ROS 1 (misma version: rpos 5.1.1-rtm, commit db3b1b95).
# Asi que en aarch64, si no hay SDK ROS 2 nativo, se combinan ambos.
SDK_LIBS_TGZ="$TGZ"
if [ ! -f "$TGZ" ] && [ "$ARCH" != "x86_64" ] && [ -z "${ROS2_SDK_TARBALL:-}" ]; then
    TGZ="$REPO/docs/slamkit/slamware_ros2_sdk_linux-x86_64-gcc9.tar.gz"
    SDK_LIBS_TGZ="${SDK_LIBS_TARBALL:-$PKG_DIR/slamware_ros_sdk_linux-${ARCH}-gcc9.tar.gz}"
    echo "[setup] no hay SDK ROS 2 para $ARCH: fuentes de $(basename "$TGZ") + libs de $(basename "$SDK_LIBS_TGZ")"
fi
for f in "$TGZ" "$SDK_LIBS_TGZ" "$BRIDGE_TGZ"; do
    [ -f "$f" ] || { echo "No encuentro $f" >&2; exit 1; }
done

# C++17 prohibe "throw(A, B)" en la declaracion de connect()
patch_throw_spec() {
    sed -i -E 's/^([[:space:]]*)throw\(ConnectionTimeOutException, ConnectionFailException\);(\r?)$/\1;\2/' \
        "$1/include/rpos/robot_platforms/slamware_core_platform.h"
}

# glibc >= 2.34: "#if PTHREAD_STACK_MIN > 0" no compila (boost antiguo del SDK)
patch_boost_pthread() {
    # (algunos ficheros del SDK tienen finales de linea CRLF: se conserva el \r)
    sed -i -E 's/^#if PTHREAD_STACK_MIN > 0(\r?)$/#if defined(PTHREAD_STACK_MIN)\1/; s/if \(size<PTHREAD_STACK_MIN\) size=PTHREAD_STACK_MIN;/if (size<static_cast<std::size_t>(PTHREAD_STACK_MIN)) size=static_cast<std::size_t>(PTHREAD_STACK_MIN);/' \
        "$1/include/boost/thread/pthread/thread_data.hpp"
}

SRC="$REPO/ros2_ws/src"
mkdir -p "$SRC"
rm -rf "$SRC/slamware_ros_sdk" "$SRC/slamware_sdk"
echo "[setup] extrayendo slamware_ros_sdk de $(basename "$TGZ")"
tar -xzf "$TGZ" -C "$SRC" --strip-components=2 --wildcards '*/src/slamware_ros_sdk/*'
echo "[setup] extrayendo slamware_sdk de $(basename "$SDK_LIBS_TGZ")"
tar -xzf "$SDK_LIBS_TGZ" -C "$SRC" --strip-components=2 --wildcards '*/src/slamware_sdk/*'
if [ "$SDK_LIBS_TGZ" != "$TGZ" ]; then
    # El slamware_sdk del SDK ROS 1 es un paquete catkin: se usan su
    # include/ y lib/, pero package.xml y CMakeLists.txt (ament) del ROS 2.
    tar -xzf "$TGZ" -C "$SRC" --strip-components=2 \
        --wildcards '*/src/slamware_sdk/package.xml' '*/src/slamware_sdk/CMakeLists.txt'
fi
# Algun tarball trae un .o suelto en lib/ (residuo de empaquetado)
find "$SRC/slamware_sdk/lib" -maxdepth 1 -name '*.o' -delete

echo "[setup] parche 1: tf2_geometry_msgs .h -> .hpp"
grep -rlE 'tf2_geometry_msgs/tf2_geometry_msgs\.h[">]' "$SRC/slamware_ros_sdk" \
    | xargs -r sed -i -E 's#tf2_geometry_msgs/tf2_geometry_msgs\.h([">])#tf2_geometry_msgs/tf2_geometry_msgs.hpp\1#'

echo "[setup] parche 2: quitar throw(...) dinamico (C++17)"
patch_throw_spec "$SRC/slamware_sdk"

echo "[setup] parche 3: PTHREAD_STACK_MIN con glibc >= 2.34"
patch_boost_pthread "$SRC/slamware_sdk"

# --- slamware_ros_bridge (odometria) -> vendor/ de slamware_ros2_bridge ---
VENDOR="$SRC/slamware_ros2_bridge/vendor"
rm -rf "$VENDOR"
mkdir -p "$VENDOR"
echo "[setup] extrayendo $(basename "$BRIDGE_TGZ") en slamware_ros2_bridge/vendor"
tar -xzf "$BRIDGE_TGZ" -C "$VENDOR" --strip-components=2 \
    --wildcards '*/src/slamware_ros_bridge/*' '*/src/slamware_sdk/*'
# Que colcon no los vea como paquetes (slamware_sdk chocaria con el del SDK ROS2)
touch "$VENDOR/COLCON_IGNORE"
echo "[setup] parche 4: config.h del bridge admite -DROS_DISTRO_VERSION=2"
sed -i -E 's/^#define ROS_DISTRO_VERSION 1(\r?)$/#ifndef ROS_DISTRO_VERSION\1\n#define ROS_DISTRO_VERSION 1\1\n#endif\1/' \
    "$VENDOR/slamware_ros_bridge/include/config.h"
echo "[setup] parche 5: throw(...) y PTHREAD_STACK_MIN (SDK del bridge)"
patch_throw_spec "$VENDOR/slamware_sdk"
patch_boost_pthread "$VENDOR/slamware_sdk"
find "$VENDOR/slamware_sdk/lib" -maxdepth 1 -name '*.o' -delete

echo "[setup] listo. Compila con:"
echo "  cd $REPO/ros2_ws && source /opt/ros/jazzy/setup.bash && colcon build --symlink-install --cmake-args -DCMAKE_BUILD_TYPE=Release"
