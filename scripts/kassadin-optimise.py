#!/usr/bin/env python3
"""KASSADIN // SYSTEM OPTIMISE

Read-only detection plus a small, snapshot-backed apply/revert path.

Design rules:
  - never assume a distro default is drift (CachyOS manages most of this);
  - every apply snapshots the files it touches;
  - boot-affecting items are detected, not applied, until they have a
    dedicated safe backend (systemd-boot BLS / Limine);
  - status is always safe to run as the desktop user.
"""
from __future__ import annotations

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time

STATE_DIR = "/var/lib/kassadin-optimise"
SNAPSHOT_DIR = os.path.join(STATE_DIR, "snapshots")
LATEST_LINK = os.path.join(STATE_DIR, "latest")
REBOOT_MARKER = os.path.join(STATE_DIR, "reboot-required")
SYSCTL_DIRS = ("/etc/sysctl.d", "/run/sysctl.d", "/usr/lib/sysctl.d")
PROFILE_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "optimise", "profiles"
)
DEFAULT_SYSCTL_FILE = "/etc/sysctl.d/99-zz-kassadin-optimise.conf"
BLS_DIR = "/boot/loader/entries"
LOADER_CONF = "/boot/loader/loader.conf"
KERNEL_CMDLINE = "/etc/kernel/cmdline"


# ---------------------------------------------------------------- helpers

def run(cmd, timeout=30):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception as exc:
        return subprocess.CompletedProcess(cmd, 1, "", str(exc))


def read(path, default=""):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            return fh.read().strip()
    except Exception:
        return default


def norm(value):
    return re.sub(r"\s+", " ", str(value).strip())


def os_release():
    data = {}
    for line in read("/etc/os-release").splitlines():
        if "=" in line:
            key, val = line.split("=", 1)
            data[key.strip()] = val.strip().strip('"').strip("'")
    return data


def cpu_vendor():
    text = read("/proc/cpuinfo").lower()
    if "authenticamd" in text:
        return "amd"
    if "genuineintel" in text:
        return "intel"
    return "other"


def kernel_version():
    return os.uname().release


def kernel_config(flag):
    for path in (f"/boot/config-{kernel_version()}", "/proc/config.gz"):
        if path.endswith(".gz") and os.path.exists(path):
            try:
                import gzip

                with gzip.open(path, "rt", errors="replace") as fh:
                    for line in fh:
                        if line.startswith(flag + "="):
                            return line.strip().split("=", 1)[1]
            except Exception:
                pass
        elif os.path.exists(path):
            for line in read(path).splitlines():
                if line.startswith(flag + "="):
                    return line.strip().split("=", 1)[1]
    return ""


def bootloader():
    if os.path.exists("/etc/default/limine"):
        return "limine"
    # bootctl works as the desktop user even when /boot/EFI is root-only, so it
    # is the reliable way to distinguish a measured UKI from a BLS entry set.
    if shutil.which("bootctl"):
        status = run(["bootctl", "status"]).stdout
        if "systemd-boot" in status:
            if "Measured UKI: yes" in status:
                return "systemd-boot-uki"
            if os.path.isdir(BLS_DIR):
                return "systemd-boot-bls"
    if glob.glob("/boot/EFI/Linux/*.efi"):
        return "systemd-boot-uki"
    if os.path.isdir(BLS_DIR):
        return "systemd-boot-bls"
    if os.path.exists("/boot/grub/grub.cfg"):
        return "grub"
    if os.path.isdir("/boot/EFI/refind"):
        return "refind"
    return "unknown"


def root_fs():
    r = run(["findmnt", "-no", "FSTYPE", "/"])
    return r.stdout.strip() or "unknown"


def root_options():
    r = run(["findmnt", "-no", "OPTIONS", "/"])
    return r.stdout.strip() or ""


def sysctl_value(key):
    r = run(["sysctl", "-n", key])
    if r.returncode != 0:
        return None
    return norm(r.stdout)


def sysctl_files(key):
    """Return [(path, value)] for every sysctl.d file that sets key."""
    found = []
    pattern = re.compile(r"^\s*" + re.escape(key) + r"\s*=\s*(.*?)\s*$")
    for directory in SYSCTL_DIRS:
        for path in glob.glob(os.path.join(directory, "*.conf")):
            for line in read(path).splitlines():
                m = pattern.match(line)
                if m:
                    found.append((path, norm(m.group(1))))
                    break
    rank = {"/usr/lib/sysctl.d": 0, "/run/sysctl.d": 1, "/etc/sysctl.d": 2}
    found.sort(key=lambda item: (os.path.basename(item[0]), rank.get(os.path.dirname(item[0]), 0)))
    return found


def unit_state(unit):
    r = run(["systemctl", "is-enabled", unit])
    return r.stdout.strip() or "unknown"


def unit_status(unit):
    return {
        "enabled": unit_state(unit) == "enabled",
        "active": run(["systemctl", "is-active", unit]).stdout.strip() == "active",
    }


def package_installed(name):
    if not shutil.which("pacman"):
        return None
    r = run(["pacman", "-Qq", name])
    return r.returncode == 0


def zram_device():
    for path in sorted(glob.glob("/sys/block/zram*/disksize")):
        try:
            if int(read(path, "0")) > 0:
                return os.path.basename(os.path.dirname(path))
        except ValueError:
            pass
    return ""


def zram_active():
    return bool(zram_device())


def zswap_enabled():
    return read("/sys/module/zswap/parameters/enabled", "N") in ("Y", "1", "y", "yes")


def sysfs_active(path):
    """Return the bracketed active value from a sysfs choice file."""
    value = read(path)
    match = re.search(r"\[([^\]]+)\]", value)
    return match.group(1) if match else value


def human_bytes(value):
    try:
        size = float(value)
    except (TypeError, ValueError):
        return "?"
    for unit in ("B", "K", "M", "G", "T"):
        if size < 1024 or unit == "T":
            return f"{size:.0f}{unit}" if unit == "B" else f"{size:.1f}{unit}"
        size /= 1024
    return f"{size:.1f}T"


