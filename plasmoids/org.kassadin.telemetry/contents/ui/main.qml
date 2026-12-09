import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    implicitWidth: 368
    implicitHeight: content.targetH
    Layout.minimumWidth: 368
    Layout.preferredWidth: 368
    Layout.maximumWidth: 368
    Layout.minimumHeight: content.targetH
    Layout.preferredHeight: content.targetH
    Layout.maximumHeight: content.targetH
    Content { id: content; cfg: Plasmoid.configuration }
}
