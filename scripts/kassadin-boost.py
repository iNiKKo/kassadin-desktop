#!/usr/bin/env python3
"""KASSADIN Window-Targeted Latency / FPS Booster & Auto-Restore Watcher."""
import glob
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time

STATE_DIR = os.path.expanduser("~/.local/state")
STATE_FILE = os.path.join(STATE_DIR, "kassadin-boost.json")
WATCHER_PID_FILE = os.path.join(STATE_DIR, "kassadin-boost-watcher.pid")

BG_THROTTLE_NAMES = {
    "ollama", "baloo_file", "baloo_file_extractor", "zen-bin", "firefox",
    "chromium", "discord", "yay", "pacman", "kassadin-update",
    "steamwebhelper", "discovernotifier", "ksystemstats",
}
PAUSE_USER_UNITS = [
    "app-org.kde.discover.notifier@autostart.service",
    "kde-baloo-idle-monitor.service",
]


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def read_first(path, default=""):
    try:
        with open(path) as f:
            return f.read().strip()
    except Exception:
        return default


def load_state():
    try:
        with open(STATE_FILE) as f:
            return json.load(f)
    except Exception:
        return {}


def save_state(st):
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(STATE_FILE, "w") as f:
        json.dump(st, f, indent=2)


def get_bt_info():
    r = run(["pactl", "list", "cards"])
    if r.returncode != 0:
        return None, None, []
    card, active_prof, profiles = None, None, []
    cur_card, in_profiles = None, False
    for line in r.stdout.splitlines():
        m = re.match(r"^\s*Name:\s*(bluez_card\.\S+)", line)
        if m:
            cur_card = m.group(1)
            card = cur_card
            in_profiles = False
            continue
        if cur_card:
            if re.match(r"^\s*Profiles:\s*$", line):
                in_profiles = True
                continue
            if re.match(r"^\s*Active Profile:\s*(\S+)", line):
                active_prof = line.split(":", 1)[1].strip()
                in_profiles = False
                continue
            if in_profiles:
                pm = re.match(r"^\s{2,}([a-zA-Z0-9_.-]+):\s", line)
                if pm:
                    profiles.append(pm.group(1))
                elif not line.startswith("\t\t"):
                    in_profiles = False
            if line.startswith("Card #"):
                cur_card = None
    return card, active_prof, profiles


def get_pw_quantum():
    r = run(["pw-metadata", "-n", "settings"])
    if r.returncode != 0:
        return "1024", "0"
    q, fq = "1024", "0"
    for line in r.stdout.splitlines():
        if "'clock.quantum'" in line:
            m = re.search(r"value:'([^']+)'", line)
            if m:
                q = m.group(1)
        elif "'clock.force-quantum'" in line:
            m = re.search(r"value:'([^']+)'", line)
            if m:
                fq = m.group(1)
    return q, fq


def get_gpu_info():
    cards = sorted(glob.glob("/sys/class/drm/card*/device/power_dpm_force_performance_level"))
    if cards:
        dpm = read_first(cards[0], "auto")
        prof_path = os.path.join(os.path.dirname(cards[0]), "pp_power_profile_mode")
        prof = "AUTO"
        for line in read_first(prof_path).splitlines():
            if "*" in line and ":" in line:
                prof = line.split(":")[0].strip().split()[-1].replace("*", "")
                break
        return dpm, prof
    if shutil.which("nvidia-smi"):
        r = run(["nvidia-smi", "--query-gpu=pstate,persistence_mode", "--format=csv,noheader,nounits"])
        if r.returncode == 0 and r.stdout.strip():
            parts = [p.strip() for p in r.stdout.strip().splitlines()[0].split(",")]
            pstate = parts[0] if parts else "N/A"
            pm = "PM" if len(parts) > 1 and parts[1].lower() == "enabled" else "AUTO"
            return pstate, pm
    return "N/A", "N/A"


def kread(group, key, default=""):
    r = run(["kreadconfig6", "--file", os.path.expanduser("~/.config/kwinrc"), "--group", group, "--key", key])
    val = r.stdout.strip()
    return val if val else default


def kwrite(group, key, val):
    if val == "":
        run(["kwriteconfig6", "--file", os.path.expanduser("~/.config/kwinrc"), "--group", group, "--key", key, "--delete"])
    else:
        run(["kwriteconfig6", "--file", os.path.expanduser("~/.config/kwinrc"), "--group", group, "--key", key, val])