def memory_stalls():
    allocstall = 0
    compact = 0
    for line in read("/proc/vmstat").splitlines():
        parts = line.split()
        if len(parts) != 2:
            continue
        if parts[0].startswith("allocstall_"):
            allocstall += int(parts[1])
        elif parts[0] == "compact_stall":
            compact = int(parts[1])
    psi = 0.0
    match = re.search(r"some avg10=([0-9.]+)", read("/proc/pressure/memory"))
    if match:
        psi = float(match.group(1))
    return allocstall, compact, psi


def default_iface():
    r = run(["ip", "-o", "route", "show", "default"])
    for line in r.stdout.splitlines():
        parts = line.split()
        if "dev" in parts:
            return parts[parts.index("dev") + 1]
    return ""


def first_nvme():
    disks = sorted(glob.glob("/sys/block/nvme*n1"))
    return disks[0] if disks else ""


def desktop_homes():
    homes = [p for p in glob.glob("/home/*") if os.path.isdir(p)]
    return homes or ["/root"]


def pacman_pkg(name):
    if not shutil.which("pacman"):
        return None
    r = run(["pacman", "-Q", name])
    if r.returncode != 0:
        return None
    parts = r.stdout.strip().split()
    return (parts[0], parts[1]) if len(parts) >= 2 else (name, "")


def gpu_bdfs():
    found = []
    for device in glob.glob("/sys/bus/pci/devices/*"):
        klass = read(os.path.join(device, "class"))
        if klass in ("0x030000", "0x030200", "0x038000"):
            found.append(os.path.basename(device))
    return found


def lspci_region0(bdf):
    r = run(["lspci", "-vv", "-s", bdf])
    match = re.search(r"(?:Region 0: )?Memory at .*?\[size=([0-9]+[MG])\]", r.stdout)
    return match.group(1) if match else ""


def systemd_watchdog():
    r = run(["systemctl", "show", "-p", "RuntimeWatchdogUSec", "--value"])
    return r.stdout.strip()


def current_boot_id():
    return read("/proc/sys/kernel/random/boot_id")


def mark_reboot():
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(REBOOT_MARKER, "w", encoding="utf-8") as fh:
        fh.write(current_boot_id() + "\n")


def reboot_pending():
    if not os.path.exists(REBOOT_MARKER):
        return False
    stored = read(REBOOT_MARKER)
    current = current_boot_id()
    if stored and current and stored != current:
        try:
            os.remove(REBOOT_MARKER)
        except OSError:
            pass
        return False
    return True


# ---------------------------------------------------------------- item checks

def check_sysctl(item):
    wanted = item.get("wanted", {})
    missing = []
    diffs = []
    for key, want in wanted.items():
        current = sysctl_value(key)
        if current is None:
            missing.append(key)
            continue
        if current != norm(want):
            diffs.append(f"{key}={current}")
        files = sysctl_files(key)
        if files:
            winner = files[-1]
            if norm(winner[1]) != norm(want):
                # The winning file does not provide the wanted value.
                diffs.append(f"{key} winner={os.path.basename(winner[0])}")
    if missing:
        return "unsupported", "missing: " + ", ".join(missing), False
    if diffs:
        return "drift", f"{len(diffs)} differ", False
    return "ok", "applied", False


def check_zram_zswap(_item):
    device = zram_device()
    zswap = zswap_enabled()
    if device and zswap:
        return "drift", "double compression", False
    if device:
        alg = sysfs_active(f"/sys/block/{device}/comp_algorithm").upper() or "ZRAM"
        disksize = read(f"/sys/block/{device}/disksize")
        mm = read(f"/sys/block/{device}/mm_stat").split()
        data = mm[0] if mm else ""
        allocstall, compact, psi = memory_stalls()
        stall = allocstall + compact
        detail = f"{alg} {human_bytes(disksize)} · {human_bytes(data)} · STALL {stall}"
        return "ok", detail, stall > 0 or psi > 0.5
    if zswap:
        return "ok", "zswap only", False
    return "ok", "no compressed swap", False


def check_boot_fallback(_item):
    bl = bootloader()
    if bl == "systemd-boot-bls":
        generator = os.path.exists("/usr/lib/systemd/system-generators/systemd-bless-boot-generator")
        bless = os.path.exists("/usr/lib/systemd/systemd-bless-boot")
        entries = glob.glob(os.path.join(BLS_DIR, "*.conf"))
        counting = any("+" in os.path.basename(p) for p in entries)
        optimised = [p for p in entries if "-optimised" in os.path.basename(p)]
        usable = [p for p in optimised if not re.search(r"\+0(-\d+)?\.conf$", os.path.basename(p))]
        if generator and bless and usable:
            return "ok", "boot counting armed" if counting else "optimised entry blessed", False
        if optimised:
            return "drift", "optimised entry marked bad", False
        return "drift", "boot counting inactive", False
    if bl == "systemd-boot-uki":
        return "unsupported", "UKI: update is not implemented", False
    if bl == "limine":
        return "unsupported", "Limine: manual only", False
    if bl == "grub":
        return "unsupported", "GRUB: update is not implemented", False
    return "unsupported", "unknown bootloader", False


def check_boot_cmdline(item):
    bl = bootloader()
    if bl == "limine":
        text = read("/etc/default/limine")
        if "KERNEL_CMDLINE[default]" in text:
            return "ok", "Limine /etc/default/limine", False
        return "drift", "Limine cmdline file missing", False
    if bl != "systemd-boot-bls":
        return "unsupported", f"{bl}: cmdline check not implemented", False

    loader = read(LOADER_CONF)
    for line in loader.splitlines():
        stripped = line.strip()
        if stripped.startswith("default ") and not stripped.startswith("#"):
            return "unsupported", "explicit loader default", False

    r = run(["bootctl", "list", "--json=short"])
    entry_id = ""
    entry_options = ""
    try:
        entries = json.loads(r.stdout) if r.stdout.strip() else []
        entry = next((e for e in entries if e.get("isDefault")), None)
        if entry is None:
            entry = next((e for e in entries if e.get("isSelected")), None)
        if entry:
            entry_id = entry.get("id", "")
            entry_options = entry.get("options", "")
    except Exception:
        pass
    if not entry_options:
        return "unsupported", "could not read active BLS entry", False

    cmdline = read(KERNEL_CMDLINE)
    if cmdline:
        file_tokens = set(cmdline.split())
        entry_tokens = set(entry_options.split())
        ignored = {t for t in file_tokens if t.startswith("initrd=")}
        file_tokens -= ignored
        if file_tokens != entry_tokens:
            return "conflict", "file ≠ BLS entry", False

    tokens = item.get("boot_tokens", [])
    missing = [token for token in tokens if token not in entry_options.split()]
    if missing:
        return "drift", f"{len(missing)} boot tokens missing", False

    if zswap_enabled() and "zswap.enabled=0" not in entry_options.split():
        return "drift", "zswap enabled on the kernel cmdline", False
    return "ok", entry_id or "BLS entry", False


