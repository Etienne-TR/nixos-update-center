import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Une entrée directe du flake : nom, versions ou dates (tronquées si trop
// longues, texte complet au survol). Ligne cliquable (fond léger au survol) :
// un clic ouvre sa fiche, avec ses actions en bas (dépôt et workflows sur
// GitHub, retour à la révision précédente, adoption).
ClickableRow {
    id: row
    required property var input
    property string label: ""
    property string url: ""
    // Source de l'entrée dans flake.lock (propriétaire, dépôt, révision, date).
    property var base: ({})
    // Entrée personnelle (dépôt du même propriétaire que la config) : ses
    // workflows GitHub sont suivis ; actions = leur état (null : inconnu).
    property bool own: false
    property var actions: null
    // État à montrer : workflows du dépôt pour une entrée personnelle, sinon
    // GitHub Actions du commit à adopter.
    readonly property string ci: own ? (actions ? actions.state : "unknown") : (input.build || "")
    readonly property var repo: (input.to && input.to.owner) ? input.to : base
    readonly property bool github: (base.type || (input.to || {}).type) === "github" && !!repo.owner
    // Entrée en ligne : le menu propose aussi « Adopter ».
    property bool updatable: false
    // Entrée adoptée, pas encore installée : « Annuler l'adoption ».
    property bool adopted: false
    // Étiquette d'état après le nom (« adoptée », « disponible »), ou rien.
    property string status: ""
    clickable: true
    // Fiche de l'entrée : versions, commits, révisions, et ses actions.
    onClicked: {
        const i = row.input, short = r => r ? r.slice(0, 12) : "?";
        const stateText = { success: "réussi", failure: "échoué", running: "en cours", other: "sans résultat" };
        const lines = [row.label];
        if (i.from && i.from.rev) lines.push("Révision : " + short(i.from.rev) + " → " + short(i.to.rev));
        else if (i.to && i.to.rev) lines.push("Révision : " + short(i.to.rev));
        else if (row.base.rev) lines.push("Révision : " + short(row.base.rev));
        if (row.repo && row.repo.owner) lines.push("Dépôt : " + row.repo.owner + "/" + row.repo.repo);
        if (row.own) {
            const a = row.actions;
            if (!a) lines.push("Workflows GitHub : statut indisponible (réseau ou limite de l'API)");
            else if (a.state === "none") lines.push("Workflows GitHub : aucun");
            else {
                lines.push("Workflows GitHub (branche principale) : " + stateText[a.state]);
                for (const w of a.workflows || [])
                    lines.push("  · " + w.name + " : " + (stateText[w.state] || w.state)
                               + (w.time ? " (" + window.when(Date.parse(w.time) / 1000) + ")" : ""));
            }
        } else if (i.build === "failure") lines.push("GitHub Actions : échoué");
        else if (i.build === "running") lines.push("GitHub Actions : en cours");
        else if (i.build === "success") lines.push("GitHub Actions : réussi");
        if (i.binary === "cached") lines.push("Binaire : prêt (cache ou magasin local)");
        else if (i.binary === "missing") lines.push(i.hasCache
            ? "Binaire : pas encore dans son cache, serait compilé localement maintenant"
            : "Binaire : dans aucun cache, sera compilé localement");
        const actions = [];
        const site = "https://github.com/" + (row.repo.owner || "") + "/" + (row.repo.repo || "");
        // Voir d'abord, agir ensuite (action principale près de Fermer).
        if (row.github) actions.push({ text: "Dépôt ↗", run: () => Qt.openUrlExternally(site) });
        if (row.github && row.own) actions.push({ text: "Workflows ↗", run: () => Qt.openUrlExternally(site + "/actions") });
        if (row.url.length > 0) actions.push({ text: "Changements ↗", run: () => Qt.openUrlExternally(row.url) });
        // Retour à la révision précédente de flake.lock (à installer, comme
        // une adoption).
        if (row.github) actions.push({ text: "Révision précédente", icon: "go-previous-symbolic",
            enabled: window.idle(["run", "prebuild"]),
            run: () => window.ask("Révision précédente de " + i.name,
                "flake.lock reprend, pour cette entrée, sa révision précédente (celle d'avant la dernière mise à jour committée). "
                + "Reste à l'installer, comme une adoption ; « Annuler l'adoption » l'annule.",
                () => backend.rollbackInput(i.name), "Revenir en arrière") });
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
    // Entrée personnelle : ses workflows sont suivis.
    Tag {
        visible: row.own
        text: "perso"
        ToolTip.visible: ownHover.hovered
        ToolTip.text: "Dépôt à toi : ses workflows GitHub sont suivis"
        HoverHandler { id: ownHover }
    }
    // Workflow GitHub Actions échoué (dernière exécution de chaque workflow :
    // sur la branche principale du dépôt pour une entrée personnelle, sur le
    // commit à adopter sinon).
    Tag {
        visible: row.ci === "failure"
        text: "workflow échoué"
        tinted: true
        tint: Kirigami.Theme.negativeTextColor
        HoverHandler { id: failedHover }
        ToolTip.visible: failedHover.hovered
        ToolTip.text: row.own ? "Un workflow du dépôt a échoué sur sa branche principale"
                              : "Un workflow GitHub Actions de cette version a échoué"
    }
    // Un workflow GitHub Actions n'a pas fini de s'exécuter.
    Tag {
        visible: row.ci === "running"
        text: "workflow en cours"
        tinted: true
        tint: Kirigami.Theme.neutralTextColor
        HoverHandler { id: runningHover }
        ToolTip.visible: runningHover.hovered
        ToolTip.text: row.own ? "Un workflow du dépôt est en cours d'exécution"
                              : "Un workflow GitHub Actions de cette version est en cours d'exécution"
    }
    // Entrée personnelle dont le statut n'a pas pu être lu : on ne le tait pas.
    Tag {
        visible: row.ci === "unknown"
        text: "workflow ?"
        HoverHandler { id: unknownHover }
        ToolTip.visible: unknownHover.hovered
        ToolTip.text: "Statut des workflows indisponible (réseau ou limite de l'API GitHub)"
    }
    // Pour une version en ligne : le binaire est-il déjà téléchargeable d'un
    // cache (« build prêt ») ? Sinon, seule une entrée qu'un cache sert
    // d'habitude est signalée (« pas encore en cache ») : attendre évite de
    // compiler. Sans cache, rien à attendre, donc pas d'étiquette.
    Tag {
        visible: row.updatable && (row.input.binary === "cached"
                                   || (row.input.binary === "missing" && row.input.hasCache === true))
        text: row.input.binary === "cached" ? "build prêt" : "pas encore en cache"
        tinted: row.input.binary === "cached"
        tint: Kirigami.Theme.positiveTextColor
        HoverHandler { id: binaryHover }
        ToolTip.visible: binaryHover.hovered
        ToolTip.text: row.input.binary === "cached"
            ? "Le binaire est téléchargeable depuis un cache : pas de compilation"
            : "Un cache sert d'habitude cette entrée, pas encore cette version : l'adopter maintenant la compilerait ici"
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
