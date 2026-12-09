import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtCore
import org.kde.plasma.plasma5support as P5

Item {
    property var cfg: ({ nodesJson: '[]', diagOpen: false })
    id: root

    readonly property real spineH: spineCol.implicitHeight + 16
    readonly property real targetH: root.collapsed ? spineH : Math.max(spineH, mainCol.implicitHeight + 28)
    width: 368
    height: targetH

    property bool collapsed: false
    property bool editOpen: false
    property var nodesList: {
        try {
            var p = JSON.parse(root.cfg.nodesJson || "[]")
            return Array.isArray(p) ? p : []
        } catch (e) {
            return []
        }
    }

    Connections {
        target: root.cfg ? root.cfg : null
        function onDiagOpenChanged() {
            var on = Boolean(root.cfg.diagOpen)
            if (on) root.collapsed = false
            root.editOpen = on
        }
    }

    property var nodeAlive: ({})

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            if (src.indexOf("kassadin-node-probe.py") !== -1) {
                try {
                    var parsed = JSON.parse((data["stdout"] || "").trim())
                    root.nodeAlive = parsed
                } catch (e) {}
            }
            disconnectSource(src)
        }
        function run(cmd) { connectSource(cmd) }
    }

    function probeNodes() {
        var list = root.nodesList
        if (!list || list.length === 0) return
        var args = []
        for (var i = 0; i < list.length; i++) {
            var s = String(list[i].ssh || "").replace(/[^a-zA-Z0-9._@-]/g, "")
            args.push("'" + s + "'")
        }
        if (args.length > 0) {
            exec.run("python3 \"" + root.scriptsDir + "/kassadin-node-probe.py\" " + args.join(" "))
        }
    }

    Component.onCompleted: probeNodes()
    onCfgChanged: probeNodes()
    onNodesListChanged: probeNodes()
    onCollapsedChanged: if (!root.collapsed) probeNodes()

    Timer {
        interval: 15000
        running: !root.collapsed
        repeat: true
        onTriggered: root.probeNodes()
    }

    readonly property string scriptsDir: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin/scripts"

    function launchSsh(target) {
        var safe = String(target || "").replace(/'/g, "")
        if (!safe) return
        exec.run("\"" + root.scriptsDir + "/kassadin-term.sh\" 'ssh " + safe + "'")
    }

    function launchRemote(rdpCmd, sshHost) {
        var cmd = String(rdpCmd || "").trim()
        if (cmd.length > 0) {
            exec.run("sh -c 'PATH=\"$HOME/.local/bin:$PATH\" " + cmd.replace(/'/g, "'\\''") + " >/dev/null 2>&1 &'")
        } else if (sshHost) {
            var h = String(sshHost).replace(/.*@/, "").replace(/'/g, "")
            exec.run("sh -c 'PATH=\"$HOME/.local/bin:$PATH\" xfreerdp3 /v:" + h + " /w:1920 /h:1080 /cert:ignore >/dev/null 2>&1 &'")
        }
    }

    function saveNodes(arr) {
        root.cfg.nodesJson = JSON.stringify(arr)
    }

    function addNode(name, ssh, rdp) {
        var n = String(name || "").trim().toUpperCase()
        var s = String(ssh || "").trim()
        var r = String(rdp || "").trim()
        if (!n || !s) return
        var next = root.nodesList.slice()
        next.push({ name: n, ssh: s, rdp: r })
        saveNodes(next)
    }

    function removeNode(idx) {
        var next = root.nodesList.slice()
        next.splice(idx, 1)
        saveNodes(next)
    }

    Rectangle {
        id: card
        anchors.right: parent.right
        anchors.top: parent.top
        width: root.collapsed ? spineTab.width : parent.width
        height: root.targetH
        color: "#DB191B1D"
        border.color: root.collapsed ? (spineMa.containsMouse ? "#FF6200" : "#D6D8D2") : "#2F3236"
        border.width: 1
        clip: true

        Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

        HoverHandler { id: cardHover }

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
                Text {
                    text: "NODES // REMOTE"
                    font.family: "Chakra Petch"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: "#7A7E78"
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    opacity: (cardHover.hovered || root.editOpen) ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    color: (root.editOpen || addBtnMa.containsMouse) ? "#FF6200" : "#25282C"
                    implicitWidth: addTxt.implicitWidth + 12
                    implicitHeight: 20
                    Text {
                        id: addTxt
                        anchors.centerIn: parent
                        text: root.editOpen ? "DONE" : "+ ADD"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: (root.editOpen || addBtnMa.containsMouse) ? "#121314" : "#D6D8D2"
                    }
                    MouseArea {
                        id: addBtnMa
                        anchors.fill: parent
                        enabled: cardHover.hovered || root.editOpen
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.editOpen = !root.editOpen
                    }
                }
            }

            Text {
                visible: root.nodesList.length === 0 && !root.editOpen
                Layout.fillWidth: true
                text: "NO NODES · HOVER & CLICK + ADD"
                font.family: "IBM Plex Mono"
                font.pixelSize: 9
                color: "#7A7E78"
            }

            Repeater {
                model: root.nodesList
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    height: 34
                    color: "#121315"
                    border.color: "#2F3236"
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 6
                        spacing: 6

                        Rectangle {
                            width: 5; height: 5
                            property var st: root.nodeAlive[String(index)]
                            color: st === true ? "#FF6200" : (st === false ? "#3A3D42" : "#D6D8D2")
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                text: (modelData.name || "NODE").toUpperCase()
                                font.family: "Chakra Petch"
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.letterSpacing: 1
                                color: "#D6D8D2"
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: modelData.ssh || ""
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 8
                                color: "#7A7E78"
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        Rectangle {
                            implicitWidth: 58
                            height: 22
                            color: sshMa.containsMouse ? "#FF6200" : "#25282C"
                            Text {
                                anchors.centerIn: parent
                                text: "SSH"
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1
                                color: sshMa.containsMouse ? "#121314" : "#D6D8D2"
                            }
                            MouseArea {
                                id: sshMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.launchSsh(modelData.ssh)
                            }
                        }

                        Rectangle {
                            implicitWidth: 58
                            height: 22
                            color: rdpMa.containsMouse ? "#FF6200" : "#25282C"
                            Text {
                                anchors.centerIn: parent
                                text: "REMOTE"
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1
                                color: rdpMa.containsMouse ? "#121314" : "#D6D8D2"
                            }
                            MouseArea {
                                id: rdpMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.launchRemote(modelData.rdp, modelData.ssh)
                            }
                        }

                        Rectangle {
                            visible: root.editOpen
                            implicitWidth: 22
                            height: 22
                            color: delMa.containsMouse ? "#D14343" : "#25282C"
                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                font.family: "Chakra Petch"
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: "#D6D8D2"
                            }
                            MouseArea {
                                id: delMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.removeNode(index)
                            }
                        }
                    }
                }
            }

            // Inline Add Node Drawer
            Rectangle {
                visible: root.editOpen
                Layout.fillWidth: true
                color: "#121315"
                border.color: "#2F3236"
                border.width: 1
                implicitHeight: addCol.implicitHeight + 12

                ColumnLayout {
                    id: addCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 5

                    QQC2.TextField {
                        id: inName
                        Layout.fillWidth: true
                        placeholderText: "NAME (e.g. SERVER 02)"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: "#D6D8D2"
                        placeholderTextColor: "#5C605A"
                        background: Rectangle { color: "#191B1D"; border.color: inName.activeFocus ? "#FF6200" : "#2F3236" }
                    }
                    QQC2.TextField {
                        id: inSsh
                        Layout.fillWidth: true
                        placeholderText: "SSH HOST (e.g. user@192.168.1.50)"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: "#D6D8D2"
                        placeholderTextColor: "#5C605A"
                        background: Rectangle { color: "#191B1D"; border.color: inSsh.activeFocus ? "#FF6200" : "#2F3236" }
                    }
                    QQC2.TextField {
                        id: inRdp
                        Layout.fillWidth: true
                        placeholderText: "REMOTE CMD (optional, e.g. moonlight stream ...)"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: "#D6D8D2"
                        placeholderTextColor: "#5C605A"
                        background: Rectangle { color: "#191B1D"; border.color: inRdp.activeFocus ? "#FF6200" : "#2F3236" }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 24
                        color: saveMa.containsMouse ? "#FF6200" : "#D6D8D2"
                        Text {
                            anchors.centerIn: parent
                            text: "+ ADD NODE"
                            font.family: "Chakra Petch"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: "#121314"
                        }
                        MouseArea {
                            id: saveMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.addNode(inName.text, inSsh.text, inRdp.text)
                                inName.text = ""
                                inSsh.text = ""
                                inRdp.text = ""
                            }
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
            color: spineMa.containsMouse ? "#FF6200" : (root.collapsed ? "#D6D8D2" : "#222528")

            Column {
                id: spineCol
                anchors.centerIn: parent
                width: parent.width
                spacing: 1
                Text {
                visible: root.nodesList.length === 0 && !root.editOpen
                Layout.fillWidth: true
                text: "NO NODES · HOVER & CLICK + ADD"
                font.family: "IBM Plex Mono"
                font.pixelSize: 9
                color: "#7A7E78"
            }

            Repeater {
                    model: "NODES".split("")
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
                onClicked: root.collapsed = !root.collapsed
            }
        }
    }
}
