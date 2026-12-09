import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5
import org.kde.plasma.private.kicker as Kicker
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    implicitWidth: 36
    implicitHeight: 36
    Layout.minimumWidth: 36
    Layout.preferredWidth: 36
    Layout.minimumHeight: 36
    Layout.preferredHeight: 36

    Connections {
        target: Plasmoid
        function onActivated() {
            root.toggleSpotlight()
        }
    }

    Kicker.RunnerModel {
        id: runnerModel
        mergeResults: true
    }

    property string mode: "query" // "query" | "apps"
    property var allApps: []
    property var filteredApps: []
    property var selectedMap: ({})
    property int selectedCount: 0
    property string ctxName: ""
    property string ctxDesktop: ""
    property string ctxAppId: ""
    property bool ctxOpen: false
    property real ctxX: 0
    property real ctxY: 0
    readonly property string appsScript: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin/scripts/kassadin-apps.py"
    readonly property string pinScript: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin/scripts/kassadin-pin.py"

    P5.DataSource {
        id: appExec
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            if (src.indexOf(" list") !== -1) {
                try {
                    root.allApps = JSON.parse((data["stdout"] || "").trim() || "[]")
                    root.filterApps()
                } catch (e) {}
            }
            disconnectSource(src)
        }
    }

    P5.DataSource {
        id: pinExec
        engine: "executable"
        connectedSources: []
        onNewData: function(src) { disconnectSource(src) }
    }

    function refreshApps() {
        appExec.connectSource("python3 \"" + root.appsScript + "\" list")
    }

    function desktopIdForResult(m) {
        if (!m) return ""
        var u = String(m.url || "")
        if (u.indexOf("applications:") === 0) {
            var id = u.slice(13)
            return id.indexOf("/") !== -1 ? id.split("/").pop() : id
        }
        if (u.slice(-8) === ".desktop") {
            var base = u.replace(/^file:\/\//, "").split("/").pop()
            try { base = decodeURIComponent(base) } catch (e) {}
            return base
        }
        var n = String(m.display || "").trim().toLowerCase()
        if (!n) return ""
        for (var i = 0; i < root.allApps.length; i++) {
            if (String(root.allApps[i].name || "").trim().toLowerCase() === n) return root.allApps[i].id
        }
        return ""
    }

    function pinToRail() {
        var q = String(root.ctxAppId || root.ctxName || "").replace(/"/g, "")
        if (!q) return
        pinExec.connectSource("python3 \"" + root.pinScript + "\" pin \"" + q + "\"")
    }

    function filterApps() {
        var q = (searchInput.text || "").trim().toLowerCase()
        if (!q) {
            root.filteredApps = root.allApps
            return
        }
        var out = []
        for (var i = 0; i < root.allApps.length; i++) {
            var it = root.allApps[i]
            if (it.name.toLowerCase().indexOf(q) !== -1 || it.source.toLowerCase().indexOf(q) !== -1 || it.id.toLowerCase().indexOf(q) !== -1) {
                out.push(it)
            }
        }
        root.filteredApps = out
    }

    function uninstallApp(nameOrDesktop) {
        root.ctxOpen = false
        spotWin.visible = false
        var safe = String(nameOrDesktop || "").replace(/"/g, '\\"')
        appExec.connectSource("python3 \"" + root.appsScript + "\" uninstall \"" + safe + "\"")
    }

    function toggleSelectApp(desktopPath) {
        var m = Object.assign({}, root.selectedMap)
        if (m[desktopPath]) delete m[desktopPath]
        else m[desktopPath] = true
        root.selectedMap = m
        root.selectedCount = Object.keys(m).length
    }

    function clearSelection() {
        root.selectedMap = ({})
        root.selectedCount = 0
    }

    function uninstallBatch() {
        var keys = Object.keys(root.selectedMap)
        if (keys.length === 0) return
        var args = ""
        for (var i = 0; i < keys.length; i++) {
            args += " \"" + String(keys[i]).replace(/"/g, '\\"') + "\""
        }
        root.clearSelection()
        spotWin.visible = false
        appExec.connectSource("python3 \"" + root.appsScript + "\" uninstall-batch" + args)
    }

    function launchDesktop(desktopId) {
        spotWin.visible = false
        var safeId = String(desktopId || "").replace(/"/g, "")
        appExec.connectSource("setsid -f gtk-launch \"" + safeId + "\" >/dev/null 2>&1 </dev/null")
    }

    function toggleSpotlight() {
        spotWin.visible = !spotWin.visible
        if (spotWin.visible) {
            root.ctxOpen = false
            searchInput.text = ""
            runnerModel.query = ""
            if (root.allApps.length === 0 || root.mode === "apps") root.refreshApps()
            spotWin.x = (Screen.width - spotWin.width) / 2
            spotWin.y = Math.round(Screen.height * 0.24)
            spotWin.requestActivate()
            searchInput.forceActiveFocus()
            focusTimer.restart()
        }
    }

    Timer {
        id: focusTimer
        interval: 30
        onTriggered: {
            spotWin.requestActivate()
            searchInput.forceActiveFocus()
        }
    }

    // Standalone borderless Twin Pillar emblem directly inside PlasmoidItem (no fullRepresentation popup)
    Canvas {
        id: pillarCanvas
        anchors.centerIn: parent
        width: 24
        height: 24
        property color fillCol: spotWin.visible ? "#FF6200" : (pillarMa.containsMouse ? "#FFFFFF" : "#D6D8D2")
        onFillColChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = fillCol
            ctx.beginPath()
            ctx.moveTo(3, 4); ctx.lineTo(7.5, 2); ctx.lineTo(7.5, 20); ctx.lineTo(3, 22); ctx.closePath(); ctx.fill()
            ctx.beginPath()
            ctx.moveTo(9.5, 8); ctx.lineTo(14, 6); ctx.lineTo(14, 16); ctx.lineTo(9.5, 18); ctx.closePath(); ctx.fill()
            ctx.beginPath()
            ctx.moveTo(16, 6); ctx.lineTo(20.5, 4); ctx.lineTo(20.5, 22); ctx.lineTo(16, 23); ctx.closePath(); ctx.fill()
        }
    }

    MouseArea {
        id: pillarMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggleSpotlight()
    }

    PlasmaCore.Dialog {
        id: spotWin
        location: PlasmaCore.Types.Floating
        backgroundHints: PlasmaCore.Dialog.NoBackground
        hideOnWindowDeactivate: true
        flags: Qt.WindowStaysOnTopHint | Qt.FramelessWindowHint
        visible: false

        mainItem: Rectangle {
            focus: true
            width: 720
            height: root.mode === "apps" ? 520 : Math.min(480, Math.max(140, 96 + resultsList.contentHeight))
            color: "#151719"
            border.color: "#FF6200"
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 1
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    height: 32
                    color: "#1B1D20"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Rectangle {
                            color: root.mode === "query" ? "#FF6200" : "#25282C"
                            implicitWidth: qTag.implicitWidth + 14
                            implicitHeight: 22
                            Text {
                                id: qTag
                                anchors.centerIn: parent
                                text: "QUERY // KASSADIN"
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1.2
                                color: root.mode === "query" ? "#121314" : "#D6D8D2"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.mode = "query"; root.ctxOpen = false; searchInput.forceActiveFocus() }
                            }
                        }
                        Rectangle {
                            color: root.mode === "apps" ? "#FF6200" : "#25282C"
                            implicitWidth: aTag.implicitWidth + 14
                            implicitHeight: 22
                            Text {
                                id: aTag
                                anchors.centerIn: parent
                                text: "INSTALLED APPS (" + root.allApps.length + ")"
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1.2
                                color: root.mode === "apps" ? "#121314" : "#D6D8D2"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.mode = "apps"; root.ctxOpen = false; root.refreshApps(); searchInput.forceActiveFocus() }
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: "RMB: PIN / UNINSTALL // ESC: CLOSE"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                            color: "#7A7E78"
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: "#2F3236"
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    height: 54
                    color: "transparent"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        spacing: 12
                        Text {
                            text: ">_"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            color: "#FF6200"
                        }
                        TextInput {
                            id: searchInput
                            focus: true
                            Layout.fillWidth: true
                            color: "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.pixelSize: 20
                            selectionColor: "#FF6200"
                            selectedTextColor: "#121314"
                            clip: true
                            onTextChanged: {
                                root.ctxOpen = false
                                runnerModel.query = text
                                resultsList.currentIndex = 0
                                if (root.mode === "apps") root.filterApps()
                            }
                            Keys.onEscapePressed: {
                                if (root.ctxOpen) root.ctxOpen = false
                                else spotWin.visible = false
                            }
                            Keys.onDownPressed: {
                                if (root.mode === "query" && resultsList.currentIndex < resultsList.count - 1) resultsList.currentIndex++
                            }
                            Keys.onUpPressed: {
                                if (root.mode === "query" && resultsList.currentIndex > 0) resultsList.currentIndex--
                            }
                            Keys.onReturnPressed: {
                                if (root.mode === "query" && resultsList.currentItem) resultsList.currentItem.activate()
                                else if (root.mode === "apps" && root.filteredApps.length > 0) root.launchDesktop(root.filteredApps[0].id)
                            }
                            Text {
                                visible: searchInput.text.length === 0
                                text: root.mode === "query" ? "Search applications, files, commands..." : "Filter installed apps (right-click or click UNINSTALL)..."
                                color: "#555854"
                                font: searchInput.font
                            }
                        }
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 1
                        color: "#2F3236"
                    }
                }

                ListView {
                    id: resultsList
                    visible: root.mode === "query"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: runnerModel.count > 0 ? runnerModel.modelForRow(0) : null
                    currentIndex: 0

                    delegate: Rectangle {
                        width: resultsList.width
                        height: 44
                        property bool isCur: ListView.isCurrentItem
                        color: isCur ? "#24E05A00" : "transparent"

                        function activate() {
                            if (resultsList.model) resultsList.model.trigger(index, "", null)
                            spotWin.visible = false
                        }

                        Rectangle {
                            visible: isCur
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: 3
                            color: "#FF6200"
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 12
                            Kirigami.Icon {
                                width: 20
                                height: 20
                                source: model.decoration || "application-x-executable"
                            }
                            Text {
                                text: model.display || ""
                                font.family: "IBM Plex Sans"
                                font.pixelSize: 14
                                color: "#D6D8D2"
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                            Text {
                                text: (model.subtext || model.category || "EXEC").toUpperCase()
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 10
                                color: isCur ? "#FF6200" : "#7A7E78"
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onEntered: resultsList.currentIndex = index
                            onClicked: function(mouse) {
                                if (mouse.button === Qt.RightButton) {
                                    root.ctxName = model.display || ""
                                    root.ctxDesktop = ""
                                    root.ctxAppId = root.desktopIdForResult(model)
                                    var pt = mapToItem(spotWin.mainItem, mouse.x, mouse.y)
                                    root.ctxX = Math.max(4, Math.min(spotWin.mainItem.width - 188, pt.x))
                                    root.ctxY = Math.max(4, Math.min(spotWin.mainItem.height - 122, pt.y))
                                    root.ctxOpen = true
                                } else {
                                    root.ctxOpen = false
                                    parent.activate()
                                }
                            }
                        }
                    }
                }

                ListView {
                    id: appsList
                    visible: root.mode === "apps"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: root.filteredApps

                    delegate: Rectangle {
                        width: appsList.width
                        height: 44
                        property bool isChecked: !!root.selectedMap[modelData.desktop]
                        color: isChecked ? "#1E1712" : (rowMa.containsMouse ? "#1E2023" : "transparent")

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            spacing: 12
                            Rectangle {
                                width: 16
                                height: 16
                                color: isChecked ? "#FF6200" : "#121314"
                                border.width: 1
                                border.color: isChecked ? "#FF6200" : (chkMa.containsMouse ? "#D6D8D2" : "#3B3E42")
                                Text {
                                    visible: isChecked
                                    anchors.centerIn: parent
                                    text: "✓"
                                    font.family: "IBM Plex Mono"
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    color: "#121314"
                                }
                                MouseArea {
                                    id: chkMa
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSelectApp(modelData.desktop)
                                }
                            }
                            Kirigami.Icon {
                                width: 20
                                height: 20
                                source: modelData.icon || "application-x-executable"
                            }
                            Text {
                                text: modelData.name
                                font.family: "IBM Plex Sans"
                                font.pixelSize: 13
                                color: "#D6D8D2"
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                color: "#121314"
                                border.width: 1
                                border.color: "#2F3236"
                                implicitWidth: srcLbl.implicitWidth + 10
                                implicitHeight: 18
                                Text {
                                    id: srcLbl
                                    anchors.centerIn: parent
                                    text: modelData.source
                                    font.family: "IBM Plex Mono"
                                    font.pixelSize: 9
                                    color: modelData.source === "FLATPAK" ? "#5B9DFF" : "#7A7E78"
                                }
                            }
                            Rectangle {
                                color: unMa.containsMouse ? "#FF6200" : "#25282C"
                                implicitWidth: unLbl.implicitWidth + 14
                                implicitHeight: 24
                                z: 2
                                Text {
                                    id: unLbl
                                    anchors.centerIn: parent
                                    text: "UNINSTALL"
                                    font.family: "Chakra Petch"
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    font.letterSpacing: 1
                                    color: unMa.containsMouse ? "#121314" : "#D6D8D2"
                                }
                                MouseArea {
                                    id: unMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.uninstallApp(modelData.desktop)
                                }
                            }
                        }

                        MouseArea {
                            id: rowMa
                            anchors.fill: parent
                            anchors.leftMargin: 40
                            anchors.rightMargin: 105
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: function(mouse) {
                                if (mouse.button === Qt.RightButton) {
                                    root.ctxName = modelData.name
                                    root.ctxDesktop = modelData.desktop
                                    root.ctxAppId = modelData.id
                                    var pt = mapToItem(spotWin.mainItem, mouse.x, mouse.y)
                                    root.ctxX = Math.max(4, Math.min(spotWin.mainItem.width - 188, pt.x))
                                    root.ctxY = Math.max(4, Math.min(spotWin.mainItem.height - 122, pt.y))
                                    root.ctxOpen = true
                                } else {
                                    root.ctxOpen = false
                                    root.launchDesktop(modelData.id)
                                }
                            }
                        }
                    }
                }

                // Batch Action Bar (when >= 1 app checked in Installed Apps)
                Rectangle {
                    visible: root.mode === "apps" && root.selectedCount > 0
                    Layout.fillWidth: true
                    height: 40
                    color: "#1B1D20"
                    Rectangle {
                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                        height: 1; color: "#FF6200"
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 10
                        Text {
                            text: "SELECTED: " + root.selectedCount + " APP(S)"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: "#D6D8D2"
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            color: clrMa.containsMouse ? "#FF6200" : "#25282C"
                            implicitWidth: clrLbl.implicitWidth + 16; implicitHeight: 24
                            Text {
                                id: clrLbl; anchors.centerIn: parent; text: "CLEAR"
                                font.family: "Chakra Petch"; font.pixelSize: 10; font.weight: Font.Bold; color: clrMa.containsMouse ? "#121314" : "#D6D8D2"
                            }
                            MouseArea { id: clrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.clearSelection() }
                        }
                        Rectangle {
                            color: batchMa.containsMouse ? "#FF7B1A" : "#FF6200"
                            implicitWidth: batchLbl.implicitWidth + 18; implicitHeight: 24
                            Text {
                                id: batchLbl; anchors.centerIn: parent
                                text: "UNINSTALL SELECTED (" + root.selectedCount + ")"
                                font.family: "Chakra Petch"; font.pixelSize: 11; font.weight: Font.Bold; font.letterSpacing: 1
                                color: "#121314"
                            }
                            MouseArea { id: batchMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.uninstallBatch() }
                        }
                    }
                }
            }

            // Right-Click Context Menu
            Rectangle {
                id: ctxMenu
                visible: root.ctxOpen
                x: root.ctxX
                y: root.ctxY
                width: 184
                height: ctxCol.implicitHeight + 8
                color: "#121314"
                border.width: 1
                border.color: "#FF6200"
                z: 20

                ColumnLayout {
                    id: ctxCol
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 2

                    Rectangle {
                        visible: root.ctxAppId.length > 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: 26
                        color: mPinMa.containsMouse ? "#FF6200" : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: "PIN TO RAIL"
                            font.family: "Chakra Petch"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: mPinMa.containsMouse ? "#121314" : "#FF6200"
                        }
                        MouseArea {
                            id: mPinMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                root.pinToRail()
                                root.ctxOpen = false
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: 26
                        color: mLaunchMa.containsMouse ? "#24E05A00" : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: "LAUNCH APP"
                            font.family: "Chakra Petch"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: "#D6D8D2"
                        }
                        MouseArea {
                            id: mLaunchMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                root.ctxOpen = false
                                if (root.mode === "apps") root.launchDesktop(root.ctxAppId)
                                else if (resultsList.currentItem) resultsList.currentItem.activate()
                            }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: 26
                        color: mUnMa.containsMouse ? "#FF6200" : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: "UNINSTALL APP"
                            font.family: "Chakra Petch"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: mUnMa.containsMouse ? "#121314" : "#FF6200"
                        }
                        MouseArea {
                            id: mUnMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.uninstallApp(root.ctxDesktop || root.ctxName)
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: 26
                        color: mCancelMa.containsMouse ? "#1E2023" : "transparent"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            text: "CANCEL"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                            color: "#7A7E78"
                        }
                        MouseArea {
                            id: mCancelMa
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.ctxOpen = false
                        }
                    }
                }
            }
        }
    }
}
