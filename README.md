# KASSADIN // Graphic Realism Desktop

Modular KDE Plasma 6 Graphic Realism desktop suite (`#121314` Obsidian + `#FF6200` Signal Orange, `0px` geometry) with hardware-portable installer, before/after mod manager, and auto-restoring Game Target Boost.

## 1-Line Install
```bash
curl -fsSL https://raw.githubusercontent.com/iNiKKo/kassadin-desktop/main/install.sh | bash
```
This clones the repo to `~/.local/share/kassadin` and launches the **KASSADIN Control Center** in your browser so you can preview modules, pick a profile (`FULL WORKSTATION`, `SERVER / HEADLESS`, `GAMER / LOW-LATENCY`, `THEME ONLY`), or click **`RESTORE DEFAULTS`** before applying.

## Headless / Server CLI
```bash
python3 ~/.local/share/kassadin/scripts/kassadin-manager.py --profile server
```
