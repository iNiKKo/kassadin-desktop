import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import SddmComponents 2.0

Rectangle {
    id: root
    width: Screen.width || 1920
    height: Screen.height || 1080
    color: "#121314"

    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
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

    Connections {
        target: sddm
        function onLoginFailed() {
            statusText.text = "AUTH // ACCESS DENIED"
            passField.text = ""
            passField.forceActiveFocus()
        }
    }

    function doLogin() {
        statusText.text = "INITIALIZING SESSION..."
        sddm.login(userField.text, passField.text, root.sessionIndex)
    }

    Component.onCompleted: {
        passField.forceActiveFocus()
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

            Text {
                anchors.horizontalCenter: parent.left
                anchors.horizontalCenterOffset: 44
                anchors.verticalCenter: parent.verticalCenter
                rotation: -90
                transformOrigin: Item.Center
                text: "BOOT: OK   //   ARCH LINUX   //   SDDM   //   " + root.dateStr
                font.family: "Chakra Petch"
                font.pixelSize: 16
                font.weight: Font.DemiBold
                font.letterSpacing: 3
                color: "#7A7E78"
            }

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

        // RIGHT HALF: INDUSTRIAL SAFETY ORANGE LOGIN PANEL
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 1
            color: "#D45800"

            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(540, parent.width * 0.72)
                spacing: 24

                // USER
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Rectangle {
                        color: "#141414"
                        implicitWidth: uLbl.implicitWidth + 24
                        implicitHeight: 30
                        Text { id: uLbl; anchors.centerIn: parent; text: "USER"; font.family: "Chakra Petch"; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 2; color: "#D6D8D2" }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 56
                        color: "#38000000"
                        TextInput {
                            id: userField
                            anchors.fill: parent
                            anchors.leftMargin: 18
                            anchors.rightMargin: 18
                            verticalAlignment: TextInput.AlignVCenter
                            text: userModel.lastUser || "nick"
                            font.family: "Chakra Petch"
                            font.pixelSize: 20
                            color: "#FFFFFF"
                            KeyNavigation.tab: passField
                            Keys.onReturnPressed: passField.forceActiveFocus()
                        }
                    }
                }

                // PASSWORD
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Rectangle {
                        color: "#141414"
                        implicitWidth: pLbl.implicitWidth + 24
                        implicitHeight: 30
                        Text { id: pLbl; anchors.centerIn: parent; text: "PASSWORD"; font.family: "Chakra Petch"; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 2; color: "#D6D8D2" }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 56
                        color: "#38000000"
                        border.color: passField.activeFocus ? "#141414" : "transparent"
                        border.width: 2
                        TextInput {
                            id: passField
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
                            Keys.onReturnPressed: root.doLogin()
                            Keys.onEnterPressed: root.doLogin()
                        }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 18
                            spacing: 5
                            Repeater {
                                model: Math.min(26, passField.text.length)
                                delegate: Rectangle {
                                    width: 8
                                    height: 22
                                    color: "#D6D8D2"
                                }
                            }
                            Rectangle {
                                visible: passField.activeFocus
                                width: 2
                                height: 22
                                color: "#FF6200"
                                SequentialAnimation on opacity {
                                    loops: Animation.Infinite
                                    running: passField.activeFocus
                                    NumberAnimation { to: 0.15; duration: 480 }
                                    NumberAnimation { to: 1.0; duration: 480 }
                                }
                            }
                        }
                    }
                }

                // SESSION (click to cycle)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Rectangle {
                        color: "#141414"
                        implicitWidth: sLbl.implicitWidth + 24
                        implicitHeight: 30
                        Text { id: sLbl; anchors.centerIn: parent; text: "SESSION"; font.family: "Chakra Petch"; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 2; color: "#D6D8D2" }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        height: 56
                        color: "#38000000"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 18
                            text: (sessionModel.data(sessionModel.index(root.sessionIndex, 0), Qt.DisplayRole) || "PLASMA (WAYLAND)").toUpperCase()
                            font.family: "Chakra Petch"
                            font.pixelSize: 18
                            font.letterSpacing: 1.5
                            color: "#E8ECE4"
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.sessionIndex = (root.sessionIndex + 1) % Math.max(1, sessionModel.rowCount())
                        }
                    }
                }

                // LOGIN BUTTON
                Rectangle {
                    Layout.fillWidth: true
                    height: 62
                    color: loginMa.containsMouse ? "#1E2023" : "#111111"
                    Text {
                        anchors.centerIn: parent
                        text: "LOGIN"
                        font.family: "Chakra Petch"
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        font.letterSpacing: 3
                        color: "#D6D8D2"
                    }
                    MouseArea {
                        id: loginMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.doLogin()
                    }
                }

                Text {
                    id: statusText
                    text: ""
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 13
                    color: "#111111"
                    Layout.fillWidth: true
                }
            }
        }
    }
}
