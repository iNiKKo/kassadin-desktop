#!/usr/bin/env bash
set -u

MODE="${1:-apps}"
B64="$(cat)"

ASKP="$(mktemp /tmp/.kassadin-askpass.XXXXXX)"
cleanup() {
    rm -f "$ASKP"
}
trap cleanup EXIT

cat > "$ASKP" <<EOF
#!/bin/sh
printf '%s' '$B64' | base64 -d
printf '\n'
EOF
chmod 700 "$ASKP"

export SUDO_ASKPASS="$ASKP"
export PACMAN_AUTH="sudo -A"

if faillock --user "$USER" 2>/dev/null | grep -q ' V$'; then
    # Only treat as locked if 3+ valid failures exist
    if [ "$(faillock --user "$USER" 2>/dev/null | grep -c ' V$')" -ge 3 ]; then
        echo "__LOCKED__"
        exit 1
    fi
fi

if ! sudo -A -v </dev/null 2>/dev/null; then
    echo "__AUTH_FAIL__"
    exit 1
fi

if [ "$MODE" = "kernel" ]; then
    sudo -A pacman -Syu --noconfirm </dev/null >/tmp/kassadin-update.log 2>&1 && \
    yay -Syu --noconfirm --answerdiff None --answerclean None --answeredit None --answerupgrade None --removemake=no --sudoloop --sudoflags "-A" </dev/null >>/tmp/kassadin-update.log 2>&1 && \
    flatpak update -y </dev/null >>/tmp/kassadin-update.log 2>&1
    RC=$?
else
    sudo -A pacman -Syu --noconfirm </dev/null >/tmp/kassadin-update.log 2>&1 && \
    flatpak update -y </dev/null >>/tmp/kassadin-update.log 2>&1
    RC=$?
fi

if [ "$RC" -eq 0 ]; then
    echo "__UPD_OK__"
else
    echo "__UPD_FAIL__"
fi
