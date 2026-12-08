// KASSADIN progressive 2..N grid, 18px snap padding, mouse edge-docking, insert-between, and slot restore
var GAP = 18;

function isAuthDialog(win) {
    if (!win) return false;
    var rc = (win.resourceClass || "").toLowerCase();
    var cap = (win.caption || "").toLowerCase();
    if (rc.indexOf("kwallet") !== -1 || rc.indexOf("polkit") !== -1 ||
        rc.indexOf("pinentry") !== -1 || rc.indexOf("xdg-desktop-portal") !== -1 ||
        rc.indexOf("kdialog") !== -1) {
        return true;
    }
    return cap.indexOf("kde wallet") !== -1 || cap.indexOf("authentication required") !== -1;
}

function isFloatingDialog(win) {
    if (!win) return true;
    if (win.dialog || win.modal || win.utility || win.splash || win.transient || win.transientFor) return true;
    return isAuthDialog(win);
}

function isGridWindow(win) {
    return Boolean(win && win.normalWindow && !win.minimized && !win.skipTaskbar && !win.fullScreen && !isFloatingDialog(win));
}

function getVisibleWindows(refWin) {
    var list = [];
    var clients = workspace.windowList();
    for (var i = 0; i < clients.length; i++) {
        var c = clients[i];
        if (isGridWindow(c) &&
            c.desktops.some(function(d) { return refWin.desktops.indexOf(d) !== -1 || c.onAllDesktops; })) {
            list.push(c);
        }
    }
    return list;
}

function clampRect(win, x, y, w, h, area, margin, topOffset, saveSlot) {
    win.setMaximize(false, false);
    var topY = Math.max(area.y + margin, topOffset);
    var maxW = area.width - margin * 2;
    var maxH = (area.y + area.height - margin) - topY;
    var minW = win.minSize ? win.minSize.width : 200;
    var minH = win.minSize ? win.minSize.height : 150;
    var fw = Math.min(maxW, Math.max(w, minW));
    var fh = Math.min(maxH, Math.max(h, minH));
    var fx = Math.max(area.x + margin, Math.min(x, area.x + area.width - margin - fw));
    var fy = Math.max(topY, Math.min(y, area.y + area.height - margin - fh));
    var r = { x: Math.round(fx), y: Math.round(fy), width: Math.round(fw), height: Math.round(fh) };
    win.frameGeometry = r;
    if (saveSlot) {
        win._savedSlot = { x: r.x, y: r.y, width: r.width, height: r.height };
    }
}

function padSnappedWindow(win) {
    if (!win || !win.normalWindow || win.fullScreen || win.skipTaskbar) return false;
    var area = workspace.clientArea(KWin.PlacementArea, win);
    var g = win.frameGeometry;
    if (g.width >= area.width - 4 && g.height >= area.height - 4) return false;

    var flushLeft = Math.abs(g.x - area.x) <= 4;
    var flushRight = Math.abs((g.x + g.width) - (area.x + area.width)) <= 4;
    var flushTop = Math.abs(g.y - area.y) <= 4;
    var flushBottom = Math.abs((g.y + g.height) - (area.y + area.height)) <= 4;
    if (!flushLeft && !flushRight && !flushTop && !flushBottom) return false;

    var topOffset = Math.max(area.y + GAP, 46);
    var availH = (area.y + area.height - GAP) - topOffset;
    var halfW = Math.floor((area.width - GAP * 3) / 2);
    var halfH = Math.floor((availH - GAP) / 2);

    var x = g.x, w = g.width;
    if (flushLeft && !flushRight) {
        x = area.x + GAP;
        w = (g.width <= area.width * 0.6) ? halfW : (area.width - GAP * 2);
    } else if (flushRight && !flushLeft) {
        w = (g.width <= area.width * 0.6) ? halfW : (area.width - GAP * 2);
        x = area.x + area.width - GAP - w;
    }

    var y = Math.max(topOffset, g.y), h = g.height;
    if (flushTop && flushBottom) {
        y = topOffset; h = availH;
    } else if (flushTop) {
        y = topOffset;
        h = (g.height <= area.height * 0.6) ? halfH : availH;
    } else if (flushBottom) {
        h = (g.height <= area.height * 0.6) ? halfH : availH;
        y = area.y + area.height - GAP - h;
    }

    clampRect(win, x, y, w, h, area, GAP, topOffset, false);
    return true;
}