def get_process_tree(root_pid):
    """Return set of root_pid and all descendant PIDs."""
    r = run(["ps", "-eo", "pid=,ppid="])
    children = {}
    for line in r.stdout.splitlines():
        parts = line.split()
        if len(parts) == 2:
            p, pp = int(parts[0]), int(parts[1])
            children.setdefault(pp, []).append(p)
    result = set()
    stack = [int(root_pid)]
    while stack:
        cur = stack.pop()
        if cur in result:
            continue
        result.add(cur)
        stack.extend(children.get(cur, []))
    return result


def pid_alive(pid):
    return pid > 0 and os.path.exists(f"/proc/{pid}")


def resolve_pid_by_name(name):
    r = run(["ps", "-eo", "pid=,comm=,args="])
    q = (name or "").strip().lower()
    if not q:
        return 0
    for line in r.stdout.splitlines():
        parts = line.strip().split(None, 2)
        if len(parts) < 2:
            continue
        pid = int(parts[0])
        if pid == os.getpid():
            continue
        comm = parts[1].lower()
        args = parts[2].lower() if len(parts) > 2 else comm
        if q in comm or q in args:
            return pid
    return 0


def gamemode_ctl(pid, register=True):
    if pid <= 0:
        return
    method = "RegisterGame" if register else "UnregisterGame"
    run([
        "gdbus", "call", "--session",
        "--dest", "com.feralinteractive.GameMode",
        "--object-path", "/com/feralinteractive/GameMode",
        "--method", f"com.feralinteractive.GameMode.{method}",
        str(pid),
    ])


def prioritize_target(pid, nice_val=-12, io_class="1", io_level="0"):
    if not pid_alive(pid):
        return
    for p in get_process_tree(pid):
        run(["renice", "-n", str(nice_val), "-p", str(p)])
        run(["ionice", "-c", io_class, "-n", io_level, "-p", str(p)])


def throttle_background(target_pids, enable=True):
    r = run(["ps", "-eo", "pid=,comm="])
    throttled = []
    ncpu = os.cpu_count() or 12
    bg_cores = f"{max(0, ncpu - 2)}-{ncpu - 1}"
    all_cores = f"0-{ncpu - 1}"
    for line in r.stdout.splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) != 2:
            continue
        pid = int(parts[0])
        comm = parts[1].strip().lower()
        if pid in target_pids:
            continue
        if any(b in comm for b in BG_THROTTLE_NAMES):
            if enable:
                run(["renice", "-n", "10", "-p", str(pid)])
                run(["ionice", "-c", "3", "-p", str(pid)])
                run(["taskset", "-apc", bg_cores, str(pid)])
                throttled.append(pid)
            else:
                run(["renice", "-n", "0", "-p", str(pid)])
                run(["ionice", "-c", "2", "-n", "4", "-p", str(pid)])
                run(["taskset", "-apc", all_cores, str(pid)])
    return throttled


def get_status():
    st = load_state()
    wpid = st.get("watcher_pid", 0)
    tpid = st.get("target_pid", 0)
    active = bool(st.get("active", False)) and (wpid == 0 or pid_alive(wpid))
    gov = read_first("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor", "unknown")
    pp = run(["powerprofilesctl", "get"]).stdout.strip() or "unknown"
    dpm, gpu_prof = get_gpu_info()
    pw_q, pw_fq = get_pw_quantum()
    bt_card, bt_prof, _ = get_bt_info()
    nmi = read_first("/proc/sys/kernel/nmi_watchdog", "1")
    baloo_susp = "Suspended" in run(["balooctl6", "status"]).stdout
    lat = kread("Compositing", "LatencyPolicy", "Medium")
    bench_max = 0
    try:
        with open(os.path.join(STATE_DIR, "kassadin-bench.json")) as bf:
            bench_max = int(json.load(bf).get("max_us", 0))
    except Exception:
        pass

    return {
        "active": active,
        "target_pid": tpid,
        "target_name": st.get("target_name", ""),
        "mode": st.get("mode", "ultra"),
        "bt_mode": st.get("bt_mode", "keep"),
        "cpu_gov": gov,
        "power_profile": pp,
        "gpu_dpm": dpm,
        "gpu_profile": gpu_prof,
        "kwin_latency": lat,
        "pw_quantum": pw_fq if pw_fq != "0" else pw_q,
        "bt_profile": bt_prof or "none",
        "baloo_suspended": baloo_susp,
        "root_boosted": (dpm == "high" and nmi == "0"),
        "bench_max_us": bench_max,
    }


