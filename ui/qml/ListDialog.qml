import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Fenêtre d'une liste à consulter (paquets, fichiers…), sur le modèle de
// celle des versions : titre en tête, lignes de liste, « Fermer » en bas ;
// hauteur ajustée à la liste, défilement au-delà de la fenêtre.
Dialog {
    id: dlg
    property string heading
    property alias model: list.model
    // Une ligne : ClickableRow (clickable: false), avec modelData.
    property alias delegate: list.delegate
    // Largeur d'une ligne, pour le délégué (marges et barre de défilement).
    readonly property real rowWidth: list.width - Kirigami.Units.gridUnit - 2 * Kirigami.Units.largeSpacing

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: window.dialogWidth
    height: Math.min(window.largeDialogHeight,
                     implicitHeaderHeight + implicitFooterHeight + topPadding + bottomPadding + list.contentHeight)
    padding: Kirigami.Units.largeSpacing * 2
    topPadding: Kirigami.Units.largeSpacing
    header: Label {
        text: dlg.heading
        font.weight: 650
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
        padding: Kirigami.Units.largeSpacing * 2
        bottomPadding: 0
        elide: Text.ElideRight
    }
    contentItem: ListView {
        id: list
        // Marge gauche dans la vue : le fond de survol des lignes y déborde
        // sans être coupé.
        leftMargin: Kirigami.Units.largeSpacing
        implicitHeight: contentHeight
        clip: true
        ScrollBar.vertical: FlatScrollBar {}
    }
    footer: RowLayout {
        Item { Layout.fillWidth: true }
        FlatButton {
            text: "Fermer"
            Layout.rightMargin: Kirigami.Units.largeSpacing * 2
            Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
            onClicked: dlg.close()
        }
    }
}