function computeBetweenPlan(win, area, topOffset) {
    var cur = workspace.cursorPos;
    if (!cur) return null;
    var wins = getVisibleWindows(win).filter(function(c) { return c !== win; });
    if (wins.length < 2) return null;

    var seamTol = 90;
    var maxGap = 90;

    // 1. Horizontal seam (side-by-side)
    for (var i = 0; i < wins.length; i++) {
        for (var j = 0; j < wins.length; j++) {
            if (i === j) continue;
            var a = wins[i].frameGeometry;
            var b = wins[j].frameGeometry;
            var gapX = b.x - (a.x + a.width);
            if (gapX < -4 || gapX > maxGap) continue;
            var ovTop = Math.max(a.y, b.y);
            var ovBot = Math.min(a.y + a.height, b.y + b.height);
            if (ovBot - ovTop < 80) continue;
            var midX = (a.x + a.width + b.x) / 2;
            if (Math.abs(cur.x - midX) <= seamTol && cur.y >= ovTop && cur.y <= ovBot) {
                var rowWins = wins.filter(function(w) {
                    var g = w.frameGeometry;
                    return Math.min(g.y + g.height, ovBot) - Math.max(g.y, ovTop) >= Math.min(g.height, ovBot - ovTop) * 0.6;
                });
                rowWins.sort(function(u, v) { return u.frameGeometry.x - v.frameGeometry.x; });
                var minX = rowWins[0].frameGeometry.x;
                var maxR = rowWins[rowWins.length - 1].frameGeometry.x + rowWins[rowWins.length - 1].frameGeometry.width;
                var totalW = maxR - minX;
                var count = rowWins.length + 1;
                var slotW = Math.floor((totalW - GAP * (count - 1)) / count);
                if (slotW < 240) continue;

                var insertAt = 0;
                for (var k = 0; k < rowWins.length; k++) {
                    if (rowWins[k].frameGeometry.x < midX) insertAt = k + 1;
                }
                var updates = [];
                var winRect = null;
                var idx = 0;
                for (var s = 0; s < count; s++) {
                    var sx = Math.round(minX + s * (slotW + GAP));
                    var sw = (s === count - 1) ? Math.round(maxR - sx) : slotW;
                    if (s === insertAt) {
                        winRect = { x: sx, y: Math.round(ovTop), width: sw, height: Math.round(ovBot - ovTop) };
                    } else {
                        var rw = rowWins[idx++];
                        updates.push({ win: rw, rect: { x: sx, y: Math.round(rw.frameGeometry.y), width: sw, height: Math.round(rw.frameGeometry.height) } });
                    }
                }
                if (winRect) {
                    return { area: area, topOffset: topOffset, winRect: winRect, updates: updates };
                }
            }
        }
    }

    // 2. Vertical seam (stacked)
    for (var i2 = 0; i2 < wins.length; i2++) {
        for (var j2 = 0; j2 < wins.length; j2++) {
            if (i2 === j2) continue;
            var a2 = wins[i2].frameGeometry;
            var b2 = wins[j2].frameGeometry;
            var gapY = b2.y - (a2.y + a2.height);
            if (gapY < -4 || gapY > maxGap) continue;
            var ovL = Math.max(a2.x, b2.x);
            var ovR = Math.min(a2.x + a2.width, b2.x + b2.width);
            if (ovR - ovL < 120) continue;
            var midY = (a2.y + a2.height + b2.y) / 2;
            if (Math.abs(cur.y - midY) <= seamTol && cur.x >= ovL && cur.x <= ovR) {
                var colWins = wins.filter(function(w) {
                    var g = w.frameGeometry;
                    return Math.min(g.x + g.width, ovR) - Math.max(g.x, ovL) >= Math.min(g.width, ovR - ovL) * 0.6;
                });
                colWins.sort(function(u, v) { return u.frameGeometry.y - v.frameGeometry.y; });
                var minY = colWins[0].frameGeometry.y;
                var maxB = colWins[colWins.length - 1].frameGeometry.y + colWins[colWins.length - 1].frameGeometry.height;
                var totalH = maxB - minY;
                var count2 = colWins.length + 1;
                var slotH = Math.floor((totalH - GAP * (count2 - 1)) / count2);
                if (slotH < 180) continue;

                var insertAt2 = 0;
                for (var k2 = 0; k2 < colWins.length; k2++) {
                    if (colWins[k2].frameGeometry.y < midY) insertAt2 = k2 + 1;
                }
                var updates2 = [];
                var winRect2 = null;
                var idx2 = 0;
                for (var s2 = 0; s2 < count2; s2++) {
                    var sy = Math.round(minY + s2 * (slotH + GAP));
                    var sh = (s2 === count2 - 1) ? Math.round(maxB - sy) : slotH;
                    if (s2 === insertAt2) {
                        winRect2 = { x: Math.round(ovL), y: sy, width: Math.round(ovR - ovL), height: sh };
                    } else {
                        var cw = colWins[idx2++];
                        updates2.push({ win: cw, rect: { x: Math.round(cw.frameGeometry.x), y: sy, width: Math.round(cw.frameGeometry.width), height: sh } });
                    }
                }
                if (winRect2) {
                    return { area: area, topOffset: topOffset, winRect: winRect2, updates: updates2 };
                }
            }
        }
    }
    return null;
}

