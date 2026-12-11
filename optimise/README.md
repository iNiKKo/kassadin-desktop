# SYSTEM // OPTIMISE

The optimiser is **profile-first**. A value is not "optimal" in isolation: CachyOS
ships its own zram, swappiness, THP, journald and scheduler defaults, and overriding
them with Arch values is a regression. Each profile declares what it owns; everything
else is reported as `DISTRO`, `OK` or `UNSUPPORTED`.

## Commands

```bash
python3 scripts/kassadin-optimise.py status
python3 scripts/kassadin-optimise.py apply --dry-run
python3 scripts/kassadin-optimise.py apply     # uses pkexec for the write
python3 scripts/kassadin-optimise.py revert    # restores the last snapshot
```

`status` is read-only and safe to run as the desktop user. `apply` and `revert`
require root and re-exec through `pkexec`.

## Profiles

Selection is by distro, CPU vendor and whether a graphical session exists:

| Profile | Used for |
|---|---|
| `arch-amd-desktop` | Arch + AMD + graphical |
| `arch-server` | Arch without a graphical session |
| `arch-generic` | other Arch desktops |
| `cachyos-intel-desktop` | CachyOS + Intel |
| `cachyos-generic` | other CachyOS installs |
| `generic` | anything else |

No hostnames, IPs or user names are stored in the profiles.

## Current support

| Profile | Runtime apply | Boot apply |
|---|---|---|
| `arch-amd-desktop` | sysctl, zram/zswap, scx_lavd, mTHP, ntsync, EEE | systemd-boot BLS + boot counting |
| `cachyos-intel-desktop` | scx_lavd, mTHP, ntsync, EEE; CachyOS sysctl stays distro-managed | Limine detect-only |
| `arch-server` | server/network sysctl, hardware watchdog + panic policy | UKI detect-only |

Check-only rows cover ReBAR, Mesa policy, KWin direct scanout/tearing, amd-pstate,
NVMe scheduler/APST, Ambessa LTS availability, and the CachyOS GameMode/ananicy
conflict. They never make the card non-optimal; they show an amber advisory instead.
The runtime rows also expose the C-state driver, zram algorithm/usage and stall
counters, the SCX runtime mode, and SMARTD/LTS state on the server.

The Arch server profile deliberately does not edit `fstab` or a measured UKI. Limine
and UKI need dedicated fallback backends before boot writes are considered safe.

The installer exposes the same engine as the **SYSTEM // OPTIMISE** SYSTEM module and
inside the Game Target Boost HUD.

## Performance profile

`arch-amd-desktop` is tuned for FPS and latency, accepting more idle power and heat:

- zram-oriented memory: swappiness `100`, page-cluster `0`, dirty writeback capped at
  `256M` / `64M`, `watermark_boost_factor=1` and `page_lock_unfairness=1` for fewer
  fragmentation/page-lock stalls;
- multi-size THP: 64/128/256/512K enabled as `madvise` while 2M stays inherited from
  the top-level `always` policy; persisted with `systemd-tmpfiles`;
- lower network latency: `netdev_max_backlog=4096`, no slow-start after idle,
  `tcp_notsent_lowat=131072`, MTU probing and faster FIN cleanup, plus EEE off on the
  active wired NIC through a snapshot-backed oneshot unit;
- NT synchronization: `ntsync` persisted in `modules-load.d` so Proton/Wine can use the
  kernel driver without relying on a udev autoload;
- recovery: `kernel.sysrq=1` and `kernel.panic=10`;
- boot tokens: PCIe ASPM `performance`, USB/BT/HDA autosuspend disabled so input and
  audio do not wake from low-power states, and `mitigations=off` for CPU performance;
- `scx_lavd` via `scx_loader.service` (installs `scx-scheds` + `scx-tools`), configured
  for `--performance`. Revert disables the service and restores the old config; the
  packages are left installed.

`mitigations=off` only exists on the optimised boot entry. The original entry keeps
CPU mitigations enabled and remains the boot-counting fallback. LACT, PPD/cpupower,
irqbalance, systemd-oomd and the distro's own tuning stay in control. The optimiser
does not disable Bluetooth or audio; it keeps those devices powered for latency.

## Safety model

- **Snapshot first.** Every apply writes `/var/lib/kassadin-optimise/snapshots/<ts>/`
  with `manifest.json`, the original files, and a standalone `restore.sh`.
- **Runtime state is captured too.** mTHP sysfs values and the previous EEE state are
  recorded in the manifest, so `revert` restores them immediately as well as removing
  the persistent unit/tmpfiles file.
- **Only drifted items are touched.** Items already matching are left alone.
- **Boot items are BLS-only.** The optimiser never edits the running entry. It
  creates `zzz-kassadin-optimised+3.conf`, keeps the original untouched, and relies
  on systemd-boot boot counting plus `systemd-bless-boot` to fall back after three
  failed boots. The fixed `zzz-` name keeps it last in the menu even after a
  bless-boot rename, without relying on `sort-key`.
- **Limine and UKI are detect-only.** Limine systems and measured-UKI servers need a
  different backend, so their boot writes are marked unsupported.
- **CachyOS defaults are not drift.** `cachyos-settings`, zram-sized swap,
  `ananicy-cpp`, `systemd-oomd`, THP and the udev swappiness rule stay owned by the
  distro.
- **Reboot is not deferrable in the UI.** If an applied item needs a reboot, the card
  shows one action: `REBOOT NOW`.

## Adding an item

Add a `kind` to `CHECKS` in `scripts/kassadin-optimise.py`, then add the item to the
profiles that should see it. Set `actionable: true` only when apply/revert is
implemented and snapshot-backed. Boot-affecting items also need `reboot: true`.
