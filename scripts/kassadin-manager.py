#!/usr/bin/env python3
"""KASSADIN Graphic Realism — Modular Control Center & Hardware-Portable Installer."""
import argparse
import glob
import http.server
import json
import os
import shutil
import socketserver
import subprocess
import time
import webbrowser

REPO_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOME = os.path.expanduser("~")
DATA_DIR = os.path.join(HOME, ".local", "share")
CFG_DIR = os.path.join(HOME, ".config")

MODULES = [
    {"id": "colors", "name": "Quiet Colors & Desktop Theme", "cat": "VISUAL", "desc": "Matte #121314 obsidian surfaces, #FF6200 Signal Orange accents, Plasma desktoptheme."},
    {"id": "fonts", "name": "Chakra Petch + IBM Plex Fonts", "cat": "VISUAL", "desc": "Installs Graphic Realism display & monospace fonts into ~/.local/share/fonts."},
    {"id": "gtk", "name": "GTK3 / GTK4 Dark 0px", "cat": "VISUAL", "desc": "Sharp 0px corners and #993A00 selection for GTK3/GTK4/Flatpak apps."},
    {"id": "icons", "name": "Kassadin Icon Theme", "cat": "VISUAL", "desc": "Monochrome obsidian folders and high-contrast file mimetype icons."},
    {"id": "wallpaper", "name": "Obsidian Grid Wallpaper", "cat": "VISUAL", "desc": "Architectural grid & registration marks wallpaper (scales to any monitor)."},
    {"id": "lockscreen", "name": "Lockscreen (Meta+L)", "cat": "VISUAL", "desc": "Split Signal Orange lockscreen with vertical password bars & orange cursor."},
    {"id": "konsole-fastfetch", "name": "Konsole & Fastfetch", "cat": "VISUAL", "desc": "IBM Plex Mono terminal profile & custom ASCII KASSADIN fastfetch config."},
    {"id": "plasmoid-topclock", "name": "Top Clock & Calendar", "cat": "WIDGETS", "desc": "Fixed-width Chakra Petch clock & calendar popup on the top-right bar."},
    {"id": "plasmoid-controls", "name": "CTRL // System Controls", "cat": "WIDGETS", "desc": "Audio, Wi-Fi, multi-Ethernet, Bluetooth, and Power quick-control drawer."},
    {"id": "plasmoid-rail", "name": "Left Dock Rail & Tray", "cat": "WIDGETS", "desc": "Middle-left vertical app rail with window slices and auto-detected default apps."},
    {"id": "plasmoid-launcher", "name": "KASSADIN Launcher + Uninstaller", "cat": "WIDGETS", "desc": "Spotlight search with right-click uninstall & Installed Apps batch tab."},
    {"id": "plasmoid-telemetry", "name": "SYS // TELEMETRY HUD", "cat": "WIDGETS", "desc": "12-segment multi-CPU/GPU/MEM/DISK/NET/USB HUD with +90° vertical collapse."},
    {"id": "plasmoid-sysstatus", "name": "SYS // HEALTH Monitor", "cat": "WIDGETS", "desc": "Boot time, NVMe SMART health, failed systemd units, inline sudo updater."},
    {"id": "plasmoid-mediadeck", "name": "MEDIA // DECK", "cat": "WIDGETS", "desc": "Auto-hiding MPRIS strip with progress hairline & sink switcher."},
    {"id": "plasmoid-notifications", "name": "Notifications & DND", "cat": "WIDGETS", "desc": "Top-right 0px floating toasts with Wayland zero-height crash guard."},
    {"id": "plasmoid-stash", "name": "Desktop Stash Folder", "cat": "WIDGETS", "desc": "Collapsible desktop file stash tile."},
    {"id": "plasmoid-nodes", "name": "NODES // SSH & Remote", "cat": "WIDGETS", "desc": "SSH & Remote Desktop quick-launch nodes with live game-server/service child rows and console control."},
    {"id": "plasmoid-stamp", "name": "Wallpaper Stamp", "cat": "WIDGETS", "desc": "Bottom-right architectural ARCH // PLASMA 6 & live kernel watermark."},
    {"id": "kwin-nudge", "name": "KWin Spatial Grid & Anim 0.25x (Not Recommended)", "cat": "EXPERIMENTAL", "desc": "Experimental spatial window grid & edge docking. Not recommended for general use."},
    {"id": "pipewire-lowlat", "name": "PipeWire 256q + BT Guard", "cat": "SYSTEM", "desc": "Sets PipeWire default quantum to 256 (~5.3ms) & prevents BT call-mode drop."},
    {"id": "system-optimise", "name": "SYSTEM // OPTIMISE", "cat": "SYSTEM", "desc": "Profile-based FPS/latency engine: kernel/network sysctl, zram/zswap, scx_lavd, mTHP, ntsync, EEE off, boot-counting fallback, snapshot/revert. Check-only advisories for ReBAR, Mesa, KWin, amd-pstate and NVMe. Arch + CachyOS; Limine/UKI boot is detect-only. Server installs watchdog/panic policy without Plasma."},
    {"id": "game-boost", "name": "Game Target Boost + Optimiser", "cat": "WIDGETS", "desc": "Window-targeted FPS/latency booster + right-side HUD with SYSTEM // OPTIMISE status, apply and revert."},
]


def run(cmd, timeout=15):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception as e:
        return subprocess.CompletedProcess(cmd, 1, "", str(e))


def check_deps():
    """Check runtime/optional dependencies and build a distro install command."""
    checks = [
        ("sensors", "lm_sensors", "CPU/GPU fallback sensors", ["plasmoid-telemetry"]),
        ("fastfetch", "fastfetch", "Fastfetch system info", ["konsole-fastfetch"]),
        ("pw-metadata", "pipewire", "PipeWire low-latency audio", ["pipewire-lowlat"]),
        ("pactl", "libpulse", "Audio & Bluetooth control", ["plasmoid-controls", "plasmoid-mediadeck"]),
        ("gamemoded", "gamemode", "Game Mode CPU/I/O boost", ["game-boost"]),
    ]
    all_missing = []
    missing = []
    pkgs = []
    for bin_name, pkg, why, mods in checks:
        if not shutil.which(bin_name):
            item = {"name": pkg, "why": why, "modules": mods}
            all_missing.append(item)
            if pkg != "gamemode" or is_installed("game-boost"):
                missing.append(item)
                pkgs.append(pkg)
    has_term = any(shutil.which(t) for t in ("konsole", "kitty", "alacritty", "foot", "wezterm", "gnome-terminal"))
    if not has_term:
        for fp_dir in ("/var/lib/flatpak/app", os.path.join(DATA_DIR, "flatpak/app")):
            if any(os.path.isdir(os.path.join(fp_dir, app)) for app in ("org.kde.konsole", "org.wezfurlong.wezterm", "com.mitchellh.ghostty")):
                has_term = True
                break
    if not has_term:
        item = {"name": "konsole", "why": "Terminal emulator", "modules": ["konsole-fastfetch", "plasmoid-sysstatus", "plasmoid-controls"]}
        all_missing.append(item)
        missing.append(item)
        pkgs.append("konsole")
    # Check python-gobject for UDisks2 NVMe SMART
    gi_r = run(["python3", "-c", "import gi; gi.require_version('UDisks', '2.0')"])
    if gi_r.returncode != 0:
        r2 = run(["python3", "-c", "from gi.repository import Gio"])
        if r2.returncode != 0:
            item = {"name": "python-gobject", "why": "NVMe SMART health", "modules": ["plasmoid-sysstatus"]}
            all_missing.append(item)
            missing.append(item)
            pkgs.append("python-gobject")

    pkg_mgr = ""
    if shutil.which("pacman"):
        pkg_mgr = "sudo pacman -S --needed "
    elif shutil.which("apt-get"):
        pkg_mgr = "sudo apt install -y "
    elif shutil.which("dnf"):
        pkg_mgr = "sudo dnf install -y "
    install_cmd = (pkg_mgr + " ".join(pkgs)) if (pkgs and pkg_mgr) else ""
    return {"missing": missing, "all_missing": all_missing, "pkg_mgr": pkg_mgr, "install_cmd": install_cmd}


def check_git_update():
    if not os.path.isdir(os.path.join(REPO_DIR, ".git")):
        return {"status": "no_git", "behind": 0, "local": "", "remote_url": ""}
    rem = run(["git", "-C", REPO_DIR, "remote", "get-url", "origin"]).stdout.strip()
    if not rem:
        return {"status": "no_remote", "behind": 0, "local": "", "remote_url": ""}
    run(["git", "-C", REPO_DIR, "fetch", "--quiet", "origin"], timeout=8)
    loc = run(["git", "-C", REPO_DIR, "rev-parse", "--short", "HEAD"]).stdout.strip()
    cnt_r = run(["git", "-C", REPO_DIR, "rev-list", "--count", "HEAD..@{u}"])
    if cnt_r.returncode != 0:
        return {"status": "offline_or_no_upstream", "behind": 0, "local": loc, "remote_url": rem}
    behind = int(cnt_r.stdout.strip() or "0")
    return {
        "status": "update_available" if behind > 0 else "up_to_date",
        "behind": behind,
        "local": loc,
        "remote_url": rem,
    }


def probe_system():
    host = run(["uname", "-n"]).stdout.strip() or "linux"
    kernel = run(["uname", "-r"]).stdout.strip()
    cpu = "Unknown CPU"
    for line in run(["lscpu"]).stdout.splitlines():
        if line.startswith("Model name:"):
            cpu = line.split(":", 1)[1].strip()
            break
    gpu = "Headless"
    for line in run(["lspci"]).stdout.splitlines():
        if any(k in line for k in ("VGA", "3D controller", "Display controller")):
            gpu = line.split(":", 2)[-1].strip()
            break
    return {"host": host, "user": os.environ.get("USER", "user"), "kernel": kernel, "cpu": cpu, "gpu": gpu}


