import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    implicitWidth: 380
    implicitHeight: 56
    Layout.minimumWidth: 320
    Layout.preferredWidth: 380
    Layout.minimumHeight: 48
    Layout.preferredHeight: 56

    property string kernelVer: "7.4.0-RC3-1-MAINLINE"
    property bool logoHovered: false

    P5.DataSource {
        id: execSrc
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            if (src.indexOf("uname -r") === 0) {
                var out = (data["stdout"] || "").trim()
                if (out.length > 0) root.kernelVer = out.toUpperCase()
            }
            disconnectSource(src)
        }
    }

    Component.onCompleted: {
        execSrc.connectSource("uname -r")
    }

    function openWorkbench() {
        var rootDir = StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin"
        execSrc.connectSource("xdg-open \"" + rootDir + "/workbench.html\"")
    }

    RowLayout {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        ColumnLayout {
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
            spacing: 2

            Text {
                Layout.alignment: Qt.AlignRight
                text: root.logoHovered ? "OPEN // WORKBENCH" : "ARCH // PLASMA 6"
                font.family: "Chakra Petch"
                font.pixelSize: 15
                font.weight: Font.Bold
                font.letterSpacing: 3
                color: root.logoHovered ? "#FF6200" : "#D6D8D2"
                opacity: root.logoHovered ? 0.95 : 0.30
                Behavior on opacity { NumberAnimation { duration: 140 } }
                Behavior on color { ColorAnimation { duration: 140 } }
            }

            Text {
                Layout.alignment: Qt.AlignRight
                text: "KERNEL " + root.kernelVer
                font.family: "Chakra Petch"
                font.pixelSize: 12
                font.letterSpacing: 3
                color: "#FF6200"
                opacity: root.logoHovered ? 0.85 : 0.50
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
        }

        Item {
            id: logoBtn
            Layout.preferredWidth: 42
            Layout.preferredHeight: 42
            Layout.alignment: Qt.AlignVCenter

            Canvas {
                id: pillarCanvas
                anchors.fill: parent
                property color fillCol: root.logoHovered ? "#FF6200" : "#D6D8D2"
                property real fillAlpha: root.logoHovered ? 0.95 : 0.20

                onFillColChanged: requestPaint()
                onFillAlphaChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.save()
                    ctx.scale(1.75, 1.75)
                    ctx.fillStyle = fillCol
                    ctx.globalAlpha = fillAlpha

                    // Bar 1: M4 4 l4 -2 v18 l-4 2 Z
                    ctx.beginPath()
                    ctx.moveTo(4, 4)
                    ctx.lineTo(8, 2)
                    ctx.lineTo(8, 20)
                    ctx.lineTo(4, 22)
                    ctx.closePath()
                    ctx.fill()

                    // Bar 2: M10 8 l4 -2 v10 l-4 2 Z
                    ctx.beginPath()
                    ctx.moveTo(10, 8)
                    ctx.lineTo(14, 6)
                    ctx.lineTo(14, 16)
                    ctx.lineTo(10, 18)
                    ctx.closePath()
                    ctx.fill()

                    // Bar 3: M16 6 l4 -2 v18 l-4 2 Z
                    ctx.beginPath()
                    ctx.moveTo(16, 6)
                    ctx.lineTo(20, 4)
                    ctx.lineTo(20, 22)
                    ctx.lineTo(16, 24)
                    ctx.closePath()
                    ctx.fill()

                    ctx.restore()
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.logoHovered = true
                onExited: root.logoHovered = false
                onClicked: root.openWorkbench()
            }
        }
    }
}
