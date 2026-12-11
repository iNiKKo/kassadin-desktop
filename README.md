# KASSADIN // Graphic Realism Desktop

Modular KDE Plasma 6 Graphic Realism desktop suite (`#121314` Obsidian + `#FF6200` Signal Orange, `0px` geometry) with before/after module selector, hardware auto-detection, auto-restoring Game Target Boost, and the profile-based **SYSTEM // OPTIMISE** engine.

## 1-Line Install
```bash
curl -fsSL https://raw.githubusercontent.com/iNiKKo/kassadin-desktop/main/install.sh | bash
```
Clones into `~/.local/share/kassadin` and opens the **KASSADIN Installer** UI in your browser so you can preview Before/After modules, select what you want, and click **`APPLY SELECTED`** (or **`RESTORE DEFAULTS`**).

## SYSTEM // OPTIMISE
The installer now exposes **SYSTEM // OPTIMISE** as a SYSTEM module, and the same engine lives inside the Game Target Boost HUD. It is profile-based, snapshot-backed and revertable:

- `arch-amd-desktop` — full FPS/latency profile, BLS boot counting, `scx_lavd`, mTHP, `ntsync`, EEE off, optional `mitigations=off`;
- `cachyos-intel-desktop` — CachyOS defaults stay owned by the distro; SCX, mTHP, `ntsync` and EEE are configured on top;
- `arch-server` — server/network sysctl plus hardware watchdog and panic policy; UKI boot stays detect-only;
- check-only advisories cover ReBAR, Mesa policy, KWin scanout, amd-pstate, NVMe and the CachyOS GameMode/ananicy conflict;
- Limine and UKI boot writes are intentionally unsupported until they have their own fallback backend.

See `optimise/README.md` for profiles, snapshot locations and safety rules.

The installer card and preview are generated from the module registry, so the new optimiser and Game Target Boost descriptions stay in sync with the code.

## Right HUD scaling
The right HUD measures the active screen and scales its whole card stack uniformly to fit. On 1080p and smaller displays the decorative stamp is hidden so the functional cards keep the height; below about 72% scale the stack becomes scrollable instead of clipping. QML scales the vector/text content directly, so there is no bitmap resampling.
