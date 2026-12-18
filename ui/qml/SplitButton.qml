import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Bouton divisé : deux segments accolés, l'action principale à gauche, une
// flèche à droite (menu), séparés par un petit écart (le fond de la page),
// sans trait ; coins extérieurs arrondis, intérieurs à peine. Chaque segment
// a son fond (plus foncé au survol, pâle s'il est grisé).
Item {
    id: sb
    property string text
    property string iconName
    property string tooltip
    property string arrowTooltip
    // Flèche (menu) affichée ou non.
    property bool hasMenu: true
    // Action principale de la vue : teintée de la couleur d'accent, comme
    // FlatButton.highlighted.
    property bool highlighted: false
    // Action principale seule grisée (rien à faire) : la flèche et son menu
    // restent utilisables.
    property bool mainEnabled: true
    // Au moins une entrée du menu utilisable (les titres de groupe, sans
    // « reason », ne comptent pas) : sinon la flèche est grisée, mais le menu
    // reste ouvrable pour y lire les raisons.
    readonly property bool anyEntryEnabled: {
        for (let i = 0; i < menu.count; ++i) {
            const it = menu.itemAt(i);
            if (it && it.reason !== undefined && it.enabled) return true;
        }
        return false;
    }
    readonly property color base: highlighted ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
    // Entrées du menu : MenuEntry.
    default property alias menuItems: menu.contentData
    signal clicked()

    readonly property int pad: Kirigami.Units.smallSpacing
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    readonly property real radius: window.cornerRadius
    readonly property real innerRadius: 2

    // Fond d'un segment, à plat comme FlatButton : teinté, plus foncé au
    // survol et à l'appui, pâle s'il est grisé.
    function segmentColor(on, active) {
        return Qt.alpha(sb.base, !on || !sb.enabled ? 0.05
                                 : active ? (sb.highlighted ? 0.34 : 0.14)
                                 : (sb.highlighted ? 0.25 : 0.08));
    }

    RowLayout {
        id: row
        spacing: 2
        AbstractButton {
            id: main
            enabled: sb.mainEnabled
            hoverEnabled: true
            implicitWidth: mainRow.implicitWidth + 2 * Kirigami.Units.largeSpacing
            implicitHeight: mainRow.implicitHeight + 2 * sb.pad
            onClicked: sb.clicked()
            background: Rectangle {
                topLeftRadius: sb.radius
                bottomLeftRadius: sb.radius
                topRightRadius: sb.hasMenu ? sb.innerRadius : sb.radius
                bottomRightRadius: sb.hasMenu ? sb.innerRadius : sb.radius
                color: sb.segmentColor(main.enabled, main.hovered || main.pressed)
            }
            contentItem: Item {
                RowLayout {
                    id: mainRow
                    anchors.centerIn: parent
                    spacing: Kirigami.Units.smallSpacing
                    opacity: main.enabled ? 1 : 0.5
                    Kirigami.Icon {
                        visible: sb.iconName.length > 0
                        source: sb.iconName
                        isMask: true
                        color: Kirigami.Theme.textColor
                        implicitWidth: Kirigami.Units.iconSizes.small
                        implicitHeight: implicitWidth
                    }
                    Label { text: sb.text }
                }
            }
            ToolTip.visible: hovered && sb.tooltip.length > 0
            ToolTip.delay: 500
            ToolTip.text: sb.tooltip
        }
        AbstractButton {
            id: arrow
            visible: sb.hasMenu
            hoverEnabled: true
            implicitWidth: Kirigami.Units.iconSizes.small + 2 * sb.pad + 2
            implicitHeight: main.implicitHeight
            // Menu ouvert : un clic sur la flèche le ferme. Le menu se ferme
            // déjà à l'appui (clic hors de lui) : sans ce délai, le relâché
            // le rouvrirait aussitôt.
            onClicked: {
                if (menu.visible) menu.close();
                else if (Date.now() - menu.closedAt > 300) menu.open();
            }
            background: Rectangle {
                topLeftRadius: sb.innerRadius
                bottomLeftRadius: sb.innerRadius
                topRightRadius: sb.radius
                bottomRightRadius: sb.radius
                color: sb.segmentColor(sb.anyEntryEnabled, arrow.hovered || arrow.pressed || menu.visible)
            }
            contentItem: Item {
                Kirigami.Icon {
                    anchors.centerIn: parent
                    opacity: sb.anyEntryEnabled ? 1 : 0.5
                    source: "pan-down-symbolic"
                    isMask: true
                    color: Kirigami.Theme.textColor
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: implicitWidth
                }
            }
            ToolTip.visible: hovered && sb.arrowTooltip.length > 0
            ToolTip.delay: 500
            ToolTip.text: sb.arrowTooltip
        }
    }
    // Aligné à droite sur le bouton, juste dessous. Position liée à la
    // largeur (et non calculée à l'ouverture) : celle-ci, ajustée aux
    // entrées, n'est connue qu'une fois le menu affiché.
    LineMenu {
        id: menu
        x: sb.width - width
        y: sb.height
        property real closedAt: 0
        onClosed: closedAt = Date.now()
    }
}