def is_installed(mid):
    if mid == "colors":
        return os.path.exists(os.path.join(DATA_DIR, "color-schemes/KassadinQuiet.colors"))
    if mid == "fonts":
        return os.path.isdir(os.path.join(DATA_DIR, "fonts/kassadin"))
    if mid == "gtk":
        return os.path.exists(os.path.join(CFG_DIR, "gtk-4.0/gtk.css"))
    if mid == "icons":
        return os.path.exists(os.path.join(DATA_DIR, "icons/kassadin"))
    if mid == "wallpaper":
        return os.path.exists(os.path.join(DATA_DIR, "kassadin/wallpaper/kassadin-obsidian-1440p.svg"))
    if mid.startswith("plasmoid-"):
        return os.path.exists(os.path.join(DATA_DIR, "plasma/plasmoids", "org.kassadin." + mid.split("-", 1)[1]))
    if mid == "kwin-nudge":
        return os.path.exists(os.path.join(DATA_DIR, "kwin/scripts/kassadin-smart-nudge"))
    if mid == "lockscreen":
        return os.path.exists(os.path.join(DATA_DIR, "plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreen.qml"))
    if mid == "konsole-fastfetch":
        return os.path.exists(os.path.join(CFG_DIR, "fastfetch/config.jsonc"))
    if mid == "pipewire-lowlat":
        return os.path.exists(os.path.join(CFG_DIR, "pipewire/pipewire.conf.d/99-kassadin-lowlatency.conf"))
    if mid == "game-boost":
        return os.path.exists(os.path.join(CFG_DIR, "kassadin-boost-enabled"))
    if mid == "system-optimise":
        return (
            os.path.exists(os.path.join(REPO_DIR, "scripts", "kassadin-optimise.py"))
            and (
                os.path.exists(os.path.join(CFG_DIR, "kassadin-optimise-enabled"))
                or os.path.exists(os.path.join(CFG_DIR, "kassadin-boost-enabled"))
            )
        )
    return False


def ensure_link(src, dst):
    if os.path.abspath(src) == os.path.abspath(dst):
        return
    if os.path.exists(dst) and os.path.realpath(src) == os.path.realpath(dst):
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.islink(dst) or os.path.exists(dst):
        if os.path.islink(dst):
            os.unlink(dst)
        elif os.path.isdir(dst):
            shutil.rmtree(dst)
        else:
            os.remove(dst)
    os.symlink(src, dst)


def copy_safe(src, dst):
    if os.path.realpath(src) == os.path.realpath(dst):
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.islink(dst):
        os.unlink(dst)
    shutil.copy2(src, dst)


def remove_path(dst):
    if os.path.islink(dst):
        os.unlink(dst)
    elif os.path.isdir(dst):
        shutil.rmtree(dst)
    elif os.path.exists(dst):
        os.remove(dst)


BACKUP_DIR = os.path.join(HOME, ".local", "state", "kassadin-preinstall-backup")
BACKUP_FILES = [
    "plasma-org.kde.plasma.desktop-appletsrc",
    "plasmashellrc",
    "plasmarc",
    "kwinrc",
    "kdeglobals",
    "gtk-3.0/gtk.css",
    "gtk-4.0/gtk.css",
]


def save_preinstall_backup():
    if os.path.exists(BACKUP_DIR):
        return
    os.makedirs(BACKUP_DIR, exist_ok=True)
    for rel in BACKUP_FILES:
        src = os.path.join(CFG_DIR, rel)
        dst = os.path.join(BACKUP_DIR, rel)
        if os.path.exists(src):
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)


