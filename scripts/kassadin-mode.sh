#!/usr/bin/env bash
set -euo pipefail

BACKUP_DIR="$HOME/projects/kassadin-desktop/backup"
mkdir -p "$BACKUP_DIR"

eval_plasma() {
  local js="$1"
  qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$js"
}

cmd="${1:-status}"

case "$cmd" in
  init)
    if [[ -f "$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" ]]; then
      cp "$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" \
         "$BACKUP_DIR/plasma-appletsrc.$(date +%Y%m%d-%H%M%S).bak"
    fi

    eval_plasma '
      // Remove existing panels cleanly to build Kassadin Rail + Top Bar
      var oldPanels = panels();
      for (var i = 0; i < oldPanels.length; i++) {
        oldPanels[i].remove();
      }

      // 1. LEFT RAIL (46px, always visible, centered icons, Twin Pillar launcher at bottom)
      var rail = new Panel("org.kde.panel");
      rail.location = "left";
      rail.height = 46;
      rail.hiding = "none";
      rail.floating = false;

      rail.addWidget("org.kde.plasma.panelspacer");

      rail.addWidget("org.kassadin.rail");

      rail.addWidget("org.kde.plasma.panelspacer");
      var launcher = rail.addWidget("org.kassadin.launcher");
      launcher.globalShortcut = "Alt+F1";

      // 2. TOP TELEMETRY BAR (34px, starts after 46px rail, Dodge Windows)
      var top = new Panel("org.kde.panel");
      top.location = "top";
      top.height = 34;
      top.hiding = "dodgewindows";
      top.floating = false;
      top.alignment = "right";
      top.lengthMode = "custom";
      var scrW = screenGeometry(0).width;
      top.offset = 0;
      top.minLength = scrW - 46;
      top.maxLength = scrW - 46;

      top.addWidget("org.kassadin.controls");
      top.addWidget("org.kde.plasma.pager");
      top.addWidget("org.kde.plasma.panelspacer");
      top.addWidget("org.kassadin.topclock");
      top.addWidget("org.kde.plasma.notifications");

      // 3. DESKTOP TELEMETRY WIDGET (if not already present on primary desktop)
      var d = desktops()[0];
      if (d) {
        var hasTel = false;
        var ws = d.widgets();
        for (var j = 0; j < ws.length; j++) {
          if (ws[j].type === "org.kassadin.telemetry") hasTel = true;
        }
        if (!hasTel) {
          d.addWidget("org.kassadin.telemetry");
        }
      }
      print("TOP_ID=" + top.id + " SCRW=" + scrW);
    '
    # Persist exact top panel width (scrW - 46) in plasmashellrc so it never overlaps the 46px Left Rail
    info="$(eval_plasma 'var ps=panels(); for(var i=0;i<ps.length;i++) if(ps[i].location==="top") print(ps[i].id+":"+screenGeometry(0).width);')"
    top_id="${info%%:*}"
    scr_w="${info##*:}"
    if [[ -n "$top_id" && -n "$scr_w" ]]; then
      top_w=$((scr_w - 46))
      kwriteconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $top_id" --group Defaults --key minLength "$top_w"
      kwriteconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $top_id" --group Defaults --key maxLength "$top_w"
      kwriteconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $top_id" --group "Horizontal${scr_w}" --key minLength "$top_w"
      kwriteconfig6 --file plasmashellrc --group PlasmaViews --group "Panel $top_id" --group "Horizontal${scr_w}" --key maxLength "$top_w"
    fi
    echo "[KASSADIN] Initialized Left Rail + Dodge-Windows Top Bar + Telemetry Widget."
    ;;

  autohide|dodge)
    eval_plasma '
      var ps = panels();
      for (var i = 0; i < ps.length; i++) {
        if (ps[i].location === "top") ps[i].hiding = "dodgewindows";
      }
    '
    echo "[KASSADIN] Top Bar set to Dodge Windows (Auto-Hide on overlap/fullscreen)."
    ;;

  always)
    eval_plasma '
      var ps = panels();
      for (var i = 0; i < ps.length; i++) {
        if (ps[i].location === "top") ps[i].hiding = "none";
      }
    '
    echo "[KASSADIN] Top Bar set to Always Visible."
    ;;

  spine)
    eval_plasma '
      var ps = panels();
      for (var i = 0; i < ps.length; i++) {
        if (ps[i].location === "top") ps[i].hiding = "autohide";
      }
    '
    echo "[KASSADIN] Top Bar set to Strict Auto-Hide (Spine mode)."
    ;;

  toggle)
    # Cycles Top Bar: dodgewindows -> none -> autohide
    eval_plasma '
      var ps = panels();
      for (var i = 0; i < ps.length; i++) {
        if (ps[i].location === "top") {
          if (ps[i].hiding === "dodgewindows") ps[i].hiding = "none";
          else if (ps[i].hiding === "none") ps[i].hiding = "autohide";
          else ps[i].hiding = "dodgewindows";
        }
      }
    '
    ;;

  *)
    echo "Usage: $0 {init|autohide|always|spine|toggle}"
    exit 1
    ;;
esac
