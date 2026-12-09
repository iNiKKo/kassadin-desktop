import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5
import org.kde.plasma.private.volume as Vol
import org.kde.bluezqt as BluezQt
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    Connections {
        target: Plasmoid.configuration
        function onDiagOpenChanged() { root.expanded = Boolean(Plasmoid.configuration.diagOpen) }
    }

    property bool audioInputTab: false
    property bool audioPickOpen: false
    property bool wifiPickOpen: false
    property bool btPickOpen: false

    property string wifiState: "OFF"
    property var ethList: []
    property string hostName: "KASSADIN"
    property string connectingSsid: ""
    property string connectingBtAddr: ""
    property var wifiList: []

    Vol.SinkModel { id: sinkModel }
    Vol.SourceModel { id: sourceModel }

    property var activeSink: Vol.PreferredDevice.sink
    property var activeSource: Vol.PreferredDevice.source
    property var currentAudioDev: audioInputTab ? activeSource : activeSink
    property int currentVolPct: currentAudioDev ? Math.round((currentAudioDev.volume / Vol.PulseAudio.NormalVolume) * 100) : 0

    function audioTransportTag(dev) {
        if (!dev) return ""
        var s = ((dev.name || "") + " " + (dev.description || "")).toLowerCase()
        if (s.indexOf("bluez") !== -1 || s.indexOf("bluetooth") !== -1 || s.indexOf("nothing") !== -1) return "BT"
        if (s.indexOf("usb") !== -1 || s.indexOf("dac") !== -1) return "USB"
        if (s.indexOf("hdmi") !== -1 || s.indexOf("displayport") !== -1 || s.indexOf("navi") !== -1) return "HDMI"
        return "AUX"
    }

    property var btManager: BluezQt.Manager
    property bool btPowered: btManager && btManager.usableAdapter ? btManager.usableAdapter.powered : false
    BluezQt.DevicesModel { id: btDevices }

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            var out = (data["stdout"] || "").trim()
            if (sourceName === "uname -n") {
                if (out.length > 0) root.hostName = out.toUpperCase()
            } else if (sourceName.indexOf("nmcli radio wifi") === 0 && sourceName.indexOf("on") === -1 && sourceName.indexOf("off") === -1) {
                root.wifiState = out.toUpperCase() === "ENABLED" ? "ON" : "OFF"
            } else if (sourceName.indexOf("nmcli -t -f DEVICE,TYPE,STATE dev") === 0) {
                var lines = out.split("\n")
                var eths = []
                for (var i = 0; i < lines.length; i++) {
                    var cols = lines[i].split(":")
                    if (cols.length >= 3 && cols[1] === "ethernet") {
                        var dev = cols[0]
                        var st = cols[2].toLowerCase()
                        if (/^(veth|docker|br-|virbr|tun|tap|wg|tailscale|lxc|podman|cni|flannel)/i.test(dev)) continue
                        if (st === "unmanaged") continue
                        eths.push({ dev: dev, connected: st === "connected", state: cols[2].toUpperCase() })
                    }
                }
                root.ethList = eths
            } else if (sourceName.indexOf("nmcli dev connect") === 0 || sourceName.indexOf("nmcli dev disconnect") === 0) {
                refreshNet()
            } else if (sourceName.indexOf("nmcli -t -f IN-USE,SSID,SIGNAL") === 0) {
                var rows = []
                var arr = out.split("\n")
                for (var j = 0; j < arr.length && rows.length < 6; j++) {
                    var parts = arr[j].split(":")
                    if (parts.length >= 3 && parts[1].length > 0) {
                        rows.push({ active: parts[0] === "*", ssid: parts[1], sig: parts[2] + "%" })
                    }
                }
                root.wifiList = rows
            } else if (sourceName.indexOf("nmcli dev wifi connect") === 0) {
                root.connectingSsid = ""
                refreshNet()
            }
            disconnectSource(sourceName)
        }
        function run(cmd) { connectSource(cmd) }
    }

    Component.onCompleted: {
        exec.run("uname -n")
    }

    function refreshNet() {
        exec.run("nmcli radio wifi")
        exec.run("nmcli -t -f DEVICE,TYPE,STATE dev")
        if (wifiPickOpen) {
            exec.run("nmcli -t -f IN-USE,SSID,SIGNAL dev wifi list --rescan no")
        }
    }

    onExpandedChanged: if (root.expanded) refreshNet()

    compactRepresentation: Item {
        property bool isVert: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        implicitWidth: isVert ? 36 : ctrlRow.implicitWidth + 28
        implicitHeight: isVert ? 36 : 30
        Layout.minimumWidth: isVert ? 36 : ctrlRow.implicitWidth + 28
        Layout.preferredWidth: isVert ? 36 : ctrlRow.implicitWidth + 28
        Layout.maximumWidth: isVert ? 36 : ctrlRow.implicitWidth + 28
        Layout.minimumHeight: isVert ? 36 : 28
        Layout.preferredHeight: isVert ? 36 : 30

        RowLayout {
            id: ctrlRow
            visible: !parent.isVert
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 14
            spacing: 8

            Rectangle {
                width: 4
                height: 14
                color: root.expanded || ctrlMa.containsMouse ? "#FF6200" : "#7A7E78"
            }

            Text {
                id: compactTxt
                text: "CTRL // " + root.hostName
                font.family: "Chakra Petch"
                font.pixelSize: 12
                font.weight: Font.Bold
                font.letterSpacing: 1.5
                color: root.expanded ? "#FF6200" : (ctrlMa.containsMouse ? "#FFFFFF" : "#D6D8D2")
            }

            Text {
                text: root.expanded ? "▾" : "▸"
                font.family: "IBM Plex Mono"
                font.pixelSize: 12
                color: root.expanded || ctrlMa.containsMouse ? "#FF6200" : "#7A7E78"
            }
        }

        Rectangle {
            visible: !parent.isVert && (root.expanded || ctrlMa.containsMouse)
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 14
            height: 2
            color: "#FF6200"
        }

        Rectangle {
            visible: parent.isVert
            anchors.centerIn: parent
            width: 14; height: 14; color: "transparent"
            border.color: root.expanded ? "#FF6200" : "#D6D8D2"; border.width: 1.5
            Rectangle { anchors.centerIn: parent; width: 4; height: 4; color: "#FF6200" }
        }

        MouseArea {
            id: ctrlMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    fullRepresentation: Item {
        implicitWidth: 348
        implicitHeight: drawerCol.implicitHeight + 24
        Layout.minimumWidth: 348
        Layout.preferredWidth: 348
        Layout.maximumWidth: 348
        Layout.minimumHeight: drawerCol.implicitHeight + 24
        Layout.preferredHeight: drawerCol.implicitHeight + 24
        Layout.maximumHeight: drawerCol.implicitHeight + 24

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 2
            color: "#FF6200"
        }

        ColumnLayout {
            id: drawerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 14

            // ===== AUDIO =====
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Rectangle {
                        color: "#D6D8D2"
                        implicitWidth: audTag.implicitWidth + 10
                        implicitHeight: 16
                        Layout.alignment: Qt.AlignVCenter
                        Text { id: audTag; anchors.centerIn: parent; text: "AUDIO"; font.family: "Chakra Petch"; font.pixelSize: 10; font.weight: Font.Bold; color: "#121314" }
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        text: root.currentAudioDev && root.currentAudioDev.muted ? "MUTED" : root.currentVolPct + "%"
                        font.family: "Chakra Petch"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        color: "#FF6200"
                    }
                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        text: "⚙"
                        font.pixelSize: 14
                        color: audCfgMa.containsMouse ? "#FF6200" : "#7A7E78"
                        MouseArea {
                            id: audCfgMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { exec.run("systemsettings kcm_pulseaudio"); root.expanded = false }
                        }
                    }
                }

                // OUTPUT / INPUT tabs
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: [ { label: "OUTPUT", isIn: false }, { label: "INPUT (MIC)", isIn: true } ]
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 22
                            property bool active: root.audioInputTab === modelData.isIn
                            color: active ? "#FF6200" : "#25282C"
                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1
                                color: active ? "#121314" : "#D6D8D2"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.audioInputTab = modelData.isIn; root.audioPickOpen = false }
                            }
                        }
                    }
                }

                // Active device with source type badge + padded chevron + matched-height mute
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        Layout.fillWidth: true
                        height: 26
                        color: "#121315"
                        border.color: root.audioPickOpen ? "#FF6200" : "#2F3236"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6
                            property string tTag: root.audioTransportTag(root.currentAudioDev)
                            Kirigami.Icon {
                                visible: parent.tTag === "BT"
                                Layout.preferredWidth: 14; Layout.preferredHeight: 14
                                Layout.maximumWidth: 14; Layout.maximumHeight: 14
                                Layout.alignment: Qt.AlignVCenter
                                source: "network-bluetooth"
                            }
                            Rectangle {
                                visible: parent.tTag !== "" && parent.tTag !== "BT"
                                color: "#222427"
                                border.color: "#2F3236"
                                implicitWidth: trBadge.implicitWidth + 8
                                implicitHeight: 16
                                Layout.alignment: Qt.AlignVCenter
                                Text { id: trBadge; anchors.centerIn: parent; text: parent.parent.tTag; font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78" }
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                elide: Text.ElideRight
                                text: root.currentAudioDev ? root.currentAudioDev.description.toUpperCase() : "NO DEVICE"
                                font.family: "Chakra Petch"
                                font.pixelSize: 12
                                color: "#D6D8D2"
                            }
                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                text: root.audioPickOpen ? "▾" : "▸"
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 15
                                color: root.audioPickOpen ? "#FF6200" : "#D6D8D2"
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.audioPickOpen = !root.audioPickOpen
                        }
                    }
                    Rectangle {
                        implicitWidth: muteTxt.implicitWidth + 14
                        height: 26
                        color: root.currentAudioDev && root.currentAudioDev.muted ? "#FF6200" : "#25282C"
                        Text {
                            id: muteTxt
                            anchors.centerIn: parent
                            text: "MUTE"
                            font.family: "Chakra Petch"
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            color: root.currentAudioDev && root.currentAudioDev.muted ? "#121314" : "#D6D8D2"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.currentAudioDev) root.currentAudioDev.muted = !root.currentAudioDev.muted
                        }
                    }
                }

                // Inline Audio device picker (bounded BT icon + padded text)
                Rectangle {
                    visible: root.audioPickOpen
                    Layout.fillWidth: true
                    color: "#111214"
                    border.color: "#2F3236"
                    implicitHeight: audDevCol.implicitHeight + 8
                    ColumnLayout {
                        id: audDevCol
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 2
                        Repeater {
                            model: root.audioInputTab ? sourceModel : sinkModel
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 24
                                property bool isDef: model.PulseObject === root.currentAudioDev
                                property string devTag: root.audioTransportTag(model.PulseObject)
                                color: isDef ? "#1AE05A00" : "transparent"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6
                                    anchors.rightMargin: 6
                                    spacing: 6
                                    Kirigami.Icon {
                                        visible: devTag === "BT"
                                        Layout.preferredWidth: 13; Layout.preferredHeight: 13
                                        Layout.maximumWidth: 13; Layout.maximumHeight: 13
                                        Layout.alignment: Qt.AlignVCenter
                                        source: "network-bluetooth"
                                    }
                                    Text {
                                        visible: devTag !== "BT"
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "[" + devTag + "]"
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 9
                                        color: "#7A7E78"
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        elide: Text.ElideRight
                                        text: model.Description
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 10
                                        color: isDef ? "#FF6200" : "#D6D8D2"
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        model.PulseObject.default = true
                                        root.audioPickOpen = false
                                    }
                                }
                            }
                        }
                    }
                }

                // 20-segment volume bar
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    Repeater {
                        model: 20
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 18
                            property int segPct: (index + 1) * 5
                            property bool isOn: root.currentAudioDev && !root.currentAudioDev.muted && root.currentVolPct >= (index * 5) + 1
                            color: !isOn ? "#282B2F" : (index >= 15 ? "#FF6200" : "#D6D8D2")
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!root.currentAudioDev) return
                                    root.currentAudioDev.muted = false
                                    root.currentAudioDev.volume = Math.round((segPct / 100.0) * Vol.PulseAudio.NormalVolume)
                                }
                            }
                        }
                    }
                }
            }

            // ===== CONNECTIONS (WI-FI, BLUETOOTH, ETHERNET with uniform switches & per-row settings) =====
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                component KassadinSwitch: Rectangle {
                    property bool checked: false
                    signal toggled()
                    width: 38
                    height: 18
                    color: checked ? "#2AE05A00" : "#121315"
                    border.color: checked ? "#FF6200" : "#2F3236"
                    border.width: 1
                    Rectangle {
                        width: 12
                        height: 12
                        anchors.verticalCenter: parent.verticalCenter
                        x: parent.checked ? parent.width - width - 3 : 3
                        color: parent.checked ? "#FF6200" : "#7A7E78"
                        Behavior on x { NumberAnimation { duration: 80 } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: parent.toggled()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Rectangle {
                        color: "#D6D8D2"
                        implicitWidth: netTag.implicitWidth + 10
                        implicitHeight: 16
                        Layout.alignment: Qt.AlignVCenter
                        Text { id: netTag; anchors.centerIn: parent; text: "CONNECTIONS"; font.family: "Chakra Petch"; font.pixelSize: 10; font.weight: Font.Bold; color: "#121314" }
                    }
                    Item { Layout.fillWidth: true }
                }

                // WI-FI row
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    color: "#191B1E"
                    border.color: root.wifiPickOpen ? "#FF6200" : "#2F3236"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8
                        Text { Layout.alignment: Qt.AlignVCenter; text: "WI-FI"; font.family: "Chakra Petch"; font.pixelSize: 12; color: "#D6D8D2" }
                        Text { Layout.alignment: Qt.AlignVCenter; text: root.wifiPickOpen ? "▾" : "▸"; font.family: "IBM Plex Mono"; font.pixelSize: 15; color: root.wifiPickOpen ? "#FF6200" : "#D6D8D2" }
                        Text {
                            visible: root.connectingSsid !== ""
                            Layout.alignment: Qt.AlignVCenter
                            text: "CONNECTING..."
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                            color: "#FF6200"
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            text: "⚙"
                            font.pixelSize: 14
                            color: wfCfgMa.containsMouse ? "#FF6200" : "#7A7E78"
                            MouseArea {
                                id: wfCfgMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { exec.run("systemsettings kcm_networkmanagement"); root.expanded = false }
                            }
                        }
                        KassadinSwitch {
                            Layout.alignment: Qt.AlignVCenter
                            checked: root.wifiState === "ON"
                            onToggled: {
                                var next = root.wifiState === "ON" ? "off" : "on"
                                exec.run("nmcli radio wifi " + next)
                                root.wifiState = next.toUpperCase()
                            }
                        }
                    }
                    MouseArea {
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        width: parent.width - 76
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.wifiPickOpen = !root.wifiPickOpen
                            if (root.wifiPickOpen) exec.run("nmcli -t -f IN-USE,SSID,SIGNAL dev wifi list --rescan no")
                        }
                    }
                }

                // Inline Wi-Fi SSID list
                Rectangle {
                    visible: root.wifiPickOpen
                    Layout.fillWidth: true
                    color: "#111214"
                    border.color: "#2F3236"
                    implicitHeight: wfCol.implicitHeight + 8
                    ColumnLayout {
                        id: wfCol
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 2
                        Repeater {
                            model: root.wifiList
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 24
                                property bool isBusy: root.connectingSsid === modelData.ssid
                                color: modelData.active || isBusy ? "#1AE05A00" : "transparent"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    Text { text: modelData.ssid; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: modelData.active || isBusy ? "#FF6200" : "#D6D8D2"; Layout.fillWidth: true; elide: Text.ElideRight }
                                    Text { text: isBusy ? "CONN..." : modelData.sig; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: isBusy ? "#FF6200" : (modelData.active ? "#B8C7B4" : "#7A7E78") }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.connectingSsid = modelData.ssid
                                        exec.run("nmcli dev wifi connect \"" + modelData.ssid.replace(/"/g, '\\"') + "\"")
                                    }
                                }
                            }
                        }
                        Text {
                            visible: root.wifiList.length === 0
                            text: "NO NETWORKS IN CACHE"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                            color: "#7A7E78"
                            Layout.margins: 4
                        }
                    }
                }

                // BLUETOOTH row
                Rectangle {
                    Layout.fillWidth: true
                    height: 30
                    color: "#191B1E"
                    border.color: root.btPickOpen ? "#FF6200" : "#2F3236"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        spacing: 8
                        Text { Layout.alignment: Qt.AlignVCenter; text: "BLUETOOTH"; font.family: "Chakra Petch"; font.pixelSize: 12; color: "#D6D8D2" }
                        Text { Layout.alignment: Qt.AlignVCenter; text: root.btPickOpen ? "▾" : "▸"; font.family: "IBM Plex Mono"; font.pixelSize: 15; color: root.btPickOpen ? "#FF6200" : "#D6D8D2" }
                        Item { Layout.fillWidth: true }
                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            text: "⚙"
                            font.pixelSize: 14
                            color: btCfgMa.containsMouse ? "#FF6200" : "#7A7E78"
                            MouseArea {
                                id: btCfgMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { exec.run("systemsettings kcm_bluetooth"); root.expanded = false }
                            }
                        }
                        KassadinSwitch {
                            Layout.alignment: Qt.AlignVCenter
                            checked: root.btPowered
                            onToggled: {
                                var next = !root.btPowered
                                if (root.btManager && root.btManager.adapters && root.btManager.adapters.length > 0) {
                                    root.btManager.adapters[0].powered = next
                                }
                                exec.run(next ? "rfkill unblock bluetooth; bluetoothctl power on" : "bluetoothctl power off")
                            }
                        }
                    }
                    MouseArea {
                        anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                        width: parent.width - 76
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.btPickOpen = !root.btPickOpen
                    }
                }

                // Inline Bluetooth devices (CONN / CONNECT / PAIR + connecting state)
                Rectangle {
                    visible: root.btPickOpen
                    Layout.fillWidth: true
                    color: "#111214"
                    border.color: "#2F3236"
                    implicitHeight: btCol.implicitHeight + 8
                    ColumnLayout {
                        id: btCol
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 2
                        Repeater {
                            model: btDevices
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 24
                                property bool isBusy: root.connectingBtAddr === model.Address && !model.Connected
                                color: model.Connected || isBusy ? "#1AE05A00" : "transparent"
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    Text { text: model.Name || model.Address; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: model.Connected || isBusy ? "#FF6200" : "#D6D8D2"; Layout.fillWidth: true; elide: Text.ElideRight }
                                    Text {
                                        text: model.Connected ? "CONN" : (isBusy ? "CONN..." : (model.Paired ? "CONNECT" : "PAIR"))
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 10
                                        color: isBusy ? "#FF6200" : (model.Connected ? "#B8C7B4" : (model.Paired ? "#D6D8D2" : "#7A7E78"))
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (model.Connected) {
                                            root.connectingBtAddr = ""
                                            model.Device.disconnectFromDevice()
                                        } else {
                                            root.connectingBtAddr = model.Address
                                            model.Device.connectToDevice()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ETHERNET rows (supports 1, 2, or N wired / USB-Ethernet adapters)
                Repeater {
                    model: root.ethList.length > 0 ? root.ethList : [{ dev: "", connected: false, state: "OFF" }]
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        height: 30
                        color: "#191B1E"
                        border.color: "#2F3236"
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8
                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                text: root.ethList.length > 1 && modelData.dev ? ("ETHERNET (" + modelData.dev + ")") : "ETHERNET"
                                font.family: "Chakra Petch"; font.pixelSize: 12; color: "#D6D8D2"
                            }
                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                text: modelData.connected ? "CONNECTED" : (modelData.dev ? modelData.state : "OFF")
                                font.family: "IBM Plex Mono"; font.pixelSize: 9
                                color: modelData.connected ? "#B8C7B4" : "#7A7E78"
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                text: "⚙"
                                font.pixelSize: 14
                                color: ethCfgMa.containsMouse ? "#FF6200" : "#7A7E78"
                                MouseArea {
                                    id: ethCfgMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { exec.run("systemsettings kcm_networkmanagement"); root.expanded = false }
                                }
                            }
                            KassadinSwitch {
                                Layout.alignment: Qt.AlignVCenter
                                checked: modelData.connected
                                onToggled: {
                                    if (!modelData.dev) return
                                    if (modelData.connected) exec.run("nmcli dev disconnect \"" + modelData.dev + "\"")
                                    else exec.run("nmcli dev connect \"" + modelData.dev + "\"")
                                }
                            }
                        }
                    }
                }
            }

            // ===== FOOTER: SETTINGS + [LOCK] [REBOOT] [SHUTDOWN] =====
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    height: 28
                    color: setMa.containsMouse ? "#FF6200" : "#25282C"
                    Text {
                        anchors.centerIn: parent
                        text: "SETTINGS"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: setMa.containsMouse ? "#121314" : "#D6D8D2"
                    }
                    MouseArea {
                        id: setMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { exec.run("systemsettings"); root.expanded = false }
                    }
                }

                Rectangle {
                    width: 32; height: 28
                    color: lockMa.containsMouse ? "#D6D8D2" : "#25282C"
                    Kirigami.Icon { anchors.centerIn: parent; width: 15; height: 15; source: "system-lock-screen" }
                    PlasmaCore.ToolTipArea {
                        anchors.fill: parent
                        mainText: "LOCK SESSION"
                        MouseArea {
                            id: lockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { exec.run("loginctl lock-session"); root.expanded = false }
                        }
                    }
                }

                Rectangle {
                    width: 32; height: 28
                    color: rebMa.containsMouse ? "#FF6200" : "#25282C"
                    Kirigami.Icon { anchors.centerIn: parent; width: 15; height: 15; source: "system-reboot" }
                    PlasmaCore.ToolTipArea {
                        anchors.fill: parent
                        mainText: "REBOOT"
                        MouseArea {
                            id: rebMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { exec.run("systemctl reboot"); root.expanded = false }
                        }
                    }
                }

                Rectangle {
                    width: 32; height: 28
                    color: pwrMa.containsMouse ? "#FF6200" : "#25282C"
                    Kirigami.Icon { anchors.centerIn: parent; width: 15; height: 15; source: "system-shutdown" }
                    PlasmaCore.ToolTipArea {
                        anchors.fill: parent
                        mainText: "SHUTDOWN"
                        MouseArea {
                            id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { exec.run("systemctl poweroff"); root.expanded = false }
                        }
                    }
                }
            }
        }
    }
}