def check_fs_noatime(_item):
    return ("ok", "on", False) if "noatime" in root_options().split(",") else ("drift", "missing", False)


def check_fs_btrfs(_item):
    fs = root_fs()
    if fs != "btrfs":
        return "unsupported", f"root is {fs}", False
    if shutil.which("snapper"):
        return "ok", "btrfs", False
    return "drift", "btrfs without snapper", False


def check_sched_scx(_item):
    config = kernel_config("CONFIG_SCHED_CLASS_EXT")
    have_ctl = bool(shutil.which("scxctl"))
    if config and config not in ("y", "m"):
        return "unsupported", "kernel lacks sched_ext", False
    if not config:
        if have_ctl:
            return "ok", "scx available · config unreadable", False
        return "unsupported", "kernel config unreadable", False
    if not have_ctl:
        return "unsupported", "scx-scheds missing", False
    active = run(["systemctl", "is-active", "scx"]).stdout.strip()
    return "ok", ("scx active" if active == "active" else "scx stopped"), False


def check_scx(item):
    if not shutil.which("pacman"):
        return "unsupported", "pacman missing", False
    config_flag = kernel_config("CONFIG_SCHED_CLASS_EXT")
    if config_flag and config_flag not in ("y", "m"):
        return "unsupported", "kernel lacks sched_ext", False
    missing = [pkg for pkg in item.get("packages", []) if package_installed(pkg) is False]
    if missing:
        return "drift", "scx packages missing", False
    config = item.get("config", "/etc/scx_loader.toml")
    if not os.path.exists(config):
        return "drift", "scx_loader not configured", False
    enabled = unit_state("scx_loader.service")
    active = run(["systemctl", "is-active", "scx_loader.service"]).stdout.strip()
    if enabled != "enabled" or active != "active":
        return "drift", f"scx_loader {enabled}/{active}", False
    if run(["systemctl", "is-active", "scx.service"]).stdout.strip() == "active":
        return "drift", "scx.service also active", False
    ops = read("/sys/kernel/sched_ext/root/ops", "").strip()
    if not ops.startswith("lavd"):
        return "drift", "scx: " + (ops or "not attached"), False
    detail = "scx_lavd"
    state = run(["scxctl", "get"]).stdout.strip()
    match = re.search(r"in ([A-Za-z]+) mode", state)
    if match:
        detail += " · " + match.group(1)
    return "ok", detail, False


def check_power_profile(item):
    if not shutil.which("powerprofilesctl"):
        return "unsupported", "power-profiles-daemon missing", False
    value = run(["powerprofilesctl", "get"]).stdout.strip()
    accepted = item.get("accepted", ["performance"])
    if value in accepted:
        return "ok", value or "performance", False
    return "drift", value or "unknown", False


def check_unit(item):
    unit = item.get("unit", "")
    if not unit:
        return "unsupported", "no unit", False
    state = unit_state(unit)
    return ("ok", "enabled", False) if state == "enabled" else ("drift", state, False)


def check_package(item):
    name = item.get("package", "")
    installed = package_installed(name)
    if installed is None:
        return "unsupported", "pacman missing", False
    return ("ok", "installed", False) if installed else ("drift", "not installed", False)


def check_cachyos_baseline(_item):
    if package_installed("cachyos-settings") is not True:
        return "drift", "cachyos-settings missing", False
    sw = sysctl_value("vm.swappiness")
    return "distro", f"swappiness {sw}", False


def check_limine_snapshots(_item):
    if bootloader() != "limine":
        return "unsupported", "not a Limine system", False
    if unit_state("limine-snapper-sync.service") != "enabled":
        return "drift", "limine-snapper-sync disabled", False
    return "ok", "snapper entries enabled", False


def check_gpu_platform(_item):
    """Check-only: ReBAR, Mesa policy, KWin scanout/tearing."""
    notes = []
    warn = False
    bdfs = gpu_bdfs()
    if not bdfs:
        return "unsupported", "no GPU", False
    size = lspci_region0(bdfs[0])
    if not size:
        notes.append("REBAR ?")
        warn = True
    elif size.endswith("G"):
        notes.append(f"REBAR {size}")
    else:
        notes.append(f"REBAR {size}")
        warn = True

    mesa = pacman_pkg("mesa")
    if mesa:
        name, version = mesa
        if "git" in name or "devel" in version:
            notes.append("MESA GIT")
            warn = True
        else:
            notes.append("MESA " + version.split("-")[0])
    else:
        notes.append("MESA ?")

    scanout_off = False
    for path in ["/etc/environment"] + glob.glob("/etc/environment.d/*.conf"):
        if "KWIN_DRM_NO_DIRECT_SCANOUT=1" in read(path):
            scanout_off = True
    for home in desktop_homes():
        for path in glob.glob(os.path.join(home, ".config/environment.d/*.conf")):
            if "KWIN_DRM_NO_DIRECT_SCANOUT=1" in read(path):
                scanout_off = True
    notes.append("SCANOUT OFF" if scanout_off else "SCANOUT ON")
    warn = warn or scanout_off

    tearing = ""
    for home in desktop_homes():
        for line in read(os.path.join(home, ".config/kwinrc")).splitlines():
            if line.strip().startswith("AllowTearing="):
                tearing = line.split("=", 1)[1].strip()
    if tearing == "true":
        notes.append("TEAR ON")
    elif tearing == "false":
        notes.append("TEAR OFF")
    return "ok", " · ".join(notes), warn


