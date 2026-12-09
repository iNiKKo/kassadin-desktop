#!/usr/bin/env python3
"""KASSADIN installed applications inventory & safe uninstaller."""
import configparser
import json
import os
import shlex
import shutil
import subprocess
import sys

APP_DIRS = [
    os.path.expanduser("~/.local/share/applications"),
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
    "/var/lib/flatpak/exports/share/applications",
    "/usr/share/applications",
]


def parse_desktop(path):
    cp = configparser.ConfigParser(interpolation=None)
    try:
        cp.read(path, encoding="utf-8")
    except Exception:
        return None
    if "Desktop Entry" not in cp:
        return None
    de = cp["Desktop Entry"]
    if de.get("Type", "") != "Application":
        return None
    if de.get("NoDisplay", "").lower() == "true" or de.get("Hidden", "").lower() == "true":
        return None
    name = de.get("Name", "").strip()
    exec_cmd = de.get("Exec", "").strip()
    if not name or not exec_cmd:
        return None
    icon = de.get("Icon", "application-x-executable").strip()
    source = "LOCAL"
    if "flatpak" in path or "flatpak run" in exec_cmd:
        source = "FLATPAK"
    elif path.startswith("/usr/share/applications") or os.path.exists(os.path.join("/usr/share/applications", os.path.basename(path))):
        source = "PACMAN"
    return {
        "id": os.path.basename(path),
        "name": name,
        "exec": exec_cmd,
        "icon": icon,
        "desktop": path,
        "source": source,
    }


def list_apps():
    seen = {}
    for d in APP_DIRS:
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".desktop") or fn in seen:
                continue
            item = parse_desktop(os.path.join(d, fn))
            if item:
                seen[fn] = item
    apps = sorted(seen.values(), key=lambda x: x["name"].lower())
    print(json.dumps(apps))


def find_app(query):
    q = query.strip().lower()
    if os.path.isfile(query):
        return parse_desktop(query)
    candidates = []
    for d in APP_DIRS:
        if not os.path.isdir(d):
            continue
        for fn in os.listdir(d):
            if not fn.endswith(".desktop"):
                continue
            item = parse_desktop(os.path.join(d, fn))
            if not item:
                continue
            if item["name"].lower() == q or item["id"].lower() == q or item["id"][:-8].lower() == q:
                return item
            if q in item["name"].lower():
                candidates.append(item)
    return candidates[0] if candidates else None


def resolve_uninstall(query):
    item = find_app(query)
    if not item:
        return None, f"echo 'Could not match installed app for: {query}'; read -p 'Press Enter to close...'"

    desktop = item["desktop"]
    name = item["name"]
    exec_cmd = item["exec"]

    # 1. Flatpak detection
    if item["source"] == "FLATPAK" or "flatpak run" in exec_cmd:
        app_id = item["id"][:-8]
        for tok in shlex.split(exec_cmd):
            if "." in tok and not tok.startswith("-") and tok != "flatpak":
                app_id = tok
                break
        cmd = (
            f"echo '=== KASSADIN UNINSTALL // FLATPAK ==='; "
            f"echo 'App: {name} ({app_id})'; "
            f"flatpak uninstall {shlex.quote(app_id)} && kbuildsycoca6; "
            f"echo ''; read -p 'Done. Press Enter to close...'"
        )
        return item, cmd

    # 2. Pacman / AUR ownership via desktop file or binary
    owner = None
    sys_desktop = os.path.join("/usr/share/applications", item["id"])
    for target in [desktop, sys_desktop]:
        if not os.path.exists(target):
            continue
        r = subprocess.run(["pacman", "-Qoq", target], capture_output=True, text=True)
        if r.returncode == 0 and r.stdout.strip():
            pkg = r.stdout.strip().splitlines()[0]
            if pkg not in CORE_PROTECTED:
                owner = pkg
                break
    if not owner:
        try:
            bin_tok = shlex.split(exec_cmd)[0]
            if os.path.basename(bin_tok) not in WRAPPER_BINS:
                bin_path = shutil.which(bin_tok) or (bin_tok if os.path.exists(bin_tok) else None)
                if bin_path:
                    r = subprocess.run(["pacman", "-Qoq", bin_path], capture_output=True, text=True)
                    if r.returncode == 0 and r.stdout.strip():
                        pkg = r.stdout.strip().splitlines()[0]
                        if pkg not in CORE_PROTECTED:
                            owner = pkg
        except Exception:
            pass

    if owner:
        cmd = (
            f"echo '=== KASSADIN UNINSTALL // PACMAN ==='; "
            f"echo 'App: {name}'; echo 'Package: {owner}'; echo ''; "
            f"sudo pacman -Rns {shlex.quote(owner)} && kbuildsycoca6; "
            f"echo ''; read -p 'Done. Press Enter to close...'"
        )
        return item, cmd

    # 3. Standalone /opt uninstaller or desktop entry removal
    need_sudo = not desktop.startswith(os.path.expanduser("~"))
    rm_cmd = f"sudo rm -f {shlex.quote(desktop)}" if need_sudo else f"rm -f {shlex.quote(desktop)}"
    opt_uninst = ""
    try:
        bin_name = shlex.split(exec_cmd)[0]
        bin_path = shutil.which(bin_name) or (bin_name if os.path.exists(bin_name) else None)
        if bin_path and bin_path.startswith("/opt/"):
            app_dir = "/".join(bin_path.split("/")[:3])
            for cand in ["maintenancetool", "uninstall", "Uninstall"]:
                p = os.path.join(app_dir, cand)
                if os.path.exists(p):
                    opt_uninst = f"sudo {shlex.quote(p)} && "
                    break
    except Exception:
        pass

    cmd = (
        f"echo '=== KASSADIN UNINSTALL // STANDALONE ENTRY ==='; "
        f"echo 'App: {name}'; echo 'Desktop file: {desktop}'; "
        f"echo 'Not owned by pacman or flatpak.'; "
        f"read -p 'Remove this app/desktop entry? [y/N] ' ans; "
        f"if [[ $ans =~ ^[Yy]$ ]]; then {opt_uninst}{rm_cmd} && kbuildsycoca6; fi; "
        f"read -p 'Done. Press Enter to close...'"
    )
    return item, cmd


