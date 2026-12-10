import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    property string enabledStr: String(Plasmoid.configuration.enabledWidgets || "telemetry,sysstatus,nodes")
    function hasMod(name) { return enabledStr.split(",").indexOf(name) !== -1 }

    readonly property real stackH: Math.max(64, stackCol.implicitHeight)
    implicitWidth: 368
    implicitHeight: stackH
    Layout.minimumWidth: 368
    Layout.preferredWidth: 368
    Layout.maximumWidth: 368
    Layout.minimumHeight: stackH
    Layout.preferredHeight: stackH
    Layout.maximumHeight: stackH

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
            id: serversLoader
            active: root.hasMod("servers")
            visible: active
            width: 368
            height: item ? item.targetH : 0
            source: Qt.resolvedUrl("../../../org.kassadin.servers/contents/ui/Content.qml")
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
