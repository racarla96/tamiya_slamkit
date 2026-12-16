#!/usr/bin/env bash
# Instala la regla udev que crea /dev/rplidar en el HOST (necesita sudo).
# Alternativa sin sudo: RPLIDAR_DEVICE=/dev/serial/by-id/... en .env.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
sudo install -m 0644 "$REPO/udev/99-rplidar.rules" /etc/udev/rules.d/99-rplidar.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=tty
sleep 1
ls -l /dev/rplidar
