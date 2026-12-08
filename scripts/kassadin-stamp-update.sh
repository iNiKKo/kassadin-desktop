#!/usr/bin/env bash
set -euo pipefail

SVG="$HOME/projects/kassadin-desktop/wallpaper/kassadin-obsidian-1440p.svg"
KVER="$(uname -r | tr '[:lower:]' '[:upper:]')"

sed -i -E "s|>KERNEL [^<]+<|>KERNEL ${KVER}<|" "$SVG"
