import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.private.mpris as Mpris
import org.kde.plasma.private.volume as Vol

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.status: root.hasPlayer ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus

    property bool deckOpen: false

    Connections {
        target: Plasmoid.configuration
        function onDiagOpenChanged() { root.deckOpen = Boolean(Plasmoid.configuration.diagOpen) }
    }

    Mpris.Mpris2Model { id: mpris }
    Vol.SinkModel { id: sinkModel }
    property var activeSink: Vol.PreferredDevice.sink

    readonly property var player: mpris.currentPlayer
    readonly property bool hasPlayer: player !== null && player !== undefined
    onHasPlayerChanged: if (!hasPlayer) deckOpen = false
    readonly property bool isPlaying: hasPlayer && player.playbackStatus === Mpris.PlaybackStatus.Playing
    readonly property string trackTitle: hasPlayer && player.track ? player.track : ""
    readonly property string artistName: hasPlayer && player.artist ? player.artist : ""
    readonly property string albumName: hasPlayer && player.album ? player.album : ""
    readonly property real posSec: hasPlayer && player.position ? (player.position / 1000000.0) : 0
    readonly property real lenSec: hasPlayer && player.length ? (player.length / 1000000.0) : 0
    readonly property real progress: lenSec > 0 ? Math.max(0, Math.min(1, posSec / lenSec)) : 0

    function fmtTime(sec) {
        var s = Math.max(0, Math.floor(sec))
        var m = Math.floor(s / 60)
        var r = s % 60
        return m + ":" + (r < 10 ? "0" + r : r)
    }

    function shortSink(dev) {
        if (!dev) return "AUDIO"
        var d = (dev.description || dev.name || "AUDIO").toUpperCase()
        if (d.indexOf("HEADPHONE") !== -1 || d.indexOf("NOTHING") !== -1) return "PHONES"
        if (d.indexOf("SPEAKER") !== -1 || d.indexOf("ANALOG") !== -1) return "SPEAKER"
        if (d.indexOf("HDMI") !== -1 || d.indexOf("NAVI") !== -1) return "HDMI"
        return d.slice(0, 10)
    }

    Timer {
        interval: 1000
        running: root.hasPlayer && root.isPlaying && (root.deckOpen || root.lenSec > 0)
        repeat: true
        onTriggered: if (root.player && root.player.updatePosition) root.player.updatePosition()
    }

    fullRepresentation: Item { implicitWidth: 1; implicitHeight: 1 }

    compactRepresentation: Item {
        id: strip
        visible: root.hasPlayer
        clip: true
        implicitWidth: root.hasPlayer ? Math.max(128, Math.min(288, row.implicitWidth + 28)) : 0
        implicitHeight: 30
        Layout.minimumWidth: root.hasPlayer ? implicitWidth : 0
        Layout.preferredWidth: root.hasPlayer ? implicitWidth : 0
        Layout.maximumWidth: root.hasPlayer ? implicitWidth : 0
        Layout.minimumHeight: 28
        Layout.preferredHeight: 30
        Layout.maximumHeight: 30
        Layout.alignment: Qt.AlignVCenter

        Rectangle {
            anchors.fill: parent
            color: stripMouse.containsMouse || root.deckOpen ? "#191B1D" : "transparent"
        }

        // Thin Graphic Realism progress hairline along bottom
        Rectangle {
            visible: root.hasPlayer && root.lenSec > 0
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.bottom: parent.bottom
            height: 2
            width: Math.max(0, (parent.width - 28) * root.progress)
            color: root.isPlaying ? "#FF6200" : "#7A7E78"
        }

        RowLayout {
            id: row
            visible: root.hasPlayer
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 14
            spacing: 8

            Rectangle {
                width: 4; height: 14
                Layout.alignment: Qt.AlignVCenter
                color: root.isPlaying ? "#FF6200" : (root.deckOpen || stripMouse.containsMouse ? "#FF6200" : "#7A7E78")
            }

            Item {
                Layout.fillWidth: true
                Layout.maximumWidth: 185
                Layout.preferredWidth: trackLbl.implicitWidth
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter

                Text {
                    id: trackLbl
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    text: root.hasPlayer
                          ? (root.trackTitle + (root.artistName ? " · " + root.artistName : ""))
                          : ("DECK // " + root.shortSink(root.activeSink))
                    color: root.hasPlayer ? "#D6D8D2" : "#7A7E78"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 12
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }

                MouseArea {
                    id: stripMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.deckOpen = !root.deckOpen
                }
            }

            Row {
                visible: root.hasPlayer
                Layout.alignment: Qt.AlignVCenter
                spacing: 8
                Text {
                    text: "◀"
                    color: prevMa.containsMouse ? "#FF6200" : "#7A7E78"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 11
                    verticalAlignment: Text.AlignVCenter
                    MouseArea {
                        id: prevMa
                        anchors.fill: parent; anchors.margins: -5
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (root.player) root.player.Previous()
                    }
                }
                Text {
                    text: root.isPlaying ? "❚❚" : "▶"
                    color: ppMa.containsMouse ? "#FF6200" : "#D6D8D2"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 11
                    verticalAlignment: Text.AlignVCenter
                    MouseArea {
                        id: ppMa
                        anchors.fill: parent; anchors.margins: -5
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (root.player) root.player.PlayPause()
                    }
                }
                Text {
                    text: "▶|"
                    color: nextMa.containsMouse ? "#FF6200" : "#7A7E78"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 11
                    verticalAlignment: Text.AlignVCenter
                    MouseArea {
                        id: nextMa
                        anchors.fill: parent; anchors.margins: -5
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (root.player) root.player.Next()
                    }
                }
            }
        }
    }

    PlasmaCore.Dialog {
        id: deckDialog
        visible: root.deckOpen
        visualParent: root
        location: Plasmoid.location
        flags: Qt.Popup
        hideOnWindowDeactivate: true
        backgroundHints: PlasmaCore.Dialog.NoBackground
        onVisibleChanged: {
            if (visible) requestActivate()
            else root.deckOpen = false
        }
        onActiveChanged: if (!active && visible) root.deckOpen = false

        mainItem: Rectangle {
            width: 330
            height: deckCol.implicitHeight + 28
            color: "#121314"
            border.width: 1
            border.color: "#2F3236"
            radius: 0

            ColumnLayout {
                id: deckCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 11

                RowLayout {
                    Layout.fillWidth: true
                    Rectangle { width: 3; height: 14; color: "#FF6200" }
                    Text {
                        text: "MEDIA // DECK"
                        color: "#D6D8D2"
                        font.family: "Chakra Petch"
                        font.bold: true
                        font.pixelSize: 13
                        font.letterSpacing: 1.4
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.hasPlayer ? (root.player.identity || "MPRIS").toUpperCase() : "IDLE"
                        color: root.isPlaying ? "#FF6200" : "#7C8288"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#2F3236" }

                ColumnLayout {
                    visible: root.hasPlayer
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        Layout.fillWidth: true
                        text: root.trackTitle || "UNKNOWN TRACK"
                        color: "#D6D8D2"
                        font.family: "IBM Plex Sans"
                        font.bold: true
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.artistName + (root.albumName ? " — " + root.albumName : "")
                        color: "#A3A8AD"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        height: 5
                        color: "#191B1D"
                        border.width: 1
                        border.color: "#2F3236"
                        Rectangle {
                            width: parent.width * root.progress
                            height: parent.height
                            color: "#FF6200"
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: root.fmtTime(root.posSec)
                            color: "#7C8288"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.fmtTime(root.lenSec)
                            color: "#7C8288"
                            font.family: "IBM Plex Mono"
                            font.pixelSize: 9
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 8
                        Rectangle {
                            Layout.fillWidth: true; height: 28
                            color: pBtnMa.containsMouse ? "#202326" : "#191B1D"
                            border.width: 1; border.color: "#2F3236"
                            Text { anchors.centerIn: parent; text: "PREV"; color: "#D6D8D2"; font.family: "Chakra Petch"; font.bold: true; font.pixelSize: 10; font.letterSpacing: 1 }
                            MouseArea { id: pBtnMa; anchors.fill: parent; hoverEnabled: true; onClicked: if (root.player) root.player.Previous() }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 28
                            color: ppBtnMa.containsMouse ? "#FF6B0A" : "#FF6200"
                            Text { anchors.centerIn: parent; text: root.isPlaying ? "PAUSE" : "PLAY"; color: "#121314"; font.family: "Chakra Petch"; font.bold: true; font.pixelSize: 11; font.letterSpacing: 1 }
                            MouseArea { id: ppBtnMa; anchors.fill: parent; hoverEnabled: true; onClicked: if (root.player) root.player.PlayPause() }
                        }
                        Rectangle {
                            Layout.fillWidth: true; height: 28
                            color: nBtnMa.containsMouse ? "#202326" : "#191B1D"
                            border.width: 1; border.color: "#2F3236"
                            Text { anchors.centerIn: parent; text: "NEXT"; color: "#D6D8D2"; font.family: "Chakra Petch"; font.bold: true; font.pixelSize: 10; font.letterSpacing: 1 }
                            MouseArea { id: nBtnMa; anchors.fill: parent; hoverEnabled: true; onClicked: if (root.player) root.player.Next() }
                        }
                    }
                }

                Text {
                    visible: !root.hasPlayer
                    text: "NO ACTIVE MPRIS PLAYER"
                    color: "#7C8288"
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    Layout.alignment: Qt.AlignHCenter
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#2F3236" }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Text {
                        text: "AUDIO OUTPUT"
                        color: "#7C8288"
                        font.family: "Chakra Petch"
                        font.bold: true
                        font.pixelSize: 10
                        font.letterSpacing: 1.2
                    }

                    Repeater {
                        model: sinkModel
                        delegate: Rectangle {
                            required property var model
                            readonly property bool isDef: model.PulseObject && root.activeSink && model.PulseObject.index === root.activeSink.index
                            Layout.fillWidth: true
                            height: 26
                            color: isDef ? "#202326" : (sMa.containsMouse ? "#191B1D" : "transparent")
                            border.width: 1
                            border.color: isDef ? "#FF6200" : "#2F3236"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                Rectangle { width: 5; height: 5; color: isDef ? "#FF6200" : "#7C8288" }
                                Text {
                                    Layout.fillWidth: true
                                    text: model.Description || model.Name || "Audio Device"
                                    color: isDef ? "#D6D8D2" : "#A3A8AD"
                                    font.family: "IBM Plex Mono"
                                    font.pixelSize: 10
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: sMa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: if (model.PulseObject) model.PulseObject.default = true
                            }
                        }
                    }
                }
            }
        }
    }
}
