#!/usr/bin/env bash
# Launch a command in the user's preferred terminal emulator.
# Usage: kassadin-term.sh "<shell command>"

CMD="$*"
[ -z "$CMD" ] && exit 1

launch_with() {
    local term="$1"
    case "$term" in
        wezterm)        exec wezterm start -- bash -c "$CMD" ;;
        kitty)          exec kitty bash -c "$CMD" ;;
        foot)           exec foot bash -c "$CMD" ;;
        ghostty)        exec ghostty -e bash -c "$CMD" ;;
        alacritty)      exec alacritty -e bash -c "$CMD" ;;
        konsole)        exec konsole -e bash -c "$CMD" ;;
        gnome-terminal) exec gnome-terminal -- bash -c "$CMD" ;;
        xterm)          exec xterm -e bash -c "$CMD" ;;
        *)              exec "$term" -e bash -c "$CMD" ;;
    esac
}

# 1. Explicit $TERMINAL
if [ -n "${TERMINAL:-}" ] && command -v "$TERMINAL" >/dev/null 2>&1; then
    launch_with "$(basename "$TERMINAL")"
fi

# 2. KDE Plasma configured default terminal (kdeglobals)
if command -v kreadconfig6 >/dev/null 2>&1; then
    KDE_TERM="$(kreadconfig6 --file kdeglobals --group General --key TerminalApplication 2>/dev/null | awk '{print $1}')"
    if [ -n "$KDE_TERM" ] && command -v "$KDE_TERM" >/dev/null 2>&1; then
        launch_with "$(basename "$KDE_TERM")"
    fi
fi

# 3. xdg-terminal-exec (XDG standard)
if command -v xdg-terminal-exec >/dev/null 2>&1; then
    exec xdg-terminal-exec bash -c "$CMD"
fi

# 4. Fallback scan of common terminals
for t in alacritty kitty ghostty wezterm foot konsole gnome-terminal xterm; do
    if command -v "$t" >/dev/null 2>&1; then
        launch_with "$t"
    fi
done

# 5. Flatpak terminals
if command -v flatpak >/dev/null 2>&1; then
    for fp in com.mitchellh.ghostty org.wezfurlong.wezterm org.kde.konsole; do
        if flatpak info "$fp" >/dev/null 2>&1; then
            if [ "$fp" = "org.wezfurlong.wezterm" ]; then
                exec flatpak run "$fp" start -- bash -c "$CMD"
            else
                exec flatpak run "$fp" -e bash -c "$CMD"
            fi
        fi
    done
fi

exit 1