def check_platform_power(_item):
    """Check-only: C-state driver, amd-pstate/EPP, NVMe scheduler."""
    notes = []
    warn = False
    driver = read("/sys/devices/system/cpu/cpuidle/current_driver")
    notes.append("CSTATE " + ("NONE" if driver == "none" else (driver.upper() or "?")))

    status = read("/sys/devices/system/cpu/amd_pstate/status")
    if status:
        notes.append("PSTATE ACT" if status == "active" else "PSTATE " + status.upper())
        if status != "active":
            warn = True
        prefcore = read("/sys/devices/system/cpu/amd_pstate/prefcore")
        if prefcore and prefcore != "enabled":
            notes.append("PREFCORE OFF")
            warn = True
        epp = read("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference")
        if epp:
            notes.append("EPP " + epp.upper())
            if epp != "performance":
                warn = True
        if read("/sys/devices/system/cpu/cpufreq/boost") == "0":
            notes.append("BOOST OFF")
            warn = True

    nvme = first_nvme()
    if nvme:
        scheduler = sysfs_active(os.path.join(nvme, "queue/scheduler"))
        if scheduler and scheduler != "none":
            notes.append("NVME " + scheduler.upper())
            warn = True
        elif scheduler:
            notes.append("NVME NONE")

    if not notes:
        return "unsupported", "no platform data", False
    return "ok", " · ".join(notes), warn


def check_ntsync(_item):
    mode = kernel_config("CONFIG_NTSYNC")
    if mode not in ("y", "m"):
        return "unsupported", "kernel lacks ntsync", False
    loaded = any(line.startswith("ntsync ") for line in read("/proc/modules").splitlines())
    device = os.path.exists("/dev/ntsync")
    persisted = any(
        line.strip() == "ntsync"
        for path in glob.glob("/etc/modules-load.d/*.conf")
        for line in read(path).splitlines()
    )
    if device and loaded and persisted:
        return "ok", "loaded + persisted", False
    if device and loaded:
        return "drift", "not persisted", False
    return "drift", "module not loaded", False


def check_ethtool_eee(_item):
    if not shutil.which("ethtool"):
        return "unsupported", "no ethtool", False
    iface = default_iface()
    if not iface:
        return "unsupported", "no default iface", False
    r = run(["ethtool", "--show-eee", iface])
    if r.returncode != 0:
        return "unsupported", f"{iface}: no EEE", False
    text = r.stdout.lower()
    if "eee status: enabled" in text:
        return "drift", f"EEE on ({iface})", False
    if "eee status: disabled" in text:
        return "ok", f"EEE off ({iface})", False
    return "unsupported", f"{iface}: EEE unknown", False


def check_mthp(item):
    wanted = item.get("sizes", [64, 128, 256, 512])
    paths = {
        size: f"/sys/kernel/mm/transparent_hugepage/hugepages-{size}kB/enabled"
        for size in wanted
    }
    present = [size for size, path in paths.items() if os.path.exists(path)]
    if not present:
        return "unsupported", "no mTHP", False
    bad = [size for size in present if sysfs_active(paths[size]) != "madvise"]
    if bad:
        return "drift", f"{len(bad)}/{len(present)} not madvise", False
    return "ok", f"{len(present)} sizes madvise", False


def check_server_health(_item):
    watchdog = systemd_watchdog()
    master = sysctl_value("kernel.watchdog") or "?"
    panic = sysctl_value("kernel.panic") or "?"
    hard = sysctl_value("kernel.hardlockup_panic") or "?"
    soft = sysctl_value("kernel.softlockup_panic") or "?"
    smartd = unit_status("smartd.service")["active"]
    lts = pacman_pkg("linux-lts")
    notes = [
        f"WD {watchdog.upper() or '0'}",
        "SMARTD " + ("ON" if smartd else "OFF"),
        "LTS " + ("YES" if lts else "NO"),
    ]
    # On some x86 kernels the legacy nmi_watchdog sysctl reads 0 even while the
    # hardlockup detector reports "NMI watchdog: Enabled". The master
    # kernel.watchdog switch plus the panic flags are the reliable contract.
    drift = (
        watchdog in ("", "0", "0us")
        or master != "1"
        or panic in ("0", "")
        or hard != "1"
        or soft != "1"
        or not smartd
    )
    if drift:
        return "drift", " · ".join(notes), not lts
    return "ok", " · ".join(notes), not lts


def check_doku_health(_item):
    ananicy = run(["systemctl", "is-active", "ananicy-cpp"]).stdout.strip() == "active"
    gamemode = package_installed("gamemode")
    sync = unit_state("limine-snapper-sync.service") == "enabled"
    notes = []
    warn = False
    if ananicy and gamemode:
        notes.append("ANANICY+GAMEMODE")
        warn = True
    elif ananicy:
        notes.append("ANANICY")
    elif gamemode:
        notes.append("GAMEMODE")
    else:
        notes.append("NO PRIO DAEMON")
    if bootloader() == "limine":
        notes.append("LIMINE SYNC" if sync else "LIMINE SYNC OFF")
        warn = warn or not sync
    return "ok", " · ".join(notes), warn


CHECKS = {
    "sysctl": check_sysctl,
    "zram_zswap": check_zram_zswap,
    "boot_fallback": check_boot_fallback,
    "boot_cmdline": check_boot_cmdline,
    "fs_noatime": check_fs_noatime,
    "fs_btrfs": check_fs_btrfs,
    "sched_scx": check_sched_scx,
    "scx": check_scx,
    "power_profile": check_power_profile,
    "unit_enabled": check_unit,
    "package": check_package,
    "cachyos_baseline": check_cachyos_baseline,
    "limine_snapshots": check_limine_snapshots,
    "gpu_platform": check_gpu_platform,
    "platform_power": check_platform_power,
    "ntsync": check_ntsync,
    "ethtool_eee": check_ethtool_eee,
    "mthp": check_mthp,
    "tmpfiles": check_mthp,
    "server_health": check_server_health,
    "doku_health": check_doku_health,
}


# ---------------------------------------------------------------- profile

