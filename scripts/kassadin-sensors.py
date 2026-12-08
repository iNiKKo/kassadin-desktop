#!/usr/bin/env python3
"""Portable multi-CPU / multi-GPU hwmon + sysfs fallback for KASSADIN Telemetry."""
import glob
import json
import os
import subprocess


def read_int(path):
    try:
        with open(path) as f:
            return int(f.read().strip())
    except Exception:
        return None


def read_str(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except Exception:
        return ""


def get_cpu_temp():
    """Return max real CPU die/package temp across all CPUs/sockets."""
    temps = []
    for hw in glob.glob("/sys/class/hwmon/hwmon*"):
        name = read_str(os.path.join(hw, "name"))
        if name not in ("k10temp", "zenpower", "coretemp", "cpu_thermal", "acpitz"):
            continue
        # Prefer Tdie over Tctl on Threadripper/Zen (Tctl can have +27C offset)
        tdie = None
        other = []
        for tp in sorted(glob.glob(os.path.join(hw, "temp*_input"))):
            val = read_int(tp)
            if val is None or val <= 0 or val >= 150000:
                continue
            lbl = read_str(tp.replace("_input", "_label")).lower()
            c = val / 1000.0
            if "tdie" in lbl or "package" in lbl:
                tdie = c
            else:
                other.append(c)
        if tdie is not None:
            temps.append(tdie)
        elif other:
            temps.append(max(other))
    return round(max(temps), 1) if temps else 0.0


def get_gpu_metrics():
    """Return max GPU usage % and temp across AMD/Intel/NVIDIA GPUs."""
    usages = []
    temps = []
    for card in sorted(glob.glob("/sys/class/drm/card[0-9]*/device")):
        busy = read_int(os.path.join(card, "gpu_busy_percent"))
        if busy is not None:
            usages.append(busy)
        for hw in glob.glob(os.path.join(card, "hwmon/hwmon*")):
            for tp in glob.glob(os.path.join(hw, "temp*_input")):
                val = read_int(tp)
                if val is not None and 0 < val < 150000:
                    temps.append(val / 1000.0)
                    break
    if not usages:
        try:
            r = subprocess.run(
                ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"],
                capture_output=True, text=True, timeout=1.5,
            )
            if r.returncode == 0:
                for line in r.stdout.strip().splitlines():
                    parts = [p.strip() for p in line.split(",")]
                    if len(parts) >= 2:
                        usages.append(float(parts[0]))
                        temps.append(float(parts[1]))
        except Exception:
            pass
    return (round(max(usages), 1) if usages else 0.0), (round(max(temps), 1) if temps else 0.0)


def main():
    cpu_temp = get_cpu_temp()
    gpu_pct, gpu_temp = get_gpu_metrics()
    print(json.dumps({"cpu_temp": cpu_temp, "gpu_pct": gpu_pct, "gpu_temp": gpu_temp}))


if __name__ == "__main__":
    main()
