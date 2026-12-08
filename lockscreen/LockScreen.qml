import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property bool debug: false
    property string notification: ""
    property bool viewVisible: false
    signal clearPassword()
    signal notificationRepeated()

    implicitWidth: 2560
    implicitHeight: 1440

    property string timeStr: Qt.formatDateTime(new Date(), "hh:mm:ss")
    property string dateStr: Qt.formatDateTime(new Date(), "yyyy.MM.dd // ddd").toUpperCase()

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            var now = new Date()
            root.timeStr = Qt.formatDateTime(now, "hh:mm:ss")
            root.dateStr = Qt.formatDateTime(now, "yyyy.MM.dd // ddd").toUpperCase()
        }
    }

    onClearPassword: {
        passInput.text = ""
        passInput.forceActiveFocus()
    }

    Connections {
        target: authenticator
        function onFailed() {
            statusLbl.text = "AUTH // ACCESS DENIED"
            passInput.text = ""
            passInput.forceActiveFocus()
            authenticator.startAuthenticating()
        }
        function onSucceeded() {
            statusLbl.text = "AUTH // GRANTED"
            authenticator.stopAuthenticating()
            Qt.quit()
        }
    }

    function submitAuth() {
        if (passInput.text.length === 0) return
        statusLbl.text = "VERIFYING..."
        authenticator.respond(passInput.text)
    }

    Timer {
        id: authInitTimer
        interval: 200
        running: true
        repeat: false
        onTriggered: authenticator.startAuthenticating()
    }

    Component.onCompleted: {
        passInput.forceActiveFocus()
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // LEFT HALF: CHARCOAL TELEMETRY + SEAM WORDMARK
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            color: "#121314"
            clip: true

            // Vertical rotated status rail
            Text {
                anchors.horizontalCenter: parent.left
                anchors.horizontalCenterOffset: 44
                anchors.verticalCenter: parent.verticalCenter
                rotation: -90
                transformOrigin: Item.Center
                text: "SESSION: LOCKED   //   ARCH LINUX   //   WAYLAND   //   " + root.dateStr
                font.family: "Chakra Petch"
                font.pixelSize: 16
                font.weight: Font.DemiBold
                font.letterSpacing: 3
                color: "#7A7E78"
            }

            // Center reticle + live clock
            Column {
                anchors.centerIn: parent
                spacing: 18
                Item {
                    width: 48; height: 48
                    anchors.horizontalCenter: parent.horizontalCenter
                    Rectangle { anchors.centerIn: parent; width: 48; height: 1.5; color: "#D6D8D2"; opacity: 0.45 }
                    Rectangle { anchors.centerIn: parent; width: 1.5; height: 48; color: "#D6D8D2"; opacity: 0.45 }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.timeStr
                    font.family: "Chakra Petch"
                    font.pixelSize: 52
                    font.weight: Font.Bold
                    font.letterSpacing: 3
                    color: "#D6D8D2"
                }
            }

            // Giant vertical seam wordmark (half tucked behind orange panel)
            Text {
                anchors.horizontalCenter: parent.right
                anchors.horizontalCenterOffset: 8
                anchors.verticalCenter: parent.verticalCenter
                rotation: -90
                text: "KASSADIN"
                font.family: "Chakra Petch"
                font.pixelSize: 148
                font.weight: Font.Bold
                font.letterSpacing: 12
                color: "#D6D8D2"
            }
        }

        // RIGHT HALF: INDUSTRIAL SAFETY ORANGE AUTH PANEL
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            color: "#D45800"

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(540, parent.width * 0.72)
                spacing: 26

                // USER
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Rectangle {
                        color: "#141414"
                        implicitWidth: uTag.implicitWidth + 24
                        implicitHeight: 30
                        Text {
                            id: uTag
                            anchors.centerIn: parent
                            text: "USER"
                            font.family: "Chakra Petch"
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.letterSpacing: 2
                            color: "#D6D8D2"
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 58
                        color: "#38000000"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 18
                            text: (typeof kscreenlocker_userName !== "undefined" ? kscreenlocker_userName : "NICK").toUpperCase()
                            font.family: "Chakra Petch"
                            font.pixelSize: 20
                            font.letterSpacing: 2
                            color: "#E8ECE4"
                        }
                    }
                }

                // PASSWORD
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Rectangle {
                        color: "#141414"
                        implicitWidth: pTag.implicitWidth + 24
                        implicitHeight: 30
                        Text {
                            id: pTag
                            anchors.centerIn: parent
                            text: "PASSWORD"
                            font.family: "Chakra Petch"
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.letterSpacing: 2
                            color: "#D6D8D2"
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 58
                        color: "#38000000"
                        border.color: passInput.activeFocus ? "#141414" : "transparent"
                        border.width: 2
                        TextInput {
                            id: passInput
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: TextInput.Password
                            font.family: "Chakra Petch"
                            font.pixelSize: 22
                            color: "transparent"
                            cursorVisible: false
                            selectionColor: "transparent"
                            selectedTextColor: "transparent"
                            focus: true
                            Keys.onReturnPressed: root.submitAuth()
                            Keys.onEnterPressed: root.submitAuth()
                        }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 18
                            spacing: 5
                            Repeater {
                                model: Math.min(26, passInput.text.length)
                                delegate: Rectangle {
                                    width: 8
                                    height: 22
                                    color: "#D6D8D2"
                                }
                            }
                            Rectangle {
                                visible: passInput.activeFocus
                                width: 2
                                height: 22
                                color: "#FF6200"
                                SequentialAnimation on opacity {
                                    loops: Animation.Infinite
                                    running: passInput.activeFocus
                                    NumberAnimation { to: 0.15; duration: 480 }
                                    NumberAnimation { to: 1.0; duration: 480 }
                                }
                            }
                        }
                    }
                }

                // UNLOCK BUTTON
                Rectangle {
                    Layout.fillWidth: true
                    height: 62
                    color: unlockMa.containsMouse ? "#1E2023" : "#111111"
                    Text {
                        anchors.centerIn: parent
                        text: "UNLOCK"
                        font.family: "Chakra Petch"
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        font.letterSpacing: 3
                        color: "#D6D8D2"
                    }
                    MouseArea {
                        id: unlockMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.submitAuth()
                    }
                }

                Text {
                    id: statusLbl
                    text: root.notification.length > 0 ? root.notification : ""
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 13
                    color: "#111111"
                    Layout.fillWidth: true
                }
            }
        }
    }
}
