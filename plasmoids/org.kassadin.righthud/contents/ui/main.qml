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
    // Reserve the stamp strip only when the stamp is actually visible.
    readonly property real bottomReserve: screenH >= 1200 ? 202 : 96
    readonly property real availableH: Math.max(240, screenH - bottomReserve)
    readonly property real stackH: Math.max(64, stackCol.implicitHeight)
    readonly property real uiScale: Math.min(1.0, availableH / stackH)
    readonly property real scaledH: stackH * uiScale

    implicitWidth: 368
    implicitHeight: scaledH
    Layout.minimumWidth: 368
    Layout.preferredWidth: 368
    Layout.maximumWidth: 368
    Layout.minimumHeight: scaledH
    Layout.preferredHeight: scaledH
    Layout.maximumHeight: scaledH

    Connections {
        target: Plasmoid.configuration
        function onDiagOpenChanged() {
            var on = Boolean(Plasmoid.configuration.diagOpen)
            if (telLoader.item && telLoader.item.setDiagOpen) telLoader.item.setDiagOpen(on)
        }
    }

    Column {
        id: stackCol
        anchors.right: parent.right
        anchors.top: parent.top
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
