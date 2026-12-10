import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtCore
import org.kde.kirigami as Kirigami

Item {
    property var cfg: ({ diagOpen: false })
    id: root

    readonly property real spineH: spineCol.implicitHeight + 16
    readonly property real targetH: root.collapsed ? spineH : Math.max(spineH, mainCol.implicitHeight + 28)
    width: 368
    height: targetH

    property bool collapsed: false
    property bool apiOk: true
    property var hosts: []
    property bool busy: false

    property bool consoleOpen: false
    property string consoleHost: ""
    property string consoleUnit: ""
    property string consoleCmd: ""
    property string consoleTitle: ""
    property string consoleText: ""
    property string confirmKey: ""

    readonly property string api: "http://127.0.0.1:8787"

    Connections {
        target: root.cfg ? root.cfg : null
        function onDiagOpenChanged() {
            if (Boolean(root.cfg.diagOpen)) root.collapsed = false
        }
    }

    function apiGet(path, cb) {
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() {
            if (x.readyState === XMLHttpRequest.DONE) {
                if (x.status === 200) { root.apiOk = true; cb(x.responseText) }
                else { root.apiOk = false; cb("") }
            }
        }
        x.open("GET", root.api + path)
        x.send()
    }

    function apiPost(path, obj, cb) {
        var x = new XMLHttpRequest()
        x.onreadystatechange = function() {
            if (x.readyState === XMLHttpRequest.DONE) {
                if (x.status === 200) { root.apiOk = true; cb(x.responseText) }
                else { root.apiOk = false; cb("") }
            }
        }
        x.open("POST", root.api + path)
        x.setRequestHeader("Content-Type", "application/json")
        x.send(JSON.stringify(obj))
    }

    function refresh() {
        apiGet("/status", function(txt) {
            try {
                var d = JSON.parse(txt)
                var hs = []
                var list = Array.isArray(d.hosts) ? d.hosts : []
                for (var hi = 0; hi < list.length; hi++) {
                    var h = list[hi]
                    var games = []
                    for (var gi = 0; gi < (h.games || []).length; gi++) {
                        var g = h.games[gi]
                        g.host = h.ssh
                        g.hostName = h.name
                        games.push(g)
                    }
                    h.games = games
                    var svcs = []
                    for (var si = 0; si < (h.services || []).length; si++) {
                        var v = h.services[si]
                        v.host = h.ssh
                        v.hostName = h.name
                        svcs.push(v)
                    }
                    h.services = svcs
                    hs.push(h)
                }
                root.hosts = hs
            } catch (e) { root.apiOk = false }
        })
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 8000
        running: !root.collapsed
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        interval: 3000
        running: root.consoleOpen
        repeat: true
        onTriggered: root.fetchLog()
    }

    Timer {
        id: confirmTimer
        interval: 4000
        onTriggered: { root.confirmKey = "" }
    }

    function fmtUp(s) {
        if (!s || s <= 0) return ""
        var d = Math.floor(s / 86400)
        var h = Math.floor((s % 86400) / 3600)
        var m = Math.floor((s % 3600) / 60)
        if (d > 0) return d + "d " + h + "h"
        if (h > 0) return h + "h " + m + "m"
        return m + "m"
    }

    function stateColor(st) {
        if (st === "active") return "#FF6200"
        if (st === "activating" || st === "reloading") return "#D6A03A"
        if (st === "failed") return "#D14343"
        if (st === "inactive" || st === "dead") return "#3A3D42"
        return "#7A7E78"
    }

    function stateText(st) {
        if (st === "active") return "ONLINE"
        if (st === "activating") return "STARTING"
        if (st === "failed") return "FAILED"
        if (st === "inactive" || st === "dead") return "STOPPED"
        return String(st || "UNKNOWN").toUpperCase()
    }

    function openConsole(host, g) {
        root.consoleHost = host
        root.consoleUnit = g.unit
        root.consoleCmd = g.consoleCmd || g.console || ""
        root.consoleTitle = g.name
        root.consoleText = ""
        root.consoleOpen = true
        root.fetchLog()
    }

    function fetchLog() {
        if (!root.consoleOpen) return
        apiGet("/log?host=" + encodeURIComponent(root.consoleHost) +
               "&unit=" + encodeURIComponent(root.consoleUnit) + "&lines=60",
               function(txt) { if (root.consoleOpen) root.consoleText = txt })
    }

    function sendConsole() {
        var t = consoleInput.text.trim()
        if (!t) return
        consoleInput.text = ""
        root.consoleText = root.consoleText + "\n> " + t + "\n"
        apiPost("/console", { host: root.consoleHost, unit: root.consoleUnit,
                              console: root.consoleCmd, command: t },
                function(txt) { if (root.consoleOpen) root.consoleText = txt })
    }

    function doAction(host, unit, action) {
        root.busy = true
        apiPost("/action", { host: host, unit: unit, action: action }, function() {
            root.busy = false
            root.refresh()
        })
    }

    function act(host, g, action) {
        var key = host + "|" + g.unit + "|" + action
        if (root.confirmKey === key) {
            root.confirmKey = ""
            root.doAction(host, g.unit, action)
        } else {
            root.confirmKey = key
            confirmTimer.restart()
        }
    }

    component RowBtn: Rectangle {
        id: btn
        property string label: ""
        property bool danger: false
        property bool armed: false
        signal activated()
        implicitWidth: Math.max(30, txt.implicitWidth + 12)
        height: 22
        color: ma.containsMouse ? (danger ? "#D14343" : "#FF6200") : "#25282C"
        Text {
            id: txt
            anchors.centerIn: parent
            text: btn.armed ? "SURE?" : btn.label
            font.family: "Chakra Petch"
            font.pixelSize: 10
            font.weight: Font.Bold
            font.letterSpacing: 1
            color: ma.containsMouse ? "#121314" : "#D6D8D2"
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.activated()
        }
    }

    component IconBtn: Rectangle {
        id: ibtn
        property string icon: ""
        property string tip: ""
        property bool danger: false
        property bool armed: false
        signal activated()
        implicitWidth: 22
        height: 22
        color: btn2.containsMouse || armed ? (danger || armed ? "#D14343" : "#FF6200") : "#25282C"
        Kirigami.Icon {
            anchors.centerIn: parent
            width: 12
            height: 12
            source: ibtn.icon
            color: (btn2.containsMouse || ibtn.armed) ? "#121314" : "#D6D8D2"
        }
        MouseArea {
            id: btn2
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ibtn.activated()
        }
        QQC2.ToolTip.visible: btn2.containsMouse
        QQC2.ToolTip.text: ibtn.armed ? "CLICK AGAIN TO CONFIRM" : ibtn.tip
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
                    text: root.consoleOpen ? root.consoleTitle + " // CONSOLE" : "SERVERS // CONTROL"
                    font.family: "Chakra Petch"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: "#7A7E78"
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: !root.consoleOpen && !root.apiOk
                    text: "API OFFLINE"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 9
                    color: "#D14343"
                }
                RowBtn {
                    visible: root.consoleOpen
                    label: "CLOSE"
                    onActivated: { root.consoleOpen = false; root.refresh() }
                }
            }

            // ---- console view ----
            ColumnLayout {
                visible: root.consoleOpen
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 210
                    color: "#0E0F10"
                    border.color: "#2F3236"
                    border.width: 1
                    clip: true

                    QQC2.TextArea {
                        id: consoleOut
                        anchors.fill: parent
                        anchors.margins: 6
                        readOnly: true
                        text: root.consoleText
                        color: "#C9CCC5"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 9
                        wrapMode: TextArea.Wrap
                        background: null
                        onTextChanged: cursorPosition = length
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    QQC2.TextField {
                        id: consoleInput
                        Layout.fillWidth: true
                        placeholderText: "command…"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: "#D6D8D2"
                        placeholderTextColor: "#5C605A"
                        background: Rectangle { color: "#191B1D"; border.color: consoleInput.activeFocus ? "#FF6200" : "#2F3236" }
                        onAccepted: root.sendConsole()
                    }
                    RowBtn { label: "SEND"; onActivated: root.sendConsole() }
                }
            }

            // ---- status view ----
            ColumnLayout {
                visible: !root.consoleOpen
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: root.hosts
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 5

                        Text {
                            text: modelData.name + (modelData.reachable ? "" : " · OFFLINE")
                            font.family: "Chakra Petch"
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            font.letterSpacing: 1.2
                            color: modelData.reachable ? "#D6D8D2" : "#D14343"
                        }

                        Repeater {
                            model: modelData.games || []
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                height: 46
                                color: "#121315"
                                border.color: "#2F3236"
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    Rectangle { width: 5; height: 5; color: root.stateColor(modelData.state) }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Text {
                                            Layout.fillWidth: true
                                            text: modelData.name
                                            font.family: "Chakra Petch"
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            font.letterSpacing: 1
                                            color: "#D6D8D2"
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            text: root.stateText(modelData.state) +
                                                  (root.fmtUp(modelData.uptime) ? " · " + root.fmtUp(modelData.uptime) : "")
                                            font.family: "IBM Plex Mono"
                                            font.pixelSize: 8
                                            color: "#7A7E78"
                                        }
                                    }

                                    RowBtn { label: "CONSOLE"; onActivated: root.openConsole(modelData.host, modelData) }
                                    IconBtn {
                                        icon: "system-reboot"; tip: "RESTART"
                                        danger: true
                                        armed: root.confirmKey === modelData.host + "|" + modelData.unit + "|restart"
                                        onActivated: root.act(modelData.host, modelData, "restart")
                                    }
                                    IconBtn {
                                        icon: modelData.state === "active" ? "system-shutdown" : "media-playback-start"
                                        tip: modelData.state === "active" ? "STOP" : "START"
                                        danger: modelData.state === "active"
                                        onActivated: {
                                            if (modelData.state === "active")
                                                root.act(modelData.host, modelData, "stop")
                                            else
                                                root.doAction(modelData.host, modelData.unit, "start")
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: modelData.services || []
                            delegate: Rectangle {
                                required property var modelData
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
                                    Rectangle { width: 5; height: 5; color: root.stateColor(modelData.state) }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.name
                                        font.family: "Chakra Petch"
                                        font.pixelSize: 11
                                        font.weight: Font.Bold
                                        font.letterSpacing: 1
                                        color: "#D6D8D2"
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        text: root.stateText(modelData.state) +
                                              (root.fmtUp(modelData.uptime) ? " · " + root.fmtUp(modelData.uptime) : "")
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 8
                                        color: "#7A7E78"
                                    }
                                }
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
                Repeater {
                    model: "SERVERS".split("")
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
