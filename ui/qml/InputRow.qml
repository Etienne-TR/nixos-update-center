import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Une entrée du flake : nom, versions ou dates (tronquées si trop longues,
// texte complet au survol). Ligne cliquable (fond léger au survol) : un clic
// ouvre sa fiche, avec ses actions en bas (Adopter pour une entrée en ligne,
// changements sur GitHub).
ClickableRow {
    id: row
    required property var input
    property string label: ""
    property string url: ""
    // Entrée en ligne : le menu propose aussi « Adopter ».
    property bool updatable: false
    // Entrée adoptée, pas encore installée : « Annuler l'adoption ».
    property bool adopted: false
    // Étiquette d'état après le nom (« adoptée », « disponible »), ou rien.
    property string status: ""
    // Cliquable seulement s'il y a une action (lien, adoption).
    clickable: row.url.length > 0 || row.updatable || row.adopted
    // Fiche de l'entrée : versions, commits, révisions, et ses actions.
    onClicked: {
        const i = row.input, short = r => r ? r.slice(0, 12) : "?";
        const lines = [row.label];
        if (i.from && i.from.rev) lines.push("Révision : " + short(i.from.rev) + " → " + short(i.to.rev));
        else if (i.to && i.to.rev) lines.push("Révision : " + short(i.to.rev));
        if (i.to && i.to.owner) lines.push("Dépôt : " + i.to.owner + "/" + i.to.repo);
        if (i.build === "failure") lines.push("Build GitHub Actions : échoué");
        else if (i.build === "running") lines.push("Build GitHub Actions : en cours");
        else if (i.build === "success") lines.push("Build GitHub Actions : réussi");
        const actions = [];
        // Voir d'abord, adopter ensuite (action principale près de Fermer).
        if (row.url.length > 0) actions.push({ text: "Voir les changements ↗", run: () => Qt.openUrlExternally(row.url) });
        // Action principale selon l'état : Adopter si une version plus
        // récente est en ligne, sinon Annuler l'adoption.
        if (row.adopted) actions.push({ text: "Annuler l'adoption", icon: "edit-undo-symbolic", main: !row.updatable,
                                         enabled: window.idle(["run", "prebuild"]), run: () => backend.unadopt(i.name) });
        if (row.updatable) actions.push({ text: "Adopter l'entrée", icon: "media-playback-start-symbolic", main: true, enabled: window.idle(["run"]), run: () => backend.updateInput(i.name) });
        window.showInfo(i.name, lines.filter(x => x).join("\n"), actions);
    }

    Label {
        id: name
        text: row.input.name
    }
    // « adoptée » en couleur (étape franchie, comme « actuelle » dans
    // Versions installées), « disponible » neutre.
    Tag {
        visible: row.status.length > 0
        text: row.status
        tinted: row.status === "adoptée"
        tint: Kirigami.Theme.positiveTextColor
    }
    // Les GitHub Actions de cette version ont échoué (dernière exécution de
    // chaque workflow sur le commit).
    Tag {
        visible: row.input.build === "failure"
        text: "build échoué"
        tinted: true
        tint: Kirigami.Theme.negativeTextColor
        HoverHandler { id: failedHover }
        ToolTip.visible: failedHover.hovered
        ToolTip.text: "Les GitHub Actions de cette version ont échoué"
    }
    Label {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        opacity: 0.7  // même retrait que les dates des fichiers
        elide: Text.ElideMiddle
        text: row.label
        ToolTip.visible: truncated && row.hovered
        ToolTip.text: row.label
    }
}