function dockOntoWindowEdge(win) {
    if (!win || !win.normalWindow || win.fullScreen || win.skipTaskbar) return false;
    var cur = workspace.cursorPos;
    if (!cur) return false;

    var area = workspace.clientArea(KWin.PlacementArea, win);
    var topOffset = Math.max(area.y + GAP, 46);

    // 1. Saved grid slot restore
    if (win._savedSlot && win._dragStart) {
        var ss = win._savedSlot;
        var movedFromSlot = Math.abs(win._dragStart.x - ss.x) > 40 || Math.abs(win._dragStart.y - ss.y) > 40;
        if (movedFromSlot &&
            cur.x >= ss.x + 40 && cur.x <= ss.x + ss.width - 40 &&
            cur.y >= ss.y && cur.y <= ss.y + ss.height - 40) {
            clampRect(win, ss.x, ss.y, ss.width, ss.height, area, GAP, topOffset, true);
            return true;
        }
    }

    // 2. Insert between two adjacent windows
    var between = computeBetweenPlan(win, area, topOffset);
    if (between) {
        clampRect(win, between.winRect.x, between.winRect.y, between.winRect.width, between.winRect.height, area, GAP, topOffset, false);
        for (var i = 0; i < between.updates.length; i++) {
            var u = between.updates[i];
            clampRect(u.win, u.rect.x, u.rect.y, u.rect.width, u.rect.height, area, GAP, topOffset, false);
        }
        return true;
    }

    // 3. Single-window edge split
    var stack = workspace.stackingOrder || getVisibleWindows(win);
    var target = null;
    for (var s = stack.length - 1; s >= 0; s--) {
        var c = stack[s];
        if (c === win || !isGridWindow(c)) continue;
        if (!c.desktops.some(function(d) { return win.desktops.indexOf(d) !== -1 || c.onAllDesktops; })) continue;
        var tg = c.frameGeometry;
        if (cur.x >= tg.x && cur.x <= tg.x + tg.width && cur.y >= tg.y && cur.y <= tg.y + tg.height) {
            target = c;
            break;
        }
    }
    if (!target) return false;

    var tg2 = target.frameGeometry;
    var relX = (cur.x - tg2.x) / Math.max(1, tg2.width);
    var relY = (cur.y - tg2.y) / Math.max(1, tg2.height);
    var minEdge = Math.min(relX, 1.0 - relX, relY, 1.0 - relY);
    if (minEdge > 0.24) return false;

    if ((minEdge === relX || minEdge === 1.0 - relX) && tg2.width >= 480) {
        var halfW = Math.floor((tg2.width - GAP) / 2);
        if (minEdge === relX) {
            clampRect(win, tg2.x, tg2.y, halfW, tg2.height, area, GAP, topOffset, false);
            clampRect(target, tg2.x + halfW + GAP, tg2.y, tg2.width - halfW - GAP, tg2.height, area, GAP, topOffset, false);
        } else {
            clampRect(target, tg2.x, tg2.y, halfW, tg2.height, area, GAP, topOffset, false);
            clampRect(win, tg2.x + halfW + GAP, tg2.y, tg2.width - halfW - GAP, tg2.height, area, GAP, topOffset, false);
        }
        return true;
    }

    if ((minEdge === relY || minEdge === 1.0 - relY) && tg2.height >= 340) {
        var halfH = Math.floor((tg2.height - GAP) / 2);
        if (minEdge === relY) {
            clampRect(win, tg2.x, tg2.y, tg2.width, halfH, area, GAP, topOffset, false);
            clampRect(target, tg2.x, tg2.y + halfH + GAP, tg2.width, tg2.height - halfH - GAP, area, GAP, topOffset, false);
        } else {
            clampRect(target, tg2.x, tg2.y, tg2.width, halfH, area, GAP, topOffset, false);
            clampRect(win, tg2.x, tg2.y + halfH + GAP, tg2.width, tg2.height - halfH - GAP, area, GAP, topOffset, false);
        }
        return true;
    }
    return false;
}