def generate_wallpaper(w, h, out_path):
    """Generate a resolution-native architectural grid SVG with symmetric 32px margins & exact 16px-snapped right rail."""
    panel_l, panel_t = 46, 34
    col_x = ((max(480, w) - 32 - 368 - panel_l) // 16) * 16
    lx = panel_l + 32
    rx = panel_l + col_x + 368 - 24
    ty = panel_t + 32
    by = max(300, h - 32)
    mx = (lx + rx) // 2
    svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
  <defs>
    <pattern id="subgrid" width="32" height="32" patternUnits="userSpaceOnUse">
      <path d="M 32 0 L 0 0 0 32" fill="none" stroke="#D6D8D2" stroke-opacity="0.014" stroke-width="1"/>
    </pattern>
    <pattern id="maingrid" width="128" height="128" patternUnits="userSpaceOnUse">
      <rect width="128" height="128" fill="url(#subgrid)"/>
      <path d="M 128 0 L 0 0 0 128" fill="none" stroke="#D6D8D2" stroke-opacity="0.045" stroke-width="1"/>
    </pattern>
    <g id="crosshair" stroke="#D6D8D2" stroke-opacity="0.30" stroke-width="2">
      <line x1="-10" y1="0" x2="10" y2="0"/>
      <line x1="0" y1="-10" x2="0" y2="10"/>
    </g>
  </defs>
  <rect width="{w}" height="{h}" fill="#121314"/>
  <rect width="{w}" height="{h}" fill="url(#maingrid)"/>
  <line x1="{rx}" y1="{ty}" x2="{rx}" y2="{by}" stroke="#D6D8D2" stroke-opacity="0.10" stroke-width="1"/>
  <use href="#crosshair" x="{lx}" y="{ty}"/>
  <use href="#crosshair" x="{rx}" y="{ty}"/>
  <use href="#crosshair" x="{lx}" y="{by}"/>
  <use href="#crosshair" x="{mx}" y="{by}"/>
  <use href="#crosshair" x="{rx}" y="{by}"/>
  <path d="M {lx} {ty + 20} L {lx} {ty} L {lx + 20} {ty}" fill="none" stroke="#D6D8D2" stroke-opacity="0.18" stroke-width="1.5"/>
  <path d="M {rx} {ty + 20} L {rx} {ty} L {rx - 20} {ty}" fill="none" stroke="#D6D8D2" stroke-opacity="0.18" stroke-width="1.5"/>
  <path d="M {lx} {by - 20} L {lx} {by} L {lx + 20} {by}" fill="none" stroke="#D6D8D2" stroke-opacity="0.18" stroke-width="1.5"/>
  <path d="M {rx} {by - 20} L {rx} {by} L {rx - 20} {by}" fill="none" stroke="#D6D8D2" stroke-opacity="0.18" stroke-width="1.5"/>
</svg>
"""
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w") as f:
        f.write(svg)


def apply_modules(selected_ids, manage_plasma=True):
    if selected_ids:
        save_preinstall_backup()
    ensure_link(REPO_DIR, os.path.join(DATA_DIR, "kassadin"))
    sel = set(selected_ids)
    log, results, diag_lines = [], [], []

    for m in MODULES:
        mid = m["id"]
        en = mid in sel
        ok = True
        detail = ""
        try:
            if mid == "colors":
                dst = os.path.join(DATA_DIR, "color-schemes/KassadinQuiet.colors")
                dt_dst = os.path.join(DATA_DIR, "plasma/desktoptheme/kassadin")
                if en:
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    copy_safe(os.path.join(REPO_DIR, "color-schemes/KassadinQuiet.colors"), dst)
                    ensure_link(os.path.join(REPO_DIR, "desktoptheme/kassadin"), dt_dst)
                    r = run(["plasma-apply-colorscheme", "KassadinQuiet"])
                    if r.returncode != 0 and r.stderr.strip():
                        detail = r.stderr.strip()
                    if shutil.which("kwriteconfig6"):
                        run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "plasmarc"), "--group", "Theme", "--key", "name", "kassadin"])
                else:
                    remove_path(dst)
                    remove_path(dt_dst)
            elif mid == "fonts":
                dst = os.path.join(DATA_DIR, "fonts/kassadin")
                if en:
                    ensure_link(os.path.join(REPO_DIR, "fonts"), dst)
                    run(["fc-cache", "-f"])
                else:
                    remove_path(dst)
            elif mid == "gtk":
                for g in ("gtk-3.0/gtk.css", "gtk-4.0/gtk.css"):
                    dst = os.path.join(CFG_DIR, g)
                    src = os.path.join(REPO_DIR, "color-schemes", g.replace("/", "-"))
                    if en and os.path.exists(src):
                        os.makedirs(os.path.dirname(dst), exist_ok=True)
                        shutil.copy2(src, dst)
                    elif not en:
                        remove_path(dst)
            elif mid == "icons":
                dst = os.path.join(DATA_DIR, "icons/kassadin")
                ensure_link(os.path.join(REPO_DIR, "icons-theme/kassadin"), dst) if en else remove_path(dst)
            elif mid == "wallpaper":
                # Applied after plasmashell restart below so org.kde.plasmashell is activatable
                pass
            elif mid == "lockscreen":
                loc_shell = os.path.join(DATA_DIR, "plasma/shells/org.kde.plasma.desktop")
                sys_shell = "/usr/share/plasma/shells/org.kde.plasma.desktop"
                src = os.path.join(REPO_DIR, "lockscreen/LockScreen.qml")
                if en and os.path.exists(src) and os.path.isdir(sys_shell):
                    os.makedirs(os.path.join(loc_shell, "contents/lockscreen"), exist_ok=True)
                    shutil.copy2(os.path.join(sys_shell, "metadata.json"), os.path.join(loc_shell, "metadata.json"))
                    for item in os.listdir(os.path.join(sys_shell, "contents")):
                        if item == "lockscreen":
                            continue
                        dst_item = os.path.join(loc_shell, "contents", item)
                        if not os.path.exists(dst_item):
                            os.symlink(os.path.join(sys_shell, "contents", item), dst_item)
                    for item in os.listdir(os.path.join(sys_shell, "contents/lockscreen")):
                        if item == "LockScreen.qml":
                            continue
                        dst_item = os.path.join(loc_shell, "contents/lockscreen", item)
                        if not os.path.exists(dst_item):
                            os.symlink(os.path.join(sys_shell, "contents/lockscreen", item), dst_item)
                    shutil.copy2(src, os.path.join(loc_shell, "contents/lockscreen/LockScreen.qml"))
                elif not en:
                    remove_path(loc_shell)
            elif mid.startswith("plasmoid-"):
                name = "org.kassadin." + mid.split("-", 1)[1]
                src_dir = os.path.join(REPO_DIR, "plasmoids", name)
                dst = os.path.join(DATA_DIR, "plasma/plasmoids", name)
                if en:
                    ensure_link(src_dir, dst)
                    qml = os.path.join(src_dir, "contents/ui/main.qml")
                    if shutil.which("qmllint-qt6") and os.path.exists(qml):
                        lr = run(["qmllint-qt6", qml])
                        errs = [l for l in (lr.stdout + "\n" + lr.stderr).splitlines() if "error" in l.lower() or "expected" in l.lower()]
                        if errs:
                            ok = False
                            detail = "\n".join(errs[:5])
                else:
                    remove_path(dst)
            elif mid == "kwin-nudge":
                dst = os.path.join(DATA_DIR, "kwin/scripts/kassadin-smart-nudge")
                ensure_link(os.path.join(REPO_DIR, "kwin-scripts/kassadin-smart-nudge"), dst) if en else remove_path(dst)
                if shutil.which("kwriteconfig6"):
                    run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "Plugins", "--key", "kassadin-smart-nudgeEnabled", "true" if en else "false"])
                    run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "KDE", "--key", "AnimationDurationFactor", "0.25" if en else "1"])
                if shutil.which("qdbus6"):
                    if not en:
                        run(["qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.unloadScript", "kassadin-smart-nudge"])
                    run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
                    if en:
                        run(["qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.start"])
            elif mid == "konsole-fastfetch":
                dst = os.path.join(CFG_DIR, "fastfetch/config.jsonc")
                if en:
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    copy_safe(os.path.join(REPO_DIR, "fastfetch/config.jsonc"), dst)
                else:
                    remove_path(dst)
            elif mid == "pipewire-lowlat":
                p1 = os.path.join(CFG_DIR, "pipewire/pipewire.conf.d/99-kassadin-lowlatency.conf")
                p2 = os.path.join(CFG_DIR, "wireplumber/wireplumber.conf.d/50-bluez-no-hfp.conf")
                if en:
                    os.makedirs(os.path.dirname(p1), exist_ok=True)
                    open(p1, "w").write("context.properties = {\n    default.clock.quantum = 256\n    default.clock.min-quantum = 64\n    default.clock.max-quantum = 1024\n}\n")
                    os.makedirs(os.path.dirname(p2), exist_ok=True)
                    open(p2, "w").write("wireplumber.settings = {\n  bluetooth.autoswitch-to-headset-profile = false\n}\n")
                else:
                    remove_path(p1)
                    remove_path(p2)
            elif mid == "system-optimise":
                flag = os.path.join(CFG_DIR, "kassadin-optimise-enabled")
                script = os.path.join(REPO_DIR, "scripts", "kassadin-optimise.py")
                if en:
                    if not os.path.exists(script):
                        raise FileNotFoundError(script)
                    os.makedirs(CFG_DIR, exist_ok=True)
                    os.chmod(script, 0o755)
                    open(flag, "w").write("1\n")
                else:
                    remove_path(flag)
            elif mid == "game-boost":
                flag = os.path.join(CFG_DIR, "kassadin-boost-enabled")
                gb_dst = os.path.join(DATA_DIR, "plasma/plasmoids/org.kassadin.gameboost")
                if en:
                    os.makedirs(CFG_DIR, exist_ok=True)
                    open(flag, "w").write("1\n")
                    optimise_script = os.path.join(REPO_DIR, "scripts", "kassadin-optimise.py")
                    if os.path.exists(optimise_script):
                        os.chmod(optimise_script, 0o755)
                    ensure_link(os.path.join(REPO_DIR, "plasmoids/org.kassadin.gameboost"), gb_dst)
                else:
                    remove_path(flag)
                    remove_path(gb_dst)
        except Exception as exc:
            ok = False
            detail = str(exc)

        status_str = ("APPLIED" if en else "REMOVED") if ok else "FAILED"
        log.append(f"{status_str}: {mid}" + (f" ({detail})" if detail else ""))
        results.append({"id": mid, "name": m["name"], "ok": ok, "status": status_str, "detail": detail})
        if not ok:
            diag_lines.append(f"[{mid}] {detail}")

    # Apply Plasma panels & desktop widgets layout dynamically for any resolution
    if manage_plasma and shutil.which("plasmashell") and shutil.which("qdbus6"):
        if shutil.which("kbuildsycoca6"):
            run(["kbuildsycoca6"])
        if shutil.which("systemctl"):
            run(["systemctl", "--user", "restart", "plasma-plasmashell.service"], timeout=12)
            time.sleep(3)
        want_left = [p for m, p in [("plasmoid-rail", "org.kassadin.rail"), ("plasmoid-launcher", "org.kassadin.launcher")] if m in sel]
        want_top = [p for m, p in [
            ("plasmoid-controls", "org.kassadin.controls"),
            ("plasmoid-mediadeck", "org.kassadin.mediadeck"),
            ("plasmoid-topclock", "org.kassadin.topclock"),
            ("plasmoid-notifications", "org.kassadin.notifications"),
        ] if m in sel]
        right_mods = [name for mid, name in [
            ("plasmoid-telemetry", "telemetry"),
            ("plasmoid-sysstatus", "sysstatus"),
            ("plasmoid-nodes", "nodes"),
            ("game-boost", "gameboost"),
        ] if mid in sel]
        rh_dst = os.path.join(DATA_DIR, "plasma/plasmoids/org.kassadin.righthud")
        if right_mods:
            ensure_link(os.path.join(REPO_DIR, "plasmoids/org.kassadin.righthud"), rh_dst)
        else:
            remove_path(rh_dst)
        want_desk = (["org.kassadin.righthud"] if right_mods else []) + [p for m, p in [
            ("plasmoid-stamp", "org.kassadin.stamp"),
            ("plasmoid-stash", "org.kassadin.stash"),
        ] if m in sel]
        stash_root = os.path.join(DATA_DIR, "kassadin-stash")
        disk_stashes = []
        if os.path.isdir(stash_root):
            for name in sorted(os.listdir(stash_root)):
                full = os.path.join(stash_root, name)
                if name.startswith("stash_") and os.path.isdir(full):
                    try:
                        if os.listdir(full):
                            disk_stashes.append(name)
                    except OSError:
                        pass
        if want_left or want_top or want_desk:
            js = f"""
var g = screenGeometry(0);
var wantLeft = {json.dumps(want_left)};
var wantTop = {json.dumps(want_top)};
var wantDesk = {json.dumps(want_desk)};
var rightModsStr = {json.dumps(",".join(right_mods))};
var diskStashes = {json.dumps(disk_stashes)};
var savedRailPinned = "";
var savedRailInit = false;
var fallbackLaunchers = "";
var existing = panels();
for (var i = 0; i < existing.length; i++) {{
    var pws = existing[i].widgets();
    for (var j = 0; j < pws.length; j++) {{
        if (pws[j].type === "org.kassadin.rail") {{
            pws[j].currentConfigGroup = ["General"];
            savedRailPinned = String(pws[j].readConfig("pinnedApps", "") || "");
            savedRailInit = String(pws[j].readConfig("pinnedInitialized", "false")).toLowerCase() === "true" || savedRailPinned.length > 0;
        }} else if (!fallbackLaunchers && (pws[j].type === "org.kde.plasma.icontasks" || pws[j].type === "org.kde.plasma.taskmanager")) {{
            pws[j].currentConfigGroup = ["General"];
            var fl = String(pws[j].readConfig("launchers", "") || "");
            if (fl) fallbackLaunchers = fl;
        }}
    }}
}}
if (!savedRailInit && fallbackLaunchers) {{
    savedRailPinned = fallbackLaunchers;
    savedRailInit = true;
}}
if (wantLeft.length > 0 || wantTop.length > 0) {{
    for (var i = existing.length - 1; i >= 0; i--) {{
        existing[i].remove();
    }}
    if (wantLeft.length > 0) {{
        var lp = new Panel;
        lp.location = "left";
        lp.height = 46;
        lp.floating = false;
        lp.addWidget("org.kde.plasma.panelspacer");
        if (wantLeft.indexOf("org.kassadin.rail") !== -1) {{
            var rw = lp.addWidget("org.kassadin.rail");
            if (savedRailInit) {{
                rw.currentConfigGroup = ["General"];
                rw.writeConfig("pinnedApps", savedRailPinned);
                rw.writeConfig("pinnedInitialized", true);
            }}
            lp.addWidget("org.kde.plasma.panelspacer");
        }}
        if (wantLeft.indexOf("org.kassadin.launcher") !== -1) {{
            lp.addWidget("org.kassadin.launcher");
        }}
    }}
    if (wantTop.length > 0) {{
        var tp = new Panel;
        tp.location = "top";
        tp.height = 34;
        tp.floating = false;
        if (wantLeft.length > 0) {{
            tp.lengthMode = "custom";
            tp.alignment = "right";
            tp.offset = 0;
            tp.minimumLength = Math.max(400, g.width - 46);
            tp.maximumLength = Math.max(400, g.width - 46);
        }}
        if (wantTop.indexOf("org.kassadin.controls") !== -1) tp.addWidget("org.kassadin.controls");
        tp.addWidget("org.kde.plasma.pager");
        tp.addWidget("org.kde.plasma.panelspacer");
        if (wantTop.indexOf("org.kassadin.mediadeck") !== -1) tp.addWidget("org.kassadin.mediadeck");
        if (wantTop.indexOf("org.kassadin.topclock") !== -1) tp.addWidget("org.kassadin.topclock");
        if (wantTop.indexOf("org.kassadin.notifications") !== -1) tp.addWidget("org.kassadin.notifications");
    }}
}}
var d = desktops()[0];
if (d) {{
    var keepStash = wantDesk.indexOf("org.kassadin.stash") !== -1;
    var keepRightHud = wantDesk.indexOf("org.kassadin.righthud") !== -1;
    var keepStamp = wantDesk.indexOf("org.kassadin.stamp") !== -1;
    var hasRightHud = false;
    var hasStamp = false;
    var activeStashIds = [];
    var savedRightCfg = {{}};
    var rightKeys = ["nodesJson", "metricOrder", "showCpu", "showMem", "showGpu", "showGpuTemp", "showGpu2", "showGpu2Temp", "showTemp", "showNet", "showDisk", "showUsb"];
    var dws = d.widgets();
    for (var i = dws.length - 1; i >= 0; i--) {{
        if (dws[i].type === "org.kassadin.righthud" && keepRightHud) {{
            dws[i].currentConfigGroup = ["General"];
            dws[i].writeConfig("enabledWidgets", rightModsStr);
            hasRightHud = true;
            continue;
        }}
        if (dws[i].type === "org.kassadin.stamp" && keepStamp) {{
            hasStamp = true;
            continue;
        }}
        if (dws[i].type === "org.kassadin.nodes" || dws[i].type === "org.kassadin.telemetry" || dws[i].type === "org.kassadin.righthud") {{
            dws[i].currentConfigGroup = ["General"];
            for (var rk = 0; rk < rightKeys.length; rk++) {{
                var kname = rightKeys[rk];
                var v = dws[i].readConfig(kname, "");
                if (v !== "" && v !== undefined && v !== null) {{
                    savedRightCfg[kname] = v;
                }}
            }}
        }}
        if (dws[i].type === "org.kassadin.stash" && keepStash) {{
            dws[i].currentConfigGroup = ["General"];
            var fid = String(dws[i].readConfig("folderId", "") || ("stash_" + dws[i].id));
            activeStashIds.push(fid);
            continue;
        }}
        if (dws[i].type.indexOf("org.kassadin.") === 0) {{
            dws[i].remove();
        }}
    }}
    var panelL = (wantLeft.length > 0) ? 46 : 0;
    var panelT = (wantTop.length > 0) ? 34 : 0;
    var colX = Math.max(32, Math.floor((g.width - 32 - 368 - panelL) / 16) * 16);
    var stampY = Math.max(80, Math.floor((g.height - 32 - 56 - panelT) / 16) * 16);
    var pos = {{
        "org.kassadin.righthud":  [colX, 64, 368, Math.min(1200, g.height - 96)],
        "org.kassadin.stamp":     [colX, stampY, 368, 56],
        "org.kassadin.stash":     [32, 32, 112, 80]
    }};
    for (var k = 0; k < wantDesk.length; k++) {{
        var t = wantDesk[k];
        if (t === "org.kassadin.stash") {{
            var added = 0;
            for (var s = 0; s < diskStashes.length; s++) {{
                if (activeStashIds.indexOf(diskStashes[s]) === -1) {{
                    var sw = d.addWidget("org.kassadin.stash", 32, 32 + (activeStashIds.length + added) * 96, 112, 80);
                    sw.currentConfigGroup = ["General"];
                    sw.writeConfig("folderId", diskStashes[s]);
                    added++;
                }}
            }}
            if (activeStashIds.length === 0 && added === 0) {{
                d.addWidget("org.kassadin.stash", 32, 32, 112, 80);
            }}
        }} else {{
            if (t === "org.kassadin.righthud" && hasRightHud) continue;
            if (t === "org.kassadin.stamp" && hasStamp) continue;
            var p = pos[t];
            var nw = d.addWidget(t, p[0], p[1], p[2], p[3]);
            if (t === "org.kassadin.righthud") {{
                nw.currentConfigGroup = ["General"];
                nw.writeConfig("enabledWidgets", rightModsStr);
                for (var sk in savedRightCfg) {{
                    nw.writeConfig(sk, savedRightCfg[sk]);
                }}
            }}
        }}
    }}
    d.currentConfigGroup = [];
    var igKey = "ItemGeometries-" + g.width + "x" + g.height;
    var ig = String(d.readConfig(igKey, "") || "");
    var dws2 = d.widgets();
    for (var m = 0; m < dws2.length; m++) {{
        var wt = dws2[m].type;
        if (pos[wt]) {{
            var pp = pos[wt];
            var entry = "Applet-" + dws2[m].id + ":" + pp[0] + "," + pp[1] + "," + pp[2] + "," + pp[3] + ",0";
            var re = new RegExp("Applet-" + dws2[m].id + ":[^;]+");
            ig = re.test(ig) ? ig.replace(re, entry) : (ig + entry + ";");
        }}
    }}
    d.writeConfig(igKey, ig);
    d.writeConfig("ItemGeometriesHorizontal", ig);
}}
"""
            r = run(["qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", js], timeout=15)
            layout_ok = (r.returncode == 0)
            log.append("PLASMA LAYOUT: " + ("APPLIED" if layout_ok else r.stderr.strip()))
            if not layout_ok:
                diag_lines.append("[plasma-layout] " + r.stderr.strip())
        if "wallpaper" in sel:
            sw, sh = 2560, 1440
            if shutil.which("qdbus6"):
                gr = run(["qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", "var g=screenGeometry(0); print(g.width + 'x' + g.height);"], timeout=5)
                if gr.returncode == 0 and "x" in gr.stdout:
                    try:
                        p = gr.stdout.strip().splitlines()[-1].split("x")
                        sw, sh = int(p[0]), int(p[1])
                    except Exception:
                        pass
            for old_wp in glob.glob(os.path.join(DATA_DIR, "kassadin-wallpaper*.svg")):
                remove_path(old_wp)
            wp_path = os.path.join(DATA_DIR, f"kassadin-wallpaper-{sw}x{sh}-{int(time.time())}.svg")
            generate_wallpaper(sw, sh, wp_path)
            wr = run(["plasma-apply-wallpaperimage", wp_path], timeout=10)
            if wr.returncode != 0:
                diag_lines.append("[wallpaper] " + (wr.stderr.strip() or wr.stdout.strip()))
        if shutil.which("journalctl"):
            jr = run(["journalctl", "--user", "-u", "plasma-plasmashell.service", "--since", "15 seconds ago", "--no-pager"])
            j_errs = [l for l in jr.stdout.splitlines() if "error when loading applet" in l.lower() or "unexpected token" in l.lower() or "invalid corona" in l.lower()]
            if j_errs:
                diag_lines.extend(j_errs[:10])

    all_ok = all(x["ok"] for x in results) and len(diag_lines) == 0
    diag_report = ""
    if diag_lines:
        hw = probe_system()
        diag_report = f"HOST: {hw['user']}@{hw['host']} | KERNEL: {hw['kernel']} | GPU: {hw['gpu']}\n" + "\n".join(diag_lines)
    return {"ok": all_ok, "log": log, "results": results, "diagnostics": diag_report}


def restore_defaults():
    if shutil.which("systemctl") and shutil.which("plasmashell"):
        run(["systemctl", "--user", "stop", "plasma-plasmashell.service"], timeout=10)

    res = apply_modules([], manage_plasma=False)

    restored_from_backup = False
    if os.path.isdir(BACKUP_DIR) and os.path.exists(os.path.join(BACKUP_DIR, "plasma-org.kde.plasma.desktop-appletsrc")):
        for rel in BACKUP_FILES:
            src = os.path.join(BACKUP_DIR, rel)
            dst = os.path.join(CFG_DIR, rel)
            if os.path.exists(src):
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                shutil.copy2(src, dst)
        restored_from_backup = True
    else:
        # Clean factory Plasma 6 fallback if no pre-install backup exists
        for fn in ("plasma-org.kde.plasma.desktop-appletsrc", "plasmashellrc"):
            remove_path(os.path.join(CFG_DIR, fn))
        if shutil.which("plasma-apply-colorscheme"):
            run(["plasma-apply-colorscheme", "BreezeDark"])
        if shutil.which("kwriteconfig6"):
            run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "plasmarc"), "--group", "Theme", "--key", "name", "default"])
            run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "Compositing", "--key", "LatencyPolicy", "--delete"])
            run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "Compositing", "--key", "AllowTearing", "--delete"])
            run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "KDE", "--key", "AnimationDurationFactor", "--delete"])

    if shutil.which("qdbus6"):
        run(["qdbus6", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.unloadScript", "kassadin-smart-nudge"])
        run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
    if shutil.which("kbuildsycoca6"):
        run(["kbuildsycoca6"])
    if shutil.which("systemctl") and shutil.which("plasmashell"):
        run(["systemctl", "--user", "start", "plasma-plasmashell.service"], timeout=12)
        if not restored_from_backup and shutil.which("qdbus6"):
            time.sleep(3)
            run(["plasma-apply-wallpaperimage", "/usr/share/wallpapers/Next/contents/images/2560x1440.png"])

    msg = "Restored your previous desktop backup." if restored_from_backup else "Reset to clean stock Plasma 6 defaults."
    return {"ok": True, "msg": msg, "log": res["log"]}


def _session_env():
    env = os.environ.copy()
    need = ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR", "XDG_SESSION_TYPE")
    if all(env.get(k) for k in ("DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR")) and (env.get("WAYLAND_DISPLAY") or env.get("DISPLAY")):
        return env
    try:
        r = subprocess.run(["pgrep", "-u", str(os.getuid()), "plasmashell"], capture_output=True, text=True, timeout=3)
        pids = r.stdout.strip().splitlines()
        if pids:
            with open(f"/proc/{pids[0]}/environ", "rb") as f:
                for item in f.read().split(b"\0"):
                    if b"=" in item:
                        k, v = item.decode("utf-8", "ignore").split("=", 1)
                        if k in need and not env.get(k):
                            env[k] = v
    except Exception:
        pass
    return env


def _run_env(cmd, env, timeout=15):
    try:
        return subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=timeout)
    except Exception as e:
        return subprocess.CompletedProcess(cmd, 1, "", str(e))


def run_diagnostic():
    ts = time.strftime("%Y%m%d-%H%M%S")
    desktop_dir = os.path.expanduser("~/Desktop")
    base_dir = desktop_dir if os.path.isdir(desktop_dir) else os.path.expanduser("~")
    diag_dir = os.path.join(base_dir, f"kassadin-diag-{ts}")
    shots_dir = os.path.join(diag_dir, "screenshots")
    cfg_out_dir = os.path.join(diag_dir, "configs")
    os.makedirs(shots_dir, exist_ok=True)
    os.makedirs(cfg_out_dir, exist_ok=True)

    env = _session_env()
    has_spectacle = bool(shutil.which("spectacle"))
    has_qdbus = bool(shutil.which("qdbus6"))
    results = []

    def eval_plasma(js):
        if not has_qdbus:
            return ""
        r = _run_env(["qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", js], env, timeout=8)
        return (r.stdout or "").strip()

    present_types = set()
    if has_qdbus:
        out = eval_plasma(
            "var out=[];"
            "var ps=panels(); for(var i=0;i<ps.length;i++){var ws=ps[i].widgets(); for(var j=0;j<ws.length;j++) out.push(ws[j].type);}"
            "var ds=desktops(); for(var i=0;i<ds.length;i++){var ws=ds[i].widgets(); for(var j=0;j<ws.length;j++) out.push(ws[j].type);}"
            "print(out.join(','));"
        )
        present_types = {x.strip() for x in out.split(",") if x.strip()}

    def set_diag_open(plugin_type, state):
        val = "true" if state else "false"
        js = (
            f"var target='{plugin_type}';"
            "function upd(c){var ws=c.widgets();for(var j=0;j<ws.length;j++){if(!target||ws[j].type===target){ws[j].currentConfigGroup=['General'];ws[j].writeConfig('diagOpen'," + val + ");}}}"
            "var ps=panels();for(var i=0;i<ps.length;i++)upd(ps[i]);"
            "var ds=desktops();for(var i=0;i<ds.length;i++)upd(ds[i]);"
        )
        eval_plasma(js)

    def capture(filename, label):
        path = os.path.join(shots_dir, filename)
        if not has_spectacle:
            results.append({"id": filename, "ok": False, "status": "NO SPECTACLE"})
            return False
        r = _run_env(["spectacle", "-b", "-n", "-f", "-o", path], env, timeout=12)
        ok = r.returncode == 0 and os.path.exists(path)
        results.append({"id": filename, "ok": ok, "status": "CAPTURED" if ok else f"ERR ({r.returncode})"})
        return ok

    def toggle_show_desktop():
        if has_qdbus:
            _run_env(["qdbus6", "org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component.invokeShortcut", "Show Desktop"], env, timeout=5)

    # 1. Clean desktop (temporarily show desktop so windows don't cover widgets)
    set_diag_open("", False)
    toggle_show_desktop()
    time.sleep(0.5)
    capture("01-desktop.png", "Clean Desktop")
    toggle_show_desktop()
    time.sleep(0.3)

    # 2. Launcher menu
    if has_qdbus and "org.kassadin.launcher" in present_types:
        _run_env(["qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.activateLauncherMenu"], env, timeout=5)
        time.sleep(0.6)
        capture("02-launcher.png", "Launcher")
        _run_env(["qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.activateLauncherMenu"], env, timeout=5)
        time.sleep(0.3)

    # 3-7. Panel & desktop plasmoid popups
    walkthrough = [
        ("org.kassadin.controls", "03-controls.png", "CTRL // LUMINOS", False),
        ("org.kassadin.righthud" if "org.kassadin.righthud" in present_types else "org.kassadin.telemetry", "04-telemetry-customize.png", "Telemetry Customize", True),
        ("org.kassadin.topclock", "05-topclock.png", "Top Clock Calendar", False),
        ("org.kassadin.mediadeck", "06-mediadeck.png", "Media Deck", False),
        ("org.kassadin.notifications", "07-notifications.png", "Notifications", False),
    ]
    for ptype, fname, lbl, show_desk in walkthrough:
        if ptype not in present_types:
            results.append({"id": fname, "ok": True, "status": "SKIPPED (NOT ON PANEL)"})
            continue
        if show_desk:
            toggle_show_desktop()
            time.sleep(0.35)
        set_diag_open(ptype, True)
        time.sleep(0.6)
        capture(fname, lbl)
        set_diag_open(ptype, False)
        if show_desk:
            toggle_show_desktop()
        time.sleep(0.25)

    # Collect system specs, configs, and logs
    def cmd_out(cmd, timeout=8):
        r = _run_env(cmd, env, timeout=timeout)
        return (r.stdout or r.stderr or "").strip()

    probe = {"hw": probe_system(), "modules": [{**m, "installed": is_installed(m["id"])} for m in MODULES], "deps": check_deps(), "update": check_git_update()}
    sensors_out = cmd_out(["python3", os.path.join(REPO_DIR, "scripts", "kassadin-sensors.py")])
    tray_out = cmd_out(["python3", os.path.join(REPO_DIR, "scripts", "kassadin-tray.py"), "list"])

    plasmoids_dir = os.path.join(DATA_DIR, "plasma", "plasmoids")
    plasmoid_links = {}
    if os.path.isdir(plasmoids_dir):
        for fn in sorted(os.listdir(plasmoids_dir)):
            fp = os.path.join(plasmoids_dir, fn)
            plasmoid_links[fn] = os.path.realpath(fp) if os.path.islink(fp) else "dir"

    for rel in BACKUP_FILES:
        src = os.path.join(CFG_DIR, rel)
        if os.path.exists(src):
            dst = os.path.join(cfg_out_dir, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst)

    report = {
        "timestamp": ts,
        "diag_dir": diag_dir,
        "session_env": {k: env.get(k, "") for k in ("XDG_SESSION_TYPE", "WAYLAND_DISPLAY", "DISPLAY")},
        "probe": probe,
        "uname": cmd_out(["uname", "-a"]),
        "plasmashell_version": cmd_out(["plasmashell", "--version"]),
        "memory": cmd_out(["free", "-h"]),
        "pci_devices": cmd_out(["sh", "-c", "lspci -nn | grep -iE 'vga|3d|display|audio|network|ethernet|wireless'"]),
        "displays": cmd_out(["kscreen-doctor", "-o"]) if shutil.which("kscreen-doctor") else cmd_out(["xrandr", "--query"]),
        "pipewire": cmd_out(["wpctl", "status"]),
        "sensors": sensors_out,
        "tray": tray_out,
        "plasmoid_links": plasmoid_links,
        "journal_plasmashell": cmd_out(["journalctl", "--user", "-u", "plasma-plasmashell.service", "-n", "80", "--no-pager"]),
        "journal_kwin": cmd_out(["journalctl", "--user", "-u", "plasma-kwin_wayland.service", "-n", "40", "--no-pager"]),
        "screenshots": results,
    }
    with open(os.path.join(diag_dir, "report.json"), "w") as f:
        json.dump(report, f, indent=2)

    txt_lines = [
        f"=== KASSADIN DIAGNOSTIC REPORT // {ts} ===",
        f"HOST: {probe['hw']['user']}@{probe['hw']['host']} | KERNEL: {probe['hw']['kernel']}",
        f"CPU: {probe['hw']['cpu']}",
        f"GPU: {probe['hw']['gpu']}",
        f"SESSION: {report['session_env']}",
        f"PLASMA: {report['plasmashell_version']}",
        f"GIT: {probe['update']}",
        f"MISSING DEPS: {[d['name'] for d in probe['deps'].get('missing', [])]}",
        "",
        "--- MODULES ---",
        *[f"  [{'ON ' if m['installed'] else 'OFF'}] {m['id']}" for m in probe["modules"]],
        "",
        "--- SCREENSHOTS ---",
        *[f"  {s['id']}: {s['status']}" for s in results],
        "",
        "--- SENSORS ---",
        sensors_out,
        "",
        "--- MEMORY ---",
        report["memory"],
        "",
        "--- PCI ---",
        report["pci_devices"],
        "",
        "--- DISPLAYS ---",
        report["displays"],
        "",
        "--- PLASMASHELL JOURNAL (LAST 80) ---",
        report["journal_plasmashell"],
    ]
    report_txt = "\n".join(txt_lines)
    with open(os.path.join(diag_dir, "report.txt"), "w") as f:
        f.write(report_txt)

    archive_path = f"{diag_dir}.tar.gz"
    _run_env(["tar", "-czf", archive_path, "-C", base_dir, os.path.basename(diag_dir)], env, timeout=20)
    results.append({"id": os.path.basename(archive_path), "ok": os.path.exists(archive_path), "status": "PACKAGED" if os.path.exists(archive_path) else "TAR FAILED"})

    return {
        "ok": True,
        "diag_dir": diag_dir,
        "archive": archive_path,
        "results": results,
        "summary": report_txt[:4000],
    }


def self_update():
    st = check_git_update()
    if st["status"] in ("no_git", "no_remote"):
        return {"ok": False, "msg": "No git origin remote configured."}
    installed = [m["id"] for m in MODULES if is_installed(m["id"])]
    r = run(["git", "-C", REPO_DIR, "pull", "--ff-only"], timeout=30)
    if r.returncode != 0:
        return {"ok": False, "msg": r.stderr.strip() or r.stdout.strip()}
    if installed:
        res = subprocess.run(
            ["python3", os.path.abspath(__file__), "--apply-list", ",".join(installed)],
            capture_output=True, text=True, timeout=45,
        )
        try:
            out = json.loads(res.stdout)
            return {"ok": out.get("ok", True), "msg": r.stdout.strip() or "Updated.", "applied": out.get("results", []), "diagnostics": out.get("diagnostics", "")}
        except Exception:
            pass
    return {"ok": True, "msg": r.stdout.strip() or "Updated.", "applied": [], "diagnostics": ""}


HTML_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>KASSADIN // INSTALLER</title>
<style>
  :root{--bg:#121314;--panel:#191B1D;--brd:#2F3236;--txt:#D6D8D2;--mut:#7A7E78;--org:#FF6200;}
  *{box-sizing:border-box;border-radius:0!important;}
  body{margin:0;background:var(--bg);color:var(--txt);font-family:monospace;padding:22px;}
  .top{display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--brd);padding-bottom:12px;margin-bottom:14px;gap:12px;flex-wrap:wrap;}
  .tag{background:var(--org);color:#121314;padding:4px 10px;font-weight:700;letter-spacing:1.5px;}
  .deps{background:#1B1712;border:1px solid #59391A;border-left:3px solid #FF9E2C;padding:10px 14px;margin-bottom:14px;font-size:11px;display:none;justify-content:space-between;align-items:center;gap:12px;}
  .bar{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:16px;align-items:center;}
  button{background:#1B1D20;color:var(--txt);border:1px solid var(--brd);padding:7px 13px;cursor:pointer;font-family:monospace;font-weight:700;font-size:11px;}
  button:hover,button.act{border-color:var(--org);color:var(--org);}
  button.primary{background:var(--org);color:#121314;border-color:var(--org);}
  .sec-head{display:flex;align-items:center;gap:10px;margin:20px 0 10px;color:var(--org);font-size:11px;font-weight:700;letter-spacing:1.4px;}
  .sec-head::after{content:"";flex:1;height:1px;background:var(--brd);}
  .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(310px,1fr));gap:12px;}
  .card{background:var(--panel);border:1px solid var(--brd);padding:13px;display:flex;flex-direction:column;gap:8px;cursor:pointer;user-select:none;transition:border-color 120ms;}
  .card:hover{border-color:#5C605A;}
  .card.sel{border-color:var(--org);background:#1C1916;}
  .row{display:flex;justify-content:space-between;align-items:center;gap:8px;}
  .chk{width:16px;height:16px;border:1px solid var(--brd);background:#121314;display:inline-flex;align-items:center;justify-content:center;font-size:11px;font-weight:700;color:#121314;flex-shrink:0;}
  .card.sel .chk{background:var(--org);border-color:var(--org);}
  .prev{display:grid;grid-template-columns:1fr 1fr;gap:6px;}
  .prev.single{grid-template-columns:1fr;}
  .shot{background:#0D0E10;border:1px solid #26292D;padding:5px;display:flex;flex-direction:column;gap:3px;}
  .shot.aft{border-color:#4A2914;}
  .slbl{font-size:8px;color:var(--mut);display:flex;justify-content:space-between;}
  .shot.aft .slbl{color:var(--org);}
  .sbox{height:46px;display:flex;align-items:center;justify-content:center;overflow:hidden;padding:2px;}
  .prev.single .sbox{height:150px;padding:4px;}
  .sbox img{max-width:100%;max-height:100%;object-fit:contain;display:block;}
  .desc{font-size:11px;color:var(--mut);line-height:1.4;}
  .modal-bg{display:none;position:fixed;inset:0;background:rgba(0,0,0,0.82);z-index:999;align-items:center;justify-content:center;padding:20px;}
  .modal-bg.open{display:flex;}
  .modal{width:min(760px,100%);max-height:86vh;overflow:auto;background:#151719;border:1px solid var(--org);padding:18px;}
</style></head><body>
<div class="top">
  <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap;">
    <span class="tag">KASSADIN // INSTALLER</span>
    <span id="hwLine" style="color:var(--mut);font-size:11px;">Probing…</span>
    <span id="updBadge" style="font-size:11px;display:flex;gap:8px;align-items:center;"></span>
  </div>
</div>
<div id="depsBar" class="deps"></div>
<div class="bar">
  <span style="color:var(--mut);font-size:11px;">CATEGORY:</span>
  <button class="act" onclick="setCat('ALL',this)">ALL</button>
  <button onclick="setCat('VISUAL',this)">VISUAL &amp; THEME</button>
  <button onclick="setCat('WIDGETS',this)">WIDGETS &amp; PANELS</button>
  <button onclick="setCat('SYSTEM',this)">SYSTEM &amp; PERF</button>
  <button onclick="setCat('EXPERIMENTAL',this)">EXPERIMENTAL</button>
  <div style="margin-left:auto;display:flex;gap:8px;">
    <button onclick="runDiagnostic()" style="border-color:#60B280;color:#60B280;">DIAGNOSTIC MODE</button>
    <button onclick="restoreAll()" style="border-color:#D14343;color:#D14343;">RESTORE DEFAULTS</button>
    <button class="primary" onclick="applyNow()">APPLY SELECTED (<span id="selCnt">0</span>)</button>
  </div>
</div>
<div id="sections"></div>

<div id="depModal" class="modal-bg">
  <div class="modal" style="border-color:#FF9E2C;">
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
      <span style="font-weight:700;font-size:12px;color:#FF9E2C;">MISSING DEPENDENCIES FOR SELECTED MODULES</span>
      <button onclick="closeDepModal()" style="padding:3px 9px;font-size:10px;">CANCEL</button>
    </div>
    <div id="depList" style="display:flex;flex-direction:column;gap:6px;margin-bottom:12px;font-size:11px;"></div>
    <div id="depCmdBox" style="background:#101113;border:1px solid var(--brd);padding:10px;margin-bottom:12px;display:flex;justify-content:space-between;align-items:center;gap:8px;">
      <code id="depCmdTxt" style="font-size:11px;color:#FF9E2C;word-break:break-all;"></code>
      <button onclick="copyDepCmd()" style="border-color:#FF9E2C;color:#FF9E2C;flex-shrink:0;">COPY COMMAND</button>
    </div>
    <div style="display:flex;justify-content:flex-end;gap:8px;">
      <button onclick="retryDeps()" style="border-color:#60B280;color:#60B280;">REFRESH / RETRY</button>
      <button class="primary" onclick="closeDepModal(); applyNow(true)">CONTINUE ANYWAY</button>
    </div>
  </div>
</div>

<div id="progModal" class="modal-bg">
  <div class="modal">
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
      <span id="progTitle" style="font-weight:700;font-size:12px;">APPLYING MODULES...</span>
      <span id="progPct" style="color:var(--org);font-weight:700;">0%</span>
    </div>
    <div style="width:100%;height:8px;background:#0D0E10;border:1px solid var(--brd);">
      <div id="progBar" style="width:0%;height:100%;background:var(--org);transition:width 220ms;"></div>
    </div>
    <div id="resList" style="display:grid;grid-template-columns:repeat(auto-fill,minmax(220px,1fr));gap:6px;margin-top:12px;font-size:11px;"></div>
    <div id="diagBox" style="display:none;margin-top:12px;background:#101113;border:1px solid #D14343;padding:10px;">
      <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;">
        <span style="color:#D14343;font-weight:700;font-size:11px;">FAILURE REPORT (PASTE TO FIX)</span>
        <button onclick="copyDiag()" style="padding:3px 10px;font-size:10px;border-color:#D14343;color:#D14343;">COPY REPORT</button>
      </div>
      <pre id="diagPre" style="margin:0;white-space:pre-wrap;font-size:11px;color:#E2B4B4;"></pre>
    </div>
    <div style="display:flex;justify-content:flex-end;margin-top:14px;">
      <button id="modalClose" onclick="closeModal()" style="display:none;">CLOSE</button>
    </div>
  </div>
</div>

<script>
let DATA = null, SEL = new Set(), CAT = 'ALL';
const CAT_LABELS = { VISUAL: '01 // VISUAL & THEME', WIDGETS: '02 // WIDGETS & PANELS', SYSTEM: '03 // SYSTEM & PERFORMANCE', EXPERIMENTAL: '04 // EXPERIMENTAL (NOT RECOMMENDED)' };

const REAL_SHOTS = new Set(['wallpaper','plasmoid-topclock','plasmoid-controls','plasmoid-rail','plasmoid-launcher','plasmoid-telemetry','plasmoid-sysstatus','plasmoid-notifications','plasmoid-stash','plasmoid-nodes','plasmoid-stamp']);

function previewHtml(id, a) {
  if (a && REAL_SHOTS.has(id)) {
    return `<img src="/assets/previews/${id}.png" alt="${id} preview">`;
  }
  const bg = a ? '#121314' : '#232629', brd = a ? '1px solid #2F3236' : '1px solid #4D5359', rad = a ? '0' : '6px', acc = a ? '#FF6200' : '#3DAEE9', txt = a ? '#D6D8D2' : '#EFF0F1';
  switch (id) {
    case 'colors': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-radius:${rad};padding:4px;display:flex;gap:4px;align-items:center"><span style="width:12px;height:12px;background:${acc};border-radius:${rad}"></span><span style="flex:1;height:8px;background:${a?'#1C1E21':'#31363B'};border-radius:${rad}"></span></div>`;
    case 'fonts': return `<div style="font-family:${a?'sans-serif':'serif'};font-size:11px;letter-spacing:${a?'2px':'0'};color:${txt}">${a?'KASSADIN // 01':'System Sans'}</div>`;
    case 'gtk': return `<div style="width:100%;height:38px;background:${bg};border:1px solid ${a?'#FF6200':'#4D5359'};border-radius:${rad};padding:4px;display:flex;flex-direction:column;gap:3px"><div style="height:11px;background:${a?'#993A00':'#3DAEE9'};border-radius:${rad};font-size:7px;color:#fff;padding:1px 4px">SELECTED</div><div style="height:10px;background:${a?'#191B1D':'#31363B'};border-radius:${rad}"></div></div>`;
    case 'icons': return `<div style="display:flex;gap:6px">${[0,1,2].map(i=>`<div style="width:18px;height:14px;background:${a?(i===0?'#FF6200':'#25282C'):'#3DAEE9'};border-radius:${a?'0':'3px'};border:1px solid ${a?'#444':'#5ec0f5'}"></div>`).join('')}</div>`;
    case 'wallpaper': return `<div style="width:100%;height:38px;background:${a?'#121314':'#1e3a5f'};border:${brd};background-image:${a?'linear-gradient(to right,rgba(214,216,210,.08) 1px,transparent 1px),linear-gradient(to bottom,rgba(214,216,210,.08) 1px,transparent 1px)':'none'};background-size:9px 9px"></div>`;
    case 'lockscreen': return a ? `<div style="width:100%;height:38px;display:grid;grid-template-columns:1fr 1fr;border:1px solid #2F3236"><div style="background:#121314;color:#D6D8D2;font-size:8px;display:flex;align-items:center;justify-content:center">15:18</div><div style="background:#D45800;display:flex;align-items:center;padding:4px;gap:2px"><i style="width:3px;height:8px;background:#D6D8D2"></i><i style="width:3px;height:8px;background:#D6D8D2"></i><i style="width:1.5px;height:8px;background:#FF6200"></i></div></div>` : `<div style="width:100%;height:38px;background:#23303d;border-radius:4px;display:flex;align-items:center;justify-content:center;gap:4px"><i style="width:5px;height:5px;border-radius:50%;background:#fff"></i><i style="width:5px;height:5px;border-radius:50%;background:#fff"></i></div>`;
    case 'konsole-fastfetch': return `<div style="width:100%;height:38px;background:${a?'#121314':'#232629'};border:${brd};padding:4px;font-size:7px;color:${a?'#FF6200':'#EFF0F1'}">${a?'[KASSADIN] // ARCH':'user@host:~$'}</div>`;
    case 'plasmoid-topclock': return `<div style="padding:4px 8px;background:${bg};border:${brd};border-radius:${rad};font-size:9px;color:${txt};letter-spacing:${a?'1.5px':'0'}">${a?'2026.12.08  15:30':'3:30 PM'}</div>`;
    case 'plasmoid-controls': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-radius:${rad};padding:4px;display:flex;justify-content:space-between;align-items:center"><span style="font-size:7px;color:${txt}">${a?'CTRL // HOST':'Volume / Net'}</span><span style="padding:1px 5px;background:${acc};color:#121314;font-size:7px;font-weight:700">${a?'MAX':'ON'}</span></div>`;
    case 'plasmoid-rail': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-radius:${rad};display:flex;align-items:center;justify-content:center;gap:5px">${[0,1,2].map(i=>`<div style="width:15px;height:24px;background:#16181A;border:1px solid ${i===0?acc:'#2F3236'};border-radius:${rad};position:relative">${i===0?`<span style="position:absolute;left:0;top:2px;bottom:2px;width:2px;background:${acc}"></span>`:''}</div>`).join('')}</div>`;
    case 'plasmoid-launcher': return `<div style="width:100%;height:38px;background:${bg};border:1px solid ${acc};border-radius:${rad};padding:4px 6px;display:flex;align-items:center;font-size:8px;color:${txt}">${a?'>_ QUERY // APP':'Search...'}</div>`;
    case 'plasmoid-telemetry':
    case 'plasmoid-sysstatus': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-radius:${rad};padding:4px 6px;display:flex;flex-direction:column;justify-content:center;gap:4px"><div style="display:flex;justify-content:space-between;font-size:7px;color:${txt}"><span>${id.includes('tel')?'CPU / GPU':'HEALTH'}</span><span style="color:${acc}">${a?'42%':'OK'}</span></div><div style="display:flex;gap:2px">${Array.from({length:9},(_,i)=>`<i style="flex:1;height:5px;border-radius:${a?'0':'2px'};background:${i<6?acc:'#2A2D31'}"></i>`).join('')}</div></div>`;
    case 'plasmoid-mediadeck': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-radius:${rad};padding:4px 6px;display:flex;justify-content:space-between;align-items:center;font-size:8px;color:${txt}"><span>${a?'MEDIA // TRACK':'Now Playing'}</span><span style="color:${acc}">▶</span></div>`;
    case 'plasmoid-notifications': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-left:3px solid ${acc};border-radius:${rad};padding:4px 6px;font-size:7px;color:${txt}">${a?'NOTIFY // TOAST':'Notification'}</div>`;
    case 'plasmoid-stash': return `<div style="width:52px;height:36px;background:${bg};border:1px solid ${acc};border-radius:${rad};display:flex;align-items:center;justify-content:center;font-size:7px;color:${txt}">${a?'STASH_01':'Folder'}</div>`;
    case 'plasmoid-nodes': return `<div style="width:100%;height:38px;background:${bg};border:${brd};border-radius:${rad};padding:4px 6px;display:flex;justify-content:space-between;align-items:center;font-size:7px;color:${txt}"><span>SERVER-01</span><span style="color:${acc}">${a?'SSH | REMOTE':'Connect'}</span></div>`;
    case 'plasmoid-stamp': return `<div style="width:100%;height:38px;background:#121314;border:${brd};position:relative">${a?'<span style="position:absolute;right:5px;bottom:4px;font-size:7px;color:#FF6200">ARCH // PLASMA 6</span>':'<span style="font-size:7px;color:#555">(empty)</span>'}</div>`;
    case 'system-optimise': return `<div style="width:100%;height:38px;background:${bg};border:1px solid ${a?'#FF6200':'#4D5359'};padding:4px 6px;font-size:7px;color:${txt}"><div style="display:flex;justify-content:space-between"><span>SYSTEM // OPTIMISE</span><span style="color:${a?'#60B280':'#7A7E78'}">${a?'OPTIMAL':'STOCK'}</span></div><div style="margin-top:4px;display:flex;gap:2px">${Array.from({length:13},()=>`<i style="flex:1;height:4px;background:${a?'#FF6200':'#31363B'}"></i>`).join('')}</div></div>`;
    case 'game-boost': return `<div style="width:100%;height:38px;background:${bg};border:1px solid ${a?'#FF6200':'#4D5359'};padding:4px 6px;font-size:7px;color:${txt}"><div style="display:flex;justify-content:space-between"><span>SYSTEM // OPTIMISE</span><span style="color:${a?'#60B280':'#7A7E78'}">${a?'OPTIMAL':'STOCK'}</span></div><div style="display:flex;justify-content:space-between;margin-top:3px;color:${a?'#FF6200':'#7A7E78'}"><span>GAME // TARGET BOOST</span><span>${a?'SCX_LAVD':'DEFAULT'}</span></div></div>`;
    case 'kwin-nudge': return `<div style="width:100%;height:38px;background:#101113;border:1px solid #26292D;padding:3px;display:grid;grid-template-columns:1fr 1fr;gap:3px"><div style="border:1px solid ${acc};border-radius:${rad}"></div><div style="display:grid;grid-template-rows:1fr 1fr;gap:2px"><div style="border:1px solid #3A3D42"></div><div style="border:1px solid #3A3D42"></div></div></div>`;
    default: return `<div style="font-size:8px;color:${acc}">${a?'256q (5.3ms)':'1024q (21.3ms)'}</div>`;
  }
}

async function load() {
  DATA = await (await fetch('/api/state')).json();
  document.getElementById('hwLine').textContent = `${DATA.hw.user}@${DATA.hw.host} • ${DATA.hw.cpu} • ${DATA.hw.gpu} • ${DATA.hw.kernel}`;
  const u = DATA.update || {};
  const ub = document.getElementById('updBadge');
  if (u.status === 'update_available') {
    ub.innerHTML = `<span style="color:var(--org);font-weight:700;">UPDATE (${u.behind})</span><button class="act" onclick="pullUpdate()" style="padding:3px 9px;font-size:10px;">PULL &amp; RE-APPLY</button>`;
  } else if (u.status === 'up_to_date') {
    ub.innerHTML = `<span style="color:#60B280;">UP TO DATE (${u.local})</span>`;
  }
  const db = document.getElementById('depsBar');
  if (DATA.deps && DATA.deps.missing && DATA.deps.missing.length > 0) {
    db.style.display = 'flex';
    const names = DATA.deps.missing.map(d => d.name).join(', ');
    db.innerHTML = `<span><b>OPTIONAL DEPENDENCIES MISSING:</b> ${names}</span>` +
      (DATA.deps.install_cmd ? `<button onclick="navigator.clipboard?.writeText('${DATA.deps.install_cmd}')" style="border-color:#FF9E2C;color:#FF9E2C;padding:4px 10px;">COPY INSTALL CMD</button>` : '');
  } else {
    db.style.display = 'none';
  }
  SEL = new Set(DATA.modules.filter(m => m.installed).map(m => m.id));
  render();
}
function setCat(c, btn) {
  CAT = c;
  document.querySelectorAll('.bar button').forEach(b => { if (!b.classList.contains('primary') && !b.style.color) b.classList.remove('act'); });
  if (btn) btn.classList.add('act');
  render();
}
function toggle(id) {
  if (SEL.has(id)) SEL.delete(id); else SEL.add(id);
  render();
}
function render() {
  document.getElementById('selCnt').textContent = SEL.size;
  const root = document.getElementById('sections'); root.innerHTML = '';
  const cats = CAT === 'ALL' ? ['VISUAL', 'WIDGETS', 'SYSTEM', 'EXPERIMENTAL'] : [CAT];
  cats.forEach(cat => {
    const items = DATA.modules.filter(m => m.cat === cat);
    if (!items.length) return;
    const h = document.createElement('div'); h.className = 'sec-head'; h.textContent = CAT_LABELS[cat];
    root.appendChild(h);
    const g = document.createElement('div'); g.className = 'grid';
    items.forEach(m => {
      const on = SEL.has(m.id);
      const c = document.createElement('div'); c.className = 'card' + (on ? ' sel' : '');
      c.onclick = () => toggle(m.id);
      const isAdditive = (m.cat === 'WIDGETS' || m.id === 'wallpaper' || m.id === 'game-boost' || m.id === 'system-optimise');
      const prevBlock = isAdditive
        ? `<div class="prev single"><div class="shot aft"><div class="slbl"><span>PREVIEW</span><span>KASSADIN</span></div><div class="sbox">${previewHtml(m.id, true)}</div></div></div>`
        : `<div class="prev"><div class="shot"><div class="slbl"><span>BEFORE</span><span>STOCK</span></div><div class="sbox">${previewHtml(m.id, false)}</div></div><div class="shot aft"><div class="slbl"><span>AFTER</span><span>KASSADIN</span></div><div class="sbox">${previewHtml(m.id, true)}</div></div></div>`;
      c.innerHTML = `
        <div class="row">
          <div style="display:flex;align-items:center;gap:8px;"><span class="chk">${on ? '✓' : ''}</span><b>${m.name}</b></div>
          <span style="font-size:10px;color:${m.installed?'#60B280':'#7A7E78'}">${m.installed?'INSTALLED':'NOT INSTALLED'}</span>
        </div>
        ${prevBlock}
        <div class="desc">${m.desc}</div>`;
      g.appendChild(c);
    });
    root.appendChild(g);
  });
}
function startProgress(label) {
  document.getElementById('progModal').classList.add('open');
  document.getElementById('progTitle').textContent = label;
  document.getElementById('progPct').textContent = '35%';
  document.getElementById('progBar').style.width = '35%';
  document.getElementById('resList').innerHTML = '';
  document.getElementById('diagBox').style.display = 'none';
  document.getElementById('modalClose').style.display = 'none';
}
function closeModal() { document.getElementById('progModal').classList.remove('open'); }
function copyDiag() { navigator.clipboard?.writeText(document.getElementById('diagPre').textContent).catch(() => {}); }
function showReport(res) {
  document.getElementById('progBar').style.width = '100%';
  document.getElementById('progPct').textContent = '100%';
  document.getElementById('modalClose').style.display = 'inline-block';
  const rs = res.results || [];
  const okCnt = rs.filter(x => x.ok).length, failCnt = rs.length - okCnt;
  document.getElementById('progTitle').textContent =
    failCnt === 0 ? `COMPLETE // ${okCnt} SUCCEEDED // 0 FAILED` : `COMPLETE // ${okCnt} OK // ${failCnt} FAILED`;
  document.getElementById('resList').innerHTML = rs.map(x =>
    `<div style="padding:4px 8px;border:1px solid ${x.ok?'#26382E':'#D14343'};background:#121314;display:flex;justify-content:space-between;"><span>${x.id}</span><span style="color:${x.ok?'#60B280':'#D14343'};font-weight:700;">${x.status}</span></div>`
  ).join('');
  const db = document.getElementById('diagBox');
  if (res.diagnostics && res.diagnostics.trim()) {
    db.style.display = 'block';
    document.getElementById('diagPre').textContent = res.diagnostics;
  } else {
    db.style.display = 'none';
  }
}
function selectedMissingDeps() {
  const all = (DATA && DATA.deps && DATA.deps.all_missing) ? DATA.deps.all_missing : [];
  return all.filter(d => (d.modules || []).some(m => SEL.has(m)));
}
function closeDepModal() { document.getElementById('depModal').classList.remove('open'); }
function copyDepCmd() { navigator.clipboard?.writeText(document.getElementById('depCmdTxt').textContent).catch(() => {}); }
function showDepModal(miss) {
  document.getElementById('depList').innerHTML = miss.map(d =>
    `<div style="padding:6px 10px;background:#121314;border:1px solid #59391A;display:flex;justify-content:space-between;gap:10px;"><span><b style="color:#FF9E2C;">${d.name}</b> — ${d.why}</span><span style="color:var(--mut);">${d.modules.filter(m=>SEL.has(m)).join(', ')}</span></div>`
  ).join('');
  const pkgs = miss.map(d => d.name).join(' ');
  const mgr = (DATA.deps && DATA.deps.pkg_mgr) ? DATA.deps.pkg_mgr : '';
  document.getElementById('depCmdTxt').textContent = mgr ? (mgr + pkgs) : pkgs;
  document.getElementById('depModal').classList.add('open');
}
async function retryDeps() {
  await load();
  const miss = selectedMissingDeps();
  if (miss.length === 0) {
    closeDepModal();
    applyNow(true);
  } else {
    showDepModal(miss);
  }
}
async function applyNow(force) {
  if (!force) {
    const miss = selectedMissingDeps();
    if (miss.length > 0) {
      showDepModal(miss);
      return;
    }
  }
  startProgress('APPLYING MODULES & RESTARTING PLASMA...');
  const res = await (await fetch('/api/apply', {method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify({selected:[...SEL]})})).json();
  showReport(res);
  load();
}
async function pullUpdate() {
  startProgress('PULLING FROM GITHUB & RE-APPLYING...');
  const res = await (await fetch('/api/update', {method:'POST'})).json();
  showReport({ok: res.ok, results: res.applied || [], diagnostics: res.diagnostics || (res.ok ? '' : res.msg)});
  load();
}
async function restoreAll() {
  if (!confirm('Remove all KASSADIN modules and restore stock Plasma defaults?')) return;
  startProgress('RESTORING STOCK PLASMA DEFAULTS...');
  const res = await (await fetch('/api/restore', {method:'POST'})).json();
  SEL.clear();
  showReport({ok: res.ok, results: (res.log||[]).map(s => ({id:s, ok:!s.startsWith('FAILED'), status:s.split(':')[0]})), diagnostics: ''});
  load();
}
async function runDiagnostic() {
  startProgress('RUNNING DIAGNOSTIC WALKTHROUGH (CAPTURING UI & SPECS)...');
  const res = await (await fetch('/api/diagnose', {method:'POST'})).json();
  showReport({ok: res.ok, results: res.results || [], diagnostics: `BUNDLE: ${res.archive || res.diag_dir}\n\n${res.summary || ''}`});
}
load();
</script></body></html>"""


def serve_web(port):
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/assets/previews/"):
                fn = os.path.basename(self.path.split("?", 1)[0])
                fp = os.path.join(REPO_DIR, "assets", "previews", fn)
                if fn.endswith(".png") and os.path.isfile(fp):
                    self.send_response(200)
                    self.send_header("Content-Type", "image/png")
                    self.end_headers()
                    with open(fp, "rb") as f:
                        self.wfile.write(f.read())
                else:
                    self.send_response(404)
                    self.end_headers()
            elif self.path == "/api/state":
                mods = [{**m, "installed": is_installed(m["id"])} for m in MODULES]
                body = json.dumps({"hw": probe_system(), "modules": mods, "update": check_git_update(), "deps": check_deps()}).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(body)
            else:
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write(HTML_PAGE.encode())

        def do_POST(self):
            if self.path == "/api/apply":
                ln = int(self.headers.get("Content-Length", "0"))
                data = json.loads(self.rfile.read(ln) or "{}")
                res = apply_modules(data.get("selected", []))
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(res).encode())
            elif self.path == "/api/update":
                res = self_update()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(res).encode())
            elif self.path == "/api/restore":
                res = restore_defaults()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(res).encode())
            elif self.path == "/api/diagnose":
                res = run_diagnostic()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(json.dumps(res).encode())

        def log_message(self, *args):
            pass

    socketserver.TCPServer.allow_reuse_address = True
    httpd = None
    for p in list(range(port, port + 15)) + [0]:
        try:
            httpd = socketserver.TCPServer(("127.0.0.1", p), Handler)
            port = httpd.server_address[1]
            break
        except OSError:
            continue
    with httpd:
        url = f"http://127.0.0.1:{port}"
        print(f"KASSADIN Control Center running at {url}")
        webbrowser.open(url)
        httpd.serve_forever()


