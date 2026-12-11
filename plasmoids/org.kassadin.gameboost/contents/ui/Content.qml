import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.plasma.plasma5support as P5
import org.kde.taskmanager as TaskManager
import org.kde.kirigami as Kirigami

Item {
    property var cfg: ({})
    id: root

    readonly property real spineH: spineCol.implicitHeight + 16
    readonly property real targetH: root.collapsed ? spineH : Math.max(spineH, mainCol.implicitHeight + 28)
    width: 368
    height: targetH

    property bool collapsed: false
    readonly property string dataRoot: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "")
    readonly property string boostScript: dataRoot + "/kassadin/scripts/kassadin-boost.py"
    readonly property string optimiseScript: dataRoot + "/kassadin/scripts/kassadin-optimise.py"
    property var optItems: []
    property var optCounts: ({})
    property int optApplyable: 0
    property bool optHasSnapshot: false
    property string optState: "CHECKING"
    property string optProfile: ""
    property string optError: ""
    property bool optBusy: false
    property bool rebootRequired: false
    onRebootRequiredChanged: if (rebootRequired) root.collapsed = false
    property bool boostActive: false
    property bool btAudioConnected: false
    property bool winPickOpen: false
    property int selWinPid: 0
    property string selWinName: ""
    property string btMode: "keep"     // "keep" | "sbc-xq" | "sbc"
    property string activeTargetName: ""
    property int activeTargetPid: 0

    TaskManager.TasksModel {
        id: winModel
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            var out = (data["stdout"] || "").trim()
            if (sourceName.indexOf("kassadin-optimise.py") !== -1) {
                try {
                    var o = JSON.parse(out)
                    if (o.status) o = o.status
                    if (o.error) {
                        root.optError = String(o.error)
                        root.optState = "ERROR"
                    }
                    if (o.state) {
                        root.optState = o.state
                        root.optProfile = o.profile || ""
                        root.optItems = o.items || []
                        root.optCounts = o.counts || ({})
                        root.optApplyable = o.applyable || 0
                        root.optHasSnapshot = !!o.has_snapshot
                        root.rebootRequired = !!o.reboot_required
                        root.optError = ""
                    }
                } catch (e) {}
                root.optBusy = false
                disconnectSource(sourceName)
                return
            }
            if (sourceName.indexOf("kassadin-boost.py") !== -1) {
                try {
                    var b = JSON.parse(out)
                    root.boostActive = !!b.active
                    root.btAudioConnected = Boolean(b.bt_profile && b.bt_profile !== "none")
                    root.activeTargetName = b.target_name || ""
                    root.activeTargetPid = b.target_pid || 0
                } catch (e) {}
            }
            disconnectSource(sourceName)
        }
        function run(cmd) { connectSource(cmd) }
    }

    function refreshBoost() {
        exec.run("python3 \"" + root.boostScript + "\" status")
    }

    function refreshOptimise() {
        exec.run("python3 \"" + root.optimiseScript + "\" status")
    }

    function runOptimise(cmd) {
        if (root.optBusy) return
        if (!root.optProfile) {
            root.refreshOptimise()
            return
        }
        root.optBusy = true
        var profile = String(root.optProfile).replace(/"/g, "")
        exec.run("python3 \"" + root.optimiseScript + "\" " + cmd + " --profile \"" + profile + "\"")
    }

    function optColor(state, warn) {
        if (warn) return "#FF9E2C"
        if (state === "ok") return "#60B280"
        if (state === "distro") return "#7A7E78"
        if (state === "unsupported") return "#4A4E54"
        if (state === "conflict") return "#D14343"
        return "#FF6200"
    }

    Component.onCompleted: {
        refreshBoost()
        refreshOptimise()
    }

    Timer {
        interval: 5000
        running: !root.collapsed
        repeat: true
        onTriggered: root.refreshBoost()
    }

    Timer {
        interval: 10000
        running: !root.collapsed
        repeat: true
        onTriggered: root.refreshOptimise()
    }

    Rectangle {
        id: card
        anchors.right: parent.right
        anchors.top: parent.top
        width: root.collapsed ? spineTab.width : parent.width
        height: root.targetH
        color: "#DB191B1D"
        border.color: (root.boostActive || root.optApplyable > 0 || root.rebootRequired) ? "#FF6200" : (root.collapsed ? (spineMa.containsMouse ? "#FF6200" : "#D6D8D2") : "#2F3236")
        border.width: 1
        clip: true

        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: spineTab.left
            anchors.top: parent.top
            anchors.margins: 14
            anchors.rightMargin: 12
            spacing: 8
            opacity: root.collapsed ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            // SYSTEM // OPTIMISE
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: "SYSTEM // OPTIMISE"
                    font.family: "Chakra Petch"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: "#7A7E78"
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: root.optState
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: root.optState === "OPTIMAL" ? "#60B280"
                         : ((root.optState === "CONFLICT" || root.optState === "ERROR") ? "#D14343" : "#FF6200")
                }
            }

            Text {
                visible: root.optError.length > 0
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.optError.toUpperCase()
                font.family: "IBM Plex Mono"
                font.pixelSize: 8
                color: "#D14343"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Repeater {
                    model: root.optItems
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 6
                        Rectangle {
                            Layout.preferredWidth: 4
                            Layout.preferredHeight: 4
                            color: root.optColor(modelData.state, modelData.warn)
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: String(modelData.title || "").toUpperCase()
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                            color: modelData.state === "unsupported" ? "#5C605A" : "#A3A8AD"
                        }
                        Text {
                            Layout.maximumWidth: 156
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            text: String(modelData.detail || "").toUpperCase()
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                            color: root.optColor(modelData.state, modelData.warn)
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26
                    color: root.optBusy ? "#25282C"
                         : (root.optApplyable > 0 ? "#FF6200" : "#25282C")
                    Text {
                        anchors.centerIn: parent
                        text: root.optBusy ? "WORKING…" : "OPTIMISE"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                        color: (root.optApplyable > 0 && !root.optBusy) ? "#121314" : "#7A7E78"
                    }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !root.optBusy && root.optApplyable > 0
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.runOptimise("apply")
                    }
                }

                Rectangle {
                    implicitWidth: 86
                    Layout.preferredHeight: 26
                    color: (root.optHasSnapshot && revMa.containsMouse) ? "#FF6200" : "#25282C"
                    Text {
                        anchors.centerIn: parent
                        text: "REVERT"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: (root.optHasSnapshot && revMa.containsMouse) ? "#121314"
                             : (root.optHasSnapshot ? "#D6D8D2" : "#5C605A")
                    }
                    MouseArea {
                        id: revMa
                        anchors.fill: parent
                        enabled: root.optHasSnapshot && !root.optBusy
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.runOptimise("revert")
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: "#2F3236" }

            // GAME // TARGET BOOST
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    text: "GAME // TARGET BOOST"
                    font.family: "Chakra Petch"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: "#7A7E78"
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    text: root.boostActive ? (root.activeTargetPid > 0 ? ("PID " + root.activeTargetPid) : "BOOST ACTIVE") : (root.selWinName ? "AUTO-RESTORE" : "NO TARGET")
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    color: root.boostActive ? "#FF6200" : "#7A7E78"
                }
            }

            // 1. Target Window Picker
            Rectangle {
                Layout.fillWidth: true
                height: 26
                color: "#121315"
                border.color: root.winPickOpen ? "#FF6200" : "#2F3236"
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    spacing: 6
                    Text {
                        text: "WINDOW"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 9
                        color: "#7A7E78"
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.boostActive ? (root.activeTargetName || "SYSTEM").toUpperCase()
                            : (root.selWinName ? root.selWinName.toUpperCase() : "NONE")
                        font.family: "Chakra Petch"
                        font.pixelSize: 11
                        color: (root.selWinName || root.boostActive) ? "#D6D8D2" : "#7A7E78"
                    }
                    Text {
                        text: root.winPickOpen ? "▾" : "▸"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 13
                        color: root.winPickOpen ? "#FF6200" : "#D6D8D2"
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    enabled: !root.boostActive
                    onClicked: root.winPickOpen = !root.winPickOpen
                }
            }

            Rectangle {
                visible: root.winPickOpen && !root.boostActive
                Layout.fillWidth: true
                color: "#111214"
                border.color: "#2F3236"
                clip: true
                implicitHeight: Math.min(130, winCol.implicitHeight + 8)
                ColumnLayout {
                    id: winCol
                    anchors.fill: parent
                    anchors.margins: 4
                    spacing: 2
                    Repeater {
                        model: winModel
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 22
                            property bool isSel: root.selWinName === (model.AppName || model.display || "")
                            color: isSel ? "#24E05A00" : (wMa.containsMouse ? "#1E2023" : "transparent")
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                spacing: 6
                                Kirigami.Icon { width: 14; height: 14; source: model.decoration || "application-x-executable" }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: (model.display || model.AppName || "Window")
                                    font.family: "IBM Plex Mono"
                                    font.pixelSize: 10
                                    color: isSel ? "#FF6200" : "#D6D8D2"
                                }
                                Text {
                                    text: model.AppPid ? ("#" + model.AppPid) : ""
                                    font.family: "IBM Plex Mono"
                                    font.pixelSize: 9
                                    color: "#7A7E78"
                                }
                            }
                            MouseArea {
                                id: wMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.selWinPid = model.AppPid || 0
                                    root.selWinName = model.AppName || model.display || ""
                                    root.winPickOpen = false
                                }
                            }
                        }
                    }
                }
            }

            // 2. Bluetooth Codec Selector (only shown when a BT audio device is connected)
            RowLayout {
                visible: root.btAudioConnected
                Layout.fillWidth: true
                spacing: 4
                Text { text: "BT CODEC"; font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78" }
                Repeater {
                    model: [
                        { k: "keep",   l: "KEEP CURRENT" },
                        { k: "sbc-xq", l: "SBC-XQ" },
                        { k: "sbc",    l: "SBC LOW" }
                    ]
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        height: 20
                        property bool act: root.btMode === modelData.k
                        color: act ? "#FF6200" : "#25282C"
                        Text {
                            anchors.centerIn: parent
                            text: modelData.l
                            font.family: "Chakra Petch"
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: act ? "#121314" : "#D6D8D2"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            enabled: !root.boostActive
                            onClicked: root.btMode = modelData.k
                        }
                    }
                }
            }

            // Start / Stop + Bench
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    height: 26
                    color: root.boostActive || bstMa.containsMouse ? "#FF6200" : "#25282C"
                    Text {
                        anchors.centerIn: parent
                        text: root.boostActive ? "STOP & RESTORE DEFAULTS" : "START GAME BOOST"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                        color: root.boostActive || bstMa.containsMouse ? "#121314" : "#D6D8D2"
                    }
                    MouseArea {
                        id: bstMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.boostActive) {
                                exec.run("python3 \"" + root.boostScript + "\" off")
                            } else {
                                var safeName = (root.selWinName || "SYSTEM").replace(/"/g, "")
                                var targetPid = root.selWinName.length > 0 ? root.selWinPid : 0
                                exec.run("python3 \"" + root.boostScript + "\" start " + targetPid + " \"" + safeName + "\" ultra " + root.btMode)
                            }
                        }
                    }
                }

                Rectangle {
                    implicitWidth: benchLbl.implicitWidth + 12
                    height: 26
                    color: benchMa.containsMouse ? "#FF6200" : "#25282C"
                    Text {
                        id: benchLbl
                        anchors.centerIn: parent
                        text: "BENCH"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: benchMa.containsMouse ? "#121314" : "#D6D8D2"
                    }
                    MouseArea {
                        id: benchMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            exec.run("\"" + root.dataRoot + "/kassadin/scripts/kassadin-term.sh\" '\"" + root.dataRoot + "/kassadin/scripts/kassadin-latencymon.sh\"'")
                        }
                    }
                }
            }
        }

        Rectangle {
            id: rebootOverlay
            anchors.fill: parent
            visible: root.rebootRequired
            z: 100
            color: "#F2121314"

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 48
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    text: "REBOOT REQUIRED"
                    font.family: "Chakra Petch"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: "#FF6200"
                }
                Text {
                    Layout.fillWidth: true
                    text: "BOOT CHANGES ARE STAGED."
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 9
                    color: "#A3A8AD"
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    color: rbMa.containsMouse ? "#FF6200" : "#25282C"
                    Text {
                        anchors.centerIn: parent
                        text: "REBOOT NOW"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1
                        color: rbMa.containsMouse ? "#121314" : "#D6D8D2"
                    }
                    MouseArea {
                        id: rbMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: exec.run("qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logoutAndReboot || pkexec systemctl reboot")
                    }
                }
            }
        }

        Rectangle {
            id: spineTab
            anchors.right: parent.right
            anchors.top: parent.top
            width: 24
            height: parent.height
            color: spineMa.containsMouse || (root.collapsed && root.boostActive) ? "#FF6200" : (root.collapsed ? "#D6D8D2" : "#222528")

            Column {
                id: spineCol
                anchors.centerIn: parent
                width: parent.width
                spacing: 1
                Repeater {
                    model: "BOOST".split("")
                    delegate: Text {
                        required property string modelData
                        width: spineCol.width
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        font.family: "Chakra Petch"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: (spineMa.containsMouse || root.collapsed) ? "#121314" : "#D6D8D2"
                    }
                }
            }

            MouseArea {
                id: spineMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.collapsed = !root.collapsed
                    if (!root.collapsed) {
                        root.refreshBoost()
                        root.refreshOptimise()
                    }
                }
            }
        }
    }
}