def pick_profile(explicit=None):
    if explicit:
        name = explicit if explicit.endswith(".json") else explicit + ".json"
        path = name if os.path.isabs(name) else os.path.join(PROFILE_DIR, name)
        if os.path.exists(path):
            return path
        raise FileNotFoundError(path)

    osid = os_release().get("ID", "")
    vendor = cpu_vendor()
    # pkexec strips the session environment. Fall back to the live Wayland/X11
    # sockets so a root apply still picks the desktop profile, not arch-server.
    graphical = bool(os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY"))
    graphical = graphical or bool(glob.glob("/run/user/*/wayland-*"))
    graphical = graphical or os.path.isdir("/tmp/.X11-unix")
    if osid == "cachyos":
        name = "cachyos-intel-desktop" if vendor == "intel" else "cachyos-generic"
    elif osid == "arch":
        if not graphical:
            name = "arch-server"
        else:
            name = "arch-amd-desktop" if vendor == "amd" else "arch-generic"
    else:
        name = "generic"

    for candidate in (name, "generic"):
        path = os.path.join(PROFILE_DIR, candidate + ".json")
        if os.path.exists(path):
            return path
    raise FileNotFoundError("no profile found in " + PROFILE_DIR)


def load_profile(explicit=None):
    path = pick_profile(explicit)
    with open(path, "r", encoding="utf-8") as fh:
        profile = json.load(fh)
    profile["_path"] = path
    return profile


def evaluate(profile):
    items = []
    counts = {"ok": 0, "drift": 0, "conflict": 0, "unsupported": 0, "distro": 0}
    for item in profile.get("items", []):
        kind = item.get("kind", "")
        check = CHECKS.get(kind)
        if check is None:
            state, detail, warn = "unsupported", f"unknown check: {kind}", False
        else:
            state, detail, warn = check(item)
        counts[state] = counts.get(state, 0) + 1
        items.append(
            {
                "id": item.get("id", ""),
                "section": item.get("section", "system"),
                "title": item.get("title", item.get("id", "")),
                "state": state,
                "detail": detail,
                "warn": bool(warn),
                "risk": item.get("risk", "low"),
                "reboot": bool(item.get("reboot", False)),
                "actionable": bool(item.get("actionable", False)),
                "owner": item.get("owner", "kassadin"),
            }
        )

    actionable = counts["drift"] + counts["conflict"]
    applyable = sum(
        1 for item in items
        if item["actionable"] and item["state"] in ("drift", "conflict")
    )
    if actionable == 0:
        state = "OPTIMAL"
    elif counts["conflict"]:
        state = "CONFLICT"
    else:
        state = "1 ITEM" if actionable == 1 else f"{actionable} ITEMS"

    return {
        "profile": profile.get("id", os.path.basename(profile["_path"]).replace(".json", "")),
        "label": profile.get("label", ""),
        "host": os.uname().nodename,
        "distro": os_release().get("ID", "unknown"),
        "kernel": kernel_version(),
        "cpu_vendor": cpu_vendor(),
        "bootloader": bootloader(),
        "root_fs": root_fs(),
        "state": state,
        "counts": counts,
        "applyable": applyable,
        "has_snapshot": bool(latest_snapshot()),
        "items": items,
        "reboot_required": reboot_pending(),
    }


# ---------------------------------------------------------------- snapshot / apply

def _snapshot_root():
    stamp = time.strftime("%Y%m%d-%H%M%S")
    root = os.path.join(SNAPSHOT_DIR, stamp)
    suffix = 1
    while os.path.exists(root):
        root = os.path.join(SNAPSHOT_DIR, f"{stamp}-{suffix}")
        suffix += 1
    return root


def snapshot_files(profile, files, units=None, sysfs=None, eee=None):
    root = _snapshot_root()
    files_dir = os.path.join(root, "files")
    os.makedirs(files_dir, exist_ok=True)
    manifest = {
        "created": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "profile": profile.get("id"),
        "files": [],
        "units": units or {},
        "sysfs": [],
        "eee": eee or [],
    }
    for path, value in (sysfs or {}).items():
        manifest["sysfs"].append({"path": path, "value": value})
    for path in files:
        rel = path.lstrip("/")
        backup = os.path.join(files_dir, rel)
        os.makedirs(os.path.dirname(backup), exist_ok=True)
        if os.path.exists(path):
            shutil.copy2(path, backup)
            manifest["files"].append({"path": path, "backup": backup, "existed": True})
        else:
            manifest["files"].append({"path": path, "backup": backup, "existed": False})
    with open(os.path.join(root, "manifest.json"), "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)

    restore = os.path.join(root, "restore.sh")
    with open(restore, "w", encoding="utf-8") as fh:
        fh.write("#!/bin/sh\nset -eu\n")
        for entry in manifest["files"]:
            if entry["existed"]:
                fh.write(f"install -D -m 0644 {json.dumps(entry['backup'])} {json.dumps(entry['path'])}\n")
            else:
                fh.write(f"rm -f {json.dumps(entry['path'])}\n")
        fh.write("sysctl --system >/dev/null 2>&1 || true\n")
        for entry in manifest.get("sysfs", []):
            if entry.get("value"):
                fh.write(f"printf '%s\\n' {json.dumps(entry['value'])} > {json.dumps(entry['path'])} 2>/dev/null || true\n")
        for entry in manifest.get("eee", []):
            if entry.get("enabled") and entry.get("iface"):
                fh.write(f"ethtool --set-eee {json.dumps(entry['iface'])} eee on >/dev/null 2>&1 || true\n")
        fh.write("systemctl daemon-reexec >/dev/null 2>&1 || true\n")
        if manifest["units"]:
            fh.write("systemctl daemon-reload >/dev/null 2>&1 || true\n")
            for unit, state in manifest["units"].items():
                enable = "enable" if state.get("enabled") else "disable"
                active = "start" if state.get("active") else "stop"
                fh.write(f"systemctl {enable} {json.dumps(unit)} >/dev/null 2>&1 || true\n")
                fh.write(f"systemctl {active} {json.dumps(unit)} >/dev/null 2>&1 || true\n")
    os.chmod(restore, 0o755)

    if os.path.islink(LATEST_LINK) or os.path.exists(LATEST_LINK):
        try:
            os.remove(LATEST_LINK)
        except OSError:
            pass
    os.symlink(os.path.basename(root), LATEST_LINK)
    return root


def write_sysctl_item(item, stamp):
    target = item.get("file") or DEFAULT_SYSCTL_FILE
    os.makedirs(os.path.dirname(target), exist_ok=True)
    lines = [
        "# KASSADIN OPTIMISE — generated " + stamp,
        "# profile item: " + item.get("id", ""),
        "",
    ]
    for key, value in item.get("wanted", {}).items():
        lines.append(f"{key} = {value}")
    with open(target, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    return target


def active_bls_entry():
    r = run(["bootctl", "list", "--json=short"])
    try:
        entries = json.loads(r.stdout) if r.stdout.strip() else []
        entry = next((e for e in entries if e.get("isDefault")), None)
        if entry is None:
            entry = next((e for e in entries if e.get("isSelected")), None)
        if entry:
            path = entry.get("path", "")
            if path and os.path.exists(path):
                return path
            entry_id = entry.get("id", "")
            if entry_id:
                candidate = os.path.join(BLS_DIR, entry_id)
                for option in (candidate, candidate + ".conf"):
                    if os.path.exists(option):
                        return option
    except Exception:
        pass
    for path in sorted(glob.glob(os.path.join(BLS_DIR, "*.conf"))):
        if not os.path.basename(path).endswith(".bak"):
            return path
    return ""


def optimised_entry_path(_active):
    # Fixed name: sorts after every normal entry even on loaders that ignore
    # sort-key, and survives a bless-boot rename as zzz-kassadin-optimised.conf.
    return os.path.join(BLS_DIR, "zzz-kassadin-optimised+3.conf")


def uncounted_entry(path):
    return re.sub(r"\+\d+(-\d+)?\.conf$", ".conf", path)


def render_optimised_entry(active, tokens=None):
    lines = read(active).splitlines()
    options = ""
    for line in lines:
        if line.strip().startswith("options "):
            options = line.strip()[len("options "):].strip()
            break
    if not options:
        raise RuntimeError("active BLS entry has no options line")
    for token in list(tokens or []) + ["zswap.enabled=0"]:
        if token not in options.split():
            options = (options + " " + token).strip()

    out = []
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("title "):
            out.append("title   Kassadin Optimised")
        elif stripped.startswith("options "):
            out.append("options " + options)
        elif stripped.startswith("sort-key "):
            continue
        else:
            out.append(line)
    return optimised_entry_path(active), "\n".join(out) + "\n", options


def apply_boot_cmdline(item):
    if bootloader() != "systemd-boot-bls":
        raise RuntimeError("boot cmdline apply only supports systemd-boot BLS")
    loader = read(LOADER_CONF)
    for line in loader.splitlines():
        stripped = line.strip()
        if stripped.startswith("default ") and not stripped.startswith("#"):
            raise RuntimeError("explicit loader default; refusing")

    active = active_bls_entry()
    if not active:
        raise RuntimeError("no active BLS entry")

    new_path, content, options = render_optimised_entry(active, item.get("boot_tokens", []))
    os.makedirs(os.path.dirname(new_path), exist_ok=True)
    with open(new_path, "w", encoding="utf-8") as fh:
        fh.write(content)
    # A previously blessed entry has no +N suffix. Remove it so the new
    # boot-counting entry is the only optimised entry in the menu.
    base_path = uncounted_entry(new_path)
    if base_path != new_path:
        try:
            os.remove(base_path)
        except FileNotFoundError:
            pass

    cmdline_path = KERNEL_CMDLINE
    if os.path.exists(cmdline_path):
        with open(cmdline_path, "w", encoding="utf-8") as fh:
            fh.write(options + "\n")

    # zram + zswap is pointless double compression; take effect now and keep
    # zswap.enabled=0 on the new boot entry for persistence.
    try:
        with open("/sys/module/zswap/parameters/enabled", "w", encoding="utf-8") as fh:
            fh.write("0\n")
    except Exception:
        pass

    return {"entry": new_path, "cmdline": cmdline_path if os.path.exists(cmdline_path) else ""}


def write_scx_config(item):
    scheduler = item.get("scheduler", "scx_lavd")
    flags = item.get("flags", ["--performance"])
    quoted = ", ".join(json.dumps(flag) for flag in flags)
    content = (
        f'default_sched = "{scheduler}"\n'
        'default_mode = "Auto"\n'
        "\n"
        f"[scheds.{scheduler}]\n"
        f"auto_mode = [{quoted}]\n"
        f"gaming_mode = [{quoted}]\n"
        f"lowlatency_mode = [{quoted}]\n"
        'powersave_mode = ["--powersave"]\n'
    )
    target = item.get("config", "/etc/scx_loader.toml")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as fh:
        fh.write(content)
    return target


def apply_scx(item):
    if not shutil.which("pacman"):
        raise RuntimeError("pacman missing")
    missing = [pkg for pkg in item.get("packages", []) if package_installed(pkg) is False]
    if missing:
        r = run(["pacman", "-S", "--needed", "--noconfirm"] + missing, timeout=300)
        if r.returncode != 0:
            raise RuntimeError((r.stderr or r.stdout or "pacman install failed").strip())

    config = write_scx_config(item)
    run(["systemctl", "disable", "--now", "scx.service"])
    run(["systemctl", "daemon-reload"])
    r = run(["systemctl", "enable", "scx_loader.service"])
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout or "could not enable scx_loader").strip())
    r = run(["systemctl", "restart", "scx_loader.service"])
    if r.returncode != 0:
        run(["systemctl", "disable", "--now", "scx_loader.service"])
        raise RuntimeError((r.stderr or r.stdout or "could not start scx_loader").strip())

    ops = ""
    for _ in range(20):
        ops = read("/sys/kernel/sched_ext/root/ops", "").strip()
        if ops.startswith("lavd"):
            break
        time.sleep(0.25)
    if not ops.startswith("lavd"):
        run(["systemctl", "disable", "--now", "scx_loader.service"])
        raise RuntimeError(f"scx_lavd did not attach (ops={ops or 'empty'})")

    return {"id": item.get("id"), "service": "scx_loader.service", "scheduler": "scx_lavd", "config": config}


def apply_tmpfiles(item, stamp):
    target = item.get("file")
    writes = item.get("writes", {})
    if not target or not writes:
        raise RuntimeError("tmpfiles item incomplete")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    lines = [
        "# KASSADIN OPTIMISE — generated " + stamp,
        "# profile item: " + item.get("id", ""),
        "",
    ]
    for path, value in writes.items():
        lines.append(f"w {path} - - - - {value}")
    with open(target, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    for path, value in writes.items():
        try:
            with open(path, "w", encoding="utf-8") as fh:
                fh.write(value + "\n")
        except OSError:
            pass
    return target


def apply_ntsync(item, stamp):
    target = item.get("file", "/etc/modules-load.d/ntsync.conf")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as fh:
        fh.write("# KASSADIN OPTIMISE — generated " + stamp + "\nntsync\n")
    r = run(["modprobe", "ntsync"])
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout or "modprobe ntsync failed").strip())
    if not os.path.exists("/dev/ntsync"):
        raise RuntimeError("ntsync module loaded but /dev/ntsync missing")
    return target


