#!/usr/bin/env python3
"""KASSADIN Graphic Realism — Modular Control Center & Hardware-Portable Installer."""
import argparse
import http.server
import json
import os
import shutil
import socketserver
import subprocess
import sys
import webbrowser

REPO_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOME = os.path.expanduser("~")
DATA_DIR = os.path.join(HOME, ".local", "share")
CFG_DIR = os.path.join(HOME, ".config")

MODULES = [
    {"id": "colors", "name": "Quiet Colors & Breeze", "cat": "THEME", "profiles": ["full", "server", "gamer", "minimal"], "desc": "Matte #121314 obsidian surfaces, #FF6200 Signal Orange accents, 0px Breeze borders.", "before": "Rounded Breeze Blue", "after": "0px #121314 + #FF6200"},
    {"id": "fonts", "name": "Chakra Petch + IBM Plex", "cat": "THEME", "profiles": ["full", "server", "gamer", "minimal"], "desc": "Installs Graphic Realism display & monospace fonts into ~/.local/share/fonts.", "before": "Noto Sans", "after": "Chakra Petch + Plex"},
    {"id": "gtk", "name": "GTK3 / GTK4 Dark 0px", "cat": "THEME", "profiles": ["full", "server", "gamer", "minimal"], "desc": "Sharp 0px corners and #993A00 selection for GTK3/GTK4/Flatpak apps.", "before": "Adwaita Rounded", "after": "Flat Matte 0px"},
    {"id": "icons", "name": "Kassadin Icon Theme", "cat": "THEME", "profiles": ["full", "gamer", "minimal"], "desc": "Monochrome obsidian folders and high-contrast file mimetype icons.", "before": "Breeze Blue Folders", "after": "Obsidian + Orange"},
    {"id": "wallpaper", "name": "Obsidian Grid Wallpaper", "cat": "DESKTOP", "profiles": ["full", "server", "gamer", "minimal"], "desc": "2560x1440 SVG architectural grid & registration marks (scales to any screen).", "before": "Default Plasma", "after": "Obsidian Grid SVG"},
    {"id": "plasmoid-topclock", "name": "Top Clock & Calendar", "cat": "PANEL", "profiles": ["full", "server", "gamer"], "desc": "Fixed-width Chakra Petch clock & calendar popup.", "before": "Digital Clock", "after": "13px Chakra Clock"},
    {"id": "plasmoid-controls", "name": "CTRL + Game Target Boost", "cat": "PANEL", "profiles": ["full", "gamer"], "desc": "Audio/BT/Network drawer + 3-step Window-Targeted Game Boost & LatencyMon.", "before": "Stock Tray", "after": "CTRL // + Game Boost"},
    {"id": "plasmoid-rail", "name": "Left Dock Rail & Tray", "cat": "PANEL", "profiles": ["full", "gamer"], "desc": "Vertical app rail with segmented window slices and inline minimized tray.", "before": "Stock Task Manager", "after": "Segmented Dock Rail"},
    {"id": "plasmoid-launcher", "name": "KASSADIN Launcher + Uninstaller", "cat": "PANEL", "profiles": ["full", "server", "gamer"], "desc": "Centered Spotlight search with right-click uninstall & Installed Apps batch tab.", "before": "Kickoff / KRunner", "after": "QUERY // Launcher"},
    {"id": "plasmoid-telemetry", "name": "SYS // TELEMETRY HUD", "cat": "DESKTOP", "profiles": ["full", "server", "gamer"], "desc": "12-segment CPU/GPU/MEM/DISK/NET/USB HUD with +90° vertical collapse.", "before": "Stock Sensors", "after": "12-Seg HUD"},
    {"id": "plasmoid-sysstatus", "name": "SYS // HEALTH Monitor", "cat": "DESKTOP", "profiles": ["full", "server", "gamer"], "desc": "Boot time, NVMe SMART health, failed systemd units, inline sudo updater.", "before": "None", "after": "SYS // HEALTH"},
    {"id": "plasmoid-mediadeck", "name": "MEDIA // DECK", "cat": "PANEL", "profiles": ["full", "gamer"], "desc": "Auto-hiding MPRIS strip with progress hairline & sink switcher.", "before": "Media Player", "after": "MEDIA // DECK"},
    {"id": "plasmoid-notifications", "name": "Notifications & DND", "cat": "PANEL", "profiles": ["full", "gamer"], "desc": "Top-right 0px floating toasts with Wayland zero-height crash guard.", "before": "Rounded Popups", "after": "0px Orange Toasts"},
    {"id": "plasmoid-stash", "name": "Desktop Stash Folder", "cat": "DESKTOP", "profiles": ["full"], "desc": "Collapsible desktop file stash tile.", "before": "Folder View", "after": "STASH Tile"},
    {"id": "plasmoid-stamp", "name": "Wallpaper Workbench Stamp", "cat": "DESKTOP", "profiles": ["full", "server"], "desc": "Bottom-right kernel stamp with clickable Twin-Pillar workbench launcher.", "before": "None", "after": "ARCH // KERNEL Stamp"},
    {"id": "kwin-nudge", "name": "KWin Spatial Grid & Dock", "cat": "SYSTEM", "profiles": ["full", "gamer"], "desc": "2..N spatial window grid, edge docking, slot restore, TopLeft Overview.", "before": "Basic Tiling", "after": "Spatial Grid"},
    {"id": "lockscreen", "name": "Lockscreen (Meta+L)", "cat": "SYSTEM", "profiles": ["full", "gamer"], "desc": "Split Signal Orange lockscreen with vertical password bars & orange cursor.", "before": "Breeze Lock", "after": "Split Orange + Bars"},
    {"id": "konsole-fastfetch", "name": "Konsole & Fastfetch", "cat": "APPS", "profiles": ["full", "server", "gamer"], "desc": "IBM Plex Mono terminal profile & custom ASCII KASSADIN fastfetch config.", "before": "Default Konsole", "after": "Plex + Fastfetch"},
    {"id": "pipewire-lowlat", "name": "PipeWire 256q Audio", "cat": "PERF", "profiles": ["full", "gamer"], "desc": "Sets PipeWire default quantum to 256 (~5.3ms) + disables BT call autoswitch.", "before": "1024q (21.3ms)", "after": "256q (5.3ms)"},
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


def restore_defaults():
    res = apply_modules([])
    if shutil.which("plasma-apply-colorscheme"):
        run(["plasma-apply-colorscheme", "BreezeDark"])
    if shutil.which("kwriteconfig6"):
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
    res = apply_modules(installed)
    if shutil.which("systemctl") and shutil.which("plasmashell"):
        run(["systemctl", "--user", "restart", "plasma-plasmashell.service"], timeout=10)
    return {"ok": True, "msg": r.stdout.strip() or "Updated & re-applied.", "applied": res["log"]}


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
    has_plasma = shutil.which("plasmashell") is not None
    has_pw = shutil.which("pw-metadata") is not None
    has_bt = bool(run(["pactl", "list", "cards"]).stdout.count("bluez_card")) if shutil.which("pactl") else False
    return {
        "host": host, "user": os.environ.get("USER", "user"), "kernel": kernel,
        "cpu": cpu, "gpu": gpu, "has_plasma": has_plasma, "has_pw": has_pw, "has_bt": has_bt,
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

    for m in MODULES:
        mid = m["id"]
        en = mid in sel
        if mid == "colors":
            dst = os.path.join(DATA_DIR, "color-schemes/KassadinQuiet.colors")
            dt_dst = os.path.join(DATA_DIR, "plasma/desktoptheme/kassadin")
            if en:
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                shutil.copy2(os.path.join(REPO_DIR, "color-schemes/KassadinQuiet.colors"), dst)
                ensure_link(os.path.join(REPO_DIR, "desktoptheme/kassadin"), dt_dst)
                run(["plasma-apply-colorscheme", "KassadinQuiet"])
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
        elif mid == "icons":
            dst = os.path.join(DATA_DIR, "icons/kassadin")
            ensure_link(os.path.join(REPO_DIR, "icons-theme/kassadin"), dst) if en else remove_path(dst)
        elif mid == "wallpaper":
            if en:
                run(["plasma-apply-wallpaperimage", os.path.join(REPO_DIR, "wallpaper/kassadin-obsidian-1440p.svg")])
        elif mid.startswith("plasmoid-"):
            name = "org.kassadin." + mid.split("-", 1)[1]
            dst = os.path.join(DATA_DIR, "plasma/plasmoids", name)
            ensure_link(os.path.join(REPO_DIR, "plasmoids", name), dst) if en else remove_path(dst)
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
        log.append(f"{'ENABLED' if en else 'DISABLED'}: {mid}")

    # Apply Plasma panels & desktop widgets layout dynamically for any resolution
    if shutil.which("plasmashell") and shutil.which("qdbus6"):
        if shutil.which("kbuildsycoca6"):
            run(["kbuildsycoca6"])
        if shutil.which("systemctl"):
            run(["systemctl", "--user", "restart", "plasma-plasmashell.service"], timeout=12)
            import time
            time.sleep(3)
        want_left = [p for m, p in [("plasmoid-rail", "org.kassadin.rail"), ("plasmoid-launcher", "org.kassadin.launcher")] if m in sel]
        want_top = [p for m, p in [
            ("plasmoid-controls", "org.kassadin.controls"),
            ("plasmoid-topclock", "org.kassadin.topclock"),
            ("plasmoid-notifications", "org.kassadin.notifications"),
            ("plasmoid-mediadeck", "org.kassadin.mediadeck"),
        ] if m in sel]
        want_desk = [p for m, p in [
            ("plasmoid-telemetry", "org.kassadin.telemetry"),
            ("plasmoid-sysstatus", "org.kassadin.sysstatus"),
            ("plasmoid-stamp", "org.kassadin.stamp"),
            ("plasmoid-stash", "org.kassadin.stash"),
        ] if m in sel]
        if want_left or want_top or want_desk:
            js = f"""
var wantLeft = {json.dumps(want_left)};
var wantTop = {json.dumps(want_top)};
var wantDesk = {json.dumps(want_desk)};
var existing = panels();
var hasKassadinPanel = false;
for (var i = 0; i < existing.length; i++) {{
    var ws = existing[i].widgets();
    for (var j = 0; j < ws.length; j++) {{
        if (ws[j].type.indexOf("org.kassadin.") === 0) hasKassadinPanel = true;
    }}
}}
if (!hasKassadinPanel && (wantLeft.length > 0 || wantTop.length > 0)) {{
    for (var i = existing.length - 1; i >= 0; i--) {{
        existing[i].remove();
    }}
    if (wantLeft.length > 0) {{
        var lp = new Panel;
        lp.location = "left";
        lp.height = 48;
        lp.addWidget("org.kde.plasma.panelspacer");
        for (var k = 0; k < wantLeft.length; k++) lp.addWidget(wantLeft[k]);
    }}
    if (wantTop.length > 0) {{
        var tp = new Panel;
        tp.location = "top";
        tp.height = 36;
        for (var k = 0; k < wantTop.length; k++) {{
            if (wantTop[k] === "org.kassadin.topclock") tp.addWidget("org.kde.plasma.panelspacer");
            tp.addWidget(wantTop[k]);
        }}
    }}
}}
var d = desktops()[0];
if (d) {{
    var g = screenGeometry(0);
    var dws = d.widgets();
    var present = {{}};
    for (var i = 0; i < dws.length; i++) present[dws[i].type] = true;
    var pos = {{
        "org.kassadin.telemetry": [Math.max(40, g.width - 420), 64, 352, 240],
        "org.kassadin.sysstatus": [Math.max(40, g.width - 420), 320, 352, 420],
        "org.kassadin.stamp":     [Math.max(40, g.width - 440), Math.max(80, g.height - 110), 380, 56],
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
            log.append("PLASMA LAYOUT: " + ("APPLIED" if r.returncode == 0 else r.stderr.strip()))

    return {"ok": True, "log": log}


HTML_PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>KASSADIN // MOD MANAGER</title>
<style>
  :root{--bg:#121314;--panel:#191B1D;--brd:#2F3236;--txt:#D6D8D2;--mut:#7A7E78;--org:#FF6200;}
  *{box-sizing:border-box;border-radius:0!important;}
  body{margin:0;background:var(--bg);color:var(--txt);font-family:monospace;padding:24px;}
  .top{display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--brd);padding-bottom:14px;margin-bottom:16px;}
  .tag{background:var(--org);color:#121314;padding:4px 10px;font-weight:700;letter-spacing:1.5px;}
  .hw{background:var(--panel);border:1px solid var(--brd);border-left:3px solid var(--org);padding:12px 16px;margin-bottom:16px;font-size:12px;line-height:1.6;}
  .bar{display:flex;gap:8px;flex-wrap:wrap;margin-bottom:18px;align-items:center;}
  button{background:#1B1D20;color:var(--txt);border:1px solid var(--brd);padding:7px 14px;cursor:pointer;font-family:monospace;font-weight:700;}
  button:hover,button.act{border-color:var(--org);color:var(--org);}
  button.primary{background:var(--org);color:#121314;border-color:var(--org);margin-left:auto;}
  .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(310px,1fr));gap:14px;}
  .card{background:var(--panel);border:1px solid var(--brd);padding:14px;display:flex;flex-direction:column;gap:8px;}
  .card.on{border-color:var(--org);}
  .row{display:flex;justify-content:space-between;align-items:center;gap:8px;}
  .prev{display:grid;grid-template-columns:1fr 1fr;gap:6px;margin:4px 0;}
  .shot{background:#0D0E10;border:1px solid #26292D;padding:8px;font-size:10px;color:var(--mut);text-align:center;}
  .shot.aft{border-color:#4A2914;color:var(--org);}
  .desc{font-size:11px;color:var(--mut);line-height:1.4;}
  #out{margin-top:16px;background:#0D0E10;border:1px solid var(--brd);padding:10px;font-size:11px;white-space:pre-wrap;display:none;}
</style></head><body>
<div class="top"><span class="tag">KASSADIN // MODULAR INSTALLER</span><span id="updBadge" style="font-size:11px;display:flex;gap:8px;align-items:center;"></span><span id="host" style="color:var(--mut);font-size:12px;"></span></div>
<div class="hw" id="hw">Probing hardware…</div>
<div class="bar">
  <span style="color:var(--mut)">PROFILE:</span>
  <button onclick="setProf('full',this)">FULL WORKSTATION</button>
  <button onclick="setProf('server',this)">SERVER / HEADLESS</button>
  <button onclick="setProf('gamer',this)">GAMER / LOW-LATENCY</button>
  <button onclick="setProf('minimal',this)">THEME ONLY</button>
  <button onclick="restoreAll()" style="border-color:#D14343;color:#D14343;">RESTORE DEFAULTS</button>
  <button class="primary" onclick="applyNow()">APPLY SELECTED MODULES</button>
</div>
<div class="grid" id="grid"></div>
<pre id="out"></pre>
<script>
let DATA = null, SEL = new Set();
async function load() {
  DATA = await (await fetch('/api/state')).json();
  document.getElementById('host').textContent = DATA.hw.user + '@' + DATA.hw.host + ' // ' + DATA.hw.kernel;
  const u = DATA.update || {};
  const ub = document.getElementById('updBadge');
  if (u.status === 'update_available') {
    ub.innerHTML = `<span style="color:var(--org);font-weight:700;">NEW UPDATE AVAILABLE (${u.behind} COMMITS)</span><button class="act" onclick="pullUpdate()" style="padding:3px 10px;font-size:10px;">PULL &amp; RE-APPLY</button>`;
  } else if (u.status === 'up_to_date') {
    ub.innerHTML = `<span style="color:#60B280;">UP TO DATE (${u.local})</span>`;
  } else {
    ub.innerHTML = `<span style="color:var(--mut);">LOCAL BUILD (${u.status})</span>`;
  }
  document.getElementById('hw').innerHTML =
    `<b>CPU:</b> ${DATA.hw.cpu} &nbsp;|&nbsp; <b>GPU:</b> ${DATA.hw.gpu}<br><b>CAPABILITIES:</b> Plasma=${DATA.hw.has_plasma} | PipeWire=${DATA.hw.has_pw} | Bluetooth=${DATA.hw.has_bt} | Repo=${DATA.hw.repo}`;
  DATA.modules.forEach(m => { if (m.installed) SEL.add(m.id); });
  render();
}
function setProf(p, btn) {
  document.querySelectorAll('.bar button').forEach(b => b.classList.remove('act'));
  if (btn) btn.classList.add('act');
  SEL = new Set(DATA.modules.filter(m => m.profiles.includes(p)).map(m => m.id));
  render();
}
function toggle(id) {
  if (SEL.has(id)) SEL.delete(id); else SEL.add(id);
  render();
}
function render() {
  const g = document.getElementById('grid'); g.innerHTML = '';
  DATA.modules.forEach(m => {
    const on = SEL.has(m.id);
    const c = document.createElement('div'); c.className = 'card' + (on ? ' on' : '');
    c.innerHTML = `
      <div class="row"><span style="color:var(--mut);font-size:10px">${m.cat}</span>
      <span style="font-size:10px;color:${m.installed?'#60B280':'#7A7E78'}">${m.installed?'INSTALLED':'NOT INSTALLED'}</span></div>
      <div class="row"><b>${m.name}</b><button onclick="toggle('${m.id}')" style="padding:3px 9px;font-size:10px;${on?'background:var(--org);color:#121314;border-color:var(--org)':''}">${on?'ENABLED':'DISABLED'}</button></div>
      <div class="prev"><div class="shot">BEFORE<br><br>${m.before}</div><div class="shot aft">AFTER<br><br>${m.after}</div></div>
      <div class="desc">${m.desc}</div>`;
    g.appendChild(c);
  });
}
async function applyNow() {
  const res = await (await fetch('/api/apply', {method:'POST', headers:{'Content-Type':'application/json'}, body: JSON.stringify({selected:[...SEL]})})).json();
  const o = document.getElementById('out'); o.style.display = 'block'; o.textContent = res.log.join('\\n');
  load();
}
async function pullUpdate() {
  const res = await (await fetch('/api/update', {method:'POST'})).json();
  const o = document.getElementById('out'); o.style.display = 'block'; o.textContent = res.msg + (res.applied ? '\\n' + res.applied.join('\\n') : '');
  load();
}
async function restoreAll() {
  if (!confirm('Disable all KASSADIN modules and restore stock Breeze defaults?')) return;
  const res = await (await fetch('/api/restore', {method:'POST'})).json();
  SEL.clear();
  const o = document.getElementById('out'); o.style.display = 'block'; o.textContent = res.msg + '\\n' + res.log.join('\\n');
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
    ap.add_argument("--profile", choices=["full", "server", "gamer", "minimal"], help="Apply preset profile in CLI mode")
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
    elif args.profile:
        sel = [m["id"] for m in MODULES if args.profile in m["profiles"]]
        print(json.dumps(apply_modules(sel), indent=2))
    else:
        serve_web(args.port)


if __name__ == "__main__":
    main()
