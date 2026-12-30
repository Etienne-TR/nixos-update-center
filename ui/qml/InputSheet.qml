import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Fiche d'une entrée du flake : ce qui change (version, retard), l'état des
// workflows et du binaire, les derniers commits, puis les actions. Fermée par
// « Fermer », Échap ou un clic à côté.
Dialog {
    id: sheet
    // Instantané de la carte cliquée (elle est recréée à chaque recherche) :
    // { name, headline, subline, facts: [{label, text, color, url, link, launch}],
    //   changes, updatable, adopted, rollback(install) (null hors GitHub) }.
    property var entry: ({})
    function show(e) { entry = e; shown = true; open(); }
    // Faux dès le début de la fermeture (« visible » le reste pendant le
    // fondu) : une carte recréée à ce moment ne doit pas rouvrir la fiche.
    property bool shown: false
    onAboutToHide: shown = false
    function act(run) { close(); run(); }
    // Action en cours sur l'entrée : boutons grisés jusqu'à son état final.
    readonly property bool working: entry.working === true

    x: Math.round((parent.width - width) / 2)
    // Même hauteur de départ que les autres fiches.
    y: Math.round(parent.height * 0.22)
    modal: true
    width: Math.min(Math.max(window.dialogWidth, contentItem.implicitWidth + leftPadding + rightPadding),
                    parent.width - Kirigami.Units.largeSpacing * 2)
    padding: Kirigami.Units.largeSpacing * 2

    component Link: AbstractButton {
        id: link
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        property color tint: Kirigami.Theme.linkColor
        contentItem: Label {
            text: link.text
            color: link.tint
            font.underline: link.hovered || link.visualFocus
            opacity: link.enabled ? 1 : 0.4
        }
    }
    contentItem: ColumnLayout {
        spacing: Kirigami.Units.smallSpacing
        // Nom de l'entrée, suivi de l'indicateur d'une action en cours (le même
        // que sur sa carte).
        RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Label {
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                opacity: 0.7
                text: sheet.entry.name || ""
            }
            BusyIndicator {
                visible: sheet.working
                running: visible
                padding: 0
                implicitWidth: Math.round(Kirigami.Units.gridUnit * 0.6)
                implicitHeight: implicitWidth
            }
            Item { Layout.fillWidth: true }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            font.weight: 650
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.35
            text: sheet.entry.headline || ""
        }
        RowLayout {
            spacing: Kirigami.Units.largeSpacing * 2
            Label {
                visible: text.length > 0
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                opacity: 0.7
                text: sheet.entry.subline || ""
            }
            Link {
                visible: !!sheet.entry.changes
                text: "Voir les changements ↗"
                onClicked: Qt.openUrlExternally(sheet.entry.changes)
            }
        }
        // Workflows et binaire : « nom : état », en deux colonnes.
        GridLayout {
            visible: (sheet.entry.facts || []).length > 0
            Layout.topMargin: Kirigami.Units.largeSpacing
            columns: 2
            columnSpacing: Kirigami.Units.largeSpacing * 2
            rowSpacing: Kirigami.Units.smallSpacing / 2
            Repeater {
                model: sheet.entry.facts || []
                Label {
                    required property var modelData
                    required property int index
                    Layout.row: index
                    Layout.column: 0
                    opacity: 0.6
                    text: modelData.label
                }
            }
            Repeater {
                model: sheet.entry.facts || []
                RowLayout {
                    id: fact
                    required property var modelData
                    required property int index
                    Layout.row: index
                    Layout.column: 1
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing * 2
                    Label {
                        // Un long titre de commit est coupé, sans élargir la
                        // fiche.
                        Layout.maximumWidth: window.dialogWidth * 0.75
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: fact.modelData.color
                        text: fact.modelData.text
                    }
                    Link {
                        visible: !!fact.modelData.url
                        text: (fact.modelData.link || "") + " ↗"
                        onClicked: Qt.openUrlExternally(fact.modelData.url)
                    }
                    Item { Layout.fillWidth: true }
                }
            }
            // Actualiser, et lancer le workflow (des boutons : elles agissent, les liens
            // ouvrent une page).
            RowLayout {
                id: workflow
                readonly property var fact: (sheet.entry.facts || []).find(f => !!f.refresh) || null
                // Sous la valeur de la dernière ligne (le workflow).
                Layout.row: (sheet.entry.facts || []).length
                Layout.column: 1
                Layout.topMargin: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing
                FlatButton {
                    // Nouvelle version de cette entrée, et ses workflows.
                    text: "Actualiser"
                    enabled: !!sheet.entry.name && !sheet.working
                    onClicked: backend.refreshInput(sheet.entry.name)
                }
                FlatButton {
                    text: "Relancer"
                    enabled: !!(workflow.fact && workflow.fact.launch)
                    onClicked: { backend.runWorkflow(...workflow.fact.launch); }
                }
            }
        }
        // Les mêmes boutons dans toutes les fiches : une action indisponible
        // est grisée, jamais retirée ni remplacée.
        RowLayout {
            Layout.topMargin: Kirigami.Units.largeSpacing * 2
            spacing: Kirigami.Units.smallSpacing
            Item { Layout.fillWidth: true }
            // Comme les autres fiches : « Fermer » avant les actions.
            FlatButton {
                text: "Fermer"
                onClicked: sheet.close()
            }
            FlatButton {
                text: "Annuler l'adoption"
                enabled: !sheet.working && sheet.entry.adopted === true && window.idle(["run", "prebuild"])
                onClicked: sheet.act(() => backend.unadopt(sheet.entry.name))
            }
            // Un seul bouton : adopter la version en ligne, sans installer ; les
            // variantes dans le menu de la flèche.
            SplitButton {
                highlighted: true
                iconName: "media-playback-start-symbolic"
                text: "Adopter sans installer"
                mainEnabled: !sheet.working && sheet.entry.updatable === true && window.idle(["run"])
                onClicked: sheet.act(() => backend.updateInput(sheet.entry.name))
                // Les sections disent sur quelle version porte chaque ligne.
                MenuDivider { title: "Dernière version" }
                // Installer emporte aussi ce qui attend déjà (config, adoptions) ;
                // une entrée déjà adoptée n'a plus qu'à être installée.
                MenuEntry {
                    text: "Adopter et installer"
                    enabled: !sheet.working && (sheet.entry.updatable === true || sheet.entry.adopted === true)
                             && window.idle(["run", "prebuild"])
                    reason: sheet.entry.updatable === true || sheet.entry.adopted === true
                            ? "action en cours" : "rien à adopter"
                    onTriggered: sheet.act(() => backend.startUpdate(sheet.entry.updatable === true
                        ? ["--input", sheet.entry.name, "system", "home"] : ["system", "home"]))
                }
                MenuEntry {
                    text: "Adopter et préparer"
                    enabled: !sheet.working && sheet.entry.updatable === true && window.idle(["run", "prebuild"])
                    reason: sheet.entry.updatable === true ? "action en cours" : "rien à adopter"
                    onTriggered: sheet.act(() => backend.startPrebuild(["--input", sheet.entry.name, "--nix"]))
                }
                MenuDivider { title: "Version précédente" }
                MenuEntry {
                    text: "Revenir et installer"
                    enabled: !sheet.working && !!sheet.entry.rollback && window.idle(["run", "prebuild"])
                    reason: sheet.entry.rollback ? "action en cours" : "dépôt hors GitHub"
                    onTriggered: sheet.act(() => sheet.entry.rollback(true))
                }
                MenuEntry {
                    text: "Revenir sans installer"
                    enabled: !sheet.working && !!sheet.entry.rollback && window.idle(["run", "prebuild"])
                    reason: sheet.entry.rollback ? "action en cours" : "dépôt hors GitHub"
                    onTriggered: sheet.act(() => sheet.entry.rollback(false))
                }
            }
        }
    }
}