def apply_ethtool_eee(item, stamp):
    iface = default_iface()
    if not iface:
        raise RuntimeError("no default network interface")
    ethtool = shutil.which("ethtool") or "/usr/bin/ethtool"
    target = item.get("file", "/etc/systemd/system/kassadin-eee-off.service")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    content = f"""# KASSADIN OPTIMISE — generated {stamp}
[Unit]
Description=Kassadin EEE off ({iface})
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'exec {ethtool} --set-eee {iface} eee off'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
"""
    with open(target, "w", encoding="utf-8") as fh:
        fh.write(content)
    run(["systemctl", "daemon-reload"])
    r = run(["systemctl", "enable", "--now", "kassadin-eee-off.service"])
    if r.returncode != 0:
        raise RuntimeError((r.stderr or r.stdout or "could not enable EEE unit").strip())
    # The oneshot may already be active from a previous apply, so set the PHY
    # state directly as well as persisting it for the next boot.
    run(["ethtool", "--set-eee", iface, "eee", "off"])
    r = run(["ethtool", "--show-eee", iface])
    if "EEE status: disabled" not in r.stdout:
        raise RuntimeError("EEE still enabled after apply")
    return target


def apply_server_health(stamp):
    watchdog = "/etc/systemd/system.conf.d/99-kassadin-watchdog.conf"
    stability = "/etc/sysctl.d/99-kassadin-stability.conf"
    os.makedirs(os.path.dirname(watchdog), exist_ok=True)
    with open(watchdog, "w", encoding="utf-8") as fh:
        fh.write(
            "# KASSADIN OPTIMISE — generated " + stamp + "\n"
            "[Manager]\nRuntimeWatchdogSec=30s\nRebootWatchdogSec=10min\n"
        )
    with open(stability, "w", encoding="utf-8") as fh:
        fh.write(
            "# KASSADIN OPTIMISE — generated " + stamp + "\n"
            "kernel.panic = 10\n"
            "kernel.panic_on_oops = 1\n"
            "kernel.hardlockup_panic = 1\n"
            "kernel.softlockup_panic = 1\n"
            "kernel.nmi_watchdog = 1\n"
            "kernel.watchdog = 1\n"
            "kernel.watchdog_thresh = 10\n"
        )
    run(["systemctl", "daemon-reexec"])
    run(["sysctl", "--system"])
    run(["systemctl", "enable", "--now", "smartd.service"])
    return {"files": [watchdog, stability]}


