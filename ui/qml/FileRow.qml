import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Ligne d'un fichier de la config : le nom en avant, son dossier en grisé,
// puis le détail (nouveau, renommé, date…).
ClickableRow {
    id: frow
    property string path
    property string detail
    readonly property int slash: path.lastIndexOf("/")
    clickable: false
    Label {
        Layout.minimumWidth: 0
        elide: Text.ElideMiddle
        text: frow.path.slice(frow.slash + 1)
    }
    Label {
        visible: frow.slash >= 0
        Layout.minimumWidth: 0
        elide: Text.ElideMiddle
        opacity: 0.5
        text: frow.path.slice(0, Math.max(frow.slash, 0))
    }
    Label {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        elide: Text.ElideRight
        opacity: 0.7
        text: frow.detail
    }
}
