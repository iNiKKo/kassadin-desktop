import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    Connections {
        target: Plasmoid.configuration
        function onDiagOpenChanged() {
            if (Plasmoid.configuration.diagOpen) {
                calDialog.x = Screen.width - 296
                calDialog.y = 38
                calDialog.visible = true
            } else {
                calDialog.visible = false
            }
        }
    }

    property string dateText: Qt.formatDateTime(new Date(), "yyyy.MM.dd")
    property string timeText: Qt.formatDateTime(new Date(), "hh:mm:ss")
    property int calYear: new Date().getFullYear()
    property int calMonth: new Date().getMonth() // 0..11

    function monthLabel(y, m) {
        var names = ["JANUARY","FEBRUARY","MARCH","APRIL","MAY","JUNE","JULY","AUGUST","SEPTEMBER","OCTOBER","NOVEMBER","DECEMBER"]
        return names[m] + " // " + y
    }

    function buildMonthDays(y, m) {
        var first = new Date(y, m, 1)
        var startOffset = (first.getDay() + 6) % 7 // Monday = 0
        var daysInMonth = new Date(y, m + 1, 0).getDate()
        var now = new Date()
        var isCur = (now.getFullYear() === y && now.getMonth() === m)
        var arr = []
        for (var i = 0; i < startOffset; i++) arr.push({ day: "", today: false })
        for (var d = 1; d <= daysInMonth; d++) arr.push({ day: String(d), today: isCur && d === now.getDate() })
        return arr
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            var now = new Date()
            root.dateText = Qt.formatDateTime(now, "yyyy.MM.dd")
            root.timeText = Qt.formatDateTime(now, "hh:mm:ss")
        }
    }

    compactRepresentation: Item {
        id: clockRoot
        implicitWidth: dateLbl.implicitWidth + 12 + 72 + 28
        implicitHeight: 30
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        Layout.alignment: Qt.AlignVCenter

        Item {
            anchors.fill: parent

            Text {
                id: dateLbl
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                text: root.dateText
                font.family: "Chakra Petch"
                font.pixelSize: 13
                font.letterSpacing: 1.2
                color: calDialog.visible ? "#FF6200" : "#7A7E78"
            }

            Text {
                id: timeLbl
                anchors.left: dateLbl.right
                anchors.leftMargin: 12
                anchors.baseline: dateLbl.baseline
                width: 72
                text: root.timeText
                font.family: "Chakra Petch"
                font.pixelSize: 13
                font.weight: Font.DemiBold
                font.letterSpacing: 1.4
                color: calDialog.visible ? "#FF6200" : "#D6D8D2"
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (!calDialog.visible) {
                    var now = new Date()
                    root.calYear = now.getFullYear()
                    root.calMonth = now.getMonth()
                    calDialog.x = Screen.width - 296
                    calDialog.y = 38
                }
                calDialog.visible = !calDialog.visible
            }
        }
    }

    fullRepresentation: Item { implicitWidth: 1; implicitHeight: 1 }

    PlasmaCore.Dialog {
        id: calDialog
        location: PlasmaCore.Types.Floating
        flags: Qt.Popup
        hideOnWindowDeactivate: true
        backgroundHints: PlasmaCore.Dialog.NoBackground
        visible: false
        onVisibleChanged: if (visible) requestActivate()
        onActiveChanged: if (!active && visible) visible = false

        mainItem: Rectangle {
            width: 280
            height: calCol.implicitHeight + 20
            color: "#121314"
            border.width: 1
            border.color: "#2F3236"

            Rectangle {
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: 2; color: "#FF6200"
            }

            ColumnLayout {
                id: calCol
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: 10
                spacing: 10

                // Month header + navigation
                RowLayout {
                    Layout.fillWidth: true
                    Rectangle {
                        width: 24; height: 22
                        color: prevCalMa.containsMouse ? "#FF6200" : "#25282C"
                        Text {
                            anchors.centerIn: parent; text: "◀"; font.pixelSize: 9
                            color: prevCalMa.containsMouse ? "#121314" : "#D6D8D2"
                        }
                        MouseArea {
                            id: prevCalMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.calMonth === 0) { root.calMonth = 11; root.calYear-- }
                                else root.calMonth--
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: root.monthLabel(root.calYear, root.calMonth)
                        font.family: "Chakra Petch"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.letterSpacing: 1.2
                        color: "#D6D8D2"
                    }
                    Rectangle {
                        width: 24; height: 22
                        color: nextCalMa.containsMouse ? "#FF6200" : "#25282C"
                        Text {
                            anchors.centerIn: parent; text: "▶"; font.pixelSize: 9
                            color: nextCalMa.containsMouse ? "#121314" : "#D6D8D2"
                        }
                        MouseArea {
                            id: nextCalMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.calMonth === 11) { root.calMonth = 0; root.calYear++ }
                                else root.calMonth++
                            }
                        }
                    }
                }

                // Weekday headers
                GridLayout {
                    Layout.fillWidth: true
                    columns: 7
                    columnSpacing: 4
                    rowSpacing: 4
                    Repeater {
                        model: ["MO","TU","WE","TH","FR","SA","SU"]
                        delegate: Text {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 10
                            color: "#7A7E78"
                        }
                    }
                    Repeater {
                        model: root.buildMonthDays(root.calYear, root.calMonth)
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 26
                            color: modelData.today ? "#FF6200" : (modelData.day !== "" ? "#191B1E" : "transparent")
                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                font.family: "IBM Plex Mono"
                                font.pixelSize: 11
                                font.bold: modelData.today
                                color: modelData.today ? "#121314" : "#D6D8D2"
                            }
                        }
                    }
                }
            }
        }
    }
}