def main():
    ap = argparse.ArgumentParser(description="KASSADIN Modular Installer & Control Center")
    ap.add_argument("--probe", action="store_true", help="Print detected hardware & module status")
    ap.add_argument("--check-update", action="store_true", help="Check GitHub/origin for new commits")
    ap.add_argument("--self-update", action="store_true", help="Pull updates and re-apply installed modules")
    ap.add_argument("--restore", action="store_true", help="Remove all KASSADIN modules and restore stock defaults")
    ap.add_argument("--diagnose", action="store_true", help="Capture UI screenshots, system specs, configs, and logs")
    ap.add_argument("--apply-list", help="Comma-separated list of module IDs to apply")
    ap.add_argument("--port", type=int, default=8765, help="Web UI port")
    args = ap.parse_args()

    if args.probe:
        mods = [{**m, "installed": is_installed(m["id"])} for m in MODULES]
        print(json.dumps({"hw": probe_system(), "modules": mods, "update": check_git_update(), "deps": check_deps()}, indent=2))
    elif args.check_update:
        print(json.dumps(check_git_update(), indent=2))
    elif args.self_update:
        print(json.dumps(self_update(), indent=2))
    elif args.restore:
        print(json.dumps(restore_defaults(), indent=2))
    elif args.diagnose:
        print(json.dumps(run_diagnostic(), indent=2))
    elif args.apply_list is not None:
        ids = [x.strip() for x in args.apply_list.split(",") if x.strip()]
        print(json.dumps(apply_modules(ids), indent=2))
    else:
        serve_web(args.port)


if __name__ == "__main__":
    main()
