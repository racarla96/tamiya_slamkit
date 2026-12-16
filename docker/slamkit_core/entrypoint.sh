#!/bin/bash
# entrypoint.sh - arranque del contenedor slamkit_core
#
# Reproduce, sin systemd, el orden del manual de SLAMKit (seccion 3.3.4
# "Start Services"): el middleware de odometria ("ctrlbus", TCP 9310) debe
# estar arriba ANTES que slamwared; si no, slamwared falla con
# "connect to sdp failed" y se cae (segfault).
#
# Middleware de odometria, dos modos (ODOM_BRIDGE):
#
#   host (por defecto) -> lo da el nodo ROS 2 Jazzy nativo del host
#        slamware_ros2_bridge (ros2_ws/), escuchando en 127.0.0.1:9310. El
#        contenedor solo espera a que ese puerto exista. Es el modo que
#        funciona: ros1_bridge de Foxy se cae (segfault) en cuanto descubre
#        un participante DDS de Jazzy, asi que /odom no puede cruzar
#        Jazzy -> Foxy -> Noetic.
#
#   ros1 -> modo original: roscore + slamware_ros_bridge (ROS1) dentro del
#        contenedor (+ ros1_bridge Foxy si ROS1_BRIDGE=1). Util solo si /odom
#        se publica desde ROS1 o desde un ROS 2 anterior a Iron.
#
# ExecStart reales tomados de las unidades systemd del .deb:
#   slamwared.service     -> /usr/bin/slamwared -t /etc/sdp_ref.json
#   agent.service         -> /usr/bin/slamware_agent -c /etc/slamware/agent.conf
#   update_server.service -> /usr/bin/slamware_update_server -c /etc/update_server.conf

# Sin "-u": los setup.bash de ROS referencian variables no definidas.
set -eo pipefail

ODOM_BRIDGE=${ODOM_BRIDGE:-host}
CTRLBUS_HOST=${CTRLBUS_HOST:-127.0.0.1}
CTRLBUS_PORT=${CTRLBUS_PORT:-9310}

PIDS=()
NAMES=()
start() {  # start <nombre> <cmd...>
    local name=$1; shift
    "$@" &
    PIDS+=($!)
    NAMES+=("$name")
}
cleanup() {
    echo "[entrypoint] deteniendo procesos..."
    for pid in "${PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
    done
}
trap 'cleanup; exit 0' SIGTERM SIGINT

port_open() { (exec 3<>"/dev/tcp/$1/$2") 2>/dev/null; }

echo "[entrypoint] 1/4 middleware de odometria (ODOM_BRIDGE=$ODOM_BRIDGE)"
if [ "$ODOM_BRIDGE" = "ros1" ]; then
    source /opt/ros/noetic/setup.bash
    start roscore roscore
    sleep 3
    source /catkin_ws/devel/setup.bash
    start slamware_ros_bridge roslaunch slamware_ros_bridge slamware_ros_bridge.launch
    if [ "${ROS1_BRIDGE:-0}" = "1" ]; then
        # Foxy se source DESPUES de Noetic (overlay), como exige ros1_bridge.
        source /opt/ros/foxy/setup.bash
        start ros1_bridge ros2 run ros1_bridge dynamic_bridge
    fi
fi
echo "[entrypoint] esperando al ctrlbus en $CTRLBUS_HOST:$CTRLBUS_PORT ..."
n=0
until port_open "$CTRLBUS_HOST" "$CTRLBUS_PORT"; do
    n=$((n+1))
    if [ $((n % 15)) -eq 1 ]; then
        echo "[entrypoint]   sin respuesta todavia. En el host: ros2 launch tamiya_slamkit_bringup slamkit.launch.py"
    fi
    sleep 2
done
echo "[entrypoint] ctrlbus disponible"

echo "[entrypoint] 2/4 config SLAMKit + comprobacion de hardware"
# Config "cube" del lidar/base. Equivale a "Upload Configuration" de
# RoboStudio: cube_config_ops.sh set copia el objeto .slamwared del fichero
# subido a /etc/customized/customized.user.conf y /etc/customized.conf, y
# check_hw.sh copia customized.user.conf -> customized.conf en cada arranque.
# El JSON montado es el "slamware_customized_cfg" de Slamkit_serial.cube_cfg_dat
# con baudrate 460800 para el C1 (ver config/slamware_customized.json).
CUSTOM_CFG=${SLAMWARE_CUSTOMIZED_CFG:-/opt/tamiya/slamware_customized.json}
if [ -f "$CUSTOM_CFG" ]; then
    jq -e 'type == "object"' "$CUSTOM_CFG" >/dev/null
    cp "$CUSTOM_CFG" /etc/customized/customized.user.conf
    echo "[entrypoint] config aplicada desde $CUSTOM_CFG"
else
    echo "[entrypoint] aviso: no hay $CUSTOM_CFG, se usa la config guardada/por defecto"
fi
/usr/bin/check_hw.sh > /tmp/check_hw.log 2>&1 \
    || echo "[entrypoint] aviso: check_hw.sh fallo (continuo igualmente, como en slamwared.service)"
echo "[entrypoint] lidar: $(jq -c .lidar.config /etc/customized.conf)"

echo "[entrypoint] 3/4 update_server (HTTP :80, RoboStudio)"
# El .deb instala el binario como slamware_update_server.new; este script
# (ExecStartPre de update_server.service) lo renombra.
/usr/bin/pre_update_server.sh > /dev/null 2>&1 || true
start update_server /usr/bin/slamware_update_server -c /etc/update_server.conf
sleep 1

echo "[entrypoint] 4/4 slamwared (:1445) + agent"
# -co: log de slamwared a stdout (docker logs). SLAMWARED_CONSOLE_LOG=0 lo quita.
SLAMWARED_ARGS=(-t /etc/sdp_ref.json)
[ "${SLAMWARED_CONSOLE_LOG:-1}" = "1" ] && SLAMWARED_ARGS+=(-co)
start slamwared /usr/bin/slamwared "${SLAMWARED_ARGS[@]}"
sleep 5
start agent /usr/bin/slamware_agent -c /etc/slamware/agent.conf

echo "[entrypoint] todo arrancado."
# Sin "set -e" aqui: wait -n devuelve el codigo del hijo que termina y no
# queremos salir sin decir cual fue.
set +e
wait -n
rc=$?
for i in "${!PIDS[@]}"; do
    if ! kill -0 "${PIDS[$i]}" 2>/dev/null; then
        echo "[entrypoint] ha terminado ${NAMES[$i]} (pid ${PIDS[$i]}, rc=$rc)"
    fi
done
echo "[entrypoint] parando el resto (docker lo reiniciara: restart unless-stopped)."
cleanup
exit 1