def apply_boost(pid, name, mode, bt_mode):
    st = load_state()
    if not st.get("active"):
        bt_card, bt_prof, _ = get_bt_info()
        paused_units = []
        if mode in ("ultra", "comp"):
            for u in PAUSE_USER_UNITS:
                if run(["systemctl", "--user", "is-active", u]).stdout.strip() == "active":
                    paused_units.append(u)
        st = {
            "active": True,
            "target_pid": pid,
            "target_name": name,
            "mode": mode,
            "bt_mode": bt_mode,
            "watcher_pid": os.getpid(),
            "prev_power_profile": run(["powerprofilesctl", "get"]).stdout.strip() or "balanced",
            "prev_latency": kread("Compositing", "LatencyPolicy", ""),
            "prev_tearing": kread("Compositing", "AllowTearing", ""),
            "prev_blur": kread("Plugins", "blurEnabled", ""),
            "prev_anim": kread("KDE", "AnimationDurationFactor", ""),
            "prev_bt_card": bt_card or "",
            "prev_bt_profile": bt_prof or "",
            "paused_units": paused_units,
        }
        save_state(st)

    run(["powerprofilesctl", "set", "performance"])
    if pid > 0:
        gamemode_ctl(pid, register=True)
    apply_root(True)

    if mode == "balanced":
        kwrite("Compositing", "LatencyPolicy", "Low")
        kwrite("Compositing", "AllowTearing", "true")
        run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
        if pid > 0:
            prioritize_target(pid, nice_val=-8, io_class="2", io_level="0")
    else:
        # ultra or comp
        kwrite("Compositing", "LatencyPolicy", "ExtremelyLow")
        kwrite("Compositing", "AllowTearing", "true")
        kwrite("Plugins", "blurEnabled", "false")
        kwrite("KDE", "AnimationDurationFactor", "0")
        run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
        run(["balooctl6", "suspend"])
        for u in st.get("paused_units", []):
            run(["systemctl", "--user", "stop", u])
        if pid > 0:
            tpids = get_process_tree(pid) if pid_alive(pid) else set()
            prioritize_target(pid, nice_val=-15, io_class="1", io_level="0")
            throttle_background(tpids, enable=True)

    if mode in ("ultra", "comp"):
        run(["pw-metadata", "-n", "settings", "0", "clock.force-quantum", "128"])

    bt_card, bt_prof, profiles = get_bt_info()
    if bt_card:
        if bt_mode == "sbc" and "a2dp-sink-sbc" in profiles and bt_prof != "a2dp-sink-sbc":
            run(["pactl", "set-card-profile", bt_card, "a2dp-sink-sbc"])
        elif bt_mode == "sbc-xq" and "a2dp-sink-sbc_xq" in profiles and bt_prof != "a2dp-sink-sbc_xq":
            run(["pactl", "set-card-profile", bt_card, "a2dp-sink-sbc_xq"])


def restore_all():
    st = load_state()
    if not st:
        return
    prev_pp = st.get("prev_power_profile", "balanced")
    if prev_pp in ("power-saver", "balanced", "performance"):
        run(["powerprofilesctl", "set", prev_pp])
    kwrite("Compositing", "LatencyPolicy", st.get("prev_latency", ""))
    kwrite("Compositing", "AllowTearing", st.get("prev_tearing", ""))
    kwrite("Plugins", "blurEnabled", st.get("prev_blur", ""))
    kwrite("KDE", "AnimationDurationFactor", st.get("prev_anim", ""))
    run(["qdbus6", "org.kde.KWin", "/KWin", "reconfigure"])
    run(["balooctl6", "resume"])
    for u in st.get("paused_units", []):
        run(["systemctl", "--user", "start", u])
    run(["pw-metadata", "-n", "settings", "0", "clock.force-quantum", "0"])
    throttle_background(set(), enable=False)

    bt_card, _, profiles = get_bt_info()
    prev_bt = st.get("prev_bt_profile", "")
    if bt_card and prev_bt and prev_bt in profiles:
        run(["pactl", "set-card-profile", bt_card, prev_bt])

    tpid = st.get("target_pid", 0)
    gamemode_ctl(tpid, register=False)
    apply_root(False)
    if pid_alive(tpid):
        prioritize_target(tpid, nice_val=0, io_class="2", io_level="4")

    st["active"] = False
    st["watcher_pid"] = 0
    save_state(st)
    try:
        os.remove(WATCHER_PID_FILE)
    except OSError:
        pass


