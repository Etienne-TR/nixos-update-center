import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami

// Petite action en icône seule, à plat : fond teinté au survol.
Item {
    id: root
    property string iconName
    // Icône de repli si le thème n'a pas la première (Breeze / Adwaita).
    property string fallbackName
    // Couleur de survol imposée (ligne cliquable survolée).
    property bool highlighted: false
    property string tooltip
    signal clicked()
    implicitWidth: Kirigami.Units.iconSizes.small + 2 * Kirigami.Units.smallSpacing
    implicitHeight: implicitWidth

    // Bouton à plat comme les autres : fond teinté au survol (accent quand
    // l'action est active, ex. terminal affiché) ; l'icône reste celle du
    // thème de la session, dans la couleur du texte.
    Rectangle {
        anchors.fill: parent
        radius: window.cornerRadius
        color: root.highlighted ? Qt.alpha(Kirigami.Theme.highlightColor, mouse.containsMouse ? 0.32 : 0.25)
             : mouse.containsMouse && root.enabled ? Qt.alpha(Kirigami.Theme.textColor, mouse.pressed ? 0.18 : 0.10)
             : "transparent"
    }

    Kirigami.Icon {
        anchors.centerIn: parent
        width: Kirigami.Units.iconSizes.small
        height: width
        source: root.iconName
        fallback: root.fallbackName.length > 0 ? root.fallbackName : "unknown"
        isMask: true
        // Un peu adoucie au repos (les icônes symboliques du thème sont
        // épaisses), pleine au survol.
        color: !root.enabled ? Kirigami.Theme.disabledTextColor
             : mouse.containsMouse || root.highlighted ? Kirigami.Theme.textColor
             : Qt.alpha(Kirigami.Theme.textColor, 0.75)
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
    ToolTip.visible: mouse.containsMouse && tooltip.length > 0
    ToolTip.text: tooltip
}
