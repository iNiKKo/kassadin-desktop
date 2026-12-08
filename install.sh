#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${KASSADIN_REPO:-https://github.com/iNiKKo/kassadin-desktop.git}"
INSTALL_DIR="${KASSADIN_DIR:-$HOME/.local/share/kassadin}"

echo "=== KASSADIN // GRAPHIC REALISM INSTALLER ==="
for dep in git python3; do
    if ! command -v "$dep" >/dev/null 2>&1; then
        echo "Missing required dependency: $dep"
        exit 1
    fi
done

mkdir -p "$(dirname "$INSTALL_DIR")"
if [ -d "$INSTALL_DIR/.git" ]; then
    echo "Updating existing repo in $INSTALL_DIR..."
    git -C "$INSTALL_DIR" pull --ff-only
else
    echo "Cloning $REPO_URL -> $INSTALL_DIR..."
    git clone --depth 1 "$REPO_URL" "$INSTALL_DIR"
fi

echo "Launching KASSADIN Control Center (configure modules before applying)..."
exec python3 "$INSTALL_DIR/scripts/kassadin-manager.py" "$@"
