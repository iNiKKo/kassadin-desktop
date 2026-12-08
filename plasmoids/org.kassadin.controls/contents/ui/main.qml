import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5
import org.kde.plasma.private.volume as Vol
import org.kde.bluezqt as BluezQt
import org.kde.taskmanager as TaskManager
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

    readonly property string dataRoot: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "")
    readonly property string boostScript: dataRoot + "/kassadin/scripts/kassadin-boost.py"
    property bool boostEnabled: false
    property bool boostActive: false
    property bool boostRoot: false
    property bool winPickOpen: false
    property int selWinPid: 0
    property string selWinName: ""
    property string boostMode: "ultra" // "balanced" | "ultra" | "comp"
    property string btMode: "keep"     // "keep" | "sbc-xq" | "sbc"
    property string activeTargetName: ""
    property int activeTargetPid: 0
    property string boostAuditLine: "CPU: -- // GPU: -- // KWIN: --"
    property string boostAudioLine: "PW: -- // BT: -- // BALOO: --"
    property int benchMaxUs: 0

    TaskManager.TasksModel {
        id: winModel
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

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
            } else if (sourceName.indexOf("kassadin-boost-enabled") !== -1) {
                if (out === "BOOST_OK") {
                    root.boostEnabled = true
                    refreshBoost()
                }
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
            } else if (sourceName.indexOf("kassadin-boost.py") !== -1) {
                try {
                    var b = JSON.parse(out)
                    root.boostActive = !!b.active
                    root.boostRoot = !!b.root_boosted
                    root.activeTargetName = b.target_name || ""
                    root.activeTargetPid = b.target_pid || 0
                    root.benchMaxUs = b.bench_max_us || 0
                    root.boostAuditLine = "CPU: " + (b.cpu_gov || "--").toUpperCase()
                        + " // GPU: " + (b.gpu_dpm === "high" ? "HIGH" : (b.gpu_profile || "--"))
                        + " // KWIN: " + (b.kwin_latency || "--").toUpperCase()
                        + (root.benchMaxUs > 0 ? (" // MAX:" + root.benchMaxUs + "us") : "")
                    root.boostAudioLine = "PW: " + (b.pw_quantum || "--") + "q"
                        + " // BT: " + (b.bt_profile === "a2dp-sink-sbc" ? "SBC" : (b.bt_profile === "a2dp-sink-sbc_xq" ? "SBC-XQ" : (b.bt_profile === "a2dp-sink" ? "LDAC" : (b.bt_profile || "NONE").toUpperCase())))
                        + " // BALOO: " + (b.baloo_suspended ? "PAUSED" : "ON")
                } catch (e) {}
            }
            disconnectSource(sourceName)
        }
        function run(cmd) { connectSource(cmd) }
    }

    Component.onCompleted: {
        exec.run("uname -n")
        exec.run("sh -c 'test -f \"$HOME/.config/kassadin-boost-enabled\" && echo BOOST_OK || true'")
    }

    function refreshBoost() {
        if (root.boostEnabled) exec.run("python3 \"" + root.boostScript + "\" status")
    }

    function refreshNet() {
        exec.run("nmcli radio wifi")
        exec.run("nmcli -t -f DEVICE,TYPE,STATE dev")
        if (wifiPickOpen) {
            exec.run("nmcli -t -f IN-USE,SSID,SIGNAL dev wifi list --rescan no")
        }
    }

    onExpandedChanged: if (root.expanded) { refreshNet(); refreshBoost() }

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
                text: root.boostActive ? ("CTRL // " + root.hostName + " [BOOST]") : ("CTRL // " + root.hostName)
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
                            color: active ? "#24E05A00" : "#121315"
                            border.color: active ? "#FF6200" : "#2F3236"
                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.letterSpacing: 1
                                color: active ? "#D6D8D2" : "#7A7E78"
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
                        color: root.currentAudioDev && root.currentAudioDev.muted ? "#24E05A00" : "#121315"
                        border.color: root.currentAudioDev && root.currentAudioDev.muted ? "#FF6200" : "#2F3236"
                        Text {
                            id: muteTxt
                            anchors.centerIn: parent
                            text: "MUTE"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                            color: root.currentAudioDev && root.currentAudioDev.muted ? "#FF6200" : "#7A7E78"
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

            // ===== SECTION 3: GAME // LATENCY BOOST (PERSONAL KASSADIN ONLY) =====
            Rectangle {
                visible: root.boostEnabled
                Layout.fillWidth: true
                color: "#17191B"
                border.color: root.boostActive ? "#FF6200" : "#2F3236"
                implicitHeight: boostCol.implicitHeight + 16

                ColumnLayout {
                    id: boostCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Rectangle { width: 3; height: 12; color: root.boostActive ? "#FF6200" : "#7A7E78" }
                        Text {
                            text: "GAME // TARGET BOOST"
                            font.family: "Chakra Petch"
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            font.letterSpacing: 1.2
                            color: "#D6D8D2"
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.boostActive ? ("LOCKED: PID " + root.activeTargetPid) : "AUTO-RESTORE ON EXIT"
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
                            anchors.leftMargin: 8; anchors.rightMargin: 8
                            spacing: 6
                            Text {
                                text: "1. WINDOW"
                                font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78"
                            }
                            Text {
                                Layout.fillWidth: true; elide: Text.ElideRight
                                text: root.boostActive ? (root.activeTargetName || "ACTIVE").toUpperCase()
                                    : (root.selWinName ? root.selWinName.toUpperCase() : "SELECT GAME WINDOW...")
                                font.family: "Chakra Petch"; font.pixelSize: 11
                                color: (root.selWinName || root.boostActive) ? "#D6D8D2" : "#7A7E78"
                            }
                            Text {
                                text: root.winPickOpen ? "▾" : "▸"
                                font.family: "IBM Plex Mono"; font.pixelSize: 13
                                color: root.winPickOpen ? "#FF6200" : "#D6D8D2"
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            enabled: !root.boostActive
                            onClicked: root.winPickOpen = !root.winPickOpen
                        }
                    }

                    Rectangle {
                        visible: root.winPickOpen && !root.boostActive
                        Layout.fillWidth: true
                        color: "#111214"
                        border.color: "#2F3236"
                        implicitHeight: Math.min(130, winCol.implicitHeight + 8)
                        ColumnLayout {
                            id: winCol
                            anchors.fill: parent; anchors.margins: 4; spacing: 2
                            Repeater {
                                model: winModel
                                delegate: Rectangle {
                                    Layout.fillWidth: true; height: 22
                                    property bool isSel: root.selWinName === (model.AppName || model.display || "")
                                    color: isSel ? "#24E05A00" : (wMa.containsMouse ? "#1E2023" : "transparent")
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                                        Kirigami.Icon { width: 14; height: 14; source: model.decoration || "application-x-executable" }
                                        Text {
                                            Layout.fillWidth: true; elide: Text.ElideRight
                                            text: (model.display || model.AppName || "Window")
                                            font.family: "IBM Plex Mono"; font.pixelSize: 10
                                            color: isSel ? "#FF6200" : "#D6D8D2"
                                        }
                                        Text {
                                            text: model.AppPid ? ("#" + model.AppPid) : ""
                                            font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78"
                                        }
                                    }
                                    MouseArea {
                                        id: wMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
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

                    // 2. Mode & Bluetooth Codec Selector
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text { text: "2. MODE"; font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78" }
                        Repeater {
                            model: [
                                { k: "balanced", l: "BALANCED" },
                                { k: "ultra",    l: "ULTRA FPS" },
                                { k: "comp",     l: "COMP" }
                            ]
                            delegate: Rectangle {
                                Layout.fillWidth: true; height: 20
                                property bool act: root.boostMode === modelData.k
                                color: act ? "#24E05A00" : "#121315"
                                border.color: act ? "#FF6200" : "#2F3236"
                                Text {
                                    anchors.centerIn: parent; text: modelData.l
                                    font.family: "IBM Plex Mono"; font.pixelSize: 9
                                    color: act ? "#FF6200" : "#A3A8AD"
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: !root.boostActive
                                    onClicked: root.boostMode = modelData.k
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Text { text: "   BT  "; font.family: "IBM Plex Mono"; font.pixelSize: 9; color: "#7A7E78" }
                        Repeater {
                            model: [
                                { k: "keep",   l: "KEEP LDAC" },
                                { k: "sbc-xq", l: "SBC-XQ" },
                                { k: "sbc",    l: "SBC LOW" }
                            ]
                            delegate: Rectangle {
                                Layout.fillWidth: true; height: 20
                                property bool act: root.btMode === modelData.k
                                color: act ? "#24E05A00" : "#121315"
                                border.color: act ? "#FF6200" : "#2F3236"
                                Text {
                                    anchors.centerIn: parent; text: modelData.l
                                    font.family: "IBM Plex Mono"; font.pixelSize: 9
                                    color: act ? "#FF6200" : "#A3A8AD"
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor; enabled: !root.boostActive
                                    onClicked: root.btMode = modelData.k
                                }
                            }
                        }
                    }

                    // 3. Start / Stop + Root GPU Lock
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            Layout.fillWidth: true
                            height: 26
                            opacity: (root.boostActive || root.selWinName.length > 0) ? 1.0 : 0.45
                            color: root.boostActive ? "#FF6200" : (bstMa.containsMouse && root.selWinName.length > 0 ? "#222427" : "#121315")
                            border.color: root.boostActive || (bstMa.containsMouse && root.selWinName.length > 0) ? "#FF6200" : "#2F3236"
                            Text {
                                anchors.centerIn: parent
                                text: root.boostActive ? "STOP & RESTORE DEFAULTS" : "3. START GAME BOOST"
                                font.family: "Chakra Petch"
                                font.pixelSize: 10
                                font.weight: Font.Bold
                                font.letterSpacing: 1
                                color: root.boostActive ? "#121314" : "#D6D8D2"
                            }
                            MouseArea {
                                id: bstMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (root.boostActive) {
                                        exec.run("python3 \"" + root.boostScript + "\" off")
                                    } else if (root.selWinName.length > 0) {
                                        var safeName = root.selWinName.replace(/"/g, "")
                                        exec.run("python3 \"" + root.boostScript + "\" start " + root.selWinPid + " \"" + safeName + "\" " + root.boostMode + " " + root.btMode)
                                    }
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: rootLatLbl.implicitWidth + 14
                            height: 26
                            color: root.boostRoot ? "#24E05A00" : "#121315"
                            border.color: root.boostRoot || rootLatMa.containsMouse ? "#FF6200" : "#2F3236"
                            Text {
                                id: rootLatLbl
                                anchors.centerIn: parent
                                text: root.boostRoot ? "GPU: HIGH" : "GPU: LOCK"
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 10
                                color: root.boostRoot ? "#FF6200" : "#A3A8AD"
                            }
                            MouseArea {
                                id: rootLatMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: exec.run("python3 \"" + root.boostScript + "\" root-toggle")
                            }
                        }

                        Rectangle {
                            implicitWidth: benchLbl.implicitWidth + 12
                            height: 26
                            color: benchMa.containsMouse ? "#222427" : "#121315"
                            border.color: benchMa.containsMouse ? "#FF6200" : "#2F3236"
                            Text {
                                id: benchLbl
                                anchors.centerIn: parent
                                text: "BENCH"
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 10
                                color: benchMa.containsMouse ? "#FF6200" : "#A3A8AD"
                            }
                            MouseArea {
                                id: benchMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    exec.run("sh -c 'S=\"" + root.dataRoot + "/kassadin/scripts/kassadin-latencymon.sh\"; if command -v konsole >/dev/null 2>&1; then konsole -e \"$S\"; elif command -v kitty >/dev/null 2>&1; then kitty \"$S\"; elif command -v alacritty >/dev/null 2>&1; then alacritty -e \"$S\"; elif command -v foot >/dev/null 2>&1; then foot \"$S\"; elif command -v wezterm >/dev/null 2>&1; then wezterm start -- \"$S\"; elif flatpak info org.kde.konsole >/dev/null 2>&1; then flatpak run org.kde.konsole -e \"$S\"; fi'")
                                    root.expanded = false
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.boostAuditLine
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 9
                        color: "#7A7E78"
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: root.boostAudioLine
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 9
                        color: "#7A7E78"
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
                    color: setMa.containsMouse ? "#222427" : "#1B1D20"
                    border.color: setMa.containsMouse ? "#FF6200" : "#2F3236"
                    Text {
                        anchors.centerIn: parent
                        text: "SETTINGS"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: "#D6D8D2"
                    }
                    MouseArea {
                        id: setMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { exec.run("systemsettings"); root.expanded = false }
                    }
                }

                Rectangle {
                    width: 32; height: 28
                    color: lockMa.containsMouse ? "#222427" : "#1B1D20"
                    border.color: lockMa.containsMouse ? "#D6D8D2" : "#2F3236"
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
                    color: rebMa.containsMouse ? "#222427" : "#1B1D20"
                    border.color: rebMa.containsMouse ? "#FF6200" : "#2F3236"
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
                    color: pwrMa.containsMouse ? "#2EE05A00" : "#1B1D20"
                    border.color: pwrMa.containsMouse ? "#FF6200" : "#2F3236"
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