def apply_profile(profile, dry_run=False):
    status = evaluate(profile)
    applied = []
    skipped = []
    planned = []
    targets = []
    units = {}
    sysfs_restore = {}
    eee_restore = []
    needs_reboot = False

    for item in profile.get("items", []):
        current = next((x for x in status["items"] if x["id"] == item.get("id")), None)
        if not current:
            continue
        if not current["actionable"] or current["state"] not in ("drift", "conflict"):
            if current["state"] in ("drift", "conflict"):
                skipped.append({"id": current["id"], "reason": "not actionable in this version"})
            continue
        kind = item.get("kind")
        if kind == "sysctl":
            target = item.get("file") or DEFAULT_SYSCTL_FILE
            targets.append(target)
            planned.append({"id": current["id"], "kind": kind, "file": target})
        elif kind == "boot_cmdline":
            active = active_bls_entry()
            if not active:
                skipped.append({"id": current["id"], "reason": "no active BLS entry"})
                continue
            entry = optimised_entry_path(active)
            targets.extend([active, entry, uncounted_entry(entry), KERNEL_CMDLINE])
            planned.append({"id": current["id"], "kind": kind, "entry": entry})
            needs_reboot = needs_reboot or bool(item.get("reboot", False))
        elif kind == "scx":
            config = item.get("config", "/etc/scx_loader.toml")
            targets.append(config)
            planned.append({
                "id": current["id"],
                "kind": kind,
                "config": config,
                "packages": item.get("packages", []),
            })
            for unit in ("scx_loader.service", "scx.service"):
                units.setdefault(unit, unit_status(unit))
        elif kind == "tmpfiles":
            target = item.get("file")
            targets.append(target)
            for path in item.get("writes", {}):
                sysfs_restore[path] = sysfs_active(path)
            planned.append({"id": current["id"], "kind": kind, "file": target})
        elif kind == "ntsync":
            target = item.get("file", "/etc/modules-load.d/ntsync.conf")
            targets.append(target)
            planned.append({"id": current["id"], "kind": kind, "file": target})
        elif kind == "ethtool_eee":
            target = item.get("file", "/etc/systemd/system/kassadin-eee-off.service")
            targets.append(target)
            units.setdefault("kassadin-eee-off.service", unit_status("kassadin-eee-off.service"))
            iface = default_iface()
            if iface:
                probe = run(["ethtool", "--show-eee", iface])
                eee_restore.append({
                    "iface": iface,
                    "enabled": "EEE status: enabled" in probe.stdout,
                })
            planned.append({"id": current["id"], "kind": kind, "file": target})
        elif kind == "server_health":
            targets.extend([
                "/etc/systemd/system.conf.d/99-kassadin-watchdog.conf",
                "/etc/sysctl.d/99-kassadin-stability.conf",
            ])
            units.setdefault("smartd.service", unit_status("smartd.service"))
            planned.append({"id": current["id"], "kind": kind})
        else:
            skipped.append({"id": current["id"], "reason": "apply not implemented"})

    if dry_run:
        return {"ok": True, "dry_run": True, "planned": planned, "skipped": skipped, "status": status}

    if not targets:
        result = {"ok": True, "applied": applied, "skipped": skipped}
        result.update(status)
        return result

    snap = snapshot_files(
        profile,
        sorted(set(targets)),
        units=units,
        sysfs=sysfs_restore,
        eee=eee_restore,
    )
    stamp = os.path.basename(snap)
    try:
        for item in profile.get("items", []):
            current = next((x for x in status["items"] if x["id"] == item.get("id")), None)
            if not current or not current["actionable"] or current["state"] not in ("drift", "conflict"):
                continue
            if item.get("kind") == "sysctl":
                target = write_sysctl_item(item, stamp)
                applied.append({"id": current["id"], "file": target})
            elif item.get("kind") == "boot_cmdline":
                info = apply_boot_cmdline(item)
                applied.append({"id": current["id"], **info})
            elif item.get("kind") == "scx":
                info = apply_scx(item)
                applied.append(info)
            elif item.get("kind") == "tmpfiles":
                target = apply_tmpfiles(item, stamp)
                applied.append({"id": current["id"], "kind": "tmpfiles", "file": target})
            elif item.get("kind") == "ntsync":
                target = apply_ntsync(item, stamp)
                applied.append({"id": current["id"], "kind": "ntsync", "file": target})
            elif item.get("kind") == "ethtool_eee":
                target = apply_ethtool_eee(item, stamp)
                applied.append({"id": current["id"], "kind": "ethtool_eee", "file": target})
            elif item.get("kind") == "server_health":
                info = apply_server_health(stamp)
                applied.append({"id": current["id"], "kind": "server_health", **info})
        warnings = []
        for applied_item in applied:
            target = applied_item.get("file")
            if not target or not target.startswith(("/etc/sysctl.d", "/run/sysctl.d")):
                continue
            r = run(["sysctl", "-p", target])
            if r.returncode != 0:
                # Some knobs are one-way or read-only after boot. Keep the
                # file in place, report the warning, and let post-apply
                # detection show exactly which keys still differ.
                warnings.append((r.stderr or r.stdout or f"sysctl -p {target} reported errors").strip())
        if needs_reboot:
            mark_reboot()
    except Exception:
        restore_snapshot(snap)
        raise

    result = {"ok": True, "applied": applied, "skipped": skipped, "snapshot": snap}
    if warnings:
        result["warnings"] = warnings
    result.update(evaluate(profile))
    return result


