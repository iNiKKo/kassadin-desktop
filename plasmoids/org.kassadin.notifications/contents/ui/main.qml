import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    property bool historyOpen: false

    Connections {
        target: Plasmoid.configuration
        function onDiagOpenChanged() { root.historyOpen = Boolean(Plasmoid.configuration.diagOpen) }
    }
    property bool dndActive: false

    NotificationManager.Settings {
        id: notifSettings
        onNotificationsInhibitedUntilChanged: root.updateDnd()
    }

    function updateDnd() {
        var until = notifSettings.notificationsInhibitedUntil
        root.dndActive = (until && !isNaN(until.getTime()) && until.getTime() > Date.now())
    }

    function toggleDnd() {
        if (root.dndActive) {
            notifSettings.notificationsInhibitedUntil = undefined
        } else {
            notifSettings.notificationsInhibitedUntil = new Date(Date.now() + 24 * 60 * 60 * 1000)
        }
        notifSettings.save()
        updateDnd()
    }

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(src) { disconnectSource(src) }
        function run(cmd) { connectSource(cmd) }
    }

    function activateNotification(modelObj, idx, itemModel) {
        if (itemModel.hasDefaultAction) {
            modelObj.invokeDefaultAction(idx)
        } else if (itemModel.actionNames && itemModel.actionNames.length > 0) {
            modelObj.invokeAction(idx, itemModel.actionNames[0])
        } else if (itemModel.desktopEntry) {
            var safe = String(itemModel.desktopEntry).replace(/"/g, "")
            exec.run("setsid -f gtk-launch \"" + safe + "\" >/dev/null 2>&1 </dev/null")
        }
    }

    function fmtBytes(n) {
        n = Number(n || 0)
        if (!isFinite(n) || n <= 0) return "0 B"
        var units = ["B", "KB", "MB", "GB", "TB"]
        var i = 0
        while (n >= 1024 && i < units.length - 1) { n /= 1024; i++ }
        var v = (i === 0) ? Math.round(n) : (n >= 100 ? n.toFixed(0) : n.toFixed(1))
        return v + " " + units[i]
    }

    function fmtDuration(seconds) {
        seconds = Math.max(0, Math.round(Number(seconds) || 0))
        var h = Math.floor(seconds / 3600)
        var m = Math.floor((seconds % 3600) / 60)
        var s = seconds % 60
        if (h > 0) return h + "H " + (m < 10 ? "0" : "") + m + "M"
        if (m > 0) return m + "M " + (s < 10 ? "0" : "") + s + "S"
        return s + "S"
    }

    // Jobs (KIO/Dolphin copies, moves, deletes...) expose the full Job object via jobDetails.
    function jobDetailText(job, model) {
        if (!job) return ""
        var stopped = job.state === NotificationManager.Notifications.JobStateStopped
        var parts = []
        var pct = Number(model.percentage)
        if (!isNaN(pct) && pct >= 0) parts.push(pct + "%")
        var remaining = -1
        if (!stopped && job.speed > 0 && job.totalBytes > job.processedBytes)
            remaining = (job.totalBytes - job.processedBytes) / job.speed
        if (remaining >= 0) parts.push(fmtDuration(remaining) + " LEFT")
        else if (!stopped && job.elapsedTime > 0) parts.push(fmtDuration(job.elapsedTime / 1000) + " ELAPSED")
        if (job.totalBytes > 0) parts.push(fmtBytes(job.processedBytes) + " / " + fmtBytes(job.totalBytes))
        else if (job.processedBytes > 0) parts.push(fmtBytes(job.processedBytes))
        if (job.speed > 0) parts.push(fmtBytes(job.speed) + "/S")
        if (job.totalItems > 0) parts.push(job.processedItems + "/" + job.totalItems + " ITEMS")
        else if (job.totalFiles > 0) parts.push(job.processedFiles + "/" + job.totalFiles + " FILES")
        if (job.state === NotificationManager.Notifications.JobStateSuspended) parts.push("PAUSED")
        if (stopped && job.error) parts.push("FAILED")
        return parts.join("  ·  ")
    }

    // Active popup notifications (unexpired, non-dismissed)
    NotificationManager.Notifications {
        id: popupModel
        limit: 4
        showExpired: false
        showDismissed: false
        showNotifications: true
        showJobs: true
        sortMode: NotificationManager.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        urgencies: NotificationManager.Notifications.LowUrgency
                 | NotificationManager.Notifications.NormalUrgency
                 | NotificationManager.Notifications.CriticalUrgency
    }

    // History list (includes expired)
    NotificationManager.Notifications {
        id: historyModel
        limit: 25
        showExpired: true
        showDismissed: false
        showNotifications: true
        showJobs: true
        sortMode: NotificationManager.Notifications.SortByDate
        sortOrder: Qt.DescendingOrder
        urgencies: NotificationManager.Notifications.LowUrgency
                 | NotificationManager.Notifications.NormalUrgency
                 | NotificationManager.Notifications.CriticalUrgency
    }

    Component.onCompleted: updateDnd()

    fullRepresentation: Item { implicitWidth: 1; implicitHeight: 1 }

    compactRepresentation: Item {
        id: pill
        implicitWidth: 44
        implicitHeight: 30
        Layout.minimumWidth: 44
        Layout.preferredWidth: 44
        Layout.maximumWidth: 44
        Layout.minimumHeight: 28
        Layout.preferredHeight: 30
        Layout.maximumHeight: 30
        Layout.alignment: Qt.AlignVCenter

        Rectangle {
            anchors.fill: parent
            color: mouseArea.containsMouse || root.historyOpen ? "#191B1D" : "transparent"
        }

        Kirigami.Icon {
            anchors.centerIn: parent
            width: 16
            height: 16
            source: root.dndActive ? "notifications-disabled" : "notifications"
            color: root.dndActive ? "#FF9E2C" : (root.historyOpen ? "#FF6200" : "#D6D8D2")
        }

        Rectangle {
            visible: historyModel.count > 0 && !root.dndActive
            width: 5; height: 5
            anchors.top: parent.top
            anchors.topMargin: 6
            anchors.right: parent.right
            anchors.rightMargin: 11
            color: "#FF6200"
        }

        Rectangle {
            visible: root.historyOpen || mouseArea.containsMouse
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 14
            height: 2
            color: "#FF6200"
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                    root.toggleDnd()
                } else {
                    root.historyOpen = !root.historyOpen
                }
            }
        }
    }

    // Floating KASSADIN Notification Popups (anchored under bell icon)
    PlasmaCore.Dialog {
        id: popupWindow
        visible: popupModel.count > 0 && !root.dndActive && !root.historyOpen
        visualParent: root
        location: Plasmoid.location
        type: PlasmaCore.Dialog.Notification
        backgroundHints: PlasmaCore.Dialog.NoBackground

        mainItem: Item {
            implicitWidth: 340
            implicitHeight: Math.max(1, popupCol.implicitHeight)
            width: 340
            height: Math.max(1, popupCol.implicitHeight)
            clip: true

            Column {
                id: popupCol
                width: 340
                spacing: 6

                Repeater {
                model: popupModel
                delegate: Rectangle {
                    id: toast
                    required property int index
                    required property var model
                    readonly property var job: model.jobDetails || null
                    readonly property bool isJob: model.type === NotificationManager.Notifications.JobType
                    readonly property int pct: Math.max(0, Math.min(100, Number(model.percentage) || 0))
                    readonly property bool showProgress: isJob && !isNaN(Number(model.percentage)) && Number(model.percentage) >= 0
                    readonly property string jobDetail: isJob ? root.jobDetailText(job, model) : ""
                    width: 340
                    height: toastCol.implicitHeight + 18
                    color: "#121314"
                    border.width: 1
                    border.color: (model.urgency === NotificationManager.Notifications.CriticalUrgency) ? "#D14343" : "#2F3236"
                    radius: 0
                    transformOrigin: Item.TopRight
                    x: 360
                    opacity: 0
                    scale: 1

                    Component.onCompleted: enterAnim.start()

                    ParallelAnimation {
                        id: enterAnim
                        NumberAnimation { target: toast; property: "x"; from: 360; to: 0; duration: 240; easing.type: Easing.OutCubic }
                        NumberAnimation { target: toast; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }
                    }

                    ParallelAnimation {
                        id: suckInAnim
                        NumberAnimation { target: toast; property: "scale"; to: 0.08; duration: 280; easing.type: Easing.InCubic }
                        NumberAnimation { target: toast; property: "x"; to: toast.width - 28; duration: 280; easing.type: Easing.InCubic }
                        NumberAnimation { target: toast; property: "y"; to: -toast.y - 24; duration: 280; easing.type: Easing.InCubic }
                        NumberAnimation { target: toast; property: "opacity"; to: 0; duration: 260; easing.type: Easing.InQuad }
                        onFinished: popupModel.expire(popupModel.index(toast.index, 0))
                    }

                    Rectangle {
                        width: 3
                        height: parent.height
                        anchors.left: parent.left
                        color: (model.urgency === NotificationManager.Notifications.CriticalUrgency) ? "#D14343" : "#FF6200"
                    }

                    Timer {
                        readonly property bool persistent: toast.isJob && toast.job !== null
                            && (toast.job.state !== NotificationManager.Notifications.JobStateStopped || toast.job.error !== 0)
                        interval: ((toast.model.timeout && toast.model.timeout > 0) ? toast.model.timeout : 4500) + (toast.index * 350)
                        running: !persistent
                        repeat: false
                        onTriggered: suckInAnim.start()
                    }

                    ColumnLayout {
                        id: toastCol
                        z: 1
                        anchors.fill: parent
                        anchors.leftMargin: 13
                        anchors.rightMargin: 10
                        anchors.topMargin: 9
                        anchors.bottomMargin: 9
                        spacing: 3

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: (toast.model.applicationName || "SYSTEM").toUpperCase()
                                color: "#FF6200"
                                font.family: "Chakra Petch"
                                font.bold: true
                                font.pixelSize: 10
                                font.letterSpacing: 1.0
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Rectangle {
                                width: 18; height: 18
                                z: 5
                                color: closeMouse.containsMouse ? "#FF6200" : "#25282C"
                                Text {
                                    anchors.centerIn: parent
                                    text: "✕"
                                    color: closeMouse.containsMouse ? "#121314" : "#D6D8D2"
                                    font.family: "IBM Plex Mono"
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                                MouseArea {
                                    id: closeMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: popupModel.close(popupModel.index(toast.index, 0))
                                }
                            }
                        }

                        Text {
                            visible: (toast.model.summary || "").length > 0
                            Layout.fillWidth: true
                            text: toast.model.summary || ""
                            color: "#D6D8D2"
                            font.family: "IBM Plex Sans"
                            font.bold: true
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: (toast.model.body || "").length > 0
                            Layout.fillWidth: true
                            text: (toast.model.body || "").replace(/<[^>]*>/g, "")
                            color: "#A3A8AD"
                            font.family: "IBM Plex Sans"
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }

                        Text {
                            visible: toast.jobDetail.length > 0
                            Layout.fillWidth: true
                            Layout.topMargin: 1
                            text: toast.jobDetail
                            color: "#7A7E78"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: toast.showProgress
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                            Layout.preferredHeight: 3
                            color: "#25282C"
                            Rectangle {
                                width: parent.width * toast.pct / 100
                                height: parent.height
                                color: "#FF6200"
                            }
                        }
                    }

                    MouseArea {
                        id: toastClickMa
                        anchors.fill: parent
                        z: 0
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            var idx = popupModel.index(toast.index, 0)
                            root.activateNotification(popupModel, idx, toast.model)
                            popupModel.expire(idx)
                        }
                    }
                }
            }
            }
        }
    }

    // Notification History Drawer
    PlasmaCore.Dialog {
        id: historyDialog
        visible: root.historyOpen
        visualParent: root
        location: Plasmoid.location
        flags: Qt.Popup
        hideOnWindowDeactivate: true
        backgroundHints: PlasmaCore.Dialog.NoBackground
        onVisibleChanged: {
            if (visible) requestActivate()
            else root.historyOpen = false
        }
        onActiveChanged: if (!active && visible) root.historyOpen = false

        mainItem: Rectangle {
            width: 350
            height: Math.min(440, Math.max(130, histCol.implicitHeight + 28))
            color: "#121314"
            border.width: 1
            border.color: "#2F3236"
            radius: 0

            Rectangle {
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: 2; color: "#FF6200"
            }

            ColumnLayout {
                id: histCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Rectangle { width: 3; height: 14; color: "#FF6200" }
                    Text {
                        text: "NOTIFY // LOG"
                        color: "#D6D8D2"
                        font.family: "Chakra Petch"
                        font.bold: true
                        font.pixelSize: 13
                        font.letterSpacing: 1.4
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        width: 48; height: 24
                        color: (root.dndActive || dndMouse.containsMouse) ? "#FF6200" : "#25282C"
                        Text {
                            anchors.centerIn: parent
                            text: "DND"
                            color: (root.dndActive || dndMouse.containsMouse) ? "#121314" : "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.bold: true
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: dndMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleDnd()
                        }
                    }
                    Rectangle {
                        width: 56; height: 24
                        color: clrMouse.containsMouse ? "#FF6200" : "#25282C"
                        Text {
                            anchors.centerIn: parent
                            text: "CLEAR"
                            color: clrMouse.containsMouse ? "#121314" : "#D6D8D2"
                            font.family: "Chakra Petch"
                            font.bold: true
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: clrMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                for (var i = historyModel.count - 1; i >= 0; i--) {
                                    historyModel.close(historyModel.index(i, 0))
                                }
                            }
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#2F3236" }

                Text {
                    visible: historyModel.count === 0
                    text: "NO ACTIVE NOTIFICATIONS"
                    color: "#7C8288"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 12
                    Layout.bottomMargin: 12
                }

                Flickable {
                    visible: historyModel.count > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(340, histList.implicitHeight)
                    contentHeight: histList.implicitHeight
                    clip: true

                    Column {
                        id: histList
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: historyModel
                            delegate: Rectangle {
                                id: hItem
                                required property int index
                                required property var model
                                readonly property var job: model.jobDetails || null
                                readonly property bool isJob: model.type === NotificationManager.Notifications.JobType
                                readonly property int pct: Math.max(0, Math.min(100, Number(model.percentage) || 0))
                                readonly property bool showProgress: isJob && !isNaN(Number(model.percentage)) && Number(model.percentage) >= 0
                                readonly property string jobDetail: isJob ? root.jobDetailText(job, model) : ""
                                width: histList.width
                                height: hInner.implicitHeight + 14
                                color: hItemMa.containsMouse ? "#202326" : "#191B1D"
                                border.width: 1
                                border.color: hItemMa.containsMouse ? "#FF6200" : "#2F3236"

                                MouseArea {
                                    id: hItemMa
                                    anchors.fill: parent
                                    z: 0
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var idx = historyModel.index(hItem.index, 0)
                                        root.activateNotification(historyModel, idx, hItem.model)
                                        root.historyOpen = false
                                    }
                                }

                                ColumnLayout {
                                    id: hInner
                                    z: 1
                                    anchors.fill: parent
                                    anchors.margins: 7
                                    spacing: 2
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            text: (hItem.model.applicationName || "SYS").toUpperCase()
                                            color: "#FF6200"
                                            font.family: "Chakra Petch"
                                            font.bold: true
                                            font.pixelSize: 10
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                        }
                                        Rectangle {
                                            width: 18; height: 18
                                            z: 5
                                            color: hCloseMa.containsMouse ? "#FF6200" : "#25282C"
                                            Text {
                                                anchors.centerIn: parent
                                                text: "✕"
                                                color: hCloseMa.containsMouse ? "#121314" : "#D6D8D2"
                                                font.family: "IBM Plex Mono"
                                                font.pixelSize: 10
                                                font.bold: true
                                            }
                                            MouseArea {
                                                id: hCloseMa
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: historyModel.close(historyModel.index(hItem.index, 0))
                                            }
                                        }
                                    }
                                    Text {
                                        visible: (hItem.model.summary || "").length > 0
                                        Layout.fillWidth: true
                                        text: hItem.model.summary || ""
                                        color: "#D6D8D2"
                                        font.family: "IBM Plex Sans"
                                        font.bold: true
                                        font.pixelSize: 11
                                        wrapMode: Text.Wrap
                                    }
                                    Text {
                                        visible: (hItem.model.body || "").length > 0
                                        Layout.fillWidth: true
                                        text: (hItem.model.body || "").replace(/<[^>]*>/g, "")
                                        color: "#A3A8AD"
                                        font.family: "IBM Plex Sans"
                                        font.pixelSize: 10
                                        wrapMode: Text.Wrap
                                    }
                                    Text {
                                        visible: hItem.jobDetail.length > 0
                                        Layout.fillWidth: true
                                        Layout.topMargin: 1
                                        text: hItem.jobDetail
                                        color: "#7A7E78"
                                        font.family: "IBM Plex Mono"
                                        font.pixelSize: 9
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                    Rectangle {
                                        visible: hItem.showProgress
                                        Layout.fillWidth: true
                                        Layout.topMargin: 2
                                        Layout.preferredHeight: 3
                                        color: "#25282C"
                                        Rectangle {
                                            width: parent.width * hItem.pct / 100
                                            height: parent.height
                                            color: "#FF6200"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
