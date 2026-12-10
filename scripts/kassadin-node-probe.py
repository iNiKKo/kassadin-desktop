#!/usr/bin/env python3
import json
import socket
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor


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


def has_local_ipv4() -> bool:
    """False while DHCP/interface setup is still in progress."""
    try:
        out = subprocess.check_output(
            ["ip", "-4", "-o", "addr", "show", "up"],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=1,
        )
    except Exception:
        return True
    for line in out.splitlines():
        parts = line.split()
        if "inet" not in parts:
            continue
        try:
            addr = parts[parts.index("inet") + 1]
        except IndexError:
            continue
        if not addr.startswith("127."):
            return True
    return False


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
    if targets and not has_local_ipv4():
        # Network is not configured yet: report "unknown" so the UI shows CHECKING,
        # not OFFLINE. The 3 s boot probe will retry once the lease is in.
        print(json.dumps({str(i): None for i in range(len(targets))}))
        return
    with ThreadPoolExecutor(max_workers=max(1, len(targets))) as pool:
        results = list(pool.map(is_alive, targets))
    res = {str(i): alive for i, alive in enumerate(results)}
    print(json.dumps(res))


if __name__ == "__main__":
    main()
