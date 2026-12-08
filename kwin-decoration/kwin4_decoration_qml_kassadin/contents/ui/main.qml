import QtQuick
import QtQuick.Layouts
import org.kde.kwin.decoration

Decoration {
    id: root
    property color borderColor: decoration.client.active ? "#E05A00" : "#2F3236"
    property color barColor: decoration.client.active ? "#1E2023" : "#16181A"
    property color titleColor: decoration.client.active ? "#D6D8D2" : "#7A7E78"

    Component.onCompleted: {
        borders.left = 1
        borders.right = 1
        borders.bottom = 1
        borders.top = 34
        extendedBorders.setAllBorders(0)
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.color: root.borderColor
        border.width: 1

        // Solid Titlebar
        Rectangle {
            id: titleBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 1
            height: 33
            color: root.barColor

            // 1px bottom divider under titlebar
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 1
                color: decoration.client.active ? "#4A4E54" : "#26292D"
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 10

                // Active orange/grey tag block
                Rectangle {
                    width: 6
                    height: 16
                    color: decoration.client.active ? "#E05A00" : "#2F3236"
                }

                Text {
                    text: decoration.client.caption.toUpperCase()
                    font.family: "Chakra Petch"
                    font.pixelSize: 12
                    font.weight: decoration.client.active ? Font.DemiBold : Font.Normal
                    font.letterSpacing: 1.2
                    color: root.titleColor
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                // Square _ □ × controls
                Row {
                    spacing: 6
                    Rectangle {
                        visible: decoration.client.minimizeable
                        width: 20; height: 20
                        color: minMa.containsMouse ? "#22D6D8D2" : "transparent"
                        border.color: minMa.containsMouse ? "#D6D8D2" : "#2F3236"
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 5; width: 8; height: 1.5; color: minMa.containsMouse ? "#D6D8D2" : "#7A7E78" }
                        MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; onClicked: decoration.requestMinimize() }
                    }
                    Rectangle {
                        visible: decoration.client.maximizeable
                        width: 20; height: 20
                        color: maxMa.containsMouse ? "#22D6D8D2" : "transparent"
                        border.color: maxMa.containsMouse ? "#D6D8D2" : "#2F3236"
                        Rectangle { anchors.centerIn: parent; width: 8; height: 8; color: "transparent"; border.color: maxMa.containsMouse ? "#D6D8D2" : "#7A7E78"; border.width: 1.5 }
                        MouseArea { id: maxMa; anchors.fill: parent; hoverEnabled: true; onClicked: decoration.requestToggleMaximization(Qt.LeftButton) }
                    }
                    Rectangle {
                        visible: decoration.client.closeable
                        width: 20; height: 20
                        color: closeMa.containsMouse ? "#2EE05A00" : "transparent"
                        border.color: closeMa.containsMouse ? "#E05A00" : "#2F3236"
                        Text { anchors.centerIn: parent; text: "×"; font.family: "IBM Plex Mono"; font.pixelSize: 13; color: closeMa.containsMouse ? "#E05A00" : "#7A7E78" }
                        MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; onClicked: decoration.requestClose() }
                    }
                }
            }
        }
    }
}
