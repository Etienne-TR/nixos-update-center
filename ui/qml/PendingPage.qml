import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Ce qui attend d'être installé : à plat et défilant, chaque domaine
// (entrées du flake, NixOS et Home Manager, Flatpaks) avec sa préparation et
// son installation. L'ensemble (tout installer, tout vérifier) est dans la
// barre d'action en bas de la fenêtre (Main.qml).
Item {
    id: page

    readonly property var pending: backend.pending
    readonly property var apply: pending.apply || {}
    readonly property var upstream: pending.upstream || {}
    readonly property var pre: backend.prebuild
    readonly property var result: backend.prebuildResult

    // Toujours « actuelle → disponible » : version du paquet principal de
    // l'entrée quand elle en a une, et date du commit (avec l'heure si c'est
    // le même jour) ; plus le nombre de commits quand GitHub le donne.
    // Adopte toutes les versions en ligne puis installe tout (le flake
    // passe en premier dans l'exécution ; --flatpak ignoré s'ils sont
    // désactivés).
    function adoptAndInstallAll() {
        backend.startUpdate(["flake", "system", "home", "flatpak"]);
    }
    // « 1.2 → 1.3 », « ajouté (1.3) », « retiré »…
    function packageChange(p) {
        return p.kind.startsWith("A") ? "ajouté" + (p.change !== "<none>" ? " (" + p.change + ")" : "")
             : p.kind.startsWith("R") ? "retiré"
             : p.change + (p.kind.startsWith("D") ? " (version plus ancienne)" : "");
    }
    // « aujourd'hui 12:50 », « hier », ou vide pour un jour plus ancien.
    // window.now : réévalué avec le temps (passage de minuit).
    function recentDay(secs) {
        const t = new Date(secs * 1000), day = new Date(window.now && Date.now());
        if (t.toDateString() === day.toDateString())
            return "aujourd'hui " + t.toLocaleTimeString(Qt.locale("fr_FR"), "HH:mm");
        day.setDate(day.getDate() - 1);
        return t.toDateString() === day.toDateString() ? "hier" : "";
    }
    // Retard de la révision que tu as (date a) sur la plus récente (date b) :
    // le jour de la plus récente si c'est aujourd'hui ou hier, sinon le
    // nombre de jours entre les deux.
    function lagLabel(a, b) {
        if (!a || !b) return "";
        const d = Math.max(1, Math.round((b - a) / 86400));
        return recentDay(b) || (d === 1 ? "1 jour" : d + " jours");
    }
    // Version d'une entrée qui change : « a → b » (une seule si elle ne
    // change pas ou si l'autre est inconnue), à défaut les révisions.
    // Version de distribution (nixpkgs) sans son hash : la date suffit.
    function versionLabel(input) {
        const short = v => (v || "").replace(/^(\d+\.\d+\.\d{8})\.[0-9a-f]+$/, "$1");
        const from = short(input.fromVersion), to = short(input.toVersion);
        if (!input.from) return "nouvelle entrée" + (to ? " · " + to : "");
        if (from && to && from !== to) return from + " → " + to;
        if (to || from) return to || from;
        const rev = r => (r || "?").slice(0, 7);
        return rev(input.from.rev) + " → " + rev(input.to.rev);
    }
    // Deuxième ligne d'une carte qui change, au plus court (la plus longue
    // fixe le nombre de colonnes) : « a → b » (distribution : « 27.05 »
    // seule), à défaut « N commits ».
    function cardLabel(input) {
        const age = sinceLabel(input).replace("depuis ", "");
        return [cardChange(input), age].filter(x => x).join(" · ");
    }
    function cardChange(input) {
        const release = v => (v || "").replace(/^(\d+\.\d+)\.\d{8}\.[0-9a-f]+$/, "$1");
        const from = release(input.fromVersion), to = release(input.toVersion);
        if (from && to && from !== to) return from + " → " + to;
        if (!input.from) return [to, "nouvelle entrée"].filter(x => x).join(" · ");
        return input.commits ? input.commits + (input.commits > 1 ? " commits" : " commit") : to || from;
    }
    // Sous-titre de la fiche d'une entrée qui change : « 6 nouveaux commits
    // · depuis 5 jours ».
    function sheetSubline(input) {
        if (!input.from) return "nouvelle entrée";
        const c = input.commits ? input.commits + (input.commits > 1 ? " nouveaux commits" : " nouveau commit") : "";
        return [c, sinceLabel(input)].filter(x => x).join(" · ");
    }
    // Âge de ta version (date de son commit) : « depuis 5 jours ». Le même
    // repère pour toute entrée à mettre à jour.
    function sinceLabel(input) {
        const a = input.from && input.from.date;
        if (!a) return "";
        const days = Math.floor(((window.now && Date.now()) / 1000 - a) / 86400);
        return days < 1 ? "depuis aujourd'hui" : "depuis " + days + (days > 1 ? " jours" : " jour");
    }
    function shortDate(secs) {
        return secs ? new Date(secs * 1000).toLocaleDateString(Qt.locale("fr_FR"), "d MMM yyyy") : "?";
    }
    // Message de commit affiché : ceux de flake.lock, faits par le centre
    // (« chore(flake): mise à jour de a, b »), en « flake.lock : a, b ».
    function commitText(subject) {
        const m = /^chore\(flake\): mise à jour (?:de |du )(.*)$/.exec(subject || "");
        return m ? "flake.lock : " + m[1].replace(/^flake\.lock$/, "toutes les entrées") : subject;
    }
    // Installation de la configuration actuelle : la plus récente des
    // générations courantes (système, Home Manager), ou 0.
    function lastInstalled() {
        const g = backend.generations, cur = l => ((l || []).find(x => x.current) || {}).time || 0;
        return Math.max(cur(g.system), cur(g.home));
    }
    // Fin de la dernière exécution où cette partie a réussi (historique), ou 0.
    function compareUrl(input) {
        if (input.to.type !== "github" || !input.from || !input.from.rev || !input.to.rev) return "";
        return "https://github.com/" + input.to.owner + "/" + input.to.repo + "/compare/"
            + input.from.rev + "..." + input.to.rev;
    }

    // Un workflow d'une entrée personnelle tourne (lancé ailleurs) : cette
    // entrée est relue chaque minute jusqu'à sa fin.
    Timer {
        interval: 60000
        repeat: true
        running: (page.pending.flakeInputs || []).some(e => e.actions && e.actions.state === "running")
        onTriggered: {
            for (const e of page.pending.flakeInputs || [])
                if (e.actions && e.actions.state === "running" && backend.followed.indexOf(e.name) < 0)
                    backend.refreshWorkflow(e.name);
        }
    }

    // Titre de liste et ligne d'élément de la carte Configuration.
    // Titre de niveau 2 : demi-gras (moins fort que le gras), avec de
    // l'espace au-dessus.
    // Air au-dessus du texte d'une ligne de liste (texte centré dans la
    // hauteur commune des lignes) : retrait d'un sous-titre qui ouvre une
    // section, pour que son texte tombe comme la première ligne des autres.
    FontMetrics { id: fm }
    readonly property real firstGap: Math.max(0, (Kirigami.Units.gridUnit * 1.6 - fm.height) / 2)
    component Heading: Label {
        Layout.topMargin: Kirigami.Units.largeSpacing
        // Un peu d'air avant la liste (les cartes n'espacent plus leurs
        // lignes).
        Layout.bottomMargin: Kirigami.Units.smallSpacing
        // Sous-titre discret : bien en dessous des titres de section.
        font.weight: 600
        opacity: 0.7
    }
    // Ligne simple d'une liste : même hauteur que les lignes cliquables.
    component ListLine: ClickableRow {
        id: ll
        property string text
        property string scope
        property bool mono: true
        clickable: false
        Label {
            Layout.fillWidth: true
            text: ll.text
            elide: Text.ElideRight
            font.family: ll.mono ? Kirigami.Theme.fixedWidthFont.family : Kirigami.Theme.defaultFont.family
        }
        Label { visible: ll.scope.length > 0; text: ll.scope; opacity: 0.6 }
    }

    // État de la préparation Nix face à ce qui est à installer : none (rien
    // à installer), ready (déjà construit), stale (à construire), unknown
    // (évaluation impossible).
    readonly property var sysSt: page.apply.system || {}
    readonly property var homeSt: page.apply.home || {}
    readonly property string prep: {
        const parts = [sysSt, homeSt];
        if (parts.some(p => p.changed !== true && p.changed !== false)) return "unknown";
        const todo = parts.filter(p => p.changed === true);
        if (todo.length === 0) return "none";
        return todo.every(p => p.built) ? "ready" : "stale";
    }
    // Préparation reprise là où elle s'était arrêtée.
    // (seulement si elle date d'après la dernière installation).
    readonly property bool resumable: prep === "stale" && (result.state === "stopped" || result.state === "failed")
        && result.time >= lastInstalled()
    readonly property var flatpaks: pending.flatpaks || []
    // Flatpaks en cours d'installation : seuls (flatpak-update) ou dans une
    // mise à jour complète.
    // Dernier passage Flatpak : un téléchargement réussi (préparation)
    // depuis la dernière installation ?
    readonly property var fpLast: ((backend.flatpakRun.parts || [])[0]) || {}
    readonly property bool fpDownloaded: fpLast.id === "flatpak_download" && backend.flatpakRun.state === "success"

    // ── Ensemble, pour la barre d'action en bas de la fenêtre (Main.qml) :
    // ce qui attend, et de quoi tout installer d'un coup. ──
    // De quoi installer sans adopter (config à appliquer, Flatpaks).
    readonly property bool installable: confCard.needsApply || flatpaks.length > 0
    readonly property int toAdopt: confCard.online.length
    // Une par élément : la configuration Nix, chaque Flatpak, chaque entrée
    // à adopter.
    readonly property int updateCount: (confCard.needsApply ? 1 : 0) + flatpaks.length + toAdopt
    // Une même forme par action : « Configuration Nix et 2 Flatpaks à
    // installer, 2 entrées du flake à adopter ».
    readonly property string summary: {
        const install = [confCard.needsApply ? "configuration Nix" : "",
                         flatpaks.length > 0 ? flatpaks.length + " Flatpak" + (flatpaks.length > 1 ? "s" : "") : ""]
                        .filter(x => x);
        const groups = [];
        if (install.length) groups.push(install.join(" et ") + " à installer");
        if (toAdopt > 0)
            groups.push(toAdopt + (toAdopt > 1 ? " entrées du flake" : " entrée du flake") + " à adopter");
        const t = groups.join(", ");
        return t ? t[0].toUpperCase() + t.slice(1) : "";
    }

    FlatScrollView {
        id: scroll
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: availableWidth
        clip: true

        ColumnLayout {
            width: scroll.availableWidth
            spacing: Kirigami.Units.largeSpacing

            // ── Entrées du flake : disponibles en ligne et adoptées (dans
            // flake.lock, pas encore installées), dans une même liste avec leur
            // état ; l'action principale de chaque fiche suit l'état. Avant
            // NixOS : on adopte, puis on installe. ──
            Card {
                id: flakeCard
                flat: true
                // Première section : pas de séparation au-dessus, la marge
                // de la fenêtre suffit (comme dans les autres onglets).
                topPadding: 0
                readonly property var online: confCard.online
                readonly property var adopted: confCard.lockInputs
                function askUnadopt() {
                    const many = adopted.length > 1;
                    window.ask("Annulation de l'adoption",
                        "flake.lock revient à sa version committée ; " + (many ? "ces entrées redeviennent" : "cette entrée redevient")
                        + " des versions en ligne, à adopter plus tard.",
                        () => backend.unadopt(), many ? "Annuler les adoptions" : "Annuler l'adoption");
                }
                title: "Entrées du flake"
                subtitle: page.upstream.time ? "vérifiées " + window.when(page.upstream.time) : ""
                badge: online.length > 0 ? online.length + " à adopter"
                     : adopted.length > 0 ? adopted.length + (adopted.length > 1 ? " adoptées" : " adoptée")
                     : ""
                badgeColor: online.length > 0 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor
                bodyVisible: confCard.entries.length > 0 || !page.upstream.checked
                Label {
                    visible: !page.upstream.checked && confCard.entries.length === 0
                    text: "Pas encore recherchées (ou réseau indisponible)"
                    opacity: 0.7
                }
                // Une carte par entrée, dans l'ordre alphabétique : la couleur
                // dit l'état. Étirées sur toute la largeur, avec une colonne
                // de plus dès que la plus longue y tient sans être coupée.
                GridLayout {
                    id: grid
                    property real cardWidth: Kirigami.Units.gridUnit * 8
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    columnSpacing: Kirigami.Units.largeSpacing
                    rowSpacing: Kirigami.Units.largeSpacing
                    uniformCellWidths: true
                    columns: Math.max(1, Math.floor((width + columnSpacing) / (cardWidth + columnSpacing)))
                    Repeater {
                        model: confCard.entries
                        InputCard {
                            required property var modelData
                            readonly property bool moving: modelData.online || modelData.adopted
                            onImplicitWidthChanged: grid.cardWidth = Math.max(grid.cardWidth, implicitWidth)
                            Component.onCompleted: grid.cardWidth = Math.max(grid.cardWidth, implicitWidth)
                            readonly property string since: modelData.base.rev ? page.recentDay(modelData.base.date) || page.shortDate(modelData.base.date) : ""
                            summary: moving ? page.cardLabel(modelData.input)
                                   : ["à jour", since].filter(x => x).join(" · ")
                            input: modelData.input
                            base: modelData.base
                            own: modelData.base.own === true
                            actions: modelData.base.actions || null
                            // Fiche : version (à défaut, révision), puis ce
                            // qui est nouveau ou « à jour ».
                            headline: moving ? page.versionLabel(modelData.input)
                                    : (modelData.base.rev || "?").slice(0, 7)
                            subline: modelData.online ? page.sheetSubline(modelData.input)
                                   : modelData.adopted ? "adoptée, pas encore installée" : summary
                            url: moving ? page.compareUrl(modelData.input) : ""
                            updatable: modelData.online
                            adopted: modelData.adopted
                        }
                    }
                }
                actions: [
                    // Toujours « Tout adopter » (grisé seul s'il n'y a rien
                    // en ligne) ; menu fixe par étape, chaque entrée grisée
                    // avec sa raison.
                    SplitButton {
                        visible: !window.running && flakeCard.online.length + flakeCard.adopted.length > 0
                        mainEnabled: flakeCard.online.length > 0 && window.idle(["prebuild"])
                        iconName: "media-playback-start-symbolic"
                        text: "Tout adopter"
                        onClicked: backend.startUpdate(["flake"])
                        MenuDivider { title: "Préparation" }
                        MenuEntry {
                            text: "Tout adopter et préparer"
                            enabled: flakeCard.online.length > 0 && window.idle(["prebuild"])
                            reason: flakeCard.online.length === 0 ? "rien à adopter" : "préparation en cours"
                            onTriggered: backend.startPrebuild(["--flake", "--nix"])
                        }
                        MenuDivider { title: "Installation" }
                        MenuEntry {
                            text: "Tout adopter et installer"
                            enabled: flakeCard.online.length > 0 && window.idle(["prebuild"])
                            reason: flakeCard.online.length === 0 ? "rien à adopter" : "préparation en cours"
                            onTriggered: backend.startUpdate(["flake", "system", "home"])
                        }
                        // Installe ce qui est déjà adopté (avec la
                        // configuration Nix).
                        MenuEntry {
                            text: "Installer les entrées adoptées"
                            enabled: flakeCard.adopted.length > 0
                            reason: "aucune adoption"
                            onTriggered: backend.startUpdate(["system", "home"])
                        }
                        MenuDivider { title: "Annulation" }
                        MenuEntry {
                            text: "Annuler les adoptions"
                            enabled: flakeCard.adopted.length > 0 && window.idle(["prebuild"])
                            reason: flakeCard.adopted.length === 0 ? "aucune adoption" : "préparation en cours"
                            onTriggered: flakeCard.askUnadopt()
                        }
                    },
                    // Relance seulement la recherche des nouvelles versions.
                    IconAction {
                        iconName: "view-refresh-symbolic"
                        enabled: window.idle(["run", "check:flake"])
                        onClicked: backend.refreshPart("flake")
                    }
                ]
            }

            // ── NixOS et Home Manager : le dépôt face à ce qui est installé,
            // la préparation (les entrées du flake ont leur section). ──
            Card {
                id: confCard
                flat: true
                readonly property var sys: page.apply.system || {}
                readonly property var home: page.apply.home || {}
                readonly property bool anyChanged: sys.changed === true || home.changed === true
                readonly property bool allInstalled: sys.changed === false && home.changed === false
                readonly property var unpushed: page.pending.unpushed || []
                // Fichiers non committés suivis par git (ceux que Nix voit), avec
                // « nouveau » ou « supprimé » selon git, leur date et s'ils sont
                // déjà installés. flake.lock : à installer tant que des entrées
                // adoptées attendent (détail dans la section du flake).
                readonly property var toInstall: (sys.dirty || []).concat(home.dirty || [], (page.apply.flake || {}).dirty || [])
                    .map(f => f.slice(3))
                // flake.lock avec des entrées adoptées : déjà détaillé dans la
                // section des entrées du flake, pas répété ici (gardé s'il
                // change sans qu'aucune entrée change).
                readonly property var files: (page.pending.uncommitted || []).filter(f => !f.startsWith("??"))
                    .filter(f => !(f.slice(3) === "flake.lock" && lockInputs.length > 0)).map(f => {
                    const st = f.slice(0, 2), path = f.slice(3);
                    const t = (page.pending.uncommittedTimes || {})[path];
                    const kind = st.includes("A") ? "nouveau" : st.includes("D") ? "supprimé" : "";
                    const pending = path === "flake.lock" ? lockInputs.length > 0 : toInstall.includes(path);
                    return { text: path, kind: kind, time: t || 0, pending: pending };
                }).sort((a, b) => (b.pending - a.pending) || a.text.localeCompare(b.text))
                readonly property int filesToInstall: files.filter(f => f.pending).length
                // Fichiers non suivis par git : invisibles pour Nix tant qu'ils ne
                // sont pas ajoutés (git add), donc jamais installés.
                readonly property var untracked: (page.pending.untracked || []).map(path => ({
                    text: path, time: (page.pending.uncommittedTimes || {})[path] || 0 }))
                readonly property var lockInputs: {
                    const seen = {}, out = [];
                    for (const i of (sys.inputs || []).concat(home.inputs || []))
                        if (!seen[i.name]) { seen[i.name] = true; out.push(i); }
                    return out;
                }
                readonly property var packages: (sys.changed === true ? (sys.packages || []).map(p => Object.assign({ scope: "système" }, p)) : [])
                    .concat(home.changed === true ? (home.packages || []).map(p => Object.assign({ scope: "utilisateur" }, p)) : [])
                readonly property var online: page.upstream.inputs || []
                // Une ligne par entrée directe du flake, toujours (même à jour,
                // pour la gérer) : disponible en ligne (et peut-être déjà
                // adoptée dans une version plus ancienne), adoptée, ou à jour.
                readonly property var direct: page.pending.flakeInputs || []
                readonly property var entries: {
                    const out = direct.map(d => {
                        const o = online.find(i => i.name === d.name), l = lockInputs.find(i => i.name === d.name);
                        return { input: o || l || { name: d.name }, base: d, online: !!o, adopted: !!l };
                    });
                    // Entrées pas (encore) dans flake.lock, ou liste pas encore
                    // calculée : celles que la recherche ou flake.lock donnent.
                    for (const o of online)
                        if (!direct.some(d => d.name === o.name)) out.push({ input: o, base: {}, online: true, adopted: lockInputs.some(l => l.name === o.name) });
                    for (const l of lockInputs)
                        if (!direct.some(d => d.name === l.name) && !online.some(i => i.name === l.name))
                            out.push({ input: l, base: {}, online: false, adopted: true });
                    // De A à Z seulement : l'étiquette dit l'état.
                    return out.sort((a, b) => a.input.name.localeCompare(b.input.name));
                }
                // À installer aussi quand seul flake.lock est à enregistrer.
                readonly property bool needsApply: anyChanged || lockInputs.length > 0
                readonly property bool hasErrors: sys.changed === null || home.changed === null

                title: "Configuration Nix"
                // État de la préparation (construction sans activation).
                tag: backend.prebuildActive ? "en préparation"
                    : page.prep === "ready" ? "préparée"
                    : page.resumable ? "préparation incomplète" : ""
                subtitle: page.lastInstalled() ? "installée " + window.when(page.lastInstalled()) : ""
                // Pas de nombre ici : ce qui change n'est connu qu'après la
                // préparation (paquets).
                badge: needsApply ? "à installer" : allInstalled ? "" : "?"
                badgeColor: needsApply ? Kirigami.Theme.neutralTextColor
                          : allInstalled ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
                bodyVisible: hasErrors || files.length + untracked.length + unpushed.length > 0 || needsApply
                    || backend.prebuildActive

                // Évaluation en échec : la dernière erreur de Nix, une seule fois
                // si système et Home Manager donnent la même.
                ColumnLayout {
                    readonly property var errors: (page.pending.errors || []).map(e => e.trim().replace(/^error: /, ""))
                                                    .filter((e, i, a) => e.length > 0 && a.indexOf(e) === i)
                    visible: confCard.hasErrors && errors.length > 0
                    Layout.bottomMargin: Kirigami.Units.largeSpacing
                    Layout.fillWidth: true
                    spacing: 0
                    Label {
                        text: "Évaluation impossible"
                        font.bold: true
                        color: Kirigami.Theme.negativeTextColor
                    }
                    Repeater {
                        model: parent.errors
                        Label {
                            required property var modelData
                            Layout.fillWidth: true
                            text: modelData
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            opacity: 0.8
                        }
                    }
                }

                // Fichiers non committés à installer : listés (ils expliquent
                // « à installer »). Ceux déjà installés : une ligne, la liste
                // au clic, comme les paquets (rien à en faire ici).
                Heading {
                    visible: confCard.filesToInstall > 0
                    Layout.topMargin: page.firstGap
                    text: confCard.filesToInstall > 1 ? "Fichiers à installer" : "Fichier à installer"
                }
                Repeater {
                    model: confCard.files.filter(f => f.pending)
                    ClickableRow {
                        required property var modelData
                        clickable: false
                        Label { text: modelData.text }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.7
                            text: [modelData.kind, modelData.time ? window.when(modelData.time) : ""].filter(x => x).join(", ")
                        }
                    }
                }
                OpenListRow {
                    readonly property int n: confCard.files.length - confCard.filesToInstall
                    visible: n > 0
                    text: n + (n > 1 ? " fichiers non committés, déjà installés" : " fichier non committé, déjà installé")
                    onClicked: installedFilesDialog.open()
                }
                ListDialog {
                    id: installedFilesDialog
                    heading: "Fichiers non committés, déjà installés"
                    model: confCard.files.filter(f => !f.pending)
                    delegate: ClickableRow {
                        required property var modelData
                        width: installedFilesDialog.rowWidth
                        clickable: false
                        Label { text: modelData.text }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.7
                            text: [modelData.kind, modelData.time ? window.when(modelData.time) : ""].filter(x => x).join(", ")
                        }
                    }
                }
                // Non suivis par git : ignorés par Nix, à ajouter pour qu'ils
                // comptent.
                RowLayout {
                    visible: confCard.untracked.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: confCard.files.length > 0 ? Kirigami.Units.largeSpacing : page.firstGap
                    Layout.bottomMargin: Kirigami.Units.smallSpacing
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label {
                            text: confCard.untracked.length > 1 ? "Fichiers non suivis par git" : "Fichier non suivi par git"
                            font.weight: 600
                            opacity: 0.7
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            opacity: 0.7
                            text: "Ignoré" + (confCard.untracked.length > 1 ? "s" : "") + " par Nix tant qu'"
                                + (confCard.untracked.length > 1 ? "ils ne sont pas ajoutés" : "il n'est pas ajouté") + " à git."
                        }
                    }
                    FlatButton {
                        icon.name: "list-add-symbolic"
                        text: confCard.untracked.length > 1 ? "Tout ajouter à git" : "Ajouter à git"
                        enabled: window.idle(["run"])
                        onClicked: backend.gitAdd([])
                    }
                }
                Repeater {
                    model: confCard.untracked
                    ClickableRow {
                        required property var modelData
                        clickable: false
                        Label { text: modelData.text }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.7
                            text: modelData.time ? window.when(modelData.time) : ""
                        }
                        IconAction {
                            visible: confCard.untracked.length > 1
                            iconName: "list-add-symbolic"
                            tooltip: "Ajouter à git"
                            enabled: window.idle(["run"])
                            onClicked: backend.gitAdd([modelData.text])
                        }
                    }
                }
                Heading {
                    visible: confCard.unpushed.length > 0
                    Layout.topMargin: confCard.files.length + confCard.untracked.length > 0 ? Kirigami.Units.largeSpacing : page.firstGap
                    text: confCard.unpushed.length > 1 ? "Commits non publiés" : "Commit non publié"
                }
                Repeater {
                    model: confCard.unpushed
                    ListLine {
                        required property var modelData
                        text: page.commitText(modelData.subject)
                        mono: false
                    }
                }
                // Paquets qui changent, quand la préparation les a calculés :
                // une ligne (nombre, premiers noms), la liste au clic, comme
                // les fichiers déjà installés. (Construction, activation et
                // publication de flake.lock se déduisent du bouton Installer.)
                OpenListRow {
                    visible: confCard.packages.length > 0
                    // Collée aux lignes d'avant comme dans une liste, sauf
                    // après un groupe titré (non suivis, commits).
                    Layout.topMargin: confCard.untracked.length + confCard.unpushed.length > 0 ? Kirigami.Units.largeSpacing : 0
                    text: confCard.packages.length > 1 ? confCard.packages.length + " paquets changent" : "1 paquet change"
                    detail: confCard.packages.slice(0, 4).map(p => p.name).join(", ") + (confCard.packages.length > 4 ? "…" : "")
                    onClicked: packagesDialog.open()
                }


                ListDialog {
                    id: packagesDialog
                    heading: "Paquets prêts à installer"
                    model: confCard.packages
                    delegate: ClickableRow {
                        required property var modelData
                        width: packagesDialog.rowWidth
                        clickable: false
                        Label { text: modelData.name }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.7
                            text: page.packageChange(modelData)
                        }
                        Tag { text: modelData.scope }
                    }
                }

                actions: [
                    // Installer : système puis utilisateur (une partie à jour est
                    // sautée) ; la flèche pour une seule partie.
                    SplitButton {
                        visible: (!confCard.allInstalled || confCard.lockInputs.length > 0 || confCard.online.length > 0) && !window.running
                        iconName: "media-playback-start-symbolic"
                        text: "Installer"
                        onClicked: backend.startUpdate(["system", "home"])
                        // Par étape : préparer (construire sans activer),
                        // puis installer.
                        MenuDivider { title: "Préparation" }
                        MenuEntry {
                            text: page.resumable ? "Reprendre la préparation" : "Préparer sans installer"
                            enabled: window.idle(["prebuild"]) && page.prep === "stale"
                            reason: !window.idle(["prebuild"]) ? "en cours"
                                  : page.prep === "ready" ? "déjà préparée" : "rien à préparer"
                            onTriggered: backend.startPrebuild(["--nix"])
                        }
                        // Adopte d'abord toutes les versions en ligne, puis
                        // prépare avec le flake.lock obtenu.
                        MenuEntry {
                            text: "Tout adopter et préparer"
                            enabled: confCard.online.length > 0 && window.idle(["prebuild"])
                            reason: confCard.online.length === 0 ? "rien à adopter" : "préparation en cours"
                            onTriggered: backend.startPrebuild(["--flake", "--nix"])
                        }
                        MenuDivider { title: "Installation" }
                        // Adopte d'abord toutes les versions en ligne, puis
                        // installe (même exécution : le flake passe en premier).
                        MenuEntry {
                            text: "Tout adopter et installer"
                            enabled: confCard.online.length > 0 && window.idle(["prebuild"])
                            reason: confCard.online.length === 0 ? "rien à adopter" : "préparation en cours"
                            onTriggered: backend.startUpdate(["flake", "system", "home"])
                        }
                        MenuEntry {
                            // Chaque partie pour elle-même : active dès
                            // qu'elle a des changements.
                            text: "Installer NixOS seulement"
                            enabled: confCard.sys.changed !== false
                            reason: "à jour"
                            onTriggered: backend.startUpdate(["system"])
                        }
                        MenuEntry {
                            text: "Installer Home Manager seulement"
                            enabled: confCard.home.changed !== false
                            reason: "à jour"
                            onTriggered: backend.startUpdate(["home"])
                        }
                    },
                    // Vérifie la configuration et cherche les nouvelles versions.
                    IconAction {
                        iconName: "view-refresh-symbolic"
                        // Configuration et flake : active tant que l'une des
                        // deux ne tourne pas (le backend lance le reste).
                        enabled: window.idle(["run"]) && (window.idle(["check:config"]) || window.idle(["check:flake"]))
                        onClicked: backend.refreshPart("nix")
                    }
                ]
            }

            // ── Flatpaks : mises à jour disponibles, leur téléchargement
            // (préparation), l'installation. ──
            Card {
                id: fpCard
                flat: true
                readonly property bool busy: !window.idle(["flatpak"])
                title: "Flatpaks"
                readonly property bool downloading: page.fpLast.id === "flatpak_download" && backend.flatpakRun.active === true
                // État de la préparation (téléchargement sans installation).
                tag: downloading ? "en téléchargement" : page.fpDownloaded && page.flatpaks.length > 0 ? "téléchargées" : ""
                subtitle: page.pending.flatpakTime ? "vérifiés " + window.when(page.pending.flatpakTime) : ""
                bodyVisible: page.flatpaks.length > 0
                badge: page.flatpaks.length > 0 ? page.flatpaks.length + " à installer" : ""
                badgeColor: page.flatpaks.length > 0 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor
                Repeater {
                    model: page.flatpaks
                    // « GIMP  3.2.8 → 3.2.9 · 102,5 Mo (4 jours) ».
                    ClickableRow {
                        id: fpRow
                        required property var modelData
                        // Fiche de l'application, avec « Installer » en bas.
                        onClicked: {
                            const m = fpRow.modelData;
                            window.showInfo(m.name,
                                [m.fromVersion && m.toVersion && m.fromVersion !== m.toVersion ? "Version : " + m.fromVersion + " → " + m.toVersion
                                     : m.toVersion ? "Version : " + m.toVersion + " (nouvelle compilation)" : "",
                                 m.size ? "Téléchargement : " + m.size : "",
                                 "Identifiant : " + m.id + " (" + m.branch + ")"].filter(x => x).join("\n"),
                                [{ text: "Installer cette mise à jour", icon: "media-playback-start-symbolic", main: true, enabled: !fpCard.busy && !!m.ref,
                                   run: () => backend.startFlatpakUpdate([m.ref]) }],
                                { text: "Supprimer", enabled: !fpCard.busy && !!m.ref,
                                  run: () => window.ask("Supprimer " + m.name + " ?",
                                      "L'application sera désinstallée. Ses données restent sur le disque.",
                                      () => backend.startFlatpakUpdate(["--uninstall", m.ref]), "Supprimer") });
                        }
                        Label { text: fpRow.modelData.name }
                        Label {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            opacity: 0.7
                            text: {
                                const m = fpRow.modelData, parts = [];
                                if (m.fromVersion && m.toVersion)
                                    parts.push(m.fromVersion === m.toVersion ? m.toVersion : m.fromVersion + " → " + m.toVersion);
                                const lag = page.lagLabel(m.fromDate, m.toDate);
                                if (m.size) parts.push(m.size + (lag ? " (" + lag + ")" : ""));
                                else if (lag) parts.push("(" + lag + ")");
                                return parts.join(" · ");
                            }
                        }
                    }
                }
                actions: [
                    // Possible pendant une installation Nix : les Flatpaks ont
                    // leur propre unité.
                    SplitButton {
                        iconName: "media-playback-start-symbolic"
                        text: "Installer"
                        visible: page.flatpaks.length > 0 && !fpCard.busy
                        onClicked: backend.startFlatpakUpdate()
                        // Télécharger sans installer (grisé si c'est déjà fait).
                        MenuDivider { title: "Préparation" }
                        MenuEntry {
                            text: "Télécharger sans installer"
                            enabled: !fpCard.downloading && !page.fpDownloaded
                            reason: fpCard.downloading ? "en cours" : "déjà téléchargées"
                            onTriggered: backend.startPrebuild(["--flatpak"])
                        }
                    },
                    IconAction {
                        iconName: "view-refresh-symbolic"
                        enabled: window.idle(["flatpak", "check:flatpak"])
                        onClicked: backend.refreshPart("flatpak")
                    }
                ]
            }
        }
    }
}
