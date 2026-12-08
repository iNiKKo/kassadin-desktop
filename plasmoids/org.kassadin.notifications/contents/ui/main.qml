import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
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

    // Floating KASSADIN Notification Popups (top-right)
    PlasmaCore.Dialog {
        id: popupWindow
        visible: popupModel.count > 0 && popupCol.implicitHeight > 0 && !root.dndActive && !root.historyOpen
        location: PlasmaCore.Types.Floating
        type: PlasmaCore.Dialog.Notification
        flags: Qt.WindowDoesNotAcceptFocus | Qt.ToolTip
        backgroundHints: PlasmaCore.Dialog.NoBackground
        x: (Screen.width || 2560) - width - 18
        y: 50

        mainItem: Item {
            implicitWidth: 340
            implicitHeight: Math.max(1, popupCol.implicitHeight)
            width: 340
            height: Math.max(1, popupCol.implicitHeight)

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
                    width: 340
                    height: toastCol.implicitHeight + 18
                    color: "#121314"
                    border.width: 1
                    border.color: (model.urgency === NotificationManager.Notifications.CriticalUrgency) ? "#D14343" : "#2F3236"
                    radius: 0

                    Rectangle {
                        width: 3
                        height: parent.height
                        anchors.left: parent.left
                        color: (model.urgency === NotificationManager.Notifications.CriticalUrgency) ? "#D14343" : "#FF6200"
                    }

                    Timer {
                        interval: (toast.model.timeout && toast.model.timeout > 0) ? toast.model.timeout : 5000
                        running: true
                        repeat: false
                        onTriggered: popupModel.expire(popupModel.index(toast.index, 0))
                    }

                    ColumnLayout {
                        id: toastCol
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
                            Text {
                                text: "✕"
                                color: closeMouse.containsMouse ? "#D6D8D2" : "#7C8288"
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 11
                                MouseArea {
                                    id: closeMouse
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    hoverEnabled: true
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
                    }

                    MouseArea {
                        anchors.fill: parent
                        z: -1
                        onClicked: {
                            var idx = popupModel.index(toast.index, 0)
                            if (toast.model.hasDefaultAction) {
                                popupModel.invokeDefaultAction(idx)
                            }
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
                        width: 44; height: 22
                        color: root.dndActive ? "#FF9E2C" : "#191B1D"
                        border.width: 1; border.color: root.dndActive ? "#FF9E2C" : "#2F3236"
                        Text {
                            anchors.centerIn: parent
                            text: "DND"
                            color: root.dndActive ? "#121314" : "#A3A8AD"
                            font.family: "IBM Plex Mono"
                            font.bold: true
                            font.pixelSize: 10
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.toggleDnd()
                        }
                    }
                    Rectangle {
                        width: 54; height: 22
                        color: clrMouse.containsMouse ? "#202326" : "#191B1D"
                        border.width: 1; border.color: "#2F3236"
                        Text {
                            anchors.centerIn: parent
                            text: "CLEAR"
                            color: "#D6D8D2"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: clrMouse
                            anchors.fill: parent
                            hoverEnabled: true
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
                                width: histList.width
                                height: hInner.implicitHeight + 14
                                color: "#191B1D"
                                border.width: 1
                                border.color: "#2F3236"

                                ColumnLayout {
                                    id: hInner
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
                                        Text {
                                            text: "✕"
                                            color: "#7C8288"
                                            font.family: "IBM Plex Mono"
                                            font.pixelSize: 10
                                            MouseArea {
                                                anchors.fill: parent
                                                anchors.margins: -5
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
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
