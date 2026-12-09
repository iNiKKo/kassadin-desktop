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
    if [ "$(faillock --user "$USER" 2>/dev/null | grep -c ' V$')" -ge 3 ]; then
        echo "__LOCKED__"
        exit 1
    fi
fi

if ! sudo -A -v </dev/null 2>/dev/null; then
    echo "__AUTH_FAIL__"
    exit 1
fi

AUR_HELPER=""
if command -v yay >/dev/null 2>&1; then
    AUR_HELPER="yay"
elif command -v paru >/dev/null 2>&1; then
    AUR_HELPER="paru"
fi

run_flatpak() {
    if command -v flatpak >/dev/null 2>&1; then
        flatpak update -y </dev/null >>/tmp/kassadin-update.log 2>&1
    fi
}

if [ "$MODE" = "full" ] || [ "$MODE" = "kernel" ]; then
    sudo -A pacman -Syu --noconfirm </dev/null >/tmp/kassadin-update.log 2>&1
    RC=$?
    if [ "$RC" -eq 0 ] && [ -n "$AUR_HELPER" ]; then
        if [ "$AUR_HELPER" = "yay" ]; then
            yay -Syu --noconfirm --answerdiff None --answerclean None --answeredit None --answerupgrade None --removemake=no --sudoloop --sudoflags "-A" </dev/null >>/tmp/kassadin-update.log 2>&1
        else
            paru -Syu --noconfirm --sudoloop --sudoflags "-A" </dev/null >>/tmp/kassadin-update.log 2>&1
        fi
        RC=$?
    fi
    if [ "$RC" -eq 0 ]; then
        run_flatpak
        RC=$?
    fi
else
    sudo -A pacman -Syu --noconfirm </dev/null >/tmp/kassadin-update.log 2>&1 && \
    run_flatpak
    RC=$?
fi

if [ "$RC" -eq 0 ]; then
    echo "__UPD_OK__"
else
    echo "__UPD_FAIL__"
fi
