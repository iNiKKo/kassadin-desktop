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
    """Return list of {pct, temp} for all AMD/Intel/NVIDIA GPUs, plus max summary."""
    gpus = []
    for card_dev in sorted(glob.glob("/sys/class/drm/card[0-9]*/device")):
        card_dir = os.path.dirname(card_dev)
        busy = read_int(os.path.join(card_dev, "gpu_busy_percent"))
        if busy is None:
            cur = read_int(os.path.join(card_dir, "gt_cur_freq_mhz")) or read_int(os.path.join(card_dir, "gt/gt0/rps_cur_freq_mhz"))
            mx = read_int(os.path.join(card_dir, "gt_max_freq_mhz")) or read_int(os.path.join(card_dir, "gt/gt0/rps_max_freq_mhz"))
            mn = read_int(os.path.join(card_dir, "gt_min_freq_mhz")) or read_int(os.path.join(card_dir, "gt/gt0/rps_min_freq_mhz")) or 0
            if cur is not None and mx is not None and mx > mn:
                busy = max(0, min(100, round(((cur - mn) / float(mx - mn)) * 100)))
        temp = None
        for hw in glob.glob(os.path.join(card_dev, "hwmon/hwmon*")):
            for tp in glob.glob(os.path.join(hw, "temp*_input")):
                val = read_int(tp)
                if val is not None and 0 < val < 150000:
                    temp = round(val / 1000.0, 1)
                    break
            if temp is not None:
                break
        if busy is not None or temp is not None:
            gpus.append({"pct": round(busy or 0, 1), "temp": temp or 0.0})
    if not gpus:
        try:
            r = subprocess.run(
                ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"],
                capture_output=True, text=True, timeout=1.5,
            )
            if r.returncode == 0:
                for line in r.stdout.strip().splitlines():
                    parts = [p.strip() for p in line.split(",")]
                    if len(parts) >= 2:
                        gpus.append({"pct": round(float(parts[0]), 1), "temp": round(float(parts[1]), 1)})
        except Exception:
            pass
    max_pct = max((g["pct"] for g in gpus), default=0.0)
    max_tmp = max((g["temp"] for g in gpus), default=0.0)
    return max_pct, max_tmp, gpus


def main():
    cpu_temp = get_cpu_temp()
    gpu_pct, gpu_temp, gpus = get_gpu_metrics()
    print(json.dumps({"cpu_temp": cpu_temp, "gpu_pct": gpu_pct, "gpu_temp": gpu_temp, "gpus": gpus}))


if __name__ == "__main__":
    main()