def stop_boost():
    st = load_state()
    wpid = st.get("watcher_pid", 0)
    if wpid and wpid != os.getpid() and pid_alive(wpid):
        try:
            os.kill(wpid, signal.SIGTERM)
            time.sleep(0.3)
        except Exception:
            pass
    restore_all()
    print(json.dumps(get_status()))


def watch_loop(pid, name, mode, bt_mode):
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(WATCHER_PID_FILE, "w") as f:
        f.write(str(os.getpid()))

    inhibit_proc = subprocess.Popen(
        ["systemd-inhibit", "--what=idle:sleep", "--who=KASSADIN-BOOST", "--why=Game Mode Active", "sleep", "infinity"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )

    def handle_sig(_s, _f):
        inhibit_proc.terminate()
        restore_all()
        sys.exit(0)

    signal.signal(signal.SIGTERM, handle_sig)
    signal.signal(signal.SIGINT, handle_sig)

    apply_boost(pid, name, mode, bt_mode)

    # Poll until the target game PID exits (or until stopped if system-wide)
    tick = 0
    while True:
        if pid > 0 and not pid_alive(pid):
            break
        time.sleep(2)
        tick += 1
        if pid > 0 and tick % 5 == 0 and mode in ("ultra", "comp"):
            prioritize_target(pid, nice_val=-15, io_class="1", io_level="0")

    inhibit_proc.terminate()
    restore_all()


def start_watcher(pid, name, mode, bt_mode):
    if pid <= 0 and name and name != "SYSTEM":
        pid = resolve_pid_by_name(name)
    if pid <= 0:
        pid = 0
        name = "SYSTEM"
    # Stop any previous watcher cleanly
    if get_status()["active"]:
        stop_boost()
    subprocess.Popen(
        [sys.executable, os.path.abspath(__file__), "_watch", str(pid), name, mode, bt_mode],
        start_new_session=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    time.sleep(0.8)
    print(json.dumps(get_status()))


def apply_root(enable=True):
    """Game-mode-only hardware power lock (GPU DPM high keeps idle watts/fans higher)."""
    lvl = "high" if enable else "auto"
    for p in glob.glob("/sys/class/drm/card*/device/power_dpm_force_performance_level"):
        try:
            with open(p, "w") as f:
                f.write(lvl + "\n")
        except Exception:
            pass
    if shutil.which("nvidia-smi"):
        run(["nvidia-smi", "-pm", "1" if enable else "0"])
        if shutil.which("nvidia-settings"):
            run(["nvidia-settings", "-a", f"[gpu:0]/GpuPowerMizerMode={'1' if enable else '0'}"])
    for p in glob.glob("/sys/devices/system/cpu/cpu*/cpuidle/state3/disable"):
        try:
            with open(p, "w") as f:
                f.write("1\n" if enable else "0\n")
        except Exception:
            pass
    epp = "performance" if enable else "balance_performance"
    for p in glob.glob("/sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference"):
        try:
            with open(p, "w") as f:
                f.write(epp + "\n")
        except Exception:
            pass
    # Also ensure permanent sysctl defaults are active right now
    if enable:
        run(["sysctl", "-w", "vm.swappiness=10", "vm.stat_interval=10",
             "vm.compaction_proactiveness=0", "kernel.nmi_watchdog=0",
             "net.core.busy_poll=50", "net.core.busy_read=50"])
        if os.path.exists("/proc/sys/kernel/split_lock_mitigate"):
            run(["sysctl", "-w", "kernel.split_lock_mitigate=0"])


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "status":
        print(json.dumps(get_status()))
    elif cmd == "start" and len(sys.argv) >= 6:
        start_watcher(int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5])
    elif cmd == "_watch" and len(sys.argv) >= 6:
        watch_loop(int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5])
    elif cmd == "off":
        stop_boost()
    elif cmd == "--apply-root":
        apply_root(True)
    elif cmd == "--revert-root":
        apply_root(False)
    elif cmd == "root-toggle":
        st = get_status()
        arg = "--revert-root" if st["root_boosted"] else "--apply-root"
        run(["pkexec", "python3", os.path.abspath(__file__), arg])
        print(json.dumps(get_status()))


if __name__ == "__main__":
    main()
