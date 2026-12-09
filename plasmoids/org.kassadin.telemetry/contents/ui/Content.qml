import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.plasma.plasma5support as P5
import org.kde.ksysguard.sensors as Sensors

Item {
    property var cfg: ({ showCpu:true, showTemp:true, showMem:true, showGpu:true, showGpuTemp:true, showGpu2:true, showGpu2Temp:true, showNet:false, showDisk:false, showUsb:true, metricOrder:'cpu,temp,mem,gpu,gputemp,gpu2,gpu2temp,net,disk,usb', diagOpen:false })
    id: root

    readonly property real spineH: spineCol.implicitHeight + 16
    readonly property real targetH: root.collapsed ? spineH : Math.max(spineH, mainCol.implicitHeight + 28)
    width: 368
    height: targetH

    property bool cfgOpen: false
    property bool collapsed: false

    Connections {
        target: root.cfg ? root.cfg : null
        function onDiagOpenChanged() {
            var on = Boolean(root.cfg.diagOpen)
            if (on) root.collapsed = false
            root.cfgOpen = on
        }
    }
    readonly property var defaultOrder: ["cpu", "temp", "mem", "gpu", "gputemp", "gpu2", "gpu2temp", "net", "disk", "usb"]
    property var orderList: {
        var raw = (root.cfg.metricOrder || "").split(",").filter(function(x) { return x.length > 0 })
        if (raw.length === 0) return defaultOrder.slice()
        var out = raw.slice()
        for (var i = 0; i < defaultOrder.length; i++) {
            if (out.indexOf(defaultOrder[i]) === -1) out.push(defaultOrder[i])
        }
        return out
    }
    property string usbLabel: ""
    property real usbPct: 0
    property bool usbMounted: false
    property real fbCpuTemp: 0
    property real fbGpuPct: 0
    property real fbGpuTemp: 0
    property bool hasGpu2: false
    property real gpu2Pct: 0
    property real gpu2Temp: 0
    readonly property string sensorsScript: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin/scripts/kassadin-sensors.py"

    function setDiagOpen(on) { if (on) root.collapsed = false; root.cfgOpen = on }

    function moveMetric(key, dir) {
        var arr = root.orderList.slice()
        var idx = arr.indexOf(key)
        var target = idx + dir
        if (idx < 0 || target < 0 || target >= arr.length) return
        var tmp = arr[idx]
        arr[idx] = arr[target]
        arr[target] = tmp
        root.cfg.metricOrder = arr.join(",")
    }

    function metaFor(key) {
        switch (key) {
        case "cpu": return { cfg: "showCpu", label: "CPU" }
        case "temp": return { cfg: "showTemp", label: "CPU °C" }
        case "mem": return { cfg: "showMem", label: "MEM" }
        case "gpu": return { cfg: "showGpu", label: "GPU" }
        case "gputemp": return { cfg: "showGpuTemp", label: "GPU °C" }
        case "gpu2": return { cfg: "showGpu2", label: "GPU 2" }
        case "gpu2temp": return { cfg: "showGpu2Temp", label: "GPU 2 °C" }
        case "net": return { cfg: "showNet", label: "NET ↓↑" }
        case "disk": return { cfg: "showDisk", label: "DISK" }
        case "usb": return { cfg: "showUsb", label: "USB" }
        default: return { cfg: "showCpu", label: key.toUpperCase() }
        }
    }

    Sensors.Sensor { id: cpuSensor; sensorId: "cpu/all/usage"; updateRateLimit: 1000 }
    Sensors.Sensor { id: memSensor; sensorId: "memory/physical/usedPercent"; updateRateLimit: 1000 }
    Sensors.Sensor { id: gpuSensor; sensorId: "gpu/all/usage"; updateRateLimit: 1000 }
    Sensors.Sensor { id: gpuTempSensor; sensorId: "gpu/gpu0/temperature"; updateRateLimit: 1000 }
    Sensors.Sensor { id: tempSensor; sensorId: "cpu/all/averageTemperature"; updateRateLimit: 1000 }
    Sensors.Sensor { id: netDlSensor; sensorId: "network/all/download"; updateRateLimit: 1000 }
    Sensors.Sensor { id: netUlSensor; sensorId: "network/all/upload"; updateRateLimit: 1000 }
    Sensors.Sensor { id: diskSensor; sensorId: "disk/all/usedPercent"; updateRateLimit: 1000 }

    // Detect mounted removable flash drives
    P5.DataSource {
        id: usbExec
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            var out = (data["stdout"] || "").trim()
            if (out.length === 0 && data["exit code"] === undefined) return
            if (src.indexOf("kassadin-sensors.py") !== -1) {
                try {
                    var s = JSON.parse(out || "{}")
                    root.fbCpuTemp = Number(s.cpu_temp) || 0
                    root.fbGpuPct = Number(s.gpu_pct) || 0
                    root.fbGpuTemp = Number(s.gpu_temp) || 0
                    if (s.gpus && s.gpus.length > 1) {
                        root.hasGpu2 = true
                        root.gpu2Pct = Number(s.gpus[1].pct) || 0
                        root.gpu2Temp = Number(s.gpus[1].temp) || 0
                    } else {
                        root.hasGpu2 = false
                    }
                } catch (e) {}
                disconnectSource(src)
                return
            }
            try {
                var parsed = JSON.parse(out || "{}")
                var devs = parsed.blockdevices || []
                var found = false
                function scan(list, parentRm) {
                    for (var i = 0; i < list.length && !found; i++) {
                        var d = list[i]
                        var isRm = Boolean(d.rm) || parentRm
                        if (isRm && d.mountpoint && d.mountpoint.indexOf("/run/media") === 0) {
                            root.usbMounted = true
                            root.usbLabel = (d.label || d.name || "USB").toUpperCase().slice(0, 7)
                            root.usbPct = parseFloat(String(d["fsuse%"] || "0").replace("%", "")) || 0
                            found = true
                            return
                        }
                        if (d.children) scan(d.children, isRm)
                    }
                }
                scan(devs, false)
                if (!found) root.usbMounted = false
            } catch (e) {}
            disconnectSource(src)
        }
    }

    Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            usbExec.connectSource("lsblk -J -o NAME,LABEL,RM,MOUNTPOINT,FSUSE%")
            usbExec.connectSource("python3 \"" + root.sensorsScript + "\"")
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
            spacing: 9
            opacity: root.collapsed ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "SYS // TELEMETRY"
                    font.family: "Chakra Petch"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.letterSpacing: 1.4
                    color: "#7A7E78"
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    opacity: (cardHover.hovered || root.cfgOpen) ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    color: (root.cfgOpen || cfgBtnMa.containsMouse) ? "#FF6200" : "#25282C"
                    implicitWidth: cfgTxt.implicitWidth + 12
                    implicitHeight: 20
                    Text {
                        id: cfgTxt
                        anchors.centerIn: parent
                        text: root.cfgOpen ? "DONE" : "CUSTOMIZE"
                        font.family: "Chakra Petch"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: (root.cfgOpen || cfgBtnMa.containsMouse) ? "#121314" : "#D6D8D2"
                    }
                    MouseArea {
                        id: cfgBtnMa
                        anchors.fill: parent
                        enabled: cardHover.hovered || root.cfgOpen
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cfgOpen = !root.cfgOpen
                    }
                }
            }

            Rectangle {
                visible: root.cfgOpen
                Layout.fillWidth: true
                color: "#121315"
                border.color: "#2F3236"
                border.width: 1
                implicitHeight: cfgCol.implicitHeight + 12
                ColumnLayout {
                    id: cfgCol
                    anchors.fill: parent
                    anchors.margins: 6
                    spacing: 4
                    Repeater {
                        model: root.orderList
                        delegate: RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            property var m: root.metaFor(modelData)
                            property bool isOn: Boolean(root.cfg[m.cfg])
                            visible: (modelData !== "gpu2" && modelData !== "gpu2temp") || root.hasGpu2

                            Rectangle {
                                Layout.fillWidth: true
                                height: 22
                                color: isOn ? "#FF6200" : "#25282C"
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    text: m.label
                                    font.family: "Chakra Petch"
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    color: isOn ? "#121314" : "#D6D8D2"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.cfg[m.cfg] = !isOn
                                }
                            }
                            Rectangle {
                                width: 22; height: 22; color: "#25282C"
                                Text { anchors.centerIn: parent; text: "↑"; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: "#D6D8D2" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.moveMetric(modelData, -1) }
                            }
                            Rectangle {
                                width: 22; height: 22; color: "#25282C"
                                Text { anchors.centerIn: parent; text: "↓"; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: "#D6D8D2" }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.moveMetric(modelData, 1) }
                            }
                        }
                    }
                }
            }

            Repeater {
                model: root.orderList
                delegate: RowLayout {
                    id: metricRow
                    property string key: modelData
                    property var m: root.metaFor(key)
                    visible: Boolean(root.cfg[m.cfg]) && (key !== "usb" || root.usbMounted) && ((key !== "gpu2" && key !== "gpu2temp") || root.hasGpu2)
                    Layout.fillWidth: true
                    spacing: 8

                    property real pct: {
                        if (key === "cpu") return Math.min(100, Math.max(0, Number(cpuSensor.value) || 0))
                        if (key === "mem") return Math.min(100, Math.max(0, Number(memSensor.value) || 0))
                        if (key === "gpu") return Math.min(100, Math.max(0, (Number(gpuSensor.value) > 0 ? Number(gpuSensor.value) : root.fbGpuPct)))
                        if (key === "gputemp") return Math.min(100, Math.max(0, (Number(gpuTempSensor.value) > 0 ? Number(gpuTempSensor.value) : root.fbGpuTemp)))
                        if (key === "gpu2") return Math.min(100, Math.max(0, root.gpu2Pct))
                        if (key === "gpu2temp") return Math.min(100, Math.max(0, root.gpu2Temp))
                        if (key === "temp") return Math.min(100, Math.max(0, (Number(tempSensor.value) > 0 ? Number(tempSensor.value) : root.fbCpuTemp)))
                        if (key === "disk") return Math.min(100, Math.max(0, Number(diskSensor.value) || 0))
                        if (key === "usb") return Math.min(100, Math.max(0, root.usbPct))
                        return 0
                    }
                    property real dlMb: (Number(netDlSensor.value) || 0) / (1024 * 1024)
                    property real ulMb: (Number(netUlSensor.value) || 0) / (1024 * 1024)

                    Text {
                        text: key === "usb" && root.usbLabel ? root.usbLabel : metricRow.m.label
                        font.family: "Chakra Petch"
                        font.pixelSize: 11
                        font.letterSpacing: 1.1
                        color: key === "usb" ? "#FF6200" : "#7A7E78"
                        Layout.preferredWidth: 66
                        elide: Text.ElideRight
                    }

                    Row {
                        visible: metricRow.key !== "net"
                        Layout.preferredWidth: 146
                        spacing: 2
                        Repeater {
                            model: 12
                            delegate: Rectangle {
                                width: 10
                                height: 13
                                property bool active: metricRow.pct >= (index / 12.0) * 100.0 + 1
                                color: !active ? "#2D3034" : (index >= 9 ? "#FF6200" : "#D6D8D2")
                            }
                        }
                    }

                    Row {
                        visible: metricRow.key === "net"
                        Layout.preferredWidth: 146
                        spacing: 2
                        property real dlPct: Math.min(100, (metricRow.dlMb / 25.0) * 100)
                        property real ulPct: Math.min(100, (metricRow.ulMb / 10.0) * 100)
                        Repeater {
                            model: 6
                            delegate: Rectangle {
                                width: 9.5
                                height: 13
                                property bool active: parent.dlPct >= (index / 6.0) * 100.0 + 0.5
                                color: active ? "#D6D8D2" : "#2D3034"
                            }
                        }
                        Rectangle { width: 3; height: 13; color: "#4A4E54" }
                        Repeater {
                            model: 6
                            delegate: Rectangle {
                                width: 9.5
                                height: 13
                                property bool active: parent.ulPct >= (index / 6.0) * 100.0 + 0.5
                                color: active ? "#FF6200" : "#2D3034"
                            }
                        }
                    }

                    Text {
                        text: {
                            if (metricRow.key === "temp" || metricRow.key === "gputemp" || metricRow.key === "gpu2temp") return Math.round(metricRow.pct) + "°C"
                            if (metricRow.key === "net") return metricRow.dlMb.toFixed(1) + "/" + metricRow.ulMb.toFixed(1) + "M"
                            return Math.round(metricRow.pct) + "%"
                        }
                        font.family: "IBM Plex Mono"
                        font.pixelSize: metricRow.key === "net" ? 10 : 11
                        color: "#D6D8D2"
                        horizontalAlignment: Text.AlignRight
                        Layout.fillWidth: true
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
                    model: "TELEMETRY".split("")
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
