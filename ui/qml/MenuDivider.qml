import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami

// Petit titre d'un groupe d'entrées d'un menu (Préparation, Installation,
// Annulation), aligné sur le texte des entrées ; pas cliquable. Une entrée
// désactivée plutôt qu'un MenuSeparator : celui-ci n'était pas affiché en
// tête de menu.
MenuItem {
    id: div
    property string title
    enabled: false
    leftPadding: Kirigami.Units.largeSpacing * 1.5
    rightPadding: Kirigami.Units.largeSpacing * 1.5
    // Hauteur portée par le contenu (le style ne tenait pas compte des
    // marges haut et bas d'une entrée désactivée) : de l'air au-dessus du
    // titre, peu dessous, près de son groupe.
    topPadding: 0
    bottomPadding: 0
    implicitHeight: contentItem.implicitHeight
    contentItem: Item {
        implicitWidth: titleLabel.implicitWidth
        implicitHeight: titleLabel.implicitHeight + Kirigami.Units.smallSpacing * 2.5
        Label {
            id: titleLabel
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Kirigami.Units.smallSpacing * 0.5
            text: div.title
            // Petites capitales espacées : un en-tête de groupe, pas une
            // entrée (même grisée).
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.weight: 600
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1
            color: Kirigami.Theme.textColor
            opacity: 0.7
        }
    }
    background: Item {}
}
