import QtQuick
import QtQuick.Controls

// ScrollView aux barres à plat. Remplacer les barres d'un ScrollView oblige
// à les placer soi-même : sans cela Qt les laisse en haut à gauche, à leur
// taille minimale (un point).
ScrollView {
    id: view
    ScrollBar.vertical: FlatScrollBar {
        parent: view
        x: view.mirrored ? 0 : view.width - width
        y: view.topPadding
        height: view.availableHeight
    }
    ScrollBar.horizontal: FlatScrollBar {
        parent: view
        x: view.leftPadding
        y: view.height - height
        width: view.availableWidth
    }
}
