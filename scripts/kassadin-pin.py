#!/usr/bin/env python3
"""KASSADIN: pin/unpin an app on the org.kassadin.rail dock.

Usage: kassadin-pin.py pin|unpin <desktop-id | app name | .desktop path>

Updates the live rail applet through the Plasma scripting bridge, so the dock
refreshes without restarting plasmashell.
"""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load_apps_module():
    spec = importlib.util.spec_from_file_location("kassadin_apps", HERE / "kassadin-apps.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def resolve_desktop(query):
    q = str(query or "").strip()
    if q.startswith("file://"):
        q = q[7:]
    if q.startswith("applications:"):
        q = q[13:]
    q = q.rsplit("/", 1)[-1]
    if q.endswith(".desktop"):
        return q
    try:
        app = load_apps_module().find_app(q)
    except Exception:
        app = None
    return app["id"] if app else ""


def qdbus_binary():
    for name in ("qdbus6", "qdbus"):
        path = shutil.which(name)
        if path:
            return path
    for path in ("/usr/bin/qdbus6", "/usr/bin/qdbus"):
        if os.path.exists(path):
            return path
    return ""


JS = r"""
var TARGET = __TARGET__;
var OP = __OP__;
function norm(s) {
    s = String(s == null ? "" : s).trim().toLowerCase();
    var k = s.lastIndexOf("/");
    if (k >= 0) s = s.slice(k + 1);
    if (s.indexOf("applications:") === 0) s = s.slice(13);
    if (s.slice(-8) === ".desktop") s = s.slice(0, -8);
    return s;
}
var rail = null;
var containments = [];
var ds = desktops();
for (var i = 0; i < ds.length; i++) containments.push(ds[i]);
var ps = panels();
for (var i = 0; i < ps.length; i++) containments.push(ps[i]);
for (var i = 0; i < containments.length && !rail; i++) {
    var ws = containments[i].widgets();
    for (var j = 0; j < ws.length; j++) {
        if (ws[j].type === "org.kassadin.rail") { rail = ws[j]; break; }
    }
}
if (!rail) {
    print("ERR no-rail");
} else {
    rail.currentConfigGroup = ["General"];
    var raw = String(rail.readConfig("pinnedApps", "") || "");
    var list = raw.split(",").map(function(x) { return x.trim(); }).filter(function(x) { return x.length > 0; });
    var target = norm(TARGET);
    var next = [];
    var found = false;
    for (var i = 0; i < list.length; i++) {
        if (norm(list[i]) === target) {
            found = true;
            if (OP === "unpin") continue;
        }
        next.push(list[i]);
    }
    if (OP === "pin" && !found) next.push("applications:" + TARGET);
    if (OP === "unpin" && !found) {
        print("ERR not-pinned");
    } else {
        rail.writeConfig("pinnedApps", next.join(","));
        rail.writeConfig("pinnedInitialized", true);
        print("OK " + (OP === "pin" ? "pinned" : "unpinned") + " " + TARGET);
    }
}
"""


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("pin", "unpin"):
        print("usage: kassadin-pin.py pin|unpin <desktop-id|name>", file=sys.stderr)
        return 2

    op = sys.argv[1]
    desktop_id = resolve_desktop(" ".join(sys.argv[2:]))
    if not desktop_id:
        print("ERR unresolved", file=sys.stderr)
        return 1

    qdbus = qdbus_binary()
    if not qdbus:
        print("ERR no-qdbus", file=sys.stderr)
        return 1

    js = JS.replace("__TARGET__", json.dumps(desktop_id)).replace("__OP__", json.dumps(op))
    try:
        res = subprocess.run(
            [qdbus, "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", js],
            capture_output=True,
            text=True,
            timeout=10,
        )
    except Exception as exc:
        print("ERR " + str(exc), file=sys.stderr)
        return 1

    out = (res.stdout + res.stderr).strip()
    print(out)
    return 0 if out.startswith("OK") else 1


if __name__ == "__main__":
    sys.exit(main())