WRAPPER_BINS = {
    "bash", "sh", "zsh", "fish", "dash", "env", "python", "python3",
    "perl", "ruby", "node", "xdg-open", "gio", "gtk-launch",
    "konsole", "steam", "wine", "proton",
}
CORE_PROTECTED = {
    "bash", "sh", "glibc", "systemd", "pacman", "base", "filesystem",
    "coreutils", "linux", "linux-mainline", "plasma-workspace", "kwin", "sddm",
}


def resolve_target(query):
    """Return (kind, value, display_name) where kind is 'flatpak'|'pacman'|'desktop'."""
    item = find_app(query)
    if not item:
        return None, query, query

    desktop = item["desktop"]
    name = item["name"]
    exec_cmd = item["exec"]

    if item["source"] == "FLATPAK" or "flatpak run" in exec_cmd:
        app_id = item["id"][:-8]
        for tok in shlex.split(exec_cmd):
            if "." in tok and not tok.startswith("-") and tok != "flatpak":
                app_id = tok
                break
        return "flatpak", app_id, name

    sys_desktop = os.path.join("/usr/share/applications", item["id"])
    for target in [desktop, sys_desktop]:
        if os.path.exists(target):
            r = subprocess.run(["pacman", "-Qoq", target], capture_output=True, text=True)
            if r.returncode == 0 and r.stdout.strip():
                pkg = r.stdout.strip().splitlines()[0]
                if pkg not in CORE_PROTECTED:
                    return "pacman", pkg, name
    try:
        bin_name = os.path.basename(shlex.split(exec_cmd)[0])
        if bin_name not in WRAPPER_BINS:
            bin_path = shutil.which(shlex.split(exec_cmd)[0]) or (
                shlex.split(exec_cmd)[0] if os.path.exists(shlex.split(exec_cmd)[0]) else None
            )
            if bin_path:
                r = subprocess.run(["pacman", "-Qoq", bin_path], capture_output=True, text=True)
                if r.returncode == 0 and r.stdout.strip():
                    pkg = r.stdout.strip().splitlines()[0]
                    if pkg not in CORE_PROTECTED:
                        return "pacman", pkg, name
    except Exception:
        pass

    return "desktop", desktop, name


def build_batch_cmd(queries):
    pac_pkgs, fp_ids, desk_user, desk_root, missing = [], [], [], [], []
    lines = ["echo '=== KASSADIN BATCH UNINSTALL ==='"]
    for q in queries:
        kind, val, name = resolve_target(q)
        if kind == "pacman" and val not in pac_pkgs:
            pac_pkgs.append(val)
            lines.append(f"echo '  [PACMAN]  {name} -> {val}'")
        elif kind == "flatpak" and val not in fp_ids:
            fp_ids.append(val)
            lines.append(f"echo '  [FLATPAK] {name} -> {val}'")
        elif kind == "desktop":
            if val.startswith(os.path.expanduser("~")):
                desk_user.append(val)
            else:
                desk_root.append(val)
            lines.append(f"echo '  [ENTRY]   {name} -> {val}'")
        elif kind is None:
            missing.append(val)
            lines.append(f"echo '  [UNKNOWN] {val}'")

    steps = []
    if pac_pkgs:
        steps.append("sudo pacman -Rns " + " ".join(shlex.quote(p) for p in pac_pkgs))
    if fp_ids:
        steps.append("flatpak uninstall " + " ".join(shlex.quote(f) for f in fp_ids))
    if desk_user:
        steps.append("rm -f " + " ".join(shlex.quote(d) for d in desk_user))
    if desk_root:
        steps.append("sudo rm -f " + " ".join(shlex.quote(d) for d in desk_root))

    if not steps:
        lines.append("read -p 'Nothing to uninstall. Press Enter to close...'")
        return "; ".join(lines)

    body = "; ".join(steps) + "; kbuildsycoca6"
    lines.append("echo ''")
    lines.append(f"read -p 'Proceed with uninstalling {len(queries)} selected item(s)? [y/N] ' ans")
    lines.append(f"if [[ $ans =~ ^[Yy]$ ]]; then {body}; fi")
    lines.append("echo ''; read -p 'Done. Press Enter to close...'")
    return "; ".join(lines)


def main():
    if len(sys.argv) < 2:
        sys.exit(1)
    action = sys.argv[1]
    term_sh = os.path.join(os.path.dirname(os.path.abspath(__file__)), "kassadin-term.sh")
    if action == "list":
        list_apps()
    elif action == "uninstall" and len(sys.argv) >= 3:
        query = " ".join(sys.argv[2:])
        _, cmd = resolve_uninstall(query)
        subprocess.Popen([term_sh, cmd])
    elif action == "uninstall-batch" and len(sys.argv) >= 3:
        cmd = build_batch_cmd(sys.argv[2:])
        subprocess.Popen([term_sh, cmd])


if __name__ == "__main__":
    main()
