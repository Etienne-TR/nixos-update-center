import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Ligne qui ouvre une liste dans une fenêtre (paquets, fichiers déjà
// installés…) : résumé, détail grisé ; cliquable comme les autres lignes
// (fond au survol), sans signe à part.
ClickableRow {
    id: orow
    property string text
    property string detail
    Label { text: orow.text }
    Label {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        elide: Text.ElideRight
        opacity: 0.6
        text: orow.detail
    }
}
