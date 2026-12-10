#!/usr/bin/env python3
"""Local API for the SERVERS widget.

Reads ~/.config/kassadin/servers.json and exposes:
  GET  /status                      -> host -> games/services states
  GET  /log?host=&unit=&lines=40    -> journal tail
  POST /console {host,unit,console,command}
  POST /action  {host,unit,action}  -> start|stop|restart

Binds 127.0.0.1 only.
"""
import base64
import json
import re
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

CONFIG = "/home/nick/.config/kassadin/servers.json"
SAFE = re.compile(r"^[A-Za-z0-9@._-]+$")


def load():
    with open(CONFIG, "r", encoding="utf-8") as fh:
        return json.load(fh)


def host_ok(value):
    return bool(value and SAFE.match(value) and ".." not in value)


def ssh(host, remote, timeout=12):
    try:
        p = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=4",
             "-o", "StrictHostKeyChecking=accept-new", host, remote],
            capture_output=True, text=True, timeout=timeout)
        return True, (p.stdout or "") + (p.stderr or "")
    except Exception as exc:  # noqa: BLE001
        return False, str(exc)


def status():
    cfg = load()
    out = []
    for h in cfg.get("hosts", []):
        host = str(h.get("ssh", ""))
        entry = {"name": h.get("name", host), "ssh": host, "reachable": False,
                 "games": [], "services": []}
        units = [g.get("unit") for g in h.get("games", [])] + \
                [s.get("unit") for s in h.get("services", [])]
        units = [u for u in units if host_ok(u)]
        if host_ok(host) and units:
            script = ['echo "N|$(cut -d. -f1 /proc/uptime)"']
            for u in units:
                script.append(
                    f'echo "U|{u}|$(systemctl is-active {u} 2>/dev/null)'
                    f'|$(systemctl show -p ActiveEnterTimestampMonotonic --value {u} 2>/dev/null)"')
            ok, text = ssh(host, "; ".join(script))
            entry["reachable"] = ok
            now = 0
            states = {}
            for line in text.splitlines():
                if line.startswith("N|"):
                    try:
                        now = int(line[2:])
                    except ValueError:
                        pass
                elif line.startswith("U|"):
                    _, unit, state, ts = line.split("|", 3)
                    try:
                        up = max(0, now - int(ts) // 1_000_000) if ts.strip() else 0
                    except ValueError:
                        up = 0
                    states[unit] = {"state": state or "unknown", "uptime": up}
            for g in h.get("games", []):
                u = g.get("unit")
                st = states.get(u, {"state": "unknown", "uptime": 0})
                entry["games"].append({"name": g.get("name", u), "unit": u,
                                       "state": st["state"], "uptime": st["uptime"]})
            for s in h.get("services", []):
                u = s.get("unit")
                st = states.get(u, {"state": "unknown", "uptime": 0})
                entry["services"].append({"name": s.get("name", u), "unit": u,
                                          "state": st["state"], "uptime": st["uptime"]})
        out.append(entry)
    return {"hosts": out}


def log_tail(host, unit, lines=40):
    if not (host_ok(host) and host_ok(unit)):
        return "bad request"
    ok, text = ssh(host, f"journalctl -u {unit} -n {int(lines)} -o cat")
    return text


def console(host, unit, console_cmd, command):
    if not (host_ok(host) and host_ok(unit)):
        return "bad request"
    b64 = base64.b64encode(command.encode()).decode()
    remote = (f'c=$(echo {b64} | base64 -d); {console_cmd} "$c"; sleep 1; '
              f'journalctl -u {unit} -n 40 -o cat')
    ok, text = ssh(host, remote, timeout=15)
    return text


def action(host, unit, act):
    if not (host_ok(host) and host_ok(unit)) or act not in ("start", "stop", "restart"):
        return "bad request"
    ok, text = ssh(host, f"sudo -n systemctl {act} {unit}", timeout=20)
    return text or ("ok" if ok else "failed")


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, body, ctype="application/json"):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass

    def do_OPTIONS(self):
        self._send(200, b"")

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        if u.path == "/status":
            try:
                self._send(200, json.dumps(status()))
            except Exception as exc:  # noqa: BLE001
                self._send(500, json.dumps({"error": str(exc)}))
        elif u.path == "/log":
            body = log_tail(q.get("host", [""])[0], q.get("unit", [""])[0],
                            q.get("lines", ["40"])[0])
            self._send(200, body, "text/plain; charset=utf-8")
        else:
            self._send(404, "not found", "text/plain")

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        try:
            data = json.loads(self.rfile.read(length) or b"{}")
        except Exception:
            data = {}
        u = urlparse(self.path)
        if u.path == "/console":
            self._send(200, console(str(data.get("host", "")), str(data.get("unit", "")),
                                    str(data.get("console", "")), str(data.get("command", ""))),
                       "text/plain; charset=utf-8")
        elif u.path == "/action":
            self._send(200, action(str(data.get("host", "")), str(data.get("unit", "")),
                                   str(data.get("action", ""))),
                       "text/plain; charset=utf-8")
        else:
            self._send(404, "not found", "text/plain")


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8787
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
