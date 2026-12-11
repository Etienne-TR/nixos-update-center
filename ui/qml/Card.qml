import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Bloc titré de la fenêtre.
Frame {
    id: card
    property string title
    property string subtitle
    // Juste après le titre : ✓ ou ? (état, en couleur), sinon une étiquette
    // (ce qui attend).
    property string badge
    readonly property bool badgeIsStatus: badge === "✓" || badge === "?"
    // Étiquette d'état après la pastille (ex. « préparée »), ou rien.
    property string tag
    property color badgeColor: Kirigami.Theme.textColor
    default property alias content: inner.data
    // Assez large pour que le fond de survol des lignes (qui déborde de
    // largeSpacing) garde une marge avec le bord de la carte.
    padding: Kirigami.Units.largeSpacing * 2
    // Section sans cadre (posée sur la page) : pas de marge intérieure,
    // sauf sur les côtés le débord du fond de survol des lignes (comme les
    // listes des autres onglets, sinon coupé par le bord de la page), et
    // au-dessus du titre de quoi séparer les sections sans trait.
    property bool flat: false
    leftPadding: flat ? Kirigami.Units.largeSpacing : padding
    rightPadding: flat ? Kirigami.Units.largeSpacing : padding
    topPadding: flat ? Kirigami.Units.largeSpacing * 2 : padding
    bottomPadding: flat ? 0 : padding
    // À plat, comme le reste : fond légèrement teinté, bordure discrète,
    // arrondi commun.
    background: Rectangle {
        visible: !card.flat
        radius: window.cornerRadius
        color: Qt.alpha(Kirigami.Theme.textColor, 0.03)
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.10)
    }
    // Boutons d'action, alignés à droite sur la ligne du titre.
    property alias actions: actionsRow.data
    // false : seulement la ligne de titre (section sans contenu à montrer).
    property bool bodyVisible: true
    Layout.fillWidth: true

    ColumnLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        // Écart titre-contenu porté par le contenu (topMargin), pour qu'il
        // disparaisse avec lui.
        spacing: 0

        // Ligne de titre : titre (avec ce qui attend, entre parenthèses)
        // et, à droite, les actions, centrées sur le titre seul.
        RowLayout {
            Layout.fillWidth: true
            // Ligne de titre un peu plus haute, même sans bouton.
            Layout.minimumHeight: Kirigami.Units.gridUnit * 2
            visible: card.title.length > 0
            Label {
                text: card.title
                font.bold: true
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
            }
            // ✓ et ? : état, en couleur. Sinon ce qui attend (« 2 à
            // installer »…) : étiquette teintée de badgeColor.
            Label {
                visible: card.badgeIsStatus
                text: card.badge
                color: card.badgeColor
                font.bold: true
            }
            Tag {
                visible: card.badge.length > 0 && !card.badgeIsStatus
                text: card.badge
                tinted: true
                tint: card.badgeColor
            }
            Tag {
                visible: card.tag.length > 0
                text: card.tag
            }
            Item { Layout.fillWidth: true }
            RowLayout {
                id: actionsRow
                spacing: Kirigami.Units.smallSpacing
            }
        }
        // Sous le titre, la date (vérifiée, installée…) : remontée vers le
        // titre (la ligne de titre a la hauteur des boutons), plus d'air
        // dessous avant le contenu.
        Label {
            id: subtitleLabel
            visible: card.title.length > 0 && card.subtitle.length > 0
            Layout.fillWidth: true
            Layout.topMargin: -Kirigami.Units.smallSpacing
            text: card.subtitle
            opacity: 0.6
            elide: Text.ElideRight
        }
        ColumnLayout {
            id: inner
            // Rien à afficher (section à jour) : pas d'espace vide. La
            // hauteur suit le contenu : sans ligne visible, elle est nulle
            // et l'écart sous le titre disparaît aussi ; bodyVisible sert
            // seulement à masquer un contenu qui serait visible.
            visible: card.bodyVisible
            Layout.fillWidth: true
            Layout.topMargin: implicitHeight > 0 && card.title.length > 0
                ? (subtitleLabel.visible ? Kirigami.Units.largeSpacing : Kirigami.Units.smallSpacing) : 0
            // Pas d'espace entre les lignes : même pas que les listes des
            // autres onglets (la hauteur de ligne suffit).
            spacing: 0
        }
    }
}
