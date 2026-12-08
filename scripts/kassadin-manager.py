#!/usr/bin/env python3
"""KASSADIN Graphic Realism — Modular Control Center & Hardware-Portable Installer."""
import argparse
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
    {"id": "plasmoid-topclock", "name": "Top Clock & Calendar", "cat": "WIDGETS", "desc": "Fixed-width Chakra Petch clock & calendar popup centered in the top bar."},
    {"id": "plasmoid-controls", "name": "CTRL + Game Target Boost", "cat": "WIDGETS", "desc": "Audio/BT/Network drawer + 3-step Window-Targeted Game Boost & LatencyMon."},
    {"id": "plasmoid-rail", "name": "Left Dock Rail & Tray", "cat": "WIDGETS", "desc": "Middle-left vertical app rail with window slices and auto-detected default apps."},
    {"id": "plasmoid-launcher", "name": "KASSADIN Launcher + Uninstaller", "cat": "WIDGETS", "desc": "Spotlight search with right-click uninstall & Installed Apps batch tab."},
    {"id": "plasmoid-telemetry", "name": "SYS // TELEMETRY HUD", "cat": "WIDGETS", "desc": "12-segment CPU/GPU/MEM/DISK/NET/USB HUD with +90° vertical collapse."},
    {"id": "plasmoid-sysstatus", "name": "SYS // HEALTH Monitor", "cat": "WIDGETS", "desc": "Boot time, NVMe SMART health, failed systemd units, inline sudo updater."},
    {"id": "plasmoid-mediadeck", "name": "MEDIA // DECK", "cat": "WIDGETS", "desc": "Auto-hiding MPRIS strip with progress hairline & sink switcher."},
    {"id": "plasmoid-notifications", "name": "Notifications & DND", "cat": "WIDGETS", "desc": "Top-right 0px floating toasts with Wayland zero-height crash guard."},
    {"id": "plasmoid-stash", "name": "Desktop Stash Folder", "cat": "WIDGETS", "desc": "Collapsible desktop file stash tile."},
    {"id": "plasmoid-stamp", "name": "Wallpaper Stamp", "cat": "WIDGETS", "desc": "Bottom-right architectural ARCH // PLASMA 6 & live kernel watermark."},
    {"id": "kwin-nudge", "name": "KWin Spatial Grid & Dock", "cat": "SYSTEM", "desc": "2..N spatial window grid, edge docking, slot restore, TopLeft Overview."},
    {"id": "pipewire-lowlat", "name": "PipeWire 256q + BT Guard", "cat": "SYSTEM", "desc": "Sets PipeWire default quantum to 256 (~5.3ms) & prevents BT call-mode drop."},
]


def run(cmd, timeout=15):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception as e:
        return subprocess.CompletedProcess(cmd, 1, "", str(e))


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
    gpu = "None / Headless"
    for line in run(["lspci"]).stdout.splitlines():
        if any(k in line for k in ("VGA", "3D controller", "Display controller")):
            gpu = line.split(":", 2)[-1].strip()
            break
    return {
        "host": host,
        "user": os.environ.get("USER", "user"),
        "kernel": kernel,
        "cpu": cpu,
        "gpu": gpu,
        "has_plasma": shutil.which("plasmashell") is not None,
        "has_pw": shutil.which("pw-metadata") is not None,
        "has_bt": bool(run(["pactl", "list", "cards"]).stdout.count("bluez_card")) if shutil.which("pactl") else False,
        "repo": REPO_DIR,
    }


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
        name = "org.kassadin." + mid.split("-", 1)[1]
        return os.path.exists(os.path.join(DATA_DIR, "plasma/plasmoids", name))
    if mid == "kwin-nudge":
        return os.path.exists(os.path.join(DATA_DIR, "kwin/scripts/kassadin-smart-nudge"))
    if mid == "lockscreen":
        return os.path.exists(os.path.join(DATA_DIR, "plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreen.qml"))
    if mid == "konsole-fastfetch":
        return os.path.exists(os.path.join(CFG_DIR, "fastfetch/config.jsonc"))
    if mid == "pipewire-lowlat":
        return os.path.exists(os.path.join(CFG_DIR, "pipewire/pipewire.conf.d/99-kassadin-lowlatency.conf"))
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


