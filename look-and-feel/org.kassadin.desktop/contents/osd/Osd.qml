import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.core as PlasmaCore

PlasmaCore.Dialog {
    id: osdRoot
    visible: false
    location: PlasmaCore.Types.Floating
    type: PlasmaCore.Dialog.OnScreenDisplay
    outputOnly: true

    property string icon: ""
    property int osdValue: 0
    property int osdMaxValue: 100
    property bool showingProgress: false

    function showProgress(icon, percent, maximumPercent, additionalText) {
        osdRoot.icon = icon
        osdRoot.osdValue = percent
        osdRoot.osdMaxValue = maximumPercent > 0 ? maximumPercent : 100
        osdRoot.showingProgress = true
        osdRoot.x = (Screen.width - mainItem.width) / 2
        osdRoot.y = Math.round(Screen.height * 0.84)
        osdRoot.visible = true
        hideTimer.restart()
    }

    function showText(icon, text) {
        osdRoot.icon = icon
        osdRoot.showingProgress = false
        osdRoot.osdValue = 0
        osdRoot.x = (Screen.width - mainItem.width) / 2
        osdRoot.y = Math.round(Screen.height * 0.84)
        osdRoot.visible = true
        hideTimer.restart()
    }

    Timer {
        id: hideTimer
        interval: 1500
        onTriggered: osdRoot.visible = false
    }

    mainItem: Rectangle {
        width: 400
        height: 76
        color: "#151719"
        border.color: "#4A4E54"
        border.width: 1

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 2
            color: "#E05A00"
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: osdRoot.icon.indexOf("brightness") !== -1 ? "DISPLAY // BRIGHTNESS"
                        : (osdRoot.icon.indexOf("mic") !== -1 ? "AUDIO // INPUT"
                        : (osdRoot.icon.indexOf("muted") !== -1 ? "AUDIO // MUTED" : "AUDIO // OUTPUT"))
                    font.family: "Chakra Petch"
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    font.letterSpacing: 1.5
                    color: "#D6D8D2"
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: osdRoot.showingProgress
                    text: osdRoot.osdValue + "%"
                    font.family: "Chakra Petch"
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: "#E05A00"
                }
            }

            // 20-segment bar matching workbench
            RowLayout {
                visible: osdRoot.showingProgress
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: 20
                    delegate: Rectangle {
                        Layout.fillWidth: true
                        height: 16
                        property real pct: osdRoot.osdMaxValue > 0 ? (osdRoot.osdValue / osdRoot.osdMaxValue) * 100.0 : 0
                        property bool isOn: pct >= (index * 5) + 1
                        color: !isOn ? "#2D3034" : (index >= 16 ? "#E05A00" : "#D6D8D2")
                    }
                }
            }
        }
    }
}
