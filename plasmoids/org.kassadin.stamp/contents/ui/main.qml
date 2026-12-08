import QtQuick
import QtQuick.Layouts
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

    property string kernelVer: "LOADING..."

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

    RowLayout {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        ColumnLayout {
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
            spacing: 2

            Text {
                Layout.alignment: Qt.AlignRight
                text: "ARCH // PLASMA 6"
                font.family: "Chakra Petch"
                font.pixelSize: 15
                font.weight: Font.Bold
                font.letterSpacing: 3
                color: "#D6D8D2"
                opacity: 0.30
            }

            Text {
                Layout.alignment: Qt.AlignRight
                text: "KERNEL " + root.kernelVer
                font.family: "Chakra Petch"
                font.pixelSize: 12
                font.letterSpacing: 3
                color: "#FF6200"
                opacity: 0.50
            }
        }

        Item {
            Layout.preferredWidth: 42
            Layout.preferredHeight: 42
            Layout.alignment: Qt.AlignVCenter

            Canvas {
                anchors.fill: parent
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.save()
                    ctx.scale(1.75, 1.75)
                    ctx.fillStyle = "#D6D8D2"
                    ctx.globalAlpha = 0.20

                    ctx.beginPath()
                    ctx.moveTo(4, 4); ctx.lineTo(8, 2); ctx.lineTo(8, 20); ctx.lineTo(4, 22); ctx.closePath(); ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(10, 8); ctx.lineTo(14, 6); ctx.lineTo(14, 16); ctx.lineTo(10, 18); ctx.closePath(); ctx.fill()
                    ctx.beginPath()
                    ctx.moveTo(16, 6); ctx.lineTo(20, 4); ctx.lineTo(20, 22); ctx.lineTo(16, 24); ctx.closePath(); ctx.fill()

                    ctx.restore()
                }
            }
        }
    }
}