def remove_path(dst):
    if os.path.islink(dst):
        os.unlink(dst)
    elif os.path.isdir(dst):
        shutil.rmtree(dst)
    elif os.path.exists(dst):
        os.remove(dst)


def apply_modules(selected_ids):
    ensure_link(REPO_DIR, os.path.join(DATA_DIR, "kassadin"))
    sel = set(selected_ids)
    log = []
    results = []
    diag_lines = []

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
                    shutil.copy2(os.path.join(REPO_DIR, "color-schemes/KassadinQuiet.colors"), dst)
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
                if en:
                    r = run(["plasma-apply-wallpaperimage", os.path.join(REPO_DIR, "wallpaper/kassadin-obsidian-1440p.svg")])
                    if r.returncode != 0:
                        ok = False
                        detail = r.stderr.strip() or r.stdout.strip()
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
                if shutil.which("qdbus6"):
                    run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
            elif mid == "konsole-fastfetch":
                dst = os.path.join(CFG_DIR, "fastfetch/config.jsonc")
                if en:
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    shutil.copy2(os.path.join(REPO_DIR, "fastfetch/config.jsonc"), dst)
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
        except Exception as exc:
            ok = False
            detail = str(exc)

        status_str = ("APPLIED" if en else "REMOVED") if ok else "FAILED"
        log.append(f"{status_str}: {mid}" + (f" ({detail})" if detail else ""))
        results.append({"id": mid, "name": m["name"], "ok": ok, "status": status_str, "detail": detail})
        if not ok:
            diag_lines.append(f"[{mid}] {detail}")

    # Apply Plasma panels & desktop widgets layout dynamically for any resolution
    if shutil.which("plasmashell") and shutil.which("qdbus6"):
        if shutil.which("kbuildsycoca6"):
            run(["kbuildsycoca6"])
        if shutil.which("systemctl"):
            run(["systemctl", "--user", "restart", "plasma-plasmashell.service"], timeout=12)
            time.sleep(3)
        want_left = [p for m, p in [("plasmoid-rail", "org.kassadin.rail"), ("plasmoid-launcher", "org.kassadin.launcher")] if m in sel]
        want_top = [p for m, p in [
            ("plasmoid-controls", "org.kassadin.controls"),
            ("plasmoid-topclock", "org.kassadin.topclock"),
            ("plasmoid-mediadeck", "org.kassadin.mediadeck"),
            ("plasmoid-notifications", "org.kassadin.notifications"),
        ] if m in sel]
        want_desk = [p for m, p in [
            ("plasmoid-telemetry", "org.kassadin.telemetry"),
            ("plasmoid-sysstatus", "org.kassadin.sysstatus"),
            ("plasmoid-stamp", "org.kassadin.stamp"),
            ("plasmoid-stash", "org.kassadin.stash"),
        ] if m in sel]
        if want_left or want_top or want_desk:
            js = f"""
var g = screenGeometry(0);
var wantLeft = {json.dumps(want_left)};
var wantTop = {json.dumps(want_top)};
var wantDesk = {json.dumps(want_desk)};
var existing = panels();
if (wantLeft.length > 0 || wantTop.length > 0) {{
    for (var i = existing.length - 1; i >= 0; i--) {{
        existing[i].remove();
    }}
    if (wantLeft.length > 0) {{
        var lp = new Panel;
        lp.location = "left";
        lp.height = 48;
        lp.addWidget("org.kde.plasma.panelspacer");
        if (wantLeft.indexOf("org.kassadin.rail") !== -1) {{
            lp.addWidget("org.kassadin.rail");
            lp.addWidget("org.kde.plasma.panelspacer");
        }}
        if (wantLeft.indexOf("org.kassadin.launcher") !== -1) {{
            lp.addWidget("org.kassadin.launcher");
        }}
    }}
    if (wantTop.length > 0) {{
        var tp = new Panel;
        tp.location = "top";
        tp.height = 36;
        if (wantLeft.length > 0) {{
            tp.alignment = "right";
            tp.minimumLength = Math.max(400, g.width - 48);
            tp.maximumLength = Math.max(400, g.width - 48);
        }}
        if (wantTop.indexOf("org.kassadin.controls") !== -1) tp.addWidget("org.kassadin.controls");
        tp.addWidget("org.kde.plasma.pager");
        tp.addWidget("org.kde.plasma.panelspacer");
        if (wantTop.indexOf("org.kassadin.topclock") !== -1) tp.addWidget("org.kassadin.topclock");
        tp.addWidget("org.kde.plasma.panelspacer");
        if (wantTop.indexOf("org.kassadin.mediadeck") !== -1) tp.addWidget("org.kassadin.mediadeck");
        if (wantTop.indexOf("org.kassadin.notifications") !== -1) tp.addWidget("org.kassadin.notifications");
    }}
}}
var d = desktops()[0];
if (d) {{
    var dws = d.widgets();
    for (var i = dws.length - 1; i >= 0; i--) {{
        if (dws[i].type.indexOf("org.kassadin.") === 0 && wantDesk.indexOf(dws[i].type) === -1) {{
            dws[i].remove();
        }}
    }}
    dws = d.widgets();
    var present = {{}};
    for (var i = 0; i < dws.length; i++) present[dws[i].type] = true;
    var pos = {{
        "org.kassadin.telemetry": [Math.max(64, g.width - 420), 64, 352, 240],
        "org.kassadin.sysstatus": [Math.max(64, g.width - 420), 320, 352, 420],
        "org.kassadin.stamp":     [Math.max(64, g.width - 468), Math.max(80, g.height - 110), 380, 56],
        "org.kassadin.stash":     [72, 48, 112, 80]
    }};
    for (var k = 0; k < wantDesk.length; k++) {{
        var t = wantDesk[k];
        if (!present[t]) {{
            var p = pos[t];
            d.addWidget(t, p[0], p[1], p[2], p[3]);
        }}
    }}
}}
"""
            r = run(["qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", js], timeout=15)
            layout_ok = (r.returncode == 0)
            log.append("PLASMA LAYOUT: " + ("APPLIED" if layout_ok else r.stderr.strip()))
            if not layout_ok:
                diag_lines.append("[plasma-layout] " + r.stderr.strip())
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
    res = apply_modules([])
    if shutil.which("plasma-apply-colorscheme"):
        run(["plasma-apply-colorscheme", "BreezeDark"])
    if shutil.which("kwriteconfig6"):
        run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "plasmarc"), "--group", "Theme", "--key", "name", "default"])
        run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "Compositing", "--key", "LatencyPolicy", "--delete"])
        run(["kwriteconfig6", "--file", os.path.join(CFG_DIR, "kwinrc"), "--group", "Compositing", "--key", "AllowTearing", "--delete"])
    if shutil.which("qdbus6"):
        run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
    if shutil.which("systemctl") and shutil.which("plasmashell"):
        run(["systemctl", "--user", "restart", "plasma-plasmashell.service"], timeout=10)
    return {"ok": True, "msg": "Restored stock Plasma defaults.", "log": res["log"]}


