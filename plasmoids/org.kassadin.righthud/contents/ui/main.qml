import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    property string enabledStr: String(Plasmoid.configuration.enabledWidgets || "telemetry,sysstatus,nodes")
    function hasMod(name) { return enabledStr.split(",").indexOf(name) !== -1 }

    // Fit the whole right stack into the actual screen instead of letting the
    // last cards run past the bottom on 1080p or smaller displays.
    readonly property real screenH: Screen.height > 0 ? Screen.height : 1440
    // Match the right-HUD placement (y=98 on the live desktop) and reserve the
    // stamp strip only when the stamp is actually visible.
    readonly property real topReserve: 98
    readonly property real bottomReserve: screenH >= 1200 ? 138 : 16
    readonly property real availableH: Math.max(240, screenH - topReserve - bottomReserve)
    readonly property real stackH: Math.max(64, stackCol.implicitHeight)
    readonly property real uiScale: Math.max(0.72, Math.min(1.0, availableH / stackH))
    readonly property real scaledH: stackH * uiScale
    readonly property real hudH: Math.min(scaledH, availableH)

    implicitWidth: 368
    implicitHeight: hudH
    Layout.minimumWidth: 368
    Layout.preferredWidth: 368
    Layout.maximumWidth: 368
    Layout.minimumHeight: hudH
    Layout.preferredHeight: hudH
    Layout.maximumHeight: hudH

    Connections {
        target: Plasmoid.configuration
        function onDiagOpenChanged() {
            var on = Boolean(Plasmoid.configuration.diagOpen)
            if (telLoader.item && telLoader.item.setDiagOpen) telLoader.item.setDiagOpen(on)
        }
    }

    Flickable {
        id: view
        anchors.top: parent.top
        anchors.right: parent.right
        width: 368
        height: Math.min(root.hudH, parent.height)
        contentWidth: width
        contentHeight: root.scaledH
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
            id: stackCol
            x: view.width - width * root.uiScale
            y: 0
            width: 368
            spacing: 16
            transformOrigin: Item.TopRight
            scale: root.uiScale

        Loader {
            id: telLoader
            active: root.hasMod("telemetry")
            visible: active
            width: 368
            height: item ? item.targetH : 0
            source: Qt.resolvedUrl("../../../org.kassadin.telemetry/contents/ui/Content.qml")
            onLoaded: if (item) item.cfg = Plasmoid.configuration
        }

        Loader {
            id: healthLoader
            active: root.hasMod("sysstatus")
            visible: active
            width: 368
            height: item ? item.targetH : 0
            source: Qt.resolvedUrl("../../../org.kassadin.sysstatus/contents/ui/Content.qml")
        }

        Loader {
            id: nodesLoader
            active: root.hasMod("nodes")
            visible: active
            width: 368
            height: item ? item.targetH : 0
            source: Qt.resolvedUrl("../../../org.kassadin.nodes/contents/ui/Content.qml")
            onLoaded: if (item) item.cfg = Plasmoid.configuration
        }

        Loader {
            id: boostLoader
            active: root.hasMod("gameboost")
            visible: active
            width: 368
            height: item ? item.targetH : 0
            source: Qt.resolvedUrl("../../../org.kassadin.gameboost/contents/ui/Content.qml")
            onLoaded: if (item) item.cfg = Plasmoid.configuration
        }
        }
    }
}
