#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
echo tcp_bbr > /etc/modules-load.d/kassadin-bbr.conf
modprobe tcp_bbr
cp "$SCRIPT_DIR/99-kassadin-latency.conf" /etc/sysctl.d/99-zz-kassadin-latency.conf
sysctl -p /etc/sysctl.d/99-zz-kassadin-latency.conf

IFACE="$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}' || true)"
if [ -n "$IFACE" ]; then
    ethtool --set-eee "$IFACE" eee off 2>/dev/null || true
fi
echo "Applied BBR + FQ + low-latency sysctls${IFACE:+ + EEE off ($IFACE)}."
