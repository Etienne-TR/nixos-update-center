import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Une entrée directe du flake, en carte de deux lignes : le nom et ses
// étiquettes, puis ce qui change (ou la date, à jour). Cette deuxième ligne est
// à la couleur d'accent tant que rien n'est installé ; s'y ajoutent, et se
// cumulent : un rond en haut à droite, une version en ligne à adopter ; un fond
// gris, adoptée, à installer (compté dans le titre de la section). Le survol ne
// touche que le contour, pour ne pas ressembler à une adoption. Un clic ouvre
// sa fiche, avec le détail et les actions.
Item {
    id: row
    required property var input
    // Deuxième ligne de la carte ; titre et sous-titre de la fiche.
    property string summary: ""
    property string headline: ""
    property string subline: ""
    property string url: ""
    // Source de l'entrée dans flake.lock (propriétaire, dépôt, révision, date).
    property var base: ({})
    // Entrée personnelle (dépôt du même propriétaire que la config) : ses
    // workflows GitHub sont suivis ; actions = leur état (null : inconnu).
    property bool own: false
    property var actions: null
    // État des workflows, pour une entrée personnelle seulement (ceux d'un
    // dépôt tiers ne se corrigent pas d'ici) ; "" : rien à montrer.
    // Un workflow lancé d'ici : « en cours » jusqu'à sa fin, avant même que
    // GitHub le montre.
    readonly property bool followed: backend.followed.indexOf(input.name) >= 0
    readonly property string ci: !own ? "" : followed ? "running"
                               : !actions ? "unknown" : actions.state === "none" ? "" : actions.state
    // La fiche ouverte sur cette entrée suit ce changement d'état.
    onFollowedChanged: if (window.openEntry === input.name) Qt.callLater(row.clicked)
    readonly property var repo: (input.to && input.to.owner) ? input.to : base
    readonly property bool github: (base.type || (input.to || {}).type) === "github" && !!repo.owner
    // Entrée en ligne : le menu propose aussi « Adopter ».
    property bool updatable: false
    // Entrée adoptée, pas encore installée : « Annuler l'adoption ».
    property bool adopted: false
    readonly property bool current: !updatable && !adopted
    // Installation en cours (système ou Home Manager) : elle emporte les
    // entrées adoptées ; l'adoption d'une autre entrée ne les touche pas.
    readonly property bool installing: backend.run.active === true
        && (backend.run.parts || []).some(p => p.id === "system" || p.id === "home")
    // Une action est en cours sur elle : son état affiché n'est pas à jour.
    readonly property bool working: backend.busy.indexOf(input.name) >= 0
        || (backend.busy.indexOf("*online") >= 0 && updatable)
        || (backend.busy.indexOf("*adopted") >= 0 && adopted) || (adopted && installing)
    // Fond gris : l'état visé par l'action en cours, sans attendre sa fin.
    readonly property bool filled: backend.busy.indexOf("*adopted") >= 0 ? false
        : backend.busy.indexOf("*online") >= 0 && updatable ? true
        : backend.adopting[input.name] !== undefined ? backend.adopting[input.name] : adopted
    onWorkingChanged: if (window && window.openEntry === input.name) Qt.callLater(row.clicked)
    // Construction de cette entrée en cours ici (préparation ou mise à jour),
    // d'après le nom des paquets en cours (« nom-version », ou « nom_version »
    // pour l'archive téléchargée).
    readonly property bool building: {
        const n = input.name;
        const named = b => (b.name || "") === n || (b.name || "").startsWith(n + "-")
                           || (b.name || "").startsWith(n + "_");
        return [].concat((backend.prebuild || {}).building || [], (backend.build || {}).building || []).some(named);
    }
    // Adoptée et préparée : la préparation a construit exactement la
    // génération de la configuration actuelle, ce paquet compris, même sans
    // aucun cache (input.binary ne le voit pas : il cherche le paquet
    // construit avec le nixpkgs de l'entrée, pas avec celui de la config).
    readonly property bool prepared: {
        const a = (backend.pending || {}).apply || {};
        return adopted && !updatable && (a.system || {}).built === true && (a.home || {}).built === true;
    }
    // La préparation peut finir pendant que la fiche est ouverte.
    onPreparedChanged: if (window.openEntry === input.name) Qt.callLater(row.clicked)
    signal clicked()
    // Les cartes sont recréées quand les données changent : la fiche ouverte
    // sur cette entrée en reprend les nouvelles.
    // (window manque si la carte est déjà détruite au moment de l'appel.)
    Component.onCompleted: Qt.callLater(() => { if (window && window.openEntry === input.name) row.clicked(); })
    // Nouvelle version en ligne : un rond à la couleur d'accent (les couleurs
    // « neutre » et « positive » de certains thèmes se confondent).
    readonly property bool news: updatable && !working
    // Largeur où tout le texte tient : elle fixe le nombre de colonnes.
    implicitWidth: column.implicitWidth + 2 * column.anchors.margins
    implicitHeight: column.implicitHeight + 2 * column.anchors.margins
    Layout.fillWidth: true
    Layout.fillHeight: true
    // Même largeur pour toutes les cartes, quel que soit leur texte.
    Layout.preferredWidth: 1
    Layout.minimumWidth: 0
    // Fiche de l'entrée (InputSheet).
    onClicked: {
        // Les mêmes deux lignes pour toutes les entrées.
        const i = row.input;
        const plain = Kirigami.Theme.textColor, bad = Kirigami.Theme.negativeTextColor,
              busy = Kirigami.Theme.neutralTextColor, good = Kirigami.Theme.positiveTextColor;
        const word = { success: "réussi", failure: "échoué", running: "en cours", unknown: "indisponible" };
        const site = row.github ? "https://github.com/" + row.repo.owner + "/" + row.repo.repo : "";
        // Ligne « Workflow » : ses workflows, pour une entrée personnelle.
        // Partout : « aucun » quand la ligne s'applique et qu'il n'y a rien,
        // « — » quand elle ne s'applique pas à l'entrée.
        let actions = { label: "Workflow", color: plain, text: row.own ? "aucun" : "—" };
        if (row.ci !== "") {
            // Le workflow qui compte : en échec, sinon en cours, sinon le dernier.
            const list = row.actions ? (row.actions.workflows || []).slice() : [];
            const rank = w => w.state === "failure" ? 2 : w.state === "running" ? 1 : 0;
            const run = list.sort((a, b) => rank(b) - rank(a) || Date.parse(b.time) - Date.parse(a.time))[0];
            // Lancement à la main, s'il en existe un et qu'aucun ne tourne.
            const manual = row.ci === "running" ? undefined : list.find(w => w.dispatch === true);
            actions = { label: "Workflow", color: row.ci === "failure" ? bad : row.ci === "running" ? busy : plain,
                text: word[row.ci] || row.ci,
                url: run && run.url ? run.url : site ? site + "/actions" : "",
                link: run && run.url ? "Voir le workflow" : "Voir les workflows",
                refresh: i.name,
                launch: manual ? [i.name, row.repo.owner, row.repo.repo, manual.path.split("/").pop()] : null };
            if (!row.followed && run && run.time) actions.text += " · " + window.when(Date.parse(run.time) / 1000);
        }
        // Binaire : son état seul. Cache : son nom seul (celui qui a la
        // version à adopter, à défaut celui qui sert l'entrée).
        const host = u => (u || "").replace(/^[a-z]+:\/\//, "").replace(/[\/?].*$/, "");
        // « état · endroit » (cette machine, par son nom, ou le cache) ;
        // installé va de soi sur la machine.
        const binary = { label: "Binaire", color: plain, text: "—" };
        // Sans paquet principal, ni binaire ni cache.
        const packaged = row.current ? row.base.package !== false : !!i.binary;
        if (!packaged) binary.text = "—";
        else if (row.current) binary.text = "installé";
        else if (row.building) Object.assign(binary, { text: "en construction · " + backend.host, color: busy });
        else if (row.prepared) Object.assign(binary, { text: "prêt · " + backend.host, color: good });
        else if (i.binary === "cached")
            Object.assign(binary, { text: "prêt · " + (i.local === true ? backend.host : "cache"), color: good });
        else if (i.binary === "missing") binary.text = "à construire · " + backend.host;
        const cache = { label: "Cache", color: plain, text: host(i.cache) || host(row.base.cache) || (packaged ? "aucun" : "—") };
        const origin = { label: "Dépôt", color: plain, link: "Voir le dépôt", url: site,
                         text: row.repo && row.repo.owner ? row.repo.owner + "/" + row.repo.repo : row.base.type || "—" };
        // Titres des nouveaux commits, une ligne chacun, sous le dépôt.
        const titles = row.current ? [] : i.subjects || [];
        const commits = (titles.length ? titles : [row.current ? "aucun" : "indisponible"]).map(
            (t, k) => ({ label: k ? "" : "Commits", color: plain, text: t }));
        // Les mêmes lignes pour toutes les fiches, « — » quand il n'y a rien.
        const facts = [origin, ...commits, cache, binary, actions];
        window.showInput({
            name: i.name, headline: row.headline, subline: row.subline, facts: facts,
            changes: row.url,
            updatable: row.updatable, adopted: row.adopted, working: row.working,
            // Retour à la révision précédente de flake.lock (à installer,
            // comme une adoption).
            rollback: !row.github ? null : install => window.ask("Révision précédente de " + i.name,
                "flake.lock reprend, pour cette entrée, sa révision précédente (celle d'avant la version installée). "
                + (install ? "Le système et Home Manager sont ensuite basculés, avec tout ce qui attend déjà d'être installé."
                           : "Reste à l'installer, comme une adoption ; « Annuler l'adoption » l'annule."),
                () => backend.rollbackInput(i.name, install),
                install ? "Revenir et installer" : "Revenir sans installer") });
    }

    Rectangle {
        anchors.fill: parent
        radius: window.cornerRadius * 2
        color: Qt.alpha(Kirigami.Theme.textColor, row.filled ? 0.09 : 0)
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, mouse.containsMouse ? 0.4 : row.filled ? 0.22 : 0.12)
    }
    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: 0
        RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Label {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: row.input.name
            }
            Tag {
                visible: row.building
                text: "construction en cours"
                tinted: true
                tint: Kirigami.Theme.neutralTextColor
            }
            // Workflow échoué (dernière exécution de chaque workflow sur la
            // branche principale du dépôt).
            Tag {
                visible: row.ci === "failure"
                text: "workflow échoué"
                tinted: true
                tint: Kirigami.Theme.negativeTextColor
                HoverHandler { id: failedHover }
                ToolTip.visible: failedHover.hovered
                ToolTip.text: "Un workflow du dépôt a échoué sur sa branche principale"
            }
            // Un workflow GitHub Actions n'a pas fini de s'exécuter.
            Tag {
                visible: row.ci === "running"
                text: "workflow en cours"
                tinted: true
                tint: Kirigami.Theme.neutralTextColor
                HoverHandler { id: runningHover }
                ToolTip.visible: runningHover.hovered
                ToolTip.text: "Un workflow du dépôt est en cours d'exécution"
            }
            // Entrée personnelle dont le statut n'a pas pu être lu : on ne le tait pas.
            Tag {
                visible: row.ci === "unknown"
                text: "workflow ?"
                HoverHandler { id: unknownHover }
                ToolTip.visible: unknownHover.hovered
                ToolTip.text: "Statut des workflows indisponible (réseau ou limite de l'API GitHub)"
            }
            // Adoptée : « binaire prêt » une fois préparée sur la machine.
            // Pour une version en ligne : le binaire est-il déjà téléchargeable d'un
            // cache (« binaire prêt ») ? Sinon, seule une entrée qu'un cache sert
            // d'habitude est signalée (« pas encore en cache ») : attendre évite de
            // compiler. Sans cache, rien à attendre, donc pas d'étiquette.
            Tag {
                readonly property bool ready: row.prepared || row.input.binary === "cached"
                visible: row.prepared || (row.updatable && (row.input.binary === "cached"
                         || (row.input.binary === "missing" && row.input.hasCache === true)))
                text: ready ? "binaire prêt" : "pas encore en cache"
                tinted: ready
                tint: Kirigami.Theme.positiveTextColor
                HoverHandler { id: binaryHover }
                ToolTip.visible: binaryHover.hovered
                ToolTip.text: row.prepared
                    ? "Déjà construit sur cette machine : reste à installer"
                    : row.input.binary === "cached"
                    ? "Le binaire est téléchargeable depuis un cache : pas de compilation"
                    : "Un cache sert d'habitude cette entrée, pas encore cette version : l'adopter maintenant la compilerait ici"
            }
            // Nouvelle version : une forme en plus de la couleur, au coin.
            Rectangle {
                visible: row.news
                implicitWidth: Math.round(Kirigami.Units.gridUnit * 0.45)
                implicitHeight: implicitWidth
                radius: width / 2
                color: Kirigami.Theme.activeTextColor
            }
            // Action en cours sur l'entrée : à la place du rond, sans rien
            // changer au reste de la carte.
            BusyIndicator {
                visible: row.working
                running: visible
                padding: 0
                // À peine plus grand que le rond qu'il remplace.
                implicitWidth: Math.round(Kirigami.Units.gridUnit * 0.6)
                implicitHeight: implicitWidth
            }
        }
        Label {
            Layout.fillWidth: true
            elide: Text.ElideRight
            // En couleur tant que ce n'est pas installé, adoptée ou non.
            color: row.current ? Kirigami.Theme.textColor : Kirigami.Theme.activeTextColor
            opacity: row.current ? 0.65 : 1
            text: row.summary
        }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: row.clicked()
    }
}
