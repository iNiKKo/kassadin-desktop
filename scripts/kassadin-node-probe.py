#!/usr/bin/env python3
import json
import socket
import subprocess
import sys


def resolve_ssh(target: str) -> tuple[str, int]:
    host = target.split("@")[-1]
    port = 22
    try:
        out = subprocess.check_output(["ssh", "-G", target], text=True, stderr=subprocess.DEVNULL, timeout=2)
        for line in out.splitlines():
            if line.startswith("hostname "):
                host = line.split(" ", 1)[1].strip()
            elif line.startswith("port "):
                try:
                    port = int(line.split(" ", 1)[1].strip())
                except ValueError:
                    pass
    except Exception:
        pass
    return host, port


def is_alive(target: str) -> bool:
    if not target:
        return False
    host, port = resolve_ssh(target)
    try:
        with socket.create_connection((host, port), timeout=1.2):
            return True
    except Exception:
        return False


def main():
    targets = sys.argv[1:]
    res = {str(i): is_alive(t) for i, t in enumerate(targets)}
    print(json.dumps(res))


if __name__ == "__main__":
    main()