def self_update():
    st = check_git_update()
    if st["status"] in ("no_git", "no_remote"):
        return {"ok": False, "msg": "No git origin remote configured."}
    installed = [m["id"] for m in MODULES if is_installed(m["id"])]
    r = run(["git", "-C", REPO_DIR, "pull", "--ff-only"], timeout=30)
    if r.returncode != 0:
        return {"ok": False, "msg": r.stderr.strip() or r.stdout.strip()}
    # Re-exec self so newly pulled layout/module code runs
    sel_args = []
    if installed:
        res = subprocess.run(
            ["python3", os.path.abspath(__file__), "--apply-list", ",".join(installed)],
            capture_output=True, text=True, timeout=45,
        )
        try:
            out = json.loads(res.stdout)
            return {"ok": True, "msg": r.stdout.strip() or "Updated & re-applied.", "applied": out.get("log", [])}
        except Exception:
            pass
    return {"ok": True, "msg": r.stdout.strip() or "Updated.", "applied": []}


HTML_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>KASSADIN // MODULAR INSTALLER</title>
<style>
  :root{--bg:#121314;--panel:#191B1D;--brd:#2F3236;--txt:#D6D8D2;--mut:#7A7E78;--org:#FF6200;}
  *{box-sizing:border-box;border-radius:0!important;}
  body{margin:0;background:var(--bg);color:var(--txt);font-family:monospace;padding:24px;}
  .top{display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--brd);padding-bottom:14px;margin-bottom:16px;gap:12px;flex-wrap:wrap;}
  .tag{background:var(--org);color:#121314;padding:4px 10px;font-weight:700;letter-spacing:1.5px;}
  .hw{background:var(--panel);border:1px solid var(--brd);border-left:3px solid var(--org);padding:12px 16px;margin-bottom:16px;font-size:12px;line-height:1.6;}
  .bar{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:18px;align-items:center;}
  button{background:#1B1D20;color:var(--txt);border:1px solid var(--brd);padding:7px 14px;cursor:pointer;font-family:monospace;font-weight:700;}
  button:hover,button.act{border-color:var(--org);color:var(--org);}
  button.primary{background:var(--org);color:#121314;border-color:var(--org);}
  .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(310px,1fr));gap:14px;}
  .card{background:var(--panel);border:1px solid var(--brd);padding:14px;display:flex;flex-direction:column;gap:8px;cursor:pointer;user-select:none;transition:border-color 120ms;}
  .card:hover{border-color:#5C605A;}
  .card.sel{border-color:var(--org);background:#1C1916;}
  .row{display:flex;justify-content:space-between;align-items:center;gap:8px;}
  .chk{width:16px;height:16px;border:1px solid var(--brd);background:#121314;display:inline-flex;align-items:center;justify-content:center;font-size:11px;font-weight:700;color:#121314;flex-shrink:0;}
  .card.sel .chk{background:var(--org);border-color:var(--org);}
  .prev{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin:2px 0;}
  .shot{background:#0D0E10;border:1px solid #26292D;padding:6px;display:flex;flex-direction:column;gap:4px;}
  .shot.aft{border-color:#4A2914;}
  .slbl{font-size:9px;color:var(--mut);display:flex;justify-content:space-between;}
  .shot.aft .slbl{color:var(--org);}
  .sbox{height:48px;display:flex;align-items:center;justify-content:center;overflow:hidden;}
  .desc{font-size:11px;color:var(--mut);line-height:1.4;}
  #out{margin-top:16px;background:#0D0E10;border:1px solid var(--brd);padding:10px;font-size:11px;white-space:pre-wrap;display:none;}
</style></head><body>
<div class="top">
  <div style="display:flex;gap:12px;align-items:center;">
    <span class="tag">KASSADIN // INSTALLER</span>
    <span id="updBadge" style="font-size:11px;display:flex;gap:8px;align-items:center;"></span>
  </div>
  <span id="host" style="color:var(--mut);font-size:12px;"></span>
</div>
<div class="hw" id="hw">Probing hardware…</div>
<div class="bar">
  <span style="color:var(--mut)">FILTER:</span>
  <button class="act" onclick="setCat('ALL',this)">ALL</button>
  <button onclick="setCat('VISUAL',this)">VISUAL / THEME</button>
  <button onclick="setCat('WIDGETS',this)">WIDGETS / PANELS</button>
  <button onclick="setCat('SYSTEM',this)">SYSTEM / PERF</button>
  <div style="margin-left:auto;display:flex;gap:8px;">
    <button onclick="restoreAll()" style="border-color:#D14343;color:#D14343;">RESTORE DEFAULTS</button>
    <button class="primary" onclick="applyNow()">APPLY SELECTED (<span id="selCnt">0</span>)</button>
  </div>
</div>
<div class="grid" id="grid"></div>
<div id="progWrap" style="display:none;margin-top:18px;background:#191B1D;border:1px solid var(--brd);padding:14px;">
  <div style="display:flex;justify-content:space-between;font-size:11px;margin-bottom:8px;">
    <span id="progTitle">APPLYING MODULES...</span>
    <span id="progPct" style="color:var(--org);font-weight:700;">0%</span>
  </div>
  <div style="width:100%;height:8px;background:#101113;border:1px solid var(--brd);">
    <div id="progBar" style="width:0%;height:100%;background:var(--org);transition:width 220ms;"></div>
  </div>
  <div id="resList" style="display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));gap:6px;margin-top:12px;font-size:11px;"></div>
  <div id="diagBox" style="display:none;margin-top:12px;background:#101113;border:1px solid #D14343;padding:10px;">
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;">
      <span style="color:#D14343;font-weight:700;font-size:11px;">FAILURE DIAGNOSTIC REPORT (PASTE TO FIX)</span>
      <button onclick="copyDiag()" style="padding:3px 10px;font-size:10px;border-color:#D14343;color:#D14343;">COPY REPORT</button>
    </div>
    <pre id="diagPre" style="margin:0;white-space:pre-wrap;font-size:11px;color:#E2B4B4;"></pre>
  </div>
</div>
<script>
let DATA = null, SEL = new Set(), CAT = 'ALL';

function previewHtml(id, after) {
  const bg = after ? '#121314' : '#232629';
  const brd = after ? '1px solid #2F3236' : '1px solid #4D5359';
  const rad = after ? '0px' : '6px';
  const acc = after ? '#FF6200' : '#3DAEE9';
  const txt = after ? '#D6D8D2' : '#EFF0F1';
  if (id === 'lockscreen') {
    return after
      ? `<div style="width:100%;height:42px;display:grid;grid-template-columns:1fr 1fr;border:1px solid #2F3236"><div style="background:#121314;display:flex;align-items:center;justify-content:center;font-size:8px;color:#D6D8D2">14:02</div><div style="background:#D45800;display:flex;align-items:center;padding:4px;gap:2px"><i style="width:3px;height:8px;background:#D6D8D2"></i><i style="width:3px;height:8px;background:#D6D8D2"></i><i style="width:3px;height:8px;background:#D6D8D2"></i><i style="width:1.5px;height:8px;background:#FF6200"></i></div></div>`
      : `<div style="width:100%;height:42px;background:#23303d;border-radius:4px;display:flex;align-items:center;justify-content:center;gap:4px"><i style="width:5px;height:5px;border-radius:50%;background:#fff"></i><i style="width:5px;height:5px;border-radius:50%;background:#fff"></i><i style="width:5px;height:5px;border-radius:50%;background:#fff"></i></div>`;
  }
  if (id === 'plasmoid-telemetry' || id === 'plasmoid-sysstatus') {
    return `<div style="width:100%;height:42px;background:${bg};border:${brd};border-radius:${rad};padding:4px 6px;display:flex;flex-direction:column;justify-content:center;gap:4px;color:${txt}"><div style="display:flex;justify-content:space-between;font-size:8px"><span>${id.includes('tel')?'CPU':'SYS'}</span><span style="color:${acc}">${after?'42%':'OK'}</span></div><div style="display:flex;gap:2px">${Array.from({length:10},(_,i)=>`<i style="flex:1;height:5px;border-radius:${after?'0':'2px'};background:${i<6?acc:'#2A2D31'}"></i>`).join('')}</div></div>`;
  }
  if (id === 'plasmoid-rail') {
    return `<div style="width:100%;height:42px;background:${bg};border:${brd};border-radius:${rad};display:flex;align-items:center;justify-content:center;gap:5px">${[0,1,2].map(i=>`<div style="width:16px;height:26px;background:#16181A;border:1px solid ${i===0?acc:'#2F3236'};border-radius:${rad};position:relative">${i===0?`<span style="position:absolute;left:0;top:2px;bottom:2px;width:2px;background:${acc}"></span>`:''}</div>`).join('')}</div>`;
  }
  if (id === 'colors' || id === 'gtk') {
    return `<div style="width:100%;height:42px;background:${bg};border:1px solid ${after?'#FF6200':'#4D5359'};border-radius:${rad};padding:4px;display:flex;flex-direction:column;gap:3px"><div style="height:10px;background:${after?'#1E2023':'#31363B'};border-radius:${rad}"></div><div style="height:11px;background:${after?'#993A00':'#3DAEE9'};border-radius:${rad}"></div></div>`;
  }
  if (id === 'wallpaper' || id === 'plasmoid-stamp') {
    return `<div style="width:100%;height:42px;background:${after?'#121314':'#1e293b'};border:${brd};background-image:${after?'linear-gradient(to right,rgba(214,216,210,.06) 1px,transparent 1px),linear-gradient(to bottom,rgba(214,216,210,.06) 1px,transparent 1px)':'none'};background-size:10px 10px;position:relative">${after?'<span style="position:absolute;right:4px;bottom:3px;font-size:7px;color:#FF6200">ARCH // 6</span>':''}</div>`;
  }
  return `<div style="width:100%;height:42px;background:${bg};border:${brd};border-radius:${rad};padding:5px 7px;display:flex;flex-direction:column;justify-content:space-between"><div style="display:flex;justify-content:space-between;align-items:center"><span style="font-size:8px;color:${txt}">${id.replace('plasmoid-','').toUpperCase()}</span><span style="width:6px;height:6px;background:${acc};border-radius:${after?'0':'50%'}"></span></div><div style="height:3px;width:${after?'75%':'50%'};background:${acc};border-radius:${rad}"></div></div>`;
}

async function load() {
  DATA = await (await fetch('/api/state')).json();
  document.getElementById('host').textContent = DATA.hw.user + '@' + DATA.hw.host + ' // ' + DATA.hw.kernel;
  const u = DATA.update || {};
  const ub = document.getElementById('updBadge');
  if (u.status === 'update_available') {
    ub.innerHTML = `<span style="color:var(--org);font-weight:700;">NEW UPDATE (${u.behind})</span><button class="act" onclick="pullUpdate()" style="padding:3px 10px;font-size:10px;">PULL &amp; RE-APPLY</button>`;
  } else if (u.status === 'up_to_date') {
    ub.innerHTML = `<span style="color:#60B280;">UP TO DATE (${u.local})</span>`;
  }
  document.getElementById('hw').innerHTML =
    `<b>CPU:</b> ${DATA.hw.cpu} &nbsp;|&nbsp; <b>GPU:</b> ${DATA.hw.gpu}<br><b>SYSTEM:</b> Plasma=${DATA.hw.has_plasma} | PipeWire=${DATA.hw.has_pw} | Bluetooth=${DATA.hw.has_bt}`;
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
  const g = document.getElementById('grid'); g.innerHTML = '';
  DATA.modules.filter(m => CAT === 'ALL' || m.cat === CAT).forEach(m => {
    const on = SEL.has(m.id);
    const c = document.createElement('div'); c.className = 'card' + (on ? ' sel' : '');
    c.onclick = () => toggle(m.id);
    c.innerHTML = `
      <div class="row">
        <div style="display:flex;align-items:center;gap:8px;"><span class="chk">${on ? '✓' : ''}</span><span style="color:var(--mut);font-size:10px">${m.cat}</span></div>
        <span style="font-size:10px;color:${m.installed?'#60B280':'#7A7E78'}">${m.installed?'INSTALLED':'NOT INSTALLED'}</span>
      </div>
      <div><b>${m.name}</b></div>
      <div class="prev">
        <div class="shot"><div class="slbl"><span>BEFORE</span><span>STOCK</span></div><div class="sbox">${previewHtml(m.id, false)}</div></div>
        <div class="shot aft"><div class="slbl"><span>AFTER</span><span>KASSADIN</span></div><div class="sbox">${previewHtml(m.id, true)}</div></div>
      </div>
      <div class="desc">${m.desc}</div>`;
    g.appendChild(c);
  });
}
function showReport(res) {
  const wrap = document.getElementById('progWrap');
  wrap.style.display = 'block';
  document.getElementById('progBar').style.width = '100%';
  document.getElementById('progPct').textContent = '100%';
  const rs = res.results || [];
  const okCnt = rs.filter(x => x.ok).length;
  const failCnt = rs.length - okCnt;
  document.getElementById('progTitle').textContent =
    failCnt === 0 ? `COMPLETE // ${okCnt} SUCCEEDED // 0 FAILED` : `COMPLETE WITH ERRORS // ${okCnt} OK // ${failCnt} FAILED`;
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
function copyDiag() {
  navigator.clipboard?.writeText(document.getElementById('diagPre').textContent).catch(() => {});
}
function startProgress(label) {
  const wrap = document.getElementById('progWrap');
  wrap.style.display = 'block';
  document.getElementById('progTitle').textContent = label;
  document.getElementById('progPct').textContent = '35%';
  document.getElementById('progBar').style.width = '35%';
  document.getElementById('resList').innerHTML = '';
  document.getElementById('diagBox').style.display = 'none';
}
async function applyNow() {
  startProgress('APPLYING MODULES & RESTARTING PLASMA...');
  const res = await (await fetch('/api/apply', {method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify({selected:[...SEL]})})).json();
  showReport(res);
  load();
}
async function pullUpdate() {
  startProgress('PULLING FROM GITHUB & RE-APPLYING...');
  const res = await (await fetch('/api/update', {method:'POST'})).json();
  showReport({ok: res.ok, results: (res.applied||[]).map(s => ({id:s, ok:!s.startsWith('FAILED'), status:s.split(':')[0]})), diagnostics: res.ok ? '' : res.msg});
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
load();
</script></body></html>"""


def serve_web(port):
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/api/state":
                mods = [{**m, "installed": is_installed(m["id"])} for m in MODULES]
                body = json.dumps({"hw": probe_system(), "modules": mods, "update": check_git_update()}).encode()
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

        def log_message(self, *args):
            pass

    with socketserver.TCPServer(("127.0.0.1", port), Handler) as httpd:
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
    ap.add_argument("--apply-list", help="Comma-separated list of module IDs to apply")
    ap.add_argument("--port", type=int, default=8765, help="Web UI port")
    args = ap.parse_args()

    if args.probe:
        mods = [{**m, "installed": is_installed(m["id"])} for m in MODULES]
        print(json.dumps({"hw": probe_system(), "modules": mods, "update": check_git_update()}, indent=2))
    elif args.check_update:
        print(json.dumps(check_git_update(), indent=2))
    elif args.self_update:
        print(json.dumps(self_update(), indent=2))
    elif args.restore:
        print(json.dumps(restore_defaults(), indent=2))
    elif args.apply_list is not None:
        ids = [x.strip() for x in args.apply_list.split(",") if x.strip()]
        print(json.dumps(apply_modules(ids), indent=2))
    else:
        serve_web(args.port)


if __name__ == "__main__":
    main()
