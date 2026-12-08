#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo: sudo $0"
  exit 1
fi

SRC="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
TARGET_HOME="$(getent passwd "${SUDO_USER:-$USER}" | cut -d: -f6)"

echo "[1/3] Installing Chakra Petch & IBM Plex fonts system-wide (for SDDM)..."
mkdir -p /usr/local/share/fonts/kassadin
if ls "$SRC"/fonts/*.ttf >/dev/null 2>&1; then
  cp -f "$SRC"/fonts/*.ttf /usr/local/share/fonts/kassadin/
elif ls "$TARGET_HOME/.local/share/fonts/kassadin/"*.ttf >/dev/null 2>&1; then
  cp -f "$TARGET_HOME/.local/share/fonts/kassadin/"*.ttf /usr/local/share/fonts/kassadin/
fi
fc-cache -f /usr/local/share/fonts/kassadin

echo "[2/3] Installing KASSADIN SDDM theme..."
mkdir -p /usr/share/sddm/themes/kassadin
cp -rf "$SRC/sddm/kassadin/"* /usr/share/sddm/themes/kassadin/
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/kassadin.conf <<'EOF'
[Theme]
Current=kassadin
EOF

echo "[3/3] Installing KASSADIN Plymouth boot theme..."
mkdir -p /usr/share/plymouth/themes/kassadin
cp -rf "$SRC/plymouth/kassadin/"* /usr/share/plymouth/themes/kassadin/
plymouth-set-default-theme kassadin

echo ""
echo "[OK] SDDM & Plymouth themes installed!"
echo "NOTE: To activate Plymouth at boot, ensure 'plymouth' is in HOOKS=(... kms plymouth ...) in /etc/mkinitcpio.conf, then run: sudo mkinitcpio -P"