function attachSnapPadding(win) {
    if (!win || !win.normalWindow || win._kassadinHooked) return;
    win._kassadinHooked = true;
    if (win.tileChanged) {
        win.tileChanged.connect(function() { padSnappedWindow(win); });
    }
    if (win.interactiveMoveResizeStarted) {
        win.interactiveMoveResizeStarted.connect(function() {
            var g = win.frameGeometry;
            win._dragStart = { x: g.x, y: g.y, w: g.width, h: g.height };
        });
    }
    win.interactiveMoveResizeFinished.connect(function() {
        var g = win.frameGeometry;
        var wasMove = win._dragStart &&
            Math.abs(g.width - win._dragStart.w) <= 2 &&
            Math.abs(g.height - win._dragStart.h) <= 2 &&
            (Math.abs(g.x - win._dragStart.x) > 16 || Math.abs(g.y - win._dragStart.y) > 16);
        win._dragStart = null;
        if (!padSnappedWindow(win) && wasMove) {
            dockOntoWindowEdge(win);
        }
    });
}

function rectsOverlap(a, b) {
    return a.x < b.x + b.width - 8 && a.x + a.width - 8 > b.x &&
           a.y < b.y + b.height - 8 && a.y + a.height - 8 > b.y;
}

function isCleanlyPlaced(win, area, topOffset) {
    var g = win.frameGeometry;
    var availW = area.width - GAP * 2;
    var availH = (area.y + area.height - GAP) - topOffset;
    // Already sized to <= ~half width or <= ~half height (tiled/quadrant/docked)
    return g.width <= availW * 0.56 || g.height <= availH * 0.56;
}

function placeNewWindowSmart(newWin) {
    var wins = getVisibleWindows(newWin);
    var others = wins.filter(function(c) { return c !== newWin; });
    if (others.length === 0) {
        layoutGrid(newWin);
        return;
    }

    var area = workspace.clientArea(KWin.PlacementArea, newWin);
    var topOffset = Math.max(area.y + GAP, 46);
    var availH = (area.y + area.height - GAP) - topOffset;
    var halfW = Math.floor((area.width - GAP * 3) / 2);
    var halfH = Math.floor((availH - GAP) / 2);

    // If all existing windows are already cleanly tiled (halves/quadrants), keep them untouched
    // and place ONLY newWin into the first free slot!
    var allClean = others.every(function(w) { return isCleanlyPlaced(w, area, topOffset); });
    if (allClean && others.length <= 3) {
        var candidates = [
            { x: area.x + GAP, y: topOffset, width: halfW, height: availH },                  // Left half
            { x: area.x + GAP * 2 + halfW, y: topOffset, width: halfW, height: availH },      // Right half
            { x: area.x + GAP, y: topOffset, width: halfW, height: halfH },                   // Top-Left
            { x: area.x + GAP * 2 + halfW, y: topOffset, width: halfW, height: halfH },       // Top-Right
            { x: area.x + GAP, y: topOffset + halfH + GAP, width: halfW, height: halfH },     // Bottom-Left
            { x: area.x + GAP * 2 + halfW, y: topOffset + halfH + GAP, width: halfW, height: halfH } // Bottom-Right
        ];
        // Prefer matching quadrant size if any existing window is quadrant-sized
        var hasQuad = others.some(function(w) { return w.frameGeometry.height <= availH * 0.56; });
        var startIdx = hasQuad ? 2 : 0;
        for (var i = startIdx; i < candidates.length; i++) {
            var slot = candidates[i];
            var busy = others.some(function(w) { return rectsOverlap(w.frameGeometry, slot); });
            if (!busy) {
                clampRect(newWin, slot.x, slot.y, slot.width, slot.height, area, GAP, topOffset, true);
                return;
            }
        }
    }

    layoutGrid(newWin);
}

