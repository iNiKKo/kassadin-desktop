import QtQuick
import QtQuick.Window
import org.kde.plasma.core as PlasmaCore

PlasmaCore.Window {
    id: previewWin
    visible: false
    color: "transparent"
    flags: Qt.X11BypassWindowManagerHint | Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowStaysOnTopHint

    property string dockSide: "dock"

    function showRect(x, y, w, h, side) {
        previewWin.x = x
        previewWin.y = y
        previewWin.width = w
        previewWin.height = h
        previewWin.dockSide = side || "dock"
        previewWin.visible = true
    }

    function hideRect() {
        previewWin.visible = false
    }

    mainItem: Rectangle {
        width: previewWin.width
        height: previewWin.height
        color: "#1AE05A00"
        border.width: 2
        border.color: "#E05A00"
        radius: 0

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            width: tagLbl.implicitWidth + 14
            height: 20
            color: "#E05A00"
            Text {
                id: tagLbl
                anchors.centerIn: parent
                text: "DOCK // " + previewWin.dockSide.toUpperCase()
                color: "#121314"
                font.family: "Chakra Petch"
                font.bold: true
                font.pixelSize: 10
                font.letterSpacing: 1.2
            }
        }
    }
}