def restore_snapshot(snap):
    manifest_path = os.path.join(snap, "manifest.json")
    with open(manifest_path, "r", encoding="utf-8") as fh:
        manifest = json.load(fh)
    restored = {entry["path"] for entry in manifest.get("files", []) if entry.get("existed")}
    for entry in manifest.get("files", []):
        if entry.get("existed"):
            os.makedirs(os.path.dirname(entry["path"]), exist_ok=True)
            shutil.copy2(entry["backup"], entry["path"])
        else:
            try:
                os.remove(entry["path"])
            except FileNotFoundError:
                pass
            # A successful boot renames entry+3.conf -> entry.conf. Remove the
            # blessed variant too, unless the snapshot restores it separately.
            base = uncounted_entry(entry["path"])
            if base != entry["path"] and base not in restored:
                try:
                    os.remove(base)
                except FileNotFoundError:
                    pass
    run(["sysctl", "--system"])
    for entry in manifest.get("sysfs", []):
        if entry.get("value"):
            try:
                with open(entry["path"], "w", encoding="utf-8") as fh:
                    fh.write(entry["value"] + "\n")
            except OSError:
                pass
    for entry in manifest.get("eee", []):
        if entry.get("enabled") and entry.get("iface"):
            run(["ethtool", "--set-eee", entry["iface"], "eee", "on"])
    run(["systemctl", "daemon-reexec"])
    if manifest.get("units"):
        run(["systemctl", "daemon-reload"])
        for unit, state in manifest["units"].items():
            run(["systemctl", "enable" if state.get("enabled") else "disable", unit])
            run(["systemctl", "start" if state.get("active") else "stop", unit])
    try:
        os.remove(REBOOT_MARKER)
    except FileNotFoundError:
        pass


def latest_snapshot():
    if not os.path.islink(LATEST_LINK):
        return None
    path = os.path.join(SNAPSHOT_DIR, os.readlink(LATEST_LINK))
    return path if os.path.isdir(path) else None


def revert_last(profile):
    snap = latest_snapshot()
    if not snap:
        return {"ok": False, "error": "no snapshot to revert"}
    restore_snapshot(snap)
    result = {"ok": True, "reverted": snap}
    result.update(evaluate(profile))
    return result


# ---------------------------------------------------------------- cli

def ensure_root(args):
    if os.geteuid() == 0:
        return
    if not shutil.which("pkexec"):
        raise RuntimeError("pkexec not found; run as root")
    argv = ["pkexec", sys.executable, os.path.abspath(__file__)] + args
    os.execvp("pkexec", argv)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("cmd", nargs="?", default="status", choices=["status", "apply", "revert", "profiles"])
    parser.add_argument("--profile", default=None)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    try:
        if args.cmd == "profiles":
            names = sorted(
                os.path.basename(p).replace(".json", "")
                for p in glob.glob(os.path.join(PROFILE_DIR, "*.json"))
            )
            print(json.dumps({"profiles": names, "dir": PROFILE_DIR}, indent=2))
            return 0

        if args.cmd in ("apply", "revert") and not (args.cmd == "apply" and args.dry_run):
            ensure_root([args.cmd] + (["--profile", args.profile] if args.profile else []))

        profile = load_profile(args.profile)
        if args.cmd == "status":
            print(json.dumps(evaluate(profile), indent=2))
        elif args.cmd == "apply":
            print(json.dumps(apply_profile(profile, dry_run=args.dry_run), indent=2))
        elif args.cmd == "revert":
            print(json.dumps(revert_last(profile), indent=2))
        return 0
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, indent=2))
        return 1


if __name__ == "__main__":
    sys.exit(main())
