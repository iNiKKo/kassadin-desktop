import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtCore
import Qt.labs.folderlistmodel
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    implicitWidth: 88
    implicitHeight: 82
    Layout.minimumWidth: 84
    Layout.preferredWidth: 88
    Layout.minimumHeight: 78
    Layout.preferredHeight: 82

    property bool renaming: false
    property bool gridView: true
    property string stashBase: StandardPaths.writableLocation(StandardPaths.GenericDataLocation).toString().replace("file://", "") + "/kassadin-stash/"
    property string stashId: {
        if (Plasmoid.configuration.folderId && Plasmoid.configuration.folderId.length > 0)
            return Plasmoid.configuration.folderId
        return "stash_" + Plasmoid.id
    }
    property string stashPath: stashBase + stashId

    P5.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(src, data) {
            disconnectSource(src)
            if (src.indexOf("mkdir -p") === 0) {
                folderModel.folder = "file://" + root.stashPath
            }
        }
        function run(cmd) { connectSource(cmd) }
    }

    Component.onCompleted: {
        if (!Plasmoid.configuration.folderId || Plasmoid.configuration.folderId.length === 0) {
            Plasmoid.configuration.folderId = "stash_" + Plasmoid.id
        }
        exec.run("mkdir -p \"" + root.stashPath + "\"")
    }

    FolderListModel {
        id: folderModel
        folder: ""
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: false
    }

    function moveUrlsIntoStash(urls) {
        for (var i = 0; i < urls.length; i++) {
            var p = urls[i].toString()
            if (p.indexOf("file://") === 0) {
                p = decodeURIComponent(p.substring(7))
                exec.run("mkdir -p \"" + root.stashPath + "\" && mv -n \"" + p.replace(/"/g, '\\"') + "\" \"" + root.stashPath + "/\"")
            }
        }
    }

    function calcWinHeight() {
        var count = folderModel.count
        if (count === 0) return 120
        if (root.gridView) {
            var rows = Math.ceil(count / 3)
            return 68 + Math.min(340, rows * 82)
        } else {
            return 68 + Math.min(340, count * 31)
        }
    }

    // Compact crate icon on desktop
    Rectangle {
        id: badge
        anchors.fill: parent
        color: stashDrop.containsDrag ? "#2AE05A00" : (stashWin.visible ? "#222427" : "#D9191B1D")
        border.color: stashDrop.containsDrag || stashWin.visible ? "#FF6200" : "#2F3236"
        border.width: 1

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 8
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                Canvas {
                    width: 20; height: 18
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = "#D6D8D2"
                        ctx.lineWidth = 1.5
                        ctx.beginPath()
                        ctx.moveTo(1, 3); ctx.lineTo(7, 3); ctx.lineTo(9, 5); ctx.lineTo(19, 5); ctx.lineTo(19, 16); ctx.lineTo(1, 16); ctx.closePath()
                        ctx.stroke()
                        ctx.fillStyle = "#FF6200"
                        ctx.fillRect(3, 11, 6, 2)
                    }
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: folderModel.count < 10 ? "0" + folderModel.count : String(folderModel.count)
                    font.family: "IBM Plex Mono"
                    font.pixelSize: 10
                    color: folderModel.count > 0 ? "#FF6200" : "#7A7E78"
                }
            }

            Item { Layout.fillHeight: true }

            Text {
                Layout.fillWidth: true
                text: (Plasmoid.configuration.groupName || "STASH").toUpperCase()
                font.family: "Chakra Petch"
                font.pixelSize: 11
                font.weight: Font.Bold
                font.letterSpacing: 1
                color: "#D6D8D2"
                elide: Text.ElideRight
            }
        }

        DropArea {
            id: stashDrop
            anchors.fill: parent
            onDropped: function(drop) {
                if (drop.hasUrls) root.moveUrlsIntoStash(drop.urls)
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                if (!stashWin.visible) {
                    var p = badge.mapToGlobal(0, 0)
                    var winW = 336
                    var winH = root.calcWinHeight()
                    stashWin.x = Math.max(54, Math.min(p.x, Screen.width - winW - 16))
                    var aboveY = p.y - winH - 8
                    var belowY = p.y + badge.height + 8
                    stashWin.y = aboveY >= 44 ? aboveY : Math.min(belowY, Screen.height - winH - 16)
                    stashWin.visible = true
                } else {
                    stashWin.visible = false
                }
            }
        }
    }

    // Native PlasmaCore.Dialog so Wayland click-outside-to-close works without grabbing desktop selection
    PlasmaCore.Dialog {
        id: stashWin
        location: PlasmaCore.Types.Floating
        hideOnWindowDeactivate: true
        visible: false

        mainItem: Item {
            width: 324
            height: root.calcWinHeight()

            Rectangle {
                anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                height: 2; color: "#FF6200"
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 10

                // Minimal Header: Group name + GRID/LIST + RENAME + DIR
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        visible: !root.renaming
                        text: (Plasmoid.configuration.groupName || "STASH").toUpperCase()
                        font.family: "Chakra Petch"
                        font.pixelSize: 12
                        font.weight: Font.Bold
                        font.letterSpacing: 1.4
                        color: "#D6D8D2"
                    }

                    Rectangle {
                        visible: root.renaming
                        Layout.fillWidth: true
                        height: 22
                        color: "#111214"
                        border.color: "#FF6200"
                        TextInput {
                            id: renameInput
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            verticalAlignment: TextInput.AlignVCenter
                            font.family: "Chakra Petch"
                            font.pixelSize: 11
                            color: "#D6D8D2"
                            text: Plasmoid.configuration.groupName
                            Keys.onReturnPressed: {
                                if (text.trim().length > 0) Plasmoid.configuration.groupName = text.trim()
                                root.renaming = false
                            }
                            Keys.onEscapePressed: root.renaming = false
                        }
                    }

                    Item { visible: !root.renaming; Layout.fillWidth: true }

                    Text {
                        text: root.gridView ? "LIST" : "GRID"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: viewMa.containsMouse ? "#FF6200" : "#7A7E78"
                        MouseArea {
                            id: viewMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.gridView = !root.gridView
                        }
                    }

                    Text { text: "·"; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: "#2F3236" }

                    Text {
                        text: root.renaming ? "SAVE" : "RENAME"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: root.renaming || renMa.containsMouse ? "#FF6200" : "#7A7E78"
                        MouseArea {
                            id: renMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.renaming) {
                                    if (renameInput.text.trim().length > 0) Plasmoid.configuration.groupName = renameInput.text.trim()
                                    root.renaming = false
                                } else {
                                    renameInput.text = Plasmoid.configuration.groupName
                                    root.renaming = true
                                    renameInput.forceActiveFocus()
                                }
                            }
                        }
                    }

                    Text { text: "·"; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: "#2F3236" }

                    Text {
                        text: "+NEW"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: newStashMa.containsMouse ? "#FF6200" : "#7A7E78"
                        MouseArea {
                            id: newStashMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                exec.run("qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'desktops()[0].addWidget(\"org.kassadin.stash\")'")
                                stashWin.visible = false
                            }
                        }
                    }

                    Text { text: "·"; font.family: "IBM Plex Mono"; font.pixelSize: 10; color: "#2F3236" }

                    Text {
                        text: "DIR"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 10
                        color: dirMa.containsMouse ? "#FF6200" : "#7A7E78"
                        MouseArea {
                            id: dirMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: Qt.openUrlExternally("file://" + root.stashPath)
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: "#26292D" }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Text {
                        visible: folderModel.count === 0
                        anchors.centerIn: parent
                        text: "DROP FILES OR FOLDERS"
                        font.family: "IBM Plex Mono"
                        font.pixelSize: 11
                        color: innerDrop.containsDrag ? "#FF6200" : "#5C605A"
                    }

                    // 3-column Folder / File Grid (hold & drag out natively with preview)
                    GridView {
                        visible: root.gridView && folderModel.count > 0
                        anchors.fill: parent
                        cellWidth: 102
                        cellHeight: 82
                        clip: true
                        model: folderModel
                        delegate: Item {
                            width: 100
                            height: 80
                            Rectangle {
                                id: gTile
                                anchors.fill: parent
                                anchors.margins: 2
                                color: gMa.containsMouse ? "#1E2023" : "transparent"
                                border.color: gMa.containsMouse ? "#2F3236" : "transparent"

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 6
                                    spacing: 4
                                    Kirigami.Icon {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 34; height: 34
                                        source: model.fileIsDir ? "folder" : "text-x-generic"
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: model.fileName
                                        font.family: "IBM Plex Sans"
                                        font.pixelSize: 11
                                        color: "#D6D8D2"
                                        elide: Text.ElideMiddle
                                    }
                                }

                                MouseArea {
                                    id: gMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    drag.target: gDrag
                                    drag.threshold: 6
                                    onPressed: {
                                        gDrag.fileUrl = model.fileUrl
                                        gTile.grabToImage(function(res) {
                                            if (res) gDrag.Drag.imageSource = res.url
                                        })
                                    }
                                    onClicked: {
                                        Qt.openUrlExternally(model.fileUrl)
                                        stashWin.visible = false
                                    }
                                }
                                Item {
                                    id: gDrag
                                    property url fileUrl: ""
                                    Drag.active: gMa.drag.active
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.MoveAction
                                    Drag.mimeData: { "text/uri-list": fileUrl.toString() }
                                }
                            }
                        }
                    }

                    // Compact List View
                    ListView {
                        visible: !root.gridView && folderModel.count > 0
                        anchors.fill: parent
                        spacing: 3
                        clip: true
                        model: folderModel
                        delegate: Rectangle {
                            id: lTile
                            width: ListView.view.width
                            height: 28
                            color: rowMa.containsMouse ? "#1E2023" : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                spacing: 8
                                Kirigami.Icon {
                                    width: 16; height: 16
                                    source: model.fileIsDir ? "folder" : "text-x-generic"
                                }
                                Text {
                                    text: model.fileName
                                    font.family: "IBM Plex Sans"
                                    font.pixelSize: 12
                                    color: "#D6D8D2"
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: rowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                drag.target: dragProxy
                                drag.threshold: 6
                                onPressed: {
                                    dragProxy.fileUrl = model.fileUrl
                                    lTile.grabToImage(function(res) {
                                        if (res) dragProxy.Drag.imageSource = res.url
                                    })
                                }
                                onClicked: {
                                    Qt.openUrlExternally(model.fileUrl)
                                    stashWin.visible = false
                                }
                            }

                            Item {
                                id: dragProxy
                                property url fileUrl: ""
                                Drag.active: rowMa.drag.active
                                Drag.dragType: Drag.Automatic
                                Drag.supportedActions: Qt.MoveAction
                                Drag.mimeData: { "text/uri-list": fileUrl.toString() }
                            }
                        }
                    }

                    DropArea {
                        id: innerDrop
                        anchors.fill: parent
                        onDropped: function(drop) {
                            if (drop.hasUrls) root.moveUrlsIntoStash(drop.urls)
                        }
                    }
                }
            }
        }
    }
}
