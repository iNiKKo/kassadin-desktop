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

    Component.onCompleted: refreshBoost()

    Timer {
        interval: 5000
        running: !root.collapsed
        repeat: true
        onTriggered: root.refreshBoost()
    }

    Rectangle {
        id: card
        anchors.right: parent.right
        anchors.top: parent.top
        width: root.collapsed ? spineTab.width : parent.width
        height: root.targetH
        color: "#DB191B1D"
        border.color: root.boostActive ? "#FF6200" : (root.collapsed ? (spineMa.containsMouse ? "#FF6200" : "#D6D8D2") : "#2F3236")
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

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Rectangle { width: 3; height: 12; color: root.boostActive ? "#FF6200" : "#7A7E78" }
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
                    text: root.boostActive ? (root.activeTargetPid > 0 ? ("PID " + root.activeTargetPid) : "BOOST ACTIVE") : (root.selWinName ? "AUTO-RESTORE" : "OPTIONAL TARGET")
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
                        text: "1. WINDOW"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 9
                        color: "#7A7E78"
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.boostActive ? (root.activeTargetName || "SYSTEM").toUpperCase()
                            : (root.selWinName ? root.selWinName.toUpperCase() : "OPTIONAL: TARGET WINDOW...")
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
                Text { text: "2. BT  "; font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78" }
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
                    if (!root.collapsed) root.refreshBoost()
                }
            }
        }
    }
}
