import QtQuick
import org.kde.kwin

Loader {
    id: root
    source: "preview.qml"
    readonly property int gap: 18

    property var activeDragWin: null
    property var pendingDock: null

    function showPreview(r, side) {
        if (root.item) {
            root.item.showRect(r.x, r.y, r.width, r.height, side)
        }
    }

    function hidePreview() {
        if (root.item) {
            root.item.hideRect()
        }
    }

    Timer {
        id: dragPoll
        interval: 30
        repeat: true
        running: root.activeDragWin !== null
        onTriggered: {
            var win = root.activeDragWin
            if (!win) {
                root.hidePreview()
                root.pendingDock = null
                return
            }
            var g = win.frameGeometry
            var wasMove = win._dragStart &&
                Math.abs(g.width - win._dragStart.w) <= 2 &&
                Math.abs(g.height - win._dragStart.h) <= 2 &&
                (Math.abs(g.x - win._dragStart.x) > 16 || Math.abs(g.y - win._dragStart.y) > 16)
            if (!wasMove) {
                root.hidePreview()
                root.pendingDock = null
                return
            }
            var plan = root.computeDockPlan(win)
            if (plan) {
                root.pendingDock = plan
                root.showPreview(plan.winRect, plan.side)
            } else {
                root.hidePreview()
                root.pendingDock = null
            }
        }
    }

    function isAuthDialog(win) {
        if (!win) return false
        var rc = (win.resourceClass || "").toLowerCase()
        var cap = (win.caption || "").toLowerCase()
        if (rc.indexOf("kwallet") !== -1 || rc.indexOf("polkit") !== -1 ||
            rc.indexOf("pinentry") !== -1 || rc.indexOf("xdg-desktop-portal") !== -1 ||
            rc.indexOf("kdialog") !== -1) {
            return true
        }
        return cap.indexOf("kde wallet") !== -1 || cap.indexOf("authentication required") !== -1
    }

    function isFloatingDialog(win) {
        if (!win) return true
        if (win.dialog || win.modal || win.utility || win.splash || win.transient || win.transientFor) return true
        return isAuthDialog(win)
    }

    function isGridWindow(win) {
        return Boolean(win && win.normalWindow && !win.minimized && !win.skipTaskbar && !win.fullScreen && !isFloatingDialog(win))
    }

    function centerOnParentAndFocus(dlg) {
        if (!dlg) return
        var parent = dlg.transientFor || Workspace.activeWindow
        var area = Workspace.clientArea(KWin.PlacementArea, dlg)
        var dg = dlg.frameGeometry
        if (parent && parent !== dlg) {
            var pg = parent.frameGeometry
            var nx = Math.round(pg.x + (pg.width - dg.width) / 2)
            var ny = Math.round(pg.y + (pg.height - dg.height) / 2)
            nx = Math.max(area.x + gap, Math.min(nx, area.x + area.width - gap - dg.width))
            ny = Math.max(Math.max(area.y + gap, 46), Math.min(ny, area.y + area.height - gap - dg.height))
            dlg.frameGeometry = Qt.rect(nx, ny, dg.width, dg.height)
        }
        dlg.keepAbove = true
        Workspace.activeWindow = dlg
    }

    function getVisibleWindows(refWin) {
        var list = []
        var clients = Workspace.windows
        for (var i = 0; i < clients.length; i++) {
            var c = clients[i]
            if (isGridWindow(c) &&
                c.desktops.some(function(d) { return refWin.desktops.indexOf(d) !== -1 || c.onAllDesktops })) {
                list.push(c)
            }
        }
        return list
    }

    function clampRect(win, x, y, w, h, area, margin, topOffset, saveSlot) {
        win.setMaximize(false, false)
        var topY = Math.max(area.y + margin, topOffset)
        var maxW = area.width - margin * 2
        var maxH = (area.y + area.height - margin) - topY
        var minW = win.minSize ? win.minSize.width : 200
        var minH = win.minSize ? win.minSize.height : 150
        var fw = Math.min(maxW, Math.max(w, minW))
        var fh = Math.min(maxH, Math.max(h, minH))
        var fx = Math.max(area.x + margin, Math.min(x, area.x + area.width - margin - fw))
        var fy = Math.max(topY, Math.min(y, area.y + area.height - margin - fh))
        var r = Qt.rect(Math.round(fx), Math.round(fy), Math.round(fw), Math.round(fh))
        win.frameGeometry = r
        if (saveSlot) {
            win._savedSlot = { x: r.x, y: r.y, width: r.width, height: r.height }
        }
    }

    function padSnappedWindow(win) {
        if (!win || !win.normalWindow || win.fullScreen || win.skipTaskbar) return false
        var area = Workspace.clientArea(KWin.PlacementArea, win)
        var g = win.frameGeometry
        if (g.width >= area.width - 4 && g.height >= area.height - 4) return false

        var flushLeft = Math.abs(g.x - area.x) <= 4
        var flushRight = Math.abs((g.x + g.width) - (area.x + area.width)) <= 4
        var flushTop = Math.abs(g.y - area.y) <= 4
        var flushBottom = Math.abs((g.y + g.height) - (area.y + area.height)) <= 4
        if (!flushLeft && !flushRight && !flushTop && !flushBottom) return false

        var topOffset = Math.max(area.y + gap, 46)
        var availH = (area.y + area.height - gap) - topOffset
        var halfW = Math.floor((area.width - gap * 3) / 2)
        var halfH = Math.floor((availH - gap) / 2)

        var x = g.x, w = g.width
        if (flushLeft && !flushRight) {
            x = area.x + gap
            w = (g.width <= area.width * 0.6) ? halfW : (area.width - gap * 2)
        } else if (flushRight && !flushLeft) {
            w = (g.width <= area.width * 0.6) ? halfW : (area.width - gap * 2)
            x = area.x + area.width - gap - w
        }

        var y = Math.max(topOffset, g.y), h = g.height
        if (flushTop && flushBottom) {
            y = topOffset; h = availH
        } else if (flushTop) {
            y = topOffset
            h = (g.height <= area.height * 0.6) ? halfH : availH
        } else if (flushBottom) {
            h = (g.height <= area.height * 0.6) ? halfH : availH
            y = area.y + area.height - gap - h
        }

        clampRect(win, x, y, w, h, area, gap, topOffset)
        return true
    }

    function computeBetweenPlan(win, area, topOffset) {
        var cur = Workspace.cursorPos
        if (!cur) return null
        var wins = getVisibleWindows(win).filter(function(c) { return c !== win })
        if (wins.length < 2) return null

        var seamTol = 90
        var maxGap = 90

        // 1. Check horizontal seam (windows side-by-side in a row)
        for (var i = 0; i < wins.length; i++) {
            for (var j = 0; j < wins.length; j++) {
                if (i === j) continue
                var a = wins[i].frameGeometry
                var b = wins[j].frameGeometry
                var gapX = b.x - (a.x + a.width)
                if (gapX < -4 || gapX > maxGap) continue
                var ovTop = Math.max(a.y, b.y)
                var ovBot = Math.min(a.y + a.height, b.y + b.height)
                if (ovBot - ovTop < 80) continue
                var midX = (a.x + a.width + b.x) / 2
                if (Math.abs(cur.x - midX) <= seamTol && cur.y >= ovTop && cur.y <= ovBot) {
                    // Gather all windows in this horizontal band
                    var rowWins = wins.filter(function(w) {
                        var g = w.frameGeometry
                        return Math.min(g.y + g.height, ovBot) - Math.max(g.y, ovTop) >= Math.min(g.height, ovBot - ovTop) * 0.6
                    })
                    rowWins.sort(function(u, v) { return u.frameGeometry.x - v.frameGeometry.x })
                    var minX = rowWins[0].frameGeometry.x
                    var maxR = rowWins[rowWins.length - 1].frameGeometry.x + rowWins[rowWins.length - 1].frameGeometry.width
                    var totalW = maxR - minX
                    var count = rowWins.length + 1
                    var slotW = Math.floor((totalW - gap * (count - 1)) / count)
                    if (slotW < 240) continue

                    var insertAt = 0
                    for (var k = 0; k < rowWins.length; k++) {
                        if (rowWins[k].frameGeometry.x < midX) insertAt = k + 1
                    }
                    var updates = []
                    var winRect = null
                    var idx = 0
                    for (var s = 0; s < count; s++) {
                        var sx = Math.round(minX + s * (slotW + gap))
                        var sw = (s === count - 1) ? Math.round(maxR - sx) : slotW
                        if (s === insertAt) {
                            winRect = { x: sx, y: Math.round(ovTop), width: sw, height: Math.round(ovBot - ovTop) }
                        } else {
                            var rw = rowWins[idx++]
                            updates.push({ win: rw, rect: { x: sx, y: Math.round(rw.frameGeometry.y), width: sw, height: Math.round(rw.frameGeometry.height) } })
                        }
                    }
                    if (winRect) {
                        return { side: "insert", area: area, topOffset: topOffset, winRect: winRect, updates: updates }
                    }
                }
            }
        }

        // 2. Check vertical seam (windows stacked in a column)
        for (var i2 = 0; i2 < wins.length; i2++) {
            for (var j2 = 0; j2 < wins.length; j2++) {
                if (i2 === j2) continue
                var a2 = wins[i2].frameGeometry
                var b2 = wins[j2].frameGeometry
                var gapY = b2.y - (a2.y + a2.height)
                if (gapY < -4 || gapY > maxGap) continue
                var ovL = Math.max(a2.x, b2.x)
                var ovR = Math.min(a2.x + a2.width, b2.x + b2.width)
                if (ovR - ovL < 120) continue
                var midY = (a2.y + a2.height + b2.y) / 2
                if (Math.abs(cur.y - midY) <= seamTol && cur.x >= ovL && cur.x <= ovR) {
                    var colWins = wins.filter(function(w) {
                        var g = w.frameGeometry
                        return Math.min(g.x + g.width, ovR) - Math.max(g.x, ovL) >= Math.min(g.width, ovR - ovL) * 0.6
                    })
                    colWins.sort(function(u, v) { return u.frameGeometry.y - v.frameGeometry.y })
                    var minY = colWins[0].frameGeometry.y
                    var maxB = colWins[colWins.length - 1].frameGeometry.y + colWins[colWins.length - 1].frameGeometry.height
                    var totalH = maxB - minY
                    var count2 = colWins.length + 1
                    var slotH = Math.floor((totalH - gap * (count2 - 1)) / count2)
                    if (slotH < 180) continue

                    var insertAt2 = 0
                    for (var k2 = 0; k2 < colWins.length; k2++) {
                        if (colWins[k2].frameGeometry.y < midY) insertAt2 = k2 + 1
                    }
                    var updates2 = []
                    var winRect2 = null
                    var idx2 = 0
                    for (var s2 = 0; s2 < count2; s2++) {
                        var sy = Math.round(minY + s2 * (slotH + gap))
                        var sh = (s2 === count2 - 1) ? Math.round(maxB - sy) : slotH
                        if (s2 === insertAt2) {
                            winRect2 = { x: Math.round(ovL), y: sy, width: Math.round(ovR - ovL), height: sh }
                        } else {
                            var cw = colWins[idx2++]
                            updates2.push({ win: cw, rect: { x: Math.round(cw.frameGeometry.x), y: sy, width: Math.round(cw.frameGeometry.width), height: sh } })
                        }
                    }
                    if (winRect2) {
                        return { side: "insert", area: area, topOffset: topOffset, winRect: winRect2, updates: updates2 }
                    }
                }
            }
        }
        return null
    }

    function computeDockPlan(win) {
        if (!win || !win.normalWindow || win.fullScreen || win.skipTaskbar) return null
        var cur = Workspace.cursorPos
        if (!cur) return null

        var area = Workspace.clientArea(KWin.PlacementArea, win)
        var topOffset = Math.max(area.y + gap, 46)

        // 1. Check if dragging back to its saved grid slot (titlebar anywhere inside inner slot)
        if (win._savedSlot && win._dragStart) {
            var ss = win._savedSlot
            var movedFromSlot = Math.abs(win._dragStart.x - ss.x) > 40 || Math.abs(win._dragStart.y - ss.y) > 40
            if (movedFromSlot &&
                cur.x >= ss.x + 40 && cur.x <= ss.x + ss.width - 40 &&
                cur.y >= ss.y && cur.y <= ss.y + ss.height - 40) {
                return { side: "restore", area: area, topOffset: topOffset, winRect: ss, updates: [] }
            }
        }

        var between = computeBetweenPlan(win, area, topOffset)
        if (between) return between

        var stack = Workspace.stackingOrder || getVisibleWindows(win)
        var target = null
        for (var i = stack.length - 1; i >= 0; i--) {
            var c = stack[i]
            if (c === win || !c.normalWindow || c.minimized || c.skipTaskbar || c.fullScreen) continue
            if (!c.desktops.some(function(d) { return win.desktops.indexOf(d) !== -1 || c.onAllDesktops })) continue
            var tg = c.frameGeometry
            if (cur.x >= tg.x && cur.x <= tg.x + tg.width && cur.y >= tg.y && cur.y <= tg.y + tg.height) {
                target = c
                break
            }
        }
        if (!target) return null

        var tg = target.frameGeometry
        var relX = (cur.x - tg.x) / Math.max(1, tg.width)
        var relY = (cur.y - tg.y) / Math.max(1, tg.height)
        var minEdge = Math.min(relX, 1.0 - relX, relY, 1.0 - relY)
        if (minEdge > 0.24) return null

        if ((minEdge === relX || minEdge === 1.0 - relX) && tg.width >= 480) {
            var halfW = Math.floor((tg.width - gap) / 2)
            if (minEdge === relX) {
                return {
                    side: "left", target: target, area: area, topOffset: topOffset,
                    winRect: { x: Math.round(tg.x), y: Math.round(tg.y), width: halfW, height: Math.round(tg.height) },
                    tgtRect: { x: Math.round(tg.x + halfW + gap), y: Math.round(tg.y), width: Math.round(tg.width - halfW - gap), height: Math.round(tg.height) }
                }
            }
            return {
                side: "right", target: target, area: area, topOffset: topOffset,
                tgtRect: { x: Math.round(tg.x), y: Math.round(tg.y), width: halfW, height: Math.round(tg.height) },
                winRect: { x: Math.round(tg.x + halfW + gap), y: Math.round(tg.y), width: Math.round(tg.width - halfW - gap), height: Math.round(tg.height) }
            }
        }

        if ((minEdge === relY || minEdge === 1.0 - relY) && tg.height >= 340) {
            var halfH = Math.floor((tg.height - gap) / 2)
            if (minEdge === relY) {
                return {
                    side: "top", target: target, area: area, topOffset: topOffset,
                    winRect: { x: Math.round(tg.x), y: Math.round(tg.y), width: Math.round(tg.width), height: halfH },
                    tgtRect: { x: Math.round(tg.x), y: Math.round(tg.y + halfH + gap), width: Math.round(tg.width), height: Math.round(tg.height - halfH - gap) }
                }
            }
            return {
                side: "bottom", target: target, area: area, topOffset: topOffset,
                tgtRect: { x: Math.round(tg.x), y: Math.round(tg.y), width: Math.round(tg.width), height: halfH },
                winRect: { x: Math.round(tg.x), y: Math.round(tg.y + halfH + gap), width: Math.round(tg.width), height: Math.round(tg.height - halfH - gap) }
            }
        }
        return null
    }

    function applyDockPlan(win, plan) {
        if (!win || !plan) return
        clampRect(win, plan.winRect.x, plan.winRect.y, plan.winRect.width, plan.winRect.height, plan.area, gap, plan.topOffset)
        if (plan.updates) {
            for (var i = 0; i < plan.updates.length; i++) {
                var u = plan.updates[i]
                clampRect(u.win, u.rect.x, u.rect.y, u.rect.width, u.rect.height, plan.area, gap, plan.topOffset)
            }
        } else if (plan.target) {
            clampRect(plan.target, plan.tgtRect.x, plan.tgtRect.y, plan.tgtRect.width, plan.tgtRect.height, plan.area, gap, plan.topOffset)
        }
    }

    function attachSnapPadding(win) {
        if (!win || !win.normalWindow || win._kassadinHooked) return
        win._kassadinHooked = true
        if (win.tileChanged) {
            win.tileChanged.connect(function() { padSnappedWindow(win) })
        }
        if (win.interactiveMoveResizeStarted) {
            win.interactiveMoveResizeStarted.connect(function() {
                var g = win.frameGeometry
                win._dragStart = { x: g.x, y: g.y, w: g.width, h: g.height }
                root.activeDragWin = win
            })
        }
        win.interactiveMoveResizeFinished.connect(function() {
            root.hidePreview()
            root.activeDragWin = null
            var plan = root.pendingDock
            root.pendingDock = null
            var g = win.frameGeometry
            var wasMove = win._dragStart &&
                Math.abs(g.width - win._dragStart.w) <= 2 &&
                Math.abs(g.height - win._dragStart.h) <= 2 &&
                (Math.abs(g.x - win._dragStart.x) > 16 || Math.abs(g.y - win._dragStart.y) > 16)
            win._dragStart = null
            if (!padSnappedWindow(win) && wasMove) {
                var finalPlan = plan || computeDockPlan(win)
                if (finalPlan) applyDockPlan(win, finalPlan)
            }
        })
    }

    function layoutGrid(refWin) {
        var wins = getVisibleWindows(refWin)
        var n = wins.length
        if (n === 0) return
        var area = Workspace.clientArea(KWin.PlacementArea, refWin)
        var topOffset = Math.max(area.y + gap, 46)
        var availH = (area.y + area.height - gap) - topOffset

        if (n === 1) {
            var g = wins[0].frameGeometry
            if (g.y < topOffset) {
                clampRect(wins[0], g.x, topOffset, g.width, g.height, area, gap, topOffset)
            }
            return
        }

        var halfW = Math.floor((area.width - gap * 3) / 2)
        var halfH = Math.floor((availH - gap) / 2)

        if (n === 2) {
            clampRect(wins[0], area.x + gap, topOffset, halfW, availH, area, gap, topOffset, true)
            clampRect(wins[1], area.x + gap * 2 + halfW, topOffset, halfW, availH, area, gap, topOffset, true)
        } else if (n === 3) {
            clampRect(wins[0], area.x + gap, topOffset, halfW, availH, area, gap, topOffset, true)
            clampRect(wins[1], area.x + gap * 2 + halfW, topOffset, halfW, halfH, area, gap, topOffset, true)
            clampRect(wins[2], area.x + gap * 2 + halfW, topOffset + halfH + gap, halfW, halfH, area, gap, topOffset, true)
        } else if (n === 4) {
            clampRect(wins[0], area.x + gap, topOffset, halfW, halfH, area, gap, topOffset, true)
            clampRect(wins[1], area.x + gap * 2 + halfW, topOffset, halfW, halfH, area, gap, topOffset, true)
            clampRect(wins[2], area.x + gap, topOffset + halfH + gap, halfW, halfH, area, gap, topOffset, true)
            clampRect(wins[3], area.x + gap * 2 + halfW, topOffset + halfH + gap, halfW, halfH, area, gap, topOffset, true)
        } else {
            var cols = (n <= 6) ? 3 : Math.ceil(Math.sqrt(n))
            var rows = Math.ceil(n / cols)
            var cellH = Math.floor((availH - gap * (rows - 1)) / rows)
            for (var r = 0; r < rows; r++) {
                var startIdx = r * cols
                var rowCount = Math.min(cols, n - startIdx)
                var cellW = Math.floor((area.width - gap * (rowCount + 1)) / rowCount)
                var cy = topOffset + r * (cellH + gap)
                for (var c = 0; c < rowCount; c++) {
                    var cx = area.x + gap + c * (cellW + gap)
                    clampRect(wins[startIdx + c], cx, cy, cellW, cellH, area, gap, topOffset, true)
                }
            }
        }
    }

    Component.onCompleted: {
        var existing = Workspace.windows
        for (var i = 0; i < existing.length; i++) {
            if (!isFloatingDialog(existing[i])) {
                attachSnapPadding(existing[i])
            }
        }
    }

    Connections {
        target: Workspace
        function onWindowAdded(newWin) {
            if (!newWin || !newWin.normalWindow || newWin.skipTaskbar || newWin.fullScreen) return
            if (newWin.popupMenu || newWin.tooltip || newWin.notification ||
                newWin.dock || newWin.desktopWindow || newWin.onScreenDisplay ||
                newWin.dropdownMenu || newWin.comboBox || newWin.dndIcon ||
                newWin.dialog || newWin.modal || newWin.utility || newWin.transient || newWin.transientFor) {
                return
            }
            var rc = (newWin.resourceClass || "").toLowerCase()
            if (!rc || rc.indexOf("plasmashell") !== -1 || rc.indexOf("kwin") !== -1 || isAuthDialog(newWin)) {
                return
            }
            if (rc.indexOf("spotify") !== -1) {
                newWin.noBorder = false
            }
            attachSnapPadding(newWin)
            layoutGrid(newWin)
        }
        function onWindowRemoved(oldWin) {
            if (!oldWin || oldWin.skipTaskbar || oldWin.fullScreen || isFloatingDialog(oldWin) || !oldWin.normalWindow) return
            var clients = Workspace.windows
            for (var i = 0; i < clients.length; i++) {
                var c = clients[i]
                if (c !== oldWin && isGridWindow(c)) {
                    layoutGrid(c)
                    break
                }
            }
        }
    }
}
