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

    // ---- servers api ----
    readonly property string api: "http://127.0.0.1:8787"
    property bool apiOk: true
    property var hostData: []

    // ---- console ----
    property bool consoleOpen: false
    property string consoleHost: ""
    property string consoleUnit: ""
    property string consoleCmd: ""
    property string consoleTitle: ""
    property string consoleText: ""
    property string confirmKey: ""

    Connections {
        target: root.cfg ? root.cfg : null
        function onDiagOpenChanged() {
            var on = Boolean(root.cfg.diagOpen)
            if (on) root.collapsed = false
            root.editOpen = on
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
                root.hostData = hs
            } catch (e) { root.apiOk = false }
        })
    }

    function hostFor(ssh) {
        var want = String(ssh || "").toLowerCase()
        for (var i = 0; i < root.hostData.length; i++) {
            if (String(root.hostData[i].ssh || "").toLowerCase() === want) return root.hostData[i]
        }
        return null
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
        root.editOpen = false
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
        apiPost("/action", { host: host, unit: unit, action: action }, function() {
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

    Timer {
        id: confirmTimer
        interval: 4000
        onTriggered: { root.confirmKey = "" }
    }

    property var nodeAlive: ({})
    property bool bootProbe: true
    property bool probing: false

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            if (src.indexOf("kassadin-node-probe.py") !== -1) {
                root.probing = false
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
        if (root.probing) return
        var list = root.nodesList
        if (!list || list.length === 0) return
        var args = []
        for (var i = 0; i < list.length; i++) {
            var s = String(list[i].ssh || "").replace(/[^a-zA-Z0-9._@-]/g, "")
            args.push("'" + s + "'")
        }
        if (args.length > 0) {
            root.probing = true
            exec.run("python3 \"" + root.scriptsDir + "/kassadin-node-probe.py\" " + args.join(" "))
        }
    }

    Component.onCompleted: { probeNodes(); root.refresh() }
    onCfgChanged: probeNodes()
    onNodesListChanged: probeNodes()
    onCollapsedChanged: { if (!root.collapsed) { probeNodes(); root.refresh() } }

    // Probe quickly while the session/network is still settling, then fall back to the
    // normal 15 s cadence. This avoids a false "offline" for the first 15 s after login.
    Timer {
        interval: 30000
        running: true
        onTriggered: root.bootProbe = false
    }

    Timer {
        interval: root.bootProbe ? 3000 : 5000
        running: !root.collapsed
        repeat: true
        onTriggered: root.probeNodes()
    }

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

    component RowBtn: Rectangle {
        id: btn
        property string label: ""
        property bool armed: false
        signal activated()
        implicitWidth: Math.max(30, txt.implicitWidth + 24)
        height: 22
        color: ma.containsMouse ? "#FF6200" : "#25282C"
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
                    text: root.consoleOpen ? root.consoleTitle + " // CONSOLE" : "NODES // REMOTE"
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
                Rectangle {
                    opacity: (cardHover.hovered || root.editOpen) && !root.consoleOpen ? 1.0 : 0.0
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
                        enabled: (cardHover.hovered || root.editOpen) && !root.consoleOpen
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
                delegate: ColumnLayout {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    spacing: 2

                    property var host: root.hostFor(modelData.ssh)

                    Rectangle {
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

                    // ---- game server children ----
                    Repeater {
                        model: parent.host ? (parent.host.games || []) : []
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.leftMargin: 20
                            height: 34
                            color: "#0E0F10"
                            border.color: "#26292D"
                            border.width: 1

                            property bool isLast: index === (parent.host ? parent.host.games.length : 0) - 1

                            // tree connector: drop from parent dot, turn into this row
                            Rectangle {
                                x: -9.5
                                y: -2
                                width: 1
                                height: parent.isLast ? 19 : 36
                                color: "#2F3236"
                            }
                            Rectangle {
                                x: -9.5
                                y: 16.5
                                width: 20
                                height: 1
                                color: "#2F3236"
                            }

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
                                        color: "#C9CCC5"
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: root.stateText(modelData.state) +
                                              (root.fmtUp(modelData.uptime) ? " · " + root.fmtUp(modelData.uptime) : "")
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 9
                                        color: "#7A7E78"
                                        elide: Text.ElideRight
                                    }
                                }

                                RowBtn {
                                    Layout.preferredWidth: 58
                                    readonly property bool isOpen: root.consoleOpen
                                        && root.consoleHost === modelData.host
                                        && root.consoleUnit === modelData.unit
                                    label: isOpen ? "CLOSE" : "CONSOLE"
                                    onActivated: {
                                        if (isOpen) root.consoleOpen = false
                                        else root.openConsole(modelData.host, modelData)
                                    }
                                }
                                RowBtn {
                                    Layout.preferredWidth: 58
                                    armed: root.confirmKey === modelData.host + "|" + modelData.unit + "|restart"
                                    label: "REBOOT"
                                    onActivated: root.act(modelData.host, modelData, "restart")
                                }
                                RowBtn {
                                    Layout.preferredWidth: 58
                                    armed: root.confirmKey === modelData.host + "|" + modelData.unit + "|stop"
                                    label: modelData.state === "active" ? "STOP" : "START"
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

                    // ---- service children ----
                    Repeater {
                        model: parent.host ? (parent.host.services || []) : []
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.leftMargin: 20
                            height: 34
                            color: "#0E0F10"
                            border.color: "#26292D"
                            border.width: 1

                            property bool isLast: index === (parent.host ? parent.host.services.length : 0) - 1

                            // tree connector: drop from parent dot, turn into this row
                            Rectangle {
                                x: -9.5
                                y: -2
                                width: 1
                                height: parent.isLast ? 19 : 36
                                color: "#2F3236"
                            }
                            Rectangle {
                                x: -9.5
                                y: 16.5
                                width: 20
                                height: 1
                                color: "#2F3236"
                            }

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
                                        color: "#C9CCC5"
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: root.stateText(modelData.state) +
                                              (root.fmtUp(modelData.uptime) ? " · " + root.fmtUp(modelData.uptime) : "")
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 9
                                        color: "#7A7E78"
                                        elide: Text.ElideRight
                                    }
                                }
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

            // Console view (game server children)
            Rectangle {
                visible: root.consoleOpen
                Layout.fillWidth: true
                color: "#121315"
                border.color: "#2F3236"
                border.width: 1
                implicitHeight: conCol.implicitHeight + 12

                ColumnLayout {
                    id: conCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 190
                        color: "#0E0F10"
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
                            wrapMode: QQC2.TextArea.Wrap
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
