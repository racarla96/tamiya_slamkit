# slamkit_core
#
# Ubuntu 20.04 (ROS1 Noetic + ROS2 Foxy, combinacion oficialmente soportada
# por ros1_bridge) con el nucleo licenciado de SLAMKit (slamwared/agent),
# el puente de odometria ROS1 (slamware_ros_bridge) y ros1_bridge.
#
# Build: usa docker compose (ver docker-compose.yml y .env.example). El
# contexto de build es la RAIZ del repo; Dockerfile.dockerignore deja pasar
# solo el .deb, el tarball del bridge y entrypoint.sh, para no mandar al
# daemon los ~500 MB de docs/.
#
#   PC de desarrollo x86_64 (por defecto):
#     PKG_DIR=docs/slamkit
#     SLAMWARE_DEB=slamware_5.1.1_all_x86_64.deb
#     ROS_BRIDGE_TARBALL=slamware_ros_bridge-x86_64-gcc9.tar.gz
#
#   Raspberry Pi 5 (aarch64):
#     PKG_DIR=docs/slamkit-arm64
#     SLAMWARE_DEB=<deb aarch64>
#     ROS_BRIDGE_TARBALL=slamware_ros_bridge-aarch64-gcc9.tar.gz

FROM ubuntu:20.04

ARG PKG_DIR=docs/slamkit
ARG SLAMWARE_DEB=slamware_5.1.1_all_x86_64.deb
ARG ROS_BRIDGE_TARBALL=slamware_ros_bridge-x86_64-gcc9.tar.gz

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    ROS_DOMAIN_ID=0 \
    RMW_IMPLEMENTATION=rmw_cyclonedds_cpp

# ---------------------------------------------------------------------------
# Paquetes base + locale
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        locales curl gnupg2 lsb-release ca-certificates software-properties-common \
        build-essential cmake git usbutils udev jq \
    && locale-gen en_US en_US.UTF-8 \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# Repositorios ROS1 Noetic + ROS2 Foxy (ambos sobre Ubuntu 20.04 focal:
# es la combinacion que soporta oficialmente ros1_bridge)
# ---------------------------------------------------------------------------
RUN curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.asc \
        -o /usr/share/keyrings/ros-archive-keyring.gpg.tmp \
    && gpg --dearmor -o /usr/share/keyrings/ros-archive-keyring.gpg /usr/share/keyrings/ros-archive-keyring.gpg.tmp \
    && rm /usr/share/keyrings/ros-archive-keyring.gpg.tmp \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros/ubuntu focal main" \
        > /etc/apt/sources.list.d/ros1-latest.list \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros2/ubuntu focal main" \
        > /etc/apt/sources.list.d/ros2-latest.list

RUN apt-get update && apt-get install -y --no-install-recommends \
        ros-noetic-ros-base \
        ros-noetic-nav-msgs ros-noetic-sensor-msgs ros-noetic-tf ros-noetic-tf2-geometry-msgs \
        python3-rosdep python3-catkin-tools python3-wstool \
        ros-foxy-ros-base \
        ros-foxy-ros1-bridge \
        ros-foxy-rmw-cyclonedds-cpp \
    && rm -rf /var/lib/apt/lists/* \
    && rosdep init && rosdep update

# ---------------------------------------------------------------------------
# Nucleo SLAMKit (slamwared / slamware_agent / slamware_update_server)
# ---------------------------------------------------------------------------
# El postinst del .deb lanza runonce.sh, que intenta (entre otras cosas)
# flashear la tarjeta de licencia y hacer "systemctl enable". Durante el
# build no hay USB ni systemd, asi que esas partes fallan sin efecto; lo que
# importa (fw_setenv platform=cp0_license en /etc/slamware_fw_env) si queda.
COPY ${PKG_DIR}/${SLAMWARE_DEB} /tmp/slamware.deb
RUN dpkg --force-all --refuse-confdef -i /tmp/slamware.deb ; \
    rm -f /tmp/slamware.deb \
    && test -x /usr/bin/slamwared \
    && cat /etc/slamware_fw_env

# udev + grupo plugdev para el lidar/tarjeta de licencia pasados por USB/serie
RUN groupadd -f plugdev

# ---------------------------------------------------------------------------
# slamware_ros_bridge (ROS1): compila el puente odometria/scan -> slamwared
# ---------------------------------------------------------------------------
# El tarball trae tres paquetes catkin: slamware_ros_bridge (el que
# necesitamos), slamware_sdk (librerias estaticas + headers que el bridge
# enlaza desde ../slamware_sdk) y slamware_ros_sdk (SDK ROS1, no se usa:
# la salida la da slamware_ros_sdk ROS2 en el host). El CMakeLists del
# bridge busca las libs en slamware_sdk/<arch>_lib, pero el tarball las trae
# en slamware_sdk/lib, de ahi el symlink.
COPY ${PKG_DIR}/${ROS_BRIDGE_TARBALL} /tmp/slamware_ros_bridge.tar.gz
RUN mkdir -p /catkin_ws/src \
    && tar -xzf /tmp/slamware_ros_bridge.tar.gz -C /tmp \
    && cp -r /tmp/slamware_ros_bridge/src/slamware_ros_bridge /tmp/slamware_ros_bridge/src/slamware_sdk /catkin_ws/src/ \
    && ln -s lib /catkin_ws/src/slamware_sdk/$(uname -m)_lib \
    && rm -rf /tmp/slamware_ros_bridge /tmp/slamware_ros_bridge.tar.gz \
    && /bin/bash -c "source /opt/ros/noetic/setup.bash && cd /catkin_ws && catkin_make -DCMAKE_BUILD_TYPE=Release"

# ---------------------------------------------------------------------------
# Config de arranque (ver docs/slamkit/Slamkit UserManualV1.0_EN 20240529.pdf,
# seccion 3.3.4 "Start Services")
# ---------------------------------------------------------------------------
COPY docker/slamkit_core/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# slamwared: API de red (SDK), update_server: HTTP de RoboStudio
EXPOSE 1445/tcp 80/tcp

ENTRYPOINT ["/entrypoint.sh"]
