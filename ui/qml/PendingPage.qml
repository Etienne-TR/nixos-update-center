import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Ce qui attend d'être installé, par domaine (NixOS et Home Manager,
// Flatpaks), chacun avec sa préparation et son installation ; en tête, de
// quoi tout installer d'un coup.
ScrollView {
    ScrollBar.vertical: FlatScrollBar {}
    ScrollBar.horizontal: FlatScrollBar {}
    id: page
    contentWidth: availableWidth
    clip: true

    readonly property var pending: backend.pending
    readonly property var apply: pending.apply || {}
    readonly property var upstream: pending.upstream || {}
    readonly property var pre: backend.prebuild
    readonly property var result: backend.prebuildResult

    // Toujours « actuelle → disponible » : version du paquet principal de
    // l'entrée quand elle en a une, et date du commit (avec l'heure si c'est
    // le même jour) ; plus le nombre de commits quand GitHub le donne.
    // backend.checking() est une fonction C++ : appelée seule dans une
    // liaison, QML ne sait pas quand la réévaluer (le bouton restait actif
    // pendant la vérification). La lecture de pendingParts l'y oblige.
    function checking(part) {
        return backend.pendingParts.length >= 0 && backend.checking(part);
    }
    function revLabel(input) {
        // Retard de la révision que tu as sur la plus récente, en jours
        // (dates des deux commits).
        const lag = (a, b) => {
            if (!a || !b) return "";
            const d = Math.round((b - a) / 86400);
            return d <= 0 ? "< 1 jour" : d === 1 ? "1 jour" : d + " jours";
        };
        if (!input.from) return "nouvelle entrée" + (input.toVersion ? " · " + input.toVersion : "");
        const parts = [];
        // Version si elle est connue : « a → b », ou une seule si elle ne
        // change pas (ou si l'autre est inconnue).
        if (input.fromVersion && input.toVersion && input.fromVersion !== input.toVersion)
            parts.push(input.fromVersion + " → " + input.toVersion);
        else if (input.toVersion || input.fromVersion)
            parts.push(input.toVersion || input.fromVersion);
        // « 936 commits (1 jour) » : nombre de commits, puis le retard.
        const l = lag(input.from.date, input.to.date);
        const c = input.commits ? input.commits + " commit" + (input.commits > 1 ? "s" : "") : "";
        if (c || l) parts.push(c && l ? c + " (" + l + ")" : c || "(" + l + ")");
        return parts.join(" · ");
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

    // Titre de liste et ligne d'élément de la carte Configuration.
    // Titre de niveau 2 : demi-gras (moins fort que le gras), avec de
    // l'espace au-dessus.
    component Heading: Label {
        Layout.topMargin: Kirigami.Units.largeSpacing
        // Un peu d'air avant la liste (les cartes n'espacent plus leurs
        // lignes).
        Layout.bottomMargin: Kirigami.Units.smallSpacing
        font.weight: 650  // entre demi-gras (600) et gras (700)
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
    readonly property bool flatpakBusy: backend.flatpakRun.active === true
        || (window.running && (backend.run.parts || []).some(p => p.id === "flatpak" && (p.state === "running" || p.state === "pending")))
    // Dernier passage Flatpak : un téléchargement réussi (préparation)
    // depuis la dernière installation ?
    readonly property var fpLast: ((backend.flatpakRun.parts || [])[0]) || {}
    readonly property bool fpDownloaded: fpLast.id === "flatpak_download" && backend.flatpakRun.state === "success"

    ColumnLayout {
        width: page.availableWidth
        spacing: Kirigami.Units.largeSpacing

        // ── Ensemble : tout installer d'un coup (NixOS, Home Manager,
        // Flatpaks) ; « Tout vérifier » est la flèche de la barre d'onglets.
        RowLayout {
            Layout.fillWidth: true
            visible: confCard.needsApply || page.flatpaks.length > 0
            Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                opacity: 0.7
                text: {
                    const n = [confCard.needsApply ? "configuration Nix" : "",
                               page.flatpaks.length > 0 ? page.flatpaks.length + " Flatpak" + (page.flatpaks.length > 1 ? "s" : "") : ""]
                              .filter(x => x);
                    return "À installer : " + n.join(", ");
                }
            }
            FlatButton {
                icon.name: "media-playback-start-symbolic"
                text: "Tout installer"
                enabled: !window.running && !page.flatpakBusy
                onClicked: backend.startUpdate([])
            }
        }

        // ── NixOS et Home Manager : le dépôt face à ce qui est installé,
        // les nouvelles versions en ligne, la préparation. ──
        Card {
            id: confCard
            readonly property var sys: page.apply.system || {}
            readonly property var home: page.apply.home || {}
            readonly property bool anyChanged: sys.changed === true || home.changed === true
            readonly property bool allInstalled: sys.changed === false && home.changed === false
            readonly property var unpushed: page.pending.unpushed || []
            // Fichiers modifiés (pas committés) pas encore installés, avec
            // « nouveau » ou « supprimé » selon git, et leur date. flake.lock :
            // ses entrées sont dans la section du flake.
            readonly property var toInstall: (sys.dirty || []).concat(home.dirty || [], (page.apply.flake || {}).dirty || [])
                .map(f => f.slice(3))
            readonly property var files: (page.pending.uncommitted || []).filter(f => {
                const path = f.slice(3);
                return path === "flake.lock" || toInstall.includes(path);
            }).map(f => {
                const st = f.slice(0, 2), path = f.slice(3);
                const t = (page.pending.uncommittedTimes || {})[path];
                const kind = st === "??" || st.includes("A") ? "nouveau" : st.includes("D") ? "supprimé" : "";
                return { text: path, kind: kind, time: t || 0 };
            })
            readonly property var lockInputs: {
                const seen = {}, out = [];
                for (const i of (sys.inputs || []).concat(home.inputs || []))
                    if (!seen[i.name]) { seen[i.name] = true; out.push(i); }
                return out;
            }
            readonly property var packages: (sys.changed === true ? (sys.packages || []).map(p => Object.assign({ scope: "système" }, p)) : [])
                .concat(home.changed === true ? (home.packages || []).map(p => Object.assign({ scope: "utilisateur" }, p)) : [])
            readonly property var online: page.upstream.inputs || []
            // Une ligne par entrée : disponible en ligne (et peut-être déjà
            // adoptée dans une version plus ancienne), ou seulement adoptée.
            readonly property var entries: {
                const out = online.map(i => ({ input: i, online: true, adopted: lockInputs.some(l => l.name === i.name) }));
                for (const l of lockInputs)
                    if (!online.some(i => i.name === l.name)) out.push({ input: l, online: false, adopted: true });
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
            badge: needsApply || online.length > 0 ? "●" : allInstalled ? "✓" : "?"
            badgeColor: needsApply || online.length > 0 ? Kirigami.Theme.neutralTextColor
                      : allInstalled ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.negativeTextColor
            bodyVisible: hasErrors || files.length + unpushed.length + lockInputs.length > 0 || needsApply
                || online.length > 0 || !page.upstream.checked || backend.prebuildActive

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

            // À installer : fichiers, commits, entrées adoptées.
            Heading {
                visible: confCard.files.length > 0
                Layout.topMargin: 0
                text: confCard.files.length > 1 ? "Fichiers modifiés" : "Fichier modifié"
            }
            Repeater {
                model: confCard.files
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
            Heading {
                visible: confCard.unpushed.length > 0
                Layout.topMargin: confCard.files.length > 0 ? Kirigami.Units.largeSpacing : 0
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
            // Entrées du flake : adoptées (dans flake.lock, pas encore
            // installées) et disponibles en ligne, dans une même liste avec
            // leur état ; l'action principale de chaque fiche suit l'état.
            // Action d'ensemble : tout adopter s'il reste des versions en
            // ligne, sinon annuler les adoptions.
            RowLayout {
                visible: confCard.entries.length > 0 || !page.upstream.checked
                Layout.fillWidth: true
                Layout.topMargin: confCard.files.length + confCard.unpushed.length > 0 ? Kirigami.Units.largeSpacing : 0
                Layout.bottomMargin: Kirigami.Units.smallSpacing
                Label {
                    text: !page.upstream.checked && confCard.entries.length === 0
                        ? "Entrées du flake : en ligne, pas encore recherché (ou réseau indisponible)"
                        : "Entrées du flake"
                    font.weight: 650
                }
                Label {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    opacity: 0.7
                    text: page.upstream.time ? "vérifiées " + window.when(page.upstream.time) : ""
                }
                FlatButton {
                    visible: !window.running && confCard.online.length > 0
                    enabled: !backend.prebuildActive
                    icon.name: "media-playback-start-symbolic"
                    text: confCard.online.length > 1 ? "Tout adopter" : "Adopter"
                    onClicked: backend.startUpdate(["--flake"])
                }
                FlatButton {
                    visible: !window.running && confCard.online.length === 0 && confCard.lockInputs.length > 0
                    enabled: !backend.prebuildActive
                    icon.name: "edit-undo-symbolic"
                    text: confCard.lockInputs.length > 1 ? "Annuler les adoptions" : "Annuler l'adoption"
                    onClicked: window.ask("Annulation de l'adoption",
                        "flake.lock revient à sa version committée ; " + (confCard.lockInputs.length > 1 ? "ces entrées redeviennent" : "cette entrée redevient")
                        + " des versions en ligne, à adopter plus tard.",
                        () => backend.unadopt(), confCard.lockInputs.length > 1 ? "Annuler les adoptions" : "Annuler l'adoption")
                }
                // Relance seulement la recherche des mises à jour des entrées
                // du flake (la flèche de la carte vérifie aussi la config).
                IconAction {
                    iconName: "view-refresh-symbolic"
                    enabled: !window.running && !page.checking("flake")
                    onClicked: backend.refreshPart("flake")
                }
            }
            Repeater {
                model: confCard.entries
                InputRow {
                    required property var modelData
                    input: modelData.input
                    label: page.revLabel(modelData.input)
                    url: page.compareUrl(modelData.input)
                    updatable: modelData.online
                    adopted: modelData.adopted
                    status: modelData.online ? "disponible" : "adoptée"
                }
            }

            // Paquets qui changent, quand la préparation les a calculés :
            // une ligne, la liste au clic. (Construction, activation et
            // publication de flake.lock se déduisent du bouton Installer.)
            Heading {
                visible: confCard.packages.length > 0
                Layout.topMargin: confCard.files.length + confCard.unpushed.length + confCard.entries.length > 0 ? Kirigami.Units.largeSpacing : 0
                text: "Paquets"
            }
            ClickableRow {
                visible: confCard.packages.length > 0
                onClicked: packagesDialog.open()
                Label {
                    text: confCard.packages.length + (confCard.packages.length > 1 ? " paquets changent" : " paquet change")
                }
            }


            Dialog {
                id: packagesDialog
                parent: Overlay.overlay
                anchors.centerIn: parent
                modal: true
                title: "Paquets prêts à installer"
                width: window.largeDialogWidth
                height: window.largeDialogHeight
                footer: RowLayout {
                    Item { Layout.fillWidth: true }
                    FlatButton {
                        text: "Fermer"
                        Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                        Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                        onClicked: packagesDialog.close()
                    }
                }
                ListView {
                    anchors.fill: parent
                    clip: true
                    model: confCard.packages
                    ScrollBar.vertical: FlatScrollBar {}
                    delegate: RowLayout {
                        required property var modelData
                        width: ListView.view.width
                        Label { text: modelData.name }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.7
                            text: modelData.kind.startsWith("A") ? "ajouté" + (modelData.change !== "<none>" ? " (" + modelData.change + ")" : "")
                                : modelData.kind.startsWith("R") ? "retiré"
                                : modelData.change + (modelData.kind.startsWith("D") ? " (version plus ancienne)" : "")
                        }
                        Label { text: modelData.scope; opacity: 0.6 }
                    }
                }
            }

            actions: [
                // Installer : système puis utilisateur (une partie à jour est
                // sautée) ; la flèche pour une seule partie.
                SplitButton {
                    visible: (!confCard.allInstalled || confCard.lockInputs.length > 0) && !window.running
                    iconName: "media-playback-start-symbolic"
                    text: "Installer"
                    onClicked: backend.startUpdate(["--system", "--home"])
                    MenuEntry {
                        text: "Installer NixOS seulement"
                        enabled: confCard.sys.changed !== false && confCard.home.changed !== false
                        onTriggered: backend.startUpdate(["--system"])
                    }
                    MenuEntry {
                        text: "Installer Home Manager seulement"
                        enabled: confCard.sys.changed !== false && confCard.home.changed !== false
                        onTriggered: backend.startUpdate(["--home"])
                    }
                    // Préparer seulement : construire sans activer (grisé
                    // s'il n'y a rien à préparer).
                    MenuEntry {
                        text: page.resumable ? "Reprendre la préparation" : "Préparer sans installer"
                        enabled: !backend.prebuildActive && page.prep === "stale"
                        onTriggered: backend.startPrebuild(["--nix"])
                    }
                },
                // Vérifie la configuration et cherche les nouvelles versions.
                IconAction {
                    iconName: "view-refresh-symbolic"
                    enabled: !window.running && !page.checking("nix")
                    onClicked: backend.refreshPart("nix")
                }
            ]
        }

        // ── Flatpaks : mises à jour disponibles, leur téléchargement
        // (préparation), l'installation. ──
        Card {
            id: fpCard
            readonly property bool busy: page.flatpakBusy
            title: "Flatpaks"
            readonly property bool downloading: page.fpLast.id === "flatpak_download" && backend.flatpakRun.active === true
            // État de la préparation (téléchargement sans installation).
            tag: downloading ? "en téléchargement" : page.fpDownloaded && page.flatpaks.length > 0 ? "téléchargées" : ""
            subtitle: page.pending.flatpakTime ? "vérifiés " + window.when(page.pending.flatpakTime) : ""
            bodyVisible: page.flatpaks.length > 0
            badge: page.flatpaks.length > 0 ? "●" : "✓"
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
                               run: () => backend.startFlatpakUpdate([m.ref]) }]);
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
                            let lag = "";
                            if (m.fromDate && m.toDate) {
                                const d = Math.round((m.toDate - m.fromDate) / 86400);
                                lag = d <= 0 ? "< 1 jour" : d === 1 ? "1 jour" : d + " jours";
                            }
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
                    MenuEntry {
                        text: "Télécharger sans installer"
                        enabled: !fpCard.downloading && !page.fpDownloaded
                        onTriggered: backend.startPrebuild(["--flatpak"])
                    }
                },
                IconAction {
                    iconName: "view-refresh-symbolic"
                    enabled: !fpCard.busy && !page.checking("flatpak")
                    onClicked: backend.refreshPart("flatpak")
                }
            ]
        }
    }
}