function layoutGrid(refWin) {
    var wins = getVisibleWindows(refWin);
    var n = wins.length;
    if (n === 0) return;
    var area = workspace.clientArea(KWin.PlacementArea, refWin);
    var topOffset = Math.max(area.y + GAP, 46);
    var availH = (area.y + area.height - GAP) - topOffset;

    if (n === 1) {
        var g = wins[0].frameGeometry;
        if (g.y < topOffset) {
            clampRect(wins[0], g.x, topOffset, g.width, g.height, area, GAP, topOffset, true);
        }
        return;
    }

    var halfW = Math.floor((area.width - GAP * 3) / 2);
    var halfH = Math.floor((availH - GAP) / 2);

    if (n === 2) {
        clampRect(wins[0], area.x + GAP, topOffset, halfW, availH, area, GAP, topOffset, true);
        clampRect(wins[1], area.x + GAP * 2 + halfW, topOffset, halfW, availH, area, GAP, topOffset, true);
    } else if (n === 3) {
        clampRect(wins[0], area.x + GAP, topOffset, halfW, availH, area, GAP, topOffset, true);
        clampRect(wins[1], area.x + GAP * 2 + halfW, topOffset, halfW, halfH, area, GAP, topOffset, true);
        clampRect(wins[2], area.x + GAP * 2 + halfW, topOffset + halfH + GAP, halfW, halfH, area, GAP, topOffset, true);
    } else if (n === 4) {
        clampRect(wins[0], area.x + GAP, topOffset, halfW, halfH, area, GAP, topOffset, true);
        clampRect(wins[1], area.x + GAP * 2 + halfW, topOffset, halfW, halfH, area, GAP, topOffset, true);
        clampRect(wins[2], area.x + GAP, topOffset + halfH + GAP, halfW, halfH, area, GAP, topOffset, true);
        clampRect(wins[3], area.x + GAP * 2 + halfW, topOffset + halfH + GAP, halfW, halfH, area, GAP, topOffset, true);
    } else {
        var cols = (n <= 6) ? 3 : Math.ceil(Math.sqrt(n));
        var rows = Math.ceil(n / cols);
        var cellH = Math.floor((availH - GAP * (rows - 1)) / rows);
        for (var r = 0; r < rows; r++) {
            var startIdx = r * cols;
            var rowCount = Math.min(cols, n - startIdx);
            var cellW = Math.floor((area.width - GAP * (rowCount + 1)) / rowCount);
            var cy = topOffset + r * (cellH + GAP);
            for (var c = 0; c < rowCount; c++) {
                var cx = area.x + GAP + c * (cellW + GAP);
                clampRect(wins[startIdx + c], cx, cy, cellW, cellH, area, GAP, topOffset, true);
            }
        }
    }
}

var existing = workspace.windowList();
for (var i = 0; i < existing.length; i++) {
    if (!isFloatingDialog(existing[i])) {
        attachSnapPadding(existing[i]);
    }
}

workspace.windowAdded.connect(function(newWin) {
    if (!newWin || !newWin.normalWindow || newWin.skipTaskbar || newWin.fullScreen) return;
    if (newWin.popupMenu || newWin.tooltip || newWin.notification ||
        newWin.dock || newWin.desktopWindow || newWin.onScreenDisplay ||
        newWin.dropdownMenu || newWin.comboBox || newWin.dndIcon ||
        newWin.dialog || newWin.modal || newWin.utility || newWin.transient || newWin.transientFor) {
        return;
    }
    var rc = (newWin.resourceClass || "").toLowerCase();
    if (!rc || rc.indexOf("plasmashell") !== -1 || rc.indexOf("kwin") !== -1 || isAuthDialog(newWin)) {
        return;
    }
    if (rc.indexOf("spotify") !== -1) {
        newWin.noBorder = false;
    }
    attachSnapPadding(newWin);
    placeNewWindowSmart(newWin);
});

function reclaimClosedSpace(oldWin) {
    var og = oldWin.frameGeometry;
    var area = workspace.clientArea(KWin.PlacementArea, oldWin);
    var topOffset = Math.max(area.y + GAP, 46);
    var wins = getVisibleWindows(oldWin).filter(function(c) { return c !== oldWin; });
    if (wins.length === 0) return;

    // 1. Check if a remaining window is directly stacked with oldWin (same X & width)
    for (var i = 0; i < wins.length; i++) {
        var g = wins[i].frameGeometry;
        if (Math.abs(g.x - og.x) <= 24 && Math.abs(g.width - og.width) <= 24) {
            var ny = Math.min(g.y, og.y);
            var nb = Math.max(g.y + g.height, og.y + og.height);
            clampRect(wins[i], g.x, ny, g.width, nb - ny, area, GAP, topOffset, true);
            return;
        }
    }

    // 2. Check if a remaining window is directly side-by-side with oldWin (same Y & height)
    for (var j = 0; j < wins.length; j++) {
        var g2 = wins[j].frameGeometry;
        if (Math.abs(g2.y - og.y) <= 24 && Math.abs(g2.height - og.height) <= 24) {
            var nx = Math.min(g2.x, og.x);
            var nr = Math.max(g2.x + g2.width, og.x + og.width);
            clampRect(wins[j], nx, g2.y, nr - nx, g2.height, area, GAP, topOffset, true);
            return;
        }
    }
}

workspace.windowRemoved.connect(function(oldWin) {
    if (!oldWin || oldWin.skipTaskbar || oldWin.fullScreen || isFloatingDialog(oldWin) || !oldWin.normalWindow) return;
    reclaimClosedSpace(oldWin);
});
