#!/usr/bin/env python3
from gi.repository import Gio, GLib

bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
try:
    om = bus.call_sync(
        "org.freedesktop.UDisks2",
        "/org/freedesktop/UDisks2",
        "org.freedesktop.DBus.ObjectManager",
        "GetManagedObjects",
        None,
        None,
        Gio.DBusCallFlags.NONE,
        1500,
        None,
    ).unpack()[0]
except Exception:
    print("UNKNOWN")
    raise SystemExit(0)

for path, ifaces in om.items():
    ctrl = ifaces.get("org.freedesktop.UDisks2.NVMe.Controller")
    if not ctrl:
        continue
    warns = ctrl.get("SmartCriticalWarning") or []
    try:
        attrs = bus.call_sync(
            "org.freedesktop.UDisks2",
            path,
            "org.freedesktop.UDisks2.NVMe.Controller",
            "SmartGetAttributes",
            GLib.Variant("(a{sv})", ({},)),
            None,
            Gio.DBusCallFlags.NONE,
            1500,
            None,
        ).unpack()[0]
    except Exception:
        attrs = {}
    used = int(attrs.get("percent_used", 0))
    media_err = int(attrs.get("media_errors", 0))
    life = max(0, 100 - used)
    if warns or media_err > 0:
        print(f"WARN|{life}% LIFE")
    elif life <= 20:
        print(f"LOW|{life}% LIFE")
    else:
        print(f"HEALTHY|{life}% LIFE")
    raise SystemExit(0)

print("UNKNOWN")
