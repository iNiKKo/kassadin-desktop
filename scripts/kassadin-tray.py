#!/usr/bin/env python3
import json
import os
import re
import subprocess
import sys

from gi.repository import Gio, GLib

WATCHER_BUS = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
SNI_IFACES = ("org.kde.StatusNotifierItem", "org.freedesktop.StatusNotifierItem")


def get_bus():
    return Gio.bus_get_sync(Gio.BusType.SESSION, None)


def get_pid(bus, svc):
    try:
        res = bus.call_sync(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "GetConnectionUnixProcessID",
            GLib.Variant("(s)", (svc,)),
            None,
            Gio.DBusCallFlags.NONE,
            1000,
            None,
        )
        return int(res.unpack()[0])
    except Exception:
        return 0


def flatpak_id_for_pid(pid):
    if pid <= 0:
        return ""
    try:
        with open(f"/proc/{pid}/cgroup", "r", encoding="utf-8", errors="ignore") as f:
            cg = f.read()
        m = re.search(r"app-flatpak-([A-Za-z0-9_.-]+)-\d+\.scope", cg)
        if m:
            return m.group(1)
    except OSError:
        pass
    return ""


def proc_comm(pid):
    if pid <= 0:
        return ""
    try:
        with open(f"/proc/{pid}/comm", "r", encoding="utf-8", errors="ignore") as f:
            return f.read().strip()
    except OSError:
        return ""


def get_sni_props(bus, svc, path):
    for iface in SNI_IFACES:
        try:
            res = bus.call_sync(
                svc,
                path,
                "org.freedesktop.DBus.Properties",
                "GetAll",
                GLib.Variant("(s)", (iface,)),
                None,
                Gio.DBusCallFlags.NONE,
                800,
                None,
            )
            return res.unpack()[0]
        except Exception:
            continue
    return {}


def friendly_name(app_id, title, icon, pid, fp_id):
    raw = " ".join(x for x in (app_id, title, icon, fp_id) if x).lower()
    if "discord" in raw:
        return "Discord"
    if "steam" in raw:
        return "Steam"
    if "spotify" in raw:
        return "Spotify"
    if title:
        return title
    if app_id:
        return app_id.replace("_status_icon_1", "").replace("_", " ").title()
    if fp_id:
        return fp_id.rsplit(".", 1)[-1]
    if icon:
        return icon
    comm = proc_comm(pid)
    if comm and comm not in ("xdg-dbus-proxy", "xembedsniproxy"):
        return comm
    return "Tray App"


def list_items():
    bus = get_bus()
    try:
        res = bus.call_sync(
            WATCHER_BUS,
            WATCHER_PATH,
            "org.freedesktop.DBus.Properties",
            "Get",
            GLib.Variant("(ss)", (WATCHER_BUS, "RegisteredStatusNotifierItems")),
            None,
            Gio.DBusCallFlags.NONE,
            1000,
            None,
        )
        raw_items = res.unpack()[0]
    except Exception:
        print("[]")
        return

    items = []
    seen = set()
    for entry in raw_items:
        if "/" not in entry:
            continue
        svc, rest = entry.split("/", 1)
        path = "/" + rest
        props = get_sni_props(bus, svc, path)
        app_id = str(props.get("Id") or "")
        title = str(props.get("Title") or "")
        icon = str(props.get("IconName") or "")
        pid = get_pid(bus, svc)
        fp_id = flatpak_id_for_pid(pid)
        name = friendly_name(app_id, title, icon, pid, fp_id)

        key = (fp_id or app_id or name).lower() + "|" + svc
        if key in seen:
            continue
        seen.add(key)

        items.append({
            "svc": svc,
            "path": path,
            "id": app_id or fp_id or name,
            "name": name,
            "icon": icon or "application-x-executable",
            "fp": fp_id,
        })
    print(json.dumps(items))


def activate(svc, path):
    bus = get_bus()
    ok = False
    for iface in SNI_IFACES:
        for method, sig, args in (
            ("Activate", "(ii)", (0, 0)),
            ("SecondaryActivate", "(ii)", (0, 0)),
            ("XAyatanaSecondaryActivate", "(u)", (0,)),
        ):
            try:
                bus.call_sync(
                    svc,
                    path,
                    iface,
                    method,
                    GLib.Variant(sig, args),
                    None,
                    Gio.DBusCallFlags.NONE,
                    800,
                    None,
                )
                ok = True
                break
            except Exception:
                continue
        if ok:
            break
    if not ok:
        pid = get_pid(bus, svc)
        fp_id = flatpak_id_for_pid(pid)
        if fp_id:
            subprocess.Popen(["flatpak", "run", fp_id],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif "steam" in path.lower():
            subprocess.Popen(["steam", "steam://open/main"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def kill_item(svc):
    bus = get_bus()
    pid = get_pid(bus, svc)
    fp_id = flatpak_id_for_pid(pid)
    if fp_id:
        subprocess.run(["flatpak", "kill", fp_id], capture_output=True)
        return
    if pid > 0 and proc_comm(pid) not in ("xdg-dbus-proxy", "xembedsniproxy"):
        subprocess.run(["kill", "-TERM", str(pid)], capture_output=True)


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "list"
    if cmd == "list":
        list_items()
    elif cmd == "activate" and len(sys.argv) >= 4:
        activate(sys.argv[2], sys.argv[3])
    elif cmd == "kill" and len(sys.argv) >= 3:
        kill_item(sys.argv[2])
