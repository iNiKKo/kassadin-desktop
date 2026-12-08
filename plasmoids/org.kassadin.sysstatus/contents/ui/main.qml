import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    implicitWidth: 352
    implicitHeight: mainCol.implicitHeight + 36
    Layout.minimumWidth: 340
    Layout.preferredWidth: 352
    Layout.minimumHeight: mainCol.implicitHeight + 36
    Layout.preferredHeight: mainCol.implicitHeight + 36

    property bool checkingUpdates: false
    property bool collapsed: false
    property int repoUpdates: 0
    property int aurUpdates: 0
    property int flatpakUpdates: 0
    property int totalUpdates: repoUpdates + aurUpdates + flatpakUpdates
    property var updateNames: []

    property string kernelVer: "--"
    property string bootTime: "--"
    property string nvmeState: "HEALTHY"
    property string nvmeDetail: "--"
    property int kernelErrCount: 0

    property int failedCount: 0
    property var failedUnits: []

    property string pendingMode: ""   // "apps" | "kernel" | ""
    property bool updating: false
    property string updateStatus: ""
    property string updateColor: "#A3A8AD"

    readonly property string scriptsDir: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin/scripts"

    function refreshFast() {
        exec.run("sh -c 'uname -r; systemd-analyze 2>/dev/null | head -n1; echo \"===KERR===\"; journalctl -p 3 -b -t kernel --no-pager -q 2>/dev/null | wc -l'")
        exec.run("python3 \"" + root.scriptsDir + "/kassadin-nvme-smart.py\"")
        exec.run("sh -c 'systemctl --failed --no-legend --plain | cut -d\" \" -f1; systemctl --user --failed --no-legend --plain | cut -d\" \" -f1 | grep -v \"^app-\" || true'")
    }

    function refreshUpdates() {
        if (checkingUpdates) return
        checkingUpdates = true
        exec.run("sh -c 'REPO=$(checkupdates 2>/dev/null | cut -d\" \" -f1 || true); AUR=$(yay -Qua 2>/dev/null | cut -d\" \" -f1 || true); FP=$(flatpak remote-ls --updates --columns=name 2>/dev/null || true); echo \"===REPO===\"; printf \"%s\\n\" \"$REPO\"; echo \"===AUR===\"; printf \"%s\\n\" \"$AUR\"; echo \"===FP===\"; printf \"%s\\n\" \"$FP\"'")
    }

    function startUpdate(mode, pw) {
        if (updating || !pw) return
        updating = true
        pendingMode = ""
        updateStatus = (mode === "kernel") ? "BUILDING KERNEL / AUR…" : "UPDATING APPS…"
        updateColor = "#FF9E2C"
        var b64 = Qt.btoa(pw)
        var m = (mode === "kernel") ? "kernel" : "apps"
        var cmd = "bash -c 'printf \"%s\" \"" + b64 + "\" | \"" + root.scriptsDir + "/kassadin-update.sh\" " + m + "'"
        exec.run(cmd)
    }

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            var out = (data["stdout"] || "").trim()
            if (sourceName.indexOf("uname -r") !== -1) {
                var parts = out.split("===KERR===")
                var head = (parts[0] || "").trim().split("\n")
                if (head.length >= 1 && head[0].trim().length > 0)
                    root.kernelVer = head[0].trim()
                if (head.length >= 2) {
                    var m = head[1].trim().match(/=\s*([^\s]+)\s*$/)
                    if (m) root.bootTime = m[1]
                }
                if (parts.length > 1) root.kernelErrCount = parseInt(parts[1].trim()) || 0
            } else if (sourceName.indexOf("kassadin-nvme-smart.py") !== -1) {
                var sp = out.split("|")
                root.nvmeState = sp[0] || "UNKNOWN"
                root.nvmeDetail = sp.length > 1 ? sp[1] : ""
            } else if (sourceName.indexOf("systemctl --failed") !== -1) {
                var flines = out.length > 0 ? out.split("\n").filter(function(l) { return l.trim().length > 0 }) : []
                root.failedUnits = flines
                root.failedCount = flines.length
            } else if (sourceName.indexOf("===REPO===") !== -1) {
                root.checkingUpdates = false
                var all = (data["stdout"] || "").split("\n")
                var sec = ""
                var rList = [], aList = [], fList = []
                for (var i = 0; i < all.length; i++) {
                    var ln = all[i].trim()
                    if (ln === "===REPO===") { sec = "repo"; continue }
                    if (ln === "===AUR===") { sec = "aur"; continue }
                    if (ln === "===FP===") { sec = "fp"; continue }
                    if (ln.length === 0) continue
                    if (sec === "repo") rList.push(ln)
                    else if (sec === "aur") aList.push(ln)
                    else if (sec === "fp") fList.push(ln)
                }
                root.repoUpdates = rList.length
                root.aurUpdates = aList.length
                root.flatpakUpdates = fList.length
                root.updateNames = rList.concat(aList).concat(fList)
            } else if (sourceName.indexOf("kassadin-update.sh") !== -1) {
                root.updating = false
                if (out.indexOf("__LOCKED__") !== -1) {
                    root.updateStatus = "SUDO LOCKED (WAIT)"
                    root.updateColor = "#D14343"
                } else if (out.indexOf("__AUTH_FAIL__") !== -1) {
                    root.updateStatus = "PASSWORD INCORRECT"
                    root.updateColor = "#D14343"
                } else if (out.indexOf("__UPD_OK__") !== -1) {
                    root.updateStatus = "UPDATE COMPLETE"
                    root.updateColor = "#60B280"
                    root.refreshUpdates()
                    root.refreshFast()
                } else {
                    root.updateStatus = "UPDATE FAILED"
                    root.updateColor = "#D14343"
                    root.refreshUpdates()
                }
            }
            disconnectSource(sourceName)
        }
        function run(cmd) { connectSource(cmd) }
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.refreshFast()
    }

    Timer {
        interval: 1800000
        running: true
        repeat: true
        onTriggered: root.refreshUpdates()
    }

    Component.onCompleted: {
        refreshFast()
        refreshUpdates()
    }

    Rectangle {
        id: card
        anchors.right: parent.right
        anchors.top: parent.top
        width: root.collapsed ? tagBtn.height : parent.width
        height: root.collapsed ? tagBtn.width : (mainCol.implicitHeight + 36)
        color: "#DB191B1D"
        border.color: root.collapsed ? (tagMa.containsMouse ? "#FF6200" : "#D6D8D2") : "#2F3236"
        border.width: 1
        radius: 0
        clip: true

        Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Behavior on height { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 10
            opacity: root.collapsed ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // Header matching SYS // TELEMETRY
            RowLayout {
                Layout.fillWidth: true
                Item {
                    implicitWidth: tagBtn.width
                    implicitHeight: tagBtn.height
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: (root.nvmeState !== "HEALTHY" || root.failedCount > 0 || root.kernelErrCount > 0)
                          ? "ATTENTION"
                          : (root.totalUpdates > 0 ? "UPDATES READY" : "NOMINAL")
                    color: (root.nvmeState === "WARN" || root.failedCount > 0) ? "#D14343"
                           : ((root.totalUpdates > 0 || root.kernelErrCount > 0) ? "#FF6200" : "#60B280")
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    font.bold: true
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#2F3236" }

            // Kernel / Boot / SMART
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "BOOT TIME"; color: "#7C8288"; font.family: "IBM Plex Mono"; font.pixelSize: 10 }
                    Item { Layout.fillWidth: true }
                    Text { text: root.bootTime; color: "#D6D8D2"; font.family: "IBM Plex Mono"; font.pixelSize: 10 }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "NVME SMART"; color: "#7C8288"; font.family: "IBM Plex Mono"; font.pixelSize: 10 }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.nvmeDetail.length > 0 ? (root.nvmeState + " · " + root.nvmeDetail) : root.nvmeState
                        color: root.nvmeState === "HEALTHY" ? "#60B280" : (root.nvmeState === "LOW" ? "#FF9E2C" : "#D14343")
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        font.bold: true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "KERNEL ERRS"; color: "#7C8288"; font.family: "IBM Plex Mono"; font.pixelSize: 10 }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.kernelErrCount === 0 ? "NONE" : (root.kernelErrCount + " (VIEW)")
                        color: root.kernelErrCount > 0 ? "#FF9E2C" : "#60B280"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        MouseArea {
                            anchors.fill: parent
                            enabled: root.kernelErrCount > 0
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: exec.run("sh -c 'CMD=\"journalctl -p 3 -b -t kernel --no-pager; echo; read -p \\\"Press Enter...\\\"\"; if command -v konsole >/dev/null 2>&1; then konsole -e bash -c \"$CMD\"; elif command -v kitty >/dev/null 2>&1; then kitty bash -c \"$CMD\"; elif command -v alacritty >/dev/null 2>&1; then alacritty -e bash -c \"$CMD\"; elif command -v foot >/dev/null 2>&1; then foot bash -c \"$CMD\"; elif command -v wezterm >/dev/null 2>&1; then wezterm start -- bash -c \"$CMD\"; elif flatpak info org.kde.konsole >/dev/null 2>&1; then flatpak run org.kde.konsole -e bash -c \"$CMD\"; fi'")
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#2F3236" }

            // Updates
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "UPDATES"
                        color: "#7C8288"
                        font.family: "Chakra Petch"
                        font.bold: true
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.checkingUpdates ? "SCANNING…"
                              : (root.totalUpdates === 0 ? "UP TO DATE"
                                 : ("PAC " + root.repoUpdates + " · AUR " + root.aurUpdates + " · FP " + root.flatpakUpdates))
                        color: root.totalUpdates > 0 ? "#FF6200" : "#60B280"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                    }
                }

                Text {
                    visible: root.updateStatus.length > 0
                    Layout.fillWidth: true
                    text: root.updateStatus
                    color: root.updateColor
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    font.bold: true
                }

                // Inline Password Prompt
                RowLayout {
                    visible: root.pendingMode.length > 0
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        height: 26
                        color: "#121314"
                        border.width: 1
                        border.color: "#FF6200"

                        TextInput {
                            id: pwField
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            color: "transparent"
                            cursorVisible: false
                            selectionColor: "transparent"
                            selectedTextColor: "transparent"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                            clip: true
                            onAccepted: {
                                var pw = text
                                text = ""
                                root.startUpdate(root.pendingMode, pw)
                            }
                            Keys.onEscapePressed: {
                                text = ""
                                root.pendingMode = ""
                            }
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                visible: pwField.text.length > 0 || pwField.activeFocus
                                Repeater {
                                    model: Math.min(28, pwField.text.length)
                                    delegate: Rectangle { width: 4; height: 11; color: "#D6D8D2" }
                                }
                                Rectangle {
                                    visible: pwField.activeFocus
                                    width: 2; height: 11; color: "#FF6200"
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Sudo password…"
                                color: "#7C8288"
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 10
                                visible: !pwField.text && !pwField.activeFocus
                            }
                        }
                    }

                    Rectangle {
                        width: 44; height: 26
                        color: "#121314"
                        border.width: 1; border.color: "#FF6200"
                        Text {
                            anchors.centerIn: parent
                            text: "GO"
                            color: "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.bold: true
                            font.pixelSize: 10
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                var pw = pwField.text
                                pwField.text = ""
                                root.startUpdate(root.pendingMode, pw)
                            }
                        }
                    }

                    Rectangle {
                        width: 26; height: 26
                        color: "#121314"
                        border.width: 1; border.color: "#2F3236"
                        Text {
                            anchors.centerIn: parent
                            text: "✕"
                            color: "#7C8288"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                pwField.text = ""
                                root.pendingMode = ""
                            }
                        }
                    }
                }

                // 3 uniform buttons: APPS | KERNEL | RESCAN
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        height: 26
                        color: appsMouse.containsMouse ? "#202326" : "#121314"
                        border.width: 1
                        border.color: appsMouse.containsMouse ? "#FF6200" : "#2F3236"
                        opacity: root.updating ? 0.45 : 1.0
                        Text {
                            anchors.centerIn: parent
                            text: "APPS"
                            color: "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.bold: true
                            font.pixelSize: 10
                            font.letterSpacing: 1.0
                        }
                        MouseArea {
                            id: appsMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !root.updating
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.updateStatus = ""
                                root.pendingMode = "apps"
                                pwField.forceActiveFocus()
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        height: 26
                        color: updMouse.containsMouse ? "#202326" : "#121314"
                        border.width: 1
                        border.color: updMouse.containsMouse ? "#FF6200" : "#2F3236"
                        opacity: root.updating ? 0.45 : 1.0
                        Text {
                            anchors.centerIn: parent
                            text: "KERNEL"
                            color: "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.bold: true
                            font.pixelSize: 10
                            font.letterSpacing: 1.0
                        }
                        MouseArea {
                            id: updMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !root.updating
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.updateStatus = ""
                                root.pendingMode = "kernel"
                                pwField.forceActiveFocus()
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        height: 26
                        color: refMouse.containsMouse ? "#202326" : "#121314"
                        border.width: 1
                        border.color: refMouse.containsMouse ? "#FF6200" : "#2F3236"
                        Text {
                            anchors.centerIn: parent
                            text: root.checkingUpdates ? "…" : "RESCAN"
                            color: "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.bold: true
                            font.pixelSize: 10
                            font.letterSpacing: 1.0
                        }
                        MouseArea {
                            id: refMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.refreshUpdates()
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: "#2F3236" }

            // Systemd
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "SYSTEMD"
                        color: "#7C8288"
                        font.family: "Chakra Petch"
                        font.bold: true
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.failedCount === 0 ? "NOMINAL" : (root.failedCount + " FAILED")
                        color: root.failedCount === 0 ? "#60B280" : "#D14343"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        font.bold: root.failedCount > 0
                    }
                    Rectangle {
                        visible: root.failedCount > 0
                        width: 48; height: 20
                        color: rstMa.containsMouse ? "#202326" : "#121314"
                        border.width: 1; border.color: "#2F3236"
                        Text {
                            anchors.centerIn: parent
                            text: "CLEAR"
                            color: "#D6D8D2"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                        }
                        MouseArea {
                            id: rstMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: exec.run("sh -c 'systemctl --user reset-failed; systemctl --failed --no-legend --plain | cut -d\" \" -f1; systemctl --user --failed --no-legend --plain | cut -d\" \" -f1 | grep -v \"^app-\" || true'")
                        }
                    }
                }
                Text {
                    visible: root.failedUnits.length > 0
                    Layout.fillWidth: true
                    text: root.failedUnits.join("\n")
                    color: "#D14343"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    wrapMode: Text.Wrap
                }
            }
        }

        Rectangle {
            id: tagBtn
            x: root.collapsed ? (card.width - width) / 2 : 18
            y: root.collapsed ? (card.height - height) / 2 : 18
            width: tagTxt.implicitWidth + 14
            height: 20
            color: tagMa.containsMouse ? "#FF6200" : "#D6D8D2"
            rotation: root.collapsed ? 90 : 0

            Behavior on x { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            Behavior on rotation { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

            Text {
                id: tagTxt
                anchors.centerIn: parent
                text: "SYS // HEALTH"
                font.family: "Chakra Petch"
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 1.4
                color: "#121314"
            }

            MouseArea {
                id: tagMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.collapsed = !root.collapsed
            }
        }
    }
}
