import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5
import org.kde.taskmanager as TaskManager
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    ListModel { id: trayListModel }
    property string trayScript: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin/scripts/kassadin-tray.py"
    property string _lastTrayJson: ""
    property bool _detectRan: false

    P5.DataSource {
        id: trayExec
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            var out = (data["stdout"] || "").trim()
            if (src.indexOf("kassadin-tray.py") !== -1 && src.indexOf(" list") !== -1) {
                if (out.length === 0 || out === root._lastTrayJson) {
                    disconnectSource(src)
                    return
                }
                try {
                    var parsed = JSON.parse(out)
                    root._lastTrayJson = out
                    trayListModel.clear()
                    for (var i = 0; i < parsed.length; i++) {
                        trayListModel.append(parsed[i])
                    }
                    railCol.updateHasBg()
                } catch (e) {}
            } else if (src.indexOf("DETECT_LAUNCHERS") !== -1) {
                if (!Plasmoid.configuration.pinnedInitialized) {
                    var arr = out.split("\n").filter(function(x) { return x.trim().length > 0 })
                    Plasmoid.configuration.pinnedApps = arr.join(",")
                    Plasmoid.configuration.pinnedInitialized = true
                    tasksModel.launcherList = arr
                }
            } else if (src.indexOf("kassadin-tray.py") !== -1 && src.indexOf(" kill") !== -1) {
                root._lastTrayJson = ""
                refreshTray()
            }
            disconnectSource(src)
        }
        function run(cmd) { connectSource(cmd) }
    }

    function detectInstalledLaunchers() {
        root._detectRan = true
        trayExec.run("sh -c '# DETECT_LAUNCHERS\n"
            + "find_first() { for d in \"$@\"; do for dir in \"$HOME/.local/share/applications\" \"$HOME/.local/share/flatpak/exports/share/applications\" \"/var/lib/flatpak/exports/share/applications\" \"/usr/share/applications\"; do if [ -f \"$dir/$d\" ]; then echo \"applications:$d\"; return 0; fi; done; done; }\n"
            + "find_first Alacritty.desktop alacritty.desktop kitty.desktop com.mitchellh.ghostty.desktop org.wezfurlong.wezterm.desktop org.kde.konsole.desktop\n"
            + "find_first org.kde.dolphin.desktop thunar.desktop nemo.desktop pcmanfm-qt.desktop org.gnome.Nautilus.desktop\n"
            + "DEF_BR=$(xdg-settings get default-web-browser 2>/dev/null || true)\n"
            + "find_first \"$DEF_BR\" zen.desktop app.zen_browser.zen.desktop zen-browser.desktop org.mozilla.firefox.desktop firefox.desktop io.gitlab.librewolf-community.desktop librewolf.desktop chromium.desktop com.google.Chrome.desktop google-chrome.desktop com.brave.Browser.desktop brave-browser.desktop\n"
            + "'")
    }

    function loadPinnedApps() {
        if (Plasmoid.configuration.pinnedInitialized) {
            var raw = String(Plasmoid.configuration.pinnedApps || "")
            var arr = raw.split(",").map(function(x) { return x.trim() }).filter(function(x) { return x.length > 0 })
            tasksModel.launcherList = arr
        } else {
            detectInstalledLaunchers()
        }
    }

    Connections {
        target: Plasmoid.configuration
        function onPinnedAppsChanged() { if (Plasmoid.configuration.pinnedInitialized) root.loadPinnedApps() }
        function onPinnedInitializedChanged() { if (Plasmoid.configuration.pinnedInitialized) root.loadPinnedApps() }
    }

    Component.onCompleted: loadPinnedApps()

    function refreshTray() {
        trayExec.run("python3 \"" + root.trayScript + "\" list")
    }

    Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshTray()
    }

    function normalizeLauncherId(val) {
        var s = String(val || "").trim().toLowerCase()
        if (!s) return ""
        var slash = s.lastIndexOf("/")
        if (slash !== -1) s = s.slice(slash + 1)
        if (s.indexOf("applications:") === 0) s = s.slice(13)
        if (s.endsWith(".desktop")) s = s.slice(0, -8)
        return s
    }

    function launcherUrlFor(launcherUrl, appId) {
        var u = String(launcherUrl || "").trim()
        if (u) return u
        var id = String(appId || "").trim()
        if (!id) return ""
        return id.toLowerCase().endsWith(".desktop") ? ("applications:" + id) : ("applications:" + id + ".desktop")
    }

    function isPinnedApp(appName, appId, launcherUrl) {
        var nId = normalizeLauncherId(appId)
        var nUrl = normalizeLauncherId(launcherUrl)
        var list = tasksModel.launcherList || []
        for (var i = 0; i < list.length; i++) {
            var nItem = normalizeLauncherId(list[i])
            if (nItem && (nItem === nId || nItem === nUrl)) return true
        }
        return false
    }

    function savePinnedList(arr) {
        Plasmoid.configuration.pinnedApps = arr.join(",")
        Plasmoid.configuration.pinnedInitialized = true
        tasksModel.launcherList = arr
    }

    function pinApp(launcherUrl, appId) {
        var url = launcherUrlFor(launcherUrl, appId)
        if (!url) return
        var target = normalizeLauncherId(url)
        var next = []
        var list = tasksModel.launcherList || []
        for (var i = 0; i < list.length; i++) {
            if (normalizeLauncherId(list[i]) === target) return
            next.push(list[i])
        }
        next.push(url)
        savePinnedList(next)
    }

    function unpinApp(launcherUrl, appId) {
        var nId = normalizeLauncherId(appId)
        var nUrl = normalizeLauncherId(launcherUrl)
        var next = []
        var list = tasksModel.launcherList || []
        for (var i = 0; i < list.length; i++) {
            var nItem = normalizeLauncherId(list[i])
            if (nItem && (nItem === nId || nItem === nUrl)) continue
            next.push(list[i])
        }
        savePinnedList(next)
    }

    function customIconFor(appName, appId) {
        var s = ((appName || "") + " " + (appId || "")).toLowerCase()
        if (s.indexOf("konsole") !== -1 || s.indexOf("terminal") !== -1 || s.indexOf("kitty") !== -1 || s.indexOf("alacritty") !== -1 || s.indexOf("wezterm") !== -1 || s.indexOf("ghostty") !== -1 || s.indexOf("foot") !== -1)
            return Qt.resolvedUrl("../icons/term.svg")
        if (s.indexOf("dolphin") !== -1 || s.indexOf("files") !== -1 || s.indexOf("thunar") !== -1 || s.indexOf("nemo") !== -1 || s.indexOf("nautilus") !== -1 || s.indexOf("pcmanfm") !== -1)
            return Qt.resolvedUrl("../icons/files.svg")
        if (s.indexOf("zen") !== -1)
            return Qt.resolvedUrl("../icons/zen.svg")
        if (s.indexOf("librewolf") !== -1 || s.indexOf("firefox") !== -1 || s.indexOf("chrome") !== -1 || s.indexOf("browser") !== -1)
            return Qt.resolvedUrl("../icons/browser.svg")
        if (s.indexOf("spotify") !== -1)
            return Qt.resolvedUrl("../icons/audio.svg")
        if (s.indexOf("discord") !== -1 || s.indexOf("vesktop") !== -1)
            return Qt.resolvedUrl("../icons/chat.svg")
        if (s.indexOf("steam") !== -1)
            return Qt.resolvedUrl("../icons/steam.svg")
        if (s.indexOf("obs") !== -1 && s.indexOf("obsidian") === -1)
            return Qt.resolvedUrl("../icons/obs.svg")
        if (s.indexOf("obsidian") !== -1)
            return Qt.resolvedUrl("../icons/obsidian.svg")
        if (s.indexOf("vlc") !== -1)
            return Qt.resolvedUrl("../icons/vlc.svg")
        if (s.indexOf("blender") !== -1)
            return Qt.resolvedUrl("../icons/blender.svg")
        if (s.indexOf("telegram") !== -1)
            return Qt.resolvedUrl("../icons/telegram.svg")
        if (s.indexOf("systemsettings") !== -1 || s.indexOf("settings") !== -1)
            return Qt.resolvedUrl("../icons/settings.svg")
        if (s.indexOf("code") !== -1 || s.indexOf("antigravity") !== -1 || s.indexOf("zed") !== -1 || s.indexOf("kate") !== -1)
            return Qt.resolvedUrl("../icons/code.svg")
        return ""
    }

    property bool bgExpanded: false

    // Foreground / pinned apps (keep filterMinimized:false so launchers always merge cleanly)
    TaskManager.TasksModel {
        id: tasksModel
        groupMode: TaskManager.TasksModel.GroupApplications
        sortMode: TaskManager.TasksModel.SortManual
        launchInPlace: true
        separateLaunchers: false
        filterMinimized: false
        launcherList: []
        onCountChanged: if (!Plasmoid.configuration.pinnedInitialized && tasksModel.launcherList.length === 0 && !root._detectRan) root.detectInstalledLaunchers()
    }

    // Background / minimized apps ONLY (filterNotMinimized hides all visible windows)
    TaskManager.TasksModel {
        id: bgTasksModel
        groupMode: TaskManager.TasksModel.GroupApplications
        filterNotMinimized: true
    }

    compactRepresentation: ColumnLayout {
        spacing: 6
        implicitWidth: 42
        implicitHeight: railCol.implicitHeight
        Layout.minimumWidth: 42
        Layout.preferredWidth: 42
        Layout.minimumHeight: railCol.implicitHeight
        Layout.preferredHeight: railCol.implicitHeight

        ColumnLayout {
            id: railCol
            spacing: 6
            Layout.fillWidth: true

        Repeater {
            id: railRep
            model: tasksModel

            delegate: Rectangle {
                id: tile
                readonly property string appKey: ((model.AppName || "") + " " + (model.AppId || "") + " " + (model.display || "")).toLowerCase()
                readonly property bool isPinned: Boolean(model.IsLauncher) || root.isPinnedApp(model.AppName || model.display, model.AppId, model.LauncherUrlWithoutIcon)
                visible: isPinned || !Boolean(model.IsMinimized)
                Layout.alignment: Qt.AlignHCenter
                width: 42
                height: visible ? 42 : 0
                property int winCount: model.IsLauncher ? 0 : Math.max(1, model.ChildCount || 1)
                property int sliceCount: Math.min(4, winCount)
                property bool isAct: Boolean(model.IsActive)
                property bool hovered: tileMa.containsMouse
                property string customSvg: root.customIconFor(model.AppName || model.display, model.AppId)

                color: isAct ? "#24E05A00" : (hovered ? "#222427" : "transparent")
                border.color: isAct ? "#4A4E54" : (hovered ? "#2F3236" : "transparent")
                border.width: 1

                // Custom KASSADIN monochrome + orange SVG when matched
                Image {
                    visible: tile.customSvg !== ""
                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    source: tile.customSvg
                    sourceSize: Qt.size(28, 28)
                    fillMode: Image.PreserveAspectFit
                    opacity: tile.isAct || !model.IsLauncher ? 1.0 : 0.85
                }

                // Fallback for any other app: automatically desaturated monochrome
                Item {
                    visible: tile.customSvg === ""
                    anchors.centerIn: parent
                    width: 28
                    height: 28
                    Kirigami.Icon {
                        id: fallbackIcon
                        anchors.fill: parent
                        source: model.decoration
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: fallbackIcon
                        source: fallbackIcon
                        saturation: -1.0
                        brightness: 0.08
                    }
                }

                // Orange notification/attention dot in top-left corner
                Rectangle {
                    visible: Boolean(model.IsDemandingAttention)
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 4
                    width: 6
                    height: 6
                    color: "#FF6200"
                }

                // Segmented multi-window indicator slices on the right edge
                Column {
                    visible: tile.sliceCount > 0
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 5
                    anchors.bottomMargin: 5
                    spacing: 3
                    width: 3

                    Repeater {
                        model: tile.sliceCount
                        delegate: Rectangle {
                            width: 3
                            height: Math.max(4, (30 - (tile.sliceCount - 1) * 3) / tile.sliceCount)
                            color: tile.isAct ? "#FF6200" : "#7A7E78"
                        }
                    }
                }

                // Orange notification/attention dot on background app too
                Rectangle {
                    visible: Boolean(model.IsDemandingAttention)
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 4
                    width: 6
                    height: 6
                    color: "#FF6200"
                }

                PlasmaCore.ToolTipArea {
                    anchors.fill: parent
                    mainText: (model.AppName || model.display || "").toUpperCase()
                    subText: tile.winCount > 0 ? (tile.winCount + (tile.winCount === 1 ? " WINDOW" : " WINDOWS")) : "LAUNCH"

                    MouseArea {
                        id: tileMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            var idx = tasksModel.index(index, 0)
                            if (mouse.button === Qt.RightButton) {
                                groupDialog.visible = false
                                ctxDialog.visible = !ctxDialog.visible
                            } else if (mouse.button === Qt.MiddleButton || model.IsLauncher) {
                                tasksModel.requestNewInstance(idx)
                            } else if (model.IsGroupParent && tasksModel.rowCount(idx) > 0) {
                                ctxDialog.visible = false
                                if (tasksModel.rowCount(idx) === 1) {
                                    tasksModel.requestActivate(tasksModel.index(0, 0, idx))
                                } else {
                                    groupDialog.refreshWindows(idx)
                                    groupDialog.visible = !groupDialog.visible
                                }
                            } else {
                                tasksModel.requestActivate(idx)
                            }
                        }
                    }

                    PlasmaCore.Dialog {
                        id: groupDialog
                        location: PlasmaCore.Types.LeftEdge
                        visualParent: tile
                        flags: Qt.Popup
                        hideOnWindowDeactivate: true
                        backgroundHints: PlasmaCore.Dialog.NoBackground
                        visible: false
                        onVisibleChanged: if (visible) requestActivate()
                        onActiveChanged: if (!active && visible) visible = false

                        property var winRows: []
                        property var parentIdx: null

                        function refreshWindows(pIdx) {
                            parentIdx = pIdx
                            var rows = []
                            var cnt = tasksModel.rowCount(pIdx)
                            for (var r = 0; r < cnt; r++) {
                                var cIdx = tasksModel.index(r, 0, pIdx)
                                var title = tasksModel.data(cIdx, Qt.DisplayRole) || ("Window " + (r + 1))
                                rows.push({ row: r, title: String(title) })
                            }
                            winRows = rows
                        }

                        mainItem: Rectangle {
                            width: 240
                            height: grpCol.implicitHeight + 12
                            color: "#151719"
                            border.color: "#4A4E54"
                            border.width: 1

                            ColumnLayout {
                                id: grpCol
                                anchors.fill: parent
                                anchors.margins: 6
                                spacing: 4

                                Text {
                                    text: (model.AppName || model.display || "WINDOWS").toUpperCase()
                                    color: "#FF6200"
                                    font.family: "Chakra Petch"
                                    font.bold: true
                                    font.pixelSize: 10
                                    font.letterSpacing: 1.2
                                    Layout.leftMargin: 4
                                }

                                Repeater {
                                    model: groupDialog.winRows
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        height: 28
                                        color: gItemMa.containsMouse ? "#25282C" : "#191B1D"
                                        border.width: 1
                                        border.color: gItemMa.containsMouse ? "#FF6200" : "#2F3236"

                                        Text {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            text: modelData.title
                                            color: "#D6D8D2"
                                            font.family: "IBM Plex Mono"
                                            font.pixelSize: 10
                                            verticalAlignment: Text.AlignVCenter
                                            elide: Text.ElideRight
                                        }

                                        MouseArea {
                                            id: gItemMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                var pIdx = tasksModel.index(index, 0)
                                                var cIdx = tasksModel.index(modelData.row, 0, pIdx)
                                                tasksModel.requestActivate(cIdx)
                                                groupDialog.visible = false
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    PlasmaCore.Dialog {
                        id: ctxDialog
                        location: PlasmaCore.Types.LeftEdge
                        visualParent: tile
                        hideOnWindowDeactivate: true
                        backgroundHints: PlasmaCore.Dialog.NoBackground
                        visible: false

                        mainItem: Rectangle {
                            width: 186
                            height: ctxCol.implicitHeight + 8
                            color: "#151719"
                            border.color: "#4A4E54"
                            border.width: 1

                            ColumnLayout {
                                id: ctxCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 4
                                spacing: 2

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 28
                                    color: newMa.containsMouse ? "#24E05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "NEW WINDOW"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.letterSpacing: 1
                                        color: "#D6D8D2"
                                    }
                                    MouseArea {
                                        id: newMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            tasksModel.requestNewInstance(tasksModel.index(index, 0))
                                            ctxDialog.visible = false
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: !tile.isPinned && root.launcherUrlFor(model.LauncherUrlWithoutIcon, model.AppId) !== ""
                                    Layout.fillWidth: true
                                    height: 28
                                    color: pinMa.containsMouse ? "#24E05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "PIN TO SIDEBAR"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.letterSpacing: 1
                                        color: "#D6D8D2"
                                    }
                                    MouseArea {
                                        id: pinMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.pinApp(model.LauncherUrlWithoutIcon, model.AppId)
                                            ctxDialog.visible = false
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: tile.isPinned
                                    Layout.fillWidth: true
                                    height: 28
                                    color: unpinMa.containsMouse ? "#24E05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "REMOVE FROM SIDEBAR"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.letterSpacing: 1
                                        color: "#D6D8D2"
                                    }
                                    MouseArea {
                                        id: unpinMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.unpinApp(model.LauncherUrlWithoutIcon, model.AppId)
                                            ctxDialog.visible = false
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: !model.IsLauncher
                                    Layout.fillWidth: true
                                    height: 28
                                    color: closeMa.containsMouse ? "#2EE05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: tile.winCount > 1 ? "CLOSE ALL (" + tile.winCount + ")" : "CLOSE APP"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1
                                        color: "#FF6200"
                                    }
                                    MouseArea {
                                        id: closeMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            tasksModel.requestClose(tasksModel.index(index, 0))
                                            ctxDialog.visible = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Hide tray entry if that app already has a window in tasksModel or bgTasksModel
        property int tasksRev: 0
        function isTrayAppOpen(trName, trId) {
            var _rev = tasksRev
            var needle = ((trName || "") + " " + (trId || "")).toLowerCase()
            var key = ""
            if (needle.indexOf("discord") !== -1) key = "discord"
            else if (needle.indexOf("steam") !== -1) key = "steam"
            else if (needle.indexOf("spotify") !== -1) key = "spotify"
            else key = (trName || "").toLowerCase()
            if (!key) return false
            for (var i = 0; i < railRep.count; i++) {
                var it = railRep.itemAt(i)
                if (it && it.appKey && it.appKey.indexOf(key) !== -1 && it.winCount > 0) {
                    return true
                }
            }
            for (var j = 0; j < bgRep.count; j++) {
                var bit = bgRep.itemAt(j)
                if (bit && bit.appKey && bit.appKey.indexOf(key) !== -1) {
                    return true
                }
            }
            return false
        }

        // Reactive count of non-pinned background + tray apps
        property bool hasBgApps: false
        function updateHasBg() {
            var count = 0
            for (var i = 0; i < bgTasksModel.rowCount(); i++) {
                var idx = bgTasksModel.index(i, 0)
                var nm = bgTasksModel.data(idx, Qt.DisplayRole) || ""
                if (!root.isPinnedApp(nm, "", "")) count++
            }
            for (var j = 0; j < trayListModel.count; j++) {
                var t = trayListModel.get(j)
                if (!isTrayAppOpen(t.name, t.id)) count++
            }
            hasBgApps = (count > 0)
        }

        Timer {
            id: bgRefreshTimer
            interval: 50
            repeat: false
            onTriggered: railCol.updateHasBg()
        }

        Connections {
            target: tasksModel
            function onRowsInserted() { railCol.tasksRev++; bgRefreshTimer.restart() }
            function onRowsRemoved() { railCol.tasksRev++; bgRefreshTimer.restart() }
            function onModelReset() { railCol.tasksRev++; bgRefreshTimer.restart() }
            function onDataChanged() { railCol.tasksRev++; bgRefreshTimer.restart() }
        }
        Connections {
            target: bgTasksModel
            function onRowsInserted() { bgRefreshTimer.restart() }
            function onRowsRemoved() { bgRefreshTimer.restart() }
            function onModelReset() { bgRefreshTimer.restart() }
            function onDataChanged() { bgRefreshTimer.restart() }
        }
        Connections {
            target: trayListModel
            function onCountChanged() { bgRefreshTimer.restart() }
        }

        Rectangle {
            visible: railCol.hasBgApps
            Layout.alignment: Qt.AlignHCenter
            width: 24
            height: 1
            color: "#2F3236"
        }

        Item {
            visible: railCol.hasBgApps
            Layout.alignment: Qt.AlignHCenter
            width: 28
            height: 16
            Text {
                anchors.centerIn: parent
                text: root.bgExpanded ? "▾" : "▸"
                font.family: "IBM Plex Mono"
                font.pixelSize: 11
                color: root.bgExpanded ? "#FF6200" : (bgToggleMa.containsMouse ? "#D6D8D2" : "#5C605A")
            }
            MouseArea {
                id: bgToggleMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.bgExpanded = !root.bgExpanded
                    if (root.bgExpanded) root.refreshTray()
                }
            }
        }

        // Expandable Background / Minimized apps (custom icons + desaturated, non-pinned only)
        Repeater {
            id: bgRep
            model: bgTasksModel
            delegate: Rectangle {
                readonly property string appKey: ((model.AppName || "") + " " + (model.AppId || "") + " " + (model.display || "")).toLowerCase()
                property bool isPinned: root.isPinnedApp(model.AppName || model.display, model.AppId, model.LauncherUrlWithoutIcon)
                visible: root.bgExpanded && !isPinned
                Layout.alignment: Qt.AlignHCenter
                width: 40
                height: visible ? 40 : 0
                property string bgCustomSvg: root.customIconFor(model.AppName || model.display, model.AppId)
                color: bgMa.containsMouse ? "#222427" : "transparent"
                border.color: bgMa.containsMouse ? "#2F3236" : "transparent"
                border.width: 1
                opacity: 0.65

                Item {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    Image {
                        id: bgCustomImg
                        visible: false
                        anchors.fill: parent
                        source: bgCustomSvg
                        sourceSize: Qt.size(24, 24)
                        fillMode: Image.PreserveAspectFit
                    }
                    Kirigami.Icon {
                        id: bgIcon
                        anchors.fill: parent
                        source: model.decoration
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: bgCustomSvg !== "" ? bgCustomImg : bgIcon
                        saturation: -1.0
                    }
                }

                Rectangle {
                    visible: Boolean(model.IsDemandingAttention)
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: 4
                    width: 6
                    height: 6
                    color: "#FF6200"
                }

                PlasmaCore.ToolTipArea {
                    anchors.fill: parent
                    mainText: (model.AppName || model.display || "").toUpperCase()
                    subText: "BACKGROUND // CLICK TO RESTORE"
                    MouseArea {
                        id: bgMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            var idx = bgTasksModel.index(index, 0)
                            if (mouse.button === Qt.RightButton) {
                                bgCtxDialog.visible = !bgCtxDialog.visible
                            } else if (model.IsGroupParent && bgTasksModel.rowCount(idx) > 0) {
                                bgTasksModel.requestActivate(bgTasksModel.index(0, 0, idx))
                            } else {
                                bgTasksModel.requestActivate(idx)
                            }
                        }
                    }

                    PlasmaCore.Dialog {
                        id: bgCtxDialog
                        location: PlasmaCore.Types.LeftEdge
                        visualParent: bgMa
                        hideOnWindowDeactivate: true
                        backgroundHints: PlasmaCore.Dialog.NoBackground
                        visible: false

                        mainItem: Rectangle {
                            width: 148
                            height: bgCtxCol.implicitHeight + 8
                            color: "#151719"
                            border.color: "#4A4E54"
                            border.width: 1

                            ColumnLayout {
                                id: bgCtxCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 4
                                spacing: 2

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 28
                                    color: bgRestMa.containsMouse ? "#24E05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "RESTORE"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.letterSpacing: 1
                                        color: "#D6D8D2"
                                    }
                                    MouseArea {
                                        id: bgRestMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            var idx = bgTasksModel.index(index, 0)
                                            if (model.IsGroupParent && bgTasksModel.rowCount(idx) > 0) {
                                                bgTasksModel.requestActivate(bgTasksModel.index(0, 0, idx))
                                            } else {
                                                bgTasksModel.requestActivate(idx)
                                            }
                                            bgCtxDialog.visible = false
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 28
                                    color: bgClsMa.containsMouse ? "#2EE05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "CLOSE APP"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1
                                        color: "#FF6200"
                                    }
                                    MouseArea {
                                        id: bgClsMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            bgTasksModel.requestClose(bgTasksModel.index(index, 0))
                                            bgCtxDialog.visible = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Expandable Headless System-Tray apps (Steam, Discord, etc.)
        Repeater {
            id: trayRep
            model: trayListModel
            delegate: Rectangle {
                visible: root.bgExpanded && !railCol.isTrayAppOpen(model.name, model.id)
                Layout.alignment: Qt.AlignHCenter
                width: 40
                height: visible ? 40 : 0
                property string trCustomSvg: root.customIconFor(model.name, model.id)
                color: trMa.containsMouse ? "#222427" : "transparent"
                border.color: trMa.containsMouse ? "#2F3236" : "transparent"
                border.width: 1
                opacity: 0.65

                Item {
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    Image {
                        id: trCustomImg
                        visible: false
                        anchors.fill: parent
                        source: trCustomSvg
                        sourceSize: Qt.size(24, 24)
                        fillMode: Image.PreserveAspectFit
                    }
                    Kirigami.Icon {
                        id: trIcon
                        anchors.fill: parent
                        source: model.icon
                        visible: false
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: trCustomSvg !== "" ? trCustomImg : trIcon
                        saturation: -1.0
                    }
                }

                PlasmaCore.ToolTipArea {
                    anchors.fill: parent
                    mainText: (model.name || "").toUpperCase()
                    subText: "TRAY // CLICK TO OPEN"
                    MouseArea {
                        id: trMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            if (mouse.button === Qt.RightButton) {
                                trCtxDialog.visible = !trCtxDialog.visible
                            } else {
                                trayExec.run("python3 \"" + root.trayScript + "\" activate \"" + model.svc + "\" \"" + model.path + "\"")
                            }
                        }
                    }

                    PlasmaCore.Dialog {
                        id: trCtxDialog
                        location: PlasmaCore.Types.LeftEdge
                        visualParent: trMa
                        hideOnWindowDeactivate: true
                        backgroundHints: PlasmaCore.Dialog.NoBackground
                        visible: false

                        mainItem: Rectangle {
                            width: 148
                            height: trCtxCol.implicitHeight + 8
                            color: "#151719"
                            border.color: "#4A4E54"
                            border.width: 1

                            ColumnLayout {
                                id: trCtxCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 4
                                spacing: 2

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 28
                                    color: trOpenMa.containsMouse ? "#24E05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "OPEN APP"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.letterSpacing: 1
                                        color: "#D6D8D2"
                                    }
                                    MouseArea {
                                        id: trOpenMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            trayExec.run("python3 \"" + root.trayScript + "\" activate \"" + model.svc + "\" \"" + model.path + "\"")
                                            trCtxDialog.visible = false
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 28
                                    color: trKillMa.containsMouse ? "#2EE05A00" : "transparent"
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        text: "QUIT PROCESS"
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1
                                        color: "#FF6200"
                                    }
                                    MouseArea {
                                        id: trKillMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            trayExec.run("python3 \"" + root.trayScript + "\" kill \"" + model.svc + "\"")
                                            trCtxDialog.visible = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        }
    }

    fullRepresentation: Item { implicitWidth: 42; implicitHeight: 42 }
}
