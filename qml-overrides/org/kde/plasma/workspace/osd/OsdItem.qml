import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: root

    property int timeout: 3200
    property var osdValue: 0
    property int osdMaxValue: 100
    property string osdAdditionalText: ""
    property string icon: ""
    property bool showingProgress: false

    implicitWidth: 390
    implicitHeight: showingProgress ? 62 : 34
    spacing: 10

    RowLayout {
        Layout.fillWidth: true
        Text {
            text: root.icon.indexOf("brightness") !== -1 ? "DISPLAY // BRIGHTNESS"
                : (root.icon.indexOf("mic") !== -1 ? "AUDIO // INPUT"
                : (root.icon.indexOf("muted") !== -1 ? "AUDIO // MUTED" : "AUDIO // OUTPUT_01"))
            font.family: "Chakra Petch"
            font.pixelSize: 12
            font.weight: Font.Bold
            font.letterSpacing: 1.5
            color: "#D6D8D2"
        }
        Item { Layout.fillWidth: true }
        Text {
            text: root.showingProgress ? (Math.round(Number(root.osdValue) || 0) + "%") : String(root.osdValue || "")
            font.family: "Chakra Petch"
            font.pixelSize: 13
            font.weight: Font.Bold
            color: "#E05A00"
        }
    }

    RowLayout {
        visible: root.showingProgress
        Layout.fillWidth: true
        spacing: 4
        Repeater {
            model: 20
            delegate: Rectangle {
                Layout.fillWidth: true
                height: 18
                property real maxV: root.osdMaxValue > 0 ? root.osdMaxValue : 100
                property real pct: ((Number(root.osdValue) || 0) / maxV) * 100.0
                property bool isOn: pct >= (index * 5) + 1
                color: !isOn ? "#2D3034" : (index >= 16 ? "#E05A00" : "#D6D8D2")
            }
        }
    }
}
