import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

ApplicationWindow {
    id: window
    // Marge unique de la fenêtre : autour des onglets et autour du contenu
    // des onglets, la même partout.
    readonly property real margin: Kirigami.Units.largeSpacing * 1.5
    // Arrondi unique des éléments (cartes, boutons, onglets, champs,
    // sélecteurs, lignes survolées) ; les pastilles intérieures des
    // sélecteurs sont concentriques (cet arrondi moins leur marge).
    readonly property int cornerRadius: Math.round(Kirigami.Units.cornerRadius)
    // Dimensions communes des fenêtres par-dessus les onglets : une seule
    // largeur pour toutes (fiches, confirmations, listes, journaux) ; hauteur
    // maximale (listes, journaux).
    readonly property real dialogWidth: Math.min(width - 2 * Kirigami.Units.gridUnit, Kirigami.Units.gridUnit * 36)
    readonly property real largeDialogHeight: height - 2 * Kirigami.Units.gridUnit
    title: backend.title
    width: 820
    height: 680
    minimumWidth: 520
    minimumHeight: 420
    visible: false

    // Vérification rapide (git seulement) à l'ouverture de la fenêtre et
    // toutes les 5 minutes tant qu'elle est ouverte ; la complète se lance
    // par le bouton « Rechercher ».
    onVisibleChanged: if (visible) backend.refreshPending(true)
    Timer {
        interval: 5 * 60 * 1000
        repeat: true
        running: window.visible
        onTriggered: backend.refreshPending(true)
    }

    // Échap : replie le bandeau déplié.
    Shortcut { sequence: "Escape"; enabled: window.expandedStrip.length > 0; onActivated: window.expandedStrip = "" }

    // Fermer la fenêtre la cache : l'icône reste dans le tray.
    onClosing: (close) => { close.accepted = false; window.hide(); }

    readonly property bool running: backend.run.active === true

    // Date relative (« aujourd'hui à… », « hier à… ») : recalculée chaque
    // minute, pour que « aujourd'hui » suive le jour de l'affichage.
    property real now: Date.now()
    Timer {
        interval: 60 * 1000
        repeat: true
        running: true
        onTriggered: window.now = Date.now()
    }
    function when(secs) { return window.now, backend.formatTime(secs); }
    // Section d'une liste par date (Journal, Versions).
    function daySection(time) {
        const d = new Date(time * 1000), now = new Date(window.now);
        const day = t => new Date(t.getFullYear(), t.getMonth(), t.getDate()).getTime();
        const days = Math.round((day(now) - day(d)) / 86400000);
        if (days <= 0) return "Aujourd'hui";
        if (days === 1) return "Hier";
        if (days < 7) return "Cette semaine";
        if (days < 31) return "Ce mois-ci";
        return "Plus ancien";
    }
    // Date courte dans une section : l'heure seule pour aujourd'hui et hier.
    function shortWhen(time) {
        const s = daySection(time);
        return s === "Aujourd'hui" || s === "Hier"
            ? new Date(time * 1000).toLocaleTimeString(Qt.locale("fr_FR"), "HH:mm") : when(time);
    }
    // Onglet imposé pour les captures de test.
    property int testTab: -1
    onTestTabChanged: if (testTab >= 0) tabs.currentIndex = testTab

    // Couleurs d'état, communes aux pages.
    function stateColor(state) {
        switch (state) {
        case "success": return Kirigami.Theme.positiveTextColor;
        case "failed": case "interrupted": return Kirigami.Theme.negativeTextColor;
        case "partial": case "stopped": return Kirigami.Theme.neutralTextColor;
        case "running": return Kirigami.Theme.highlightColor;
        default: return Kirigami.Theme.disabledTextColor;
        }
    }
    function stateGlyph(state) {
        switch (state) {
        case "success": return "✓";
        case "failed": return "✗";
        case "running": return "●";
        default: return "○";
        }
    }
    function runTitle(state) {
        switch (state) {
        case "running": return "Mise à jour en cours";
        case "success": return "Mise à jour terminée";
        case "partial": return "Mise à jour incomplète";
        case "failed": return "Mise à jour en échec";
        case "stopped": return "Mise à jour arrêtée";
        default: return "Aucune mise à jour lancée";
        }
    }

    // Ordre des onglets : 0 Mises à jour, 1 Versions installées, 2 Journal,
    // 3 Planification.
    readonly property int journalTab: 2
    function showRunTab() { tabs.currentIndex = window.journalTab; journalPage.openRunning(); }


    // Confirmation avant une action lourde (arrêt, retour arrière).
    // Titre court, détails dessous, bouton de confirmation qui dit l'action ;
    // pas de croix (Échap ou Annuler).
    Dialog {
        id: confirm
        property var action
        property alias message: confirmText.text
        property string confirmLabel: "Confirmer"
        // Position verticale fixe (haut à hauteur constante), quelle que
        // soit la hauteur du contenu : la fenêtre ne saute pas d'une fiche
        // à l'autre.
        x: Math.round((parent.width - width) / 2)
        y: Math.round(parent.height * 0.22)
        modal: true
        width: window.dialogWidth
        padding: Kirigami.Units.largeSpacing * 2
        header: Label {
            text: confirm.title
            font.weight: 650
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
            padding: Kirigami.Units.largeSpacing * 2
            bottomPadding: 0
        }
        contentItem: Label {
            id: confirmText
            wrapMode: Text.WordWrap
        }
        // Ordre des boutons de toute l'appli : Annuler / Fermer d'abord,
        // l'action principale tout à droite.
        footer: RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Item { Layout.fillWidth: true }
            FlatButton {
                text: "Annuler"
                Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                onClicked: confirm.reject()
            }
            FlatButton {
                text: confirm.confirmLabel
                highlighted: true
                Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                onClicked: confirm.accept()
            }
        }
        onAccepted: action()
    }
    // Fiche d'une ligne (entrée du flake, Flatpak, version) : titre, infos,
    // et ses actions en bas (Fermer en dernier). Remplace les menus de ligne.
    Dialog {
        id: info
        property alias message: infoText.text
        property var actions: []
        // Action à part (suppression), tout à gauche.
        property var aside: null
        // Position verticale fixe (haut à hauteur constante), quelle que
        // soit la hauteur du contenu : la fenêtre ne saute pas d'une fiche
        // à l'autre.
        x: Math.round((parent.width - width) / 2)
        y: Math.round(parent.height * 0.22)
        modal: true
        width: window.dialogWidth
        padding: Kirigami.Units.largeSpacing * 2
        header: Label {
            text: info.title
            font.weight: 650
            font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
            padding: Kirigami.Units.largeSpacing * 2
            bottomPadding: 0
            elide: Text.ElideRight
        }
        contentItem: Label {
            id: infoText
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
        }
        footer: RowLayout {
            spacing: Kirigami.Units.smallSpacing
            FlatButton {
                visible: info.aside !== null
                Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                text: info.aside ? info.aside.text : ""
                enabled: info.aside !== null && info.aside.enabled !== false
                onClicked: { const a = info.aside; info.close(); a.run(); }
            }
            Item { Layout.fillWidth: true; Layout.leftMargin: info.aside ? 0 : Kirigami.Units.largeSpacing * 2 }
            // « Fermer » d'abord, les actions ensuite, la principale (la
            // dernière) tout à droite.
            FlatButton {
                text: "Fermer"
                Layout.rightMargin: info.actions.length > 0 ? 0 : Kirigami.Units.largeSpacing * 2
                Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                onClicked: info.close()
            }
            Repeater {
                model: info.actions
                FlatButton {
                    required property var modelData
                    required property int index
                    Layout.rightMargin: index === info.actions.length - 1 ? Kirigami.Units.largeSpacing * 2 : 0
                    Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                    text: modelData.text
                    // Action principale (main) : icône et teinte d'accent.
                    icon.name: modelData.icon || ""
                    highlighted: modelData.main === true
                    enabled: modelData.enabled !== false
                    onClicked: { info.close(); modelData.run(); }
                }
            }
        }
    }
    InputSheet { id: inputSheet }
    function showInput(entry) { inputSheet.show(entry); }
    readonly property string openEntry: inputSheet.visible ? inputSheet.entry.name : ""
    function showInfo(title, message, actions, aside) {
        info.title = title;
        info.message = message;
        info.actions = actions || [];
        info.aside = aside || null;
        info.open();
    }

    function ask(title, message, action, confirmLabel) {
        confirm.title = title;
        confirm.message = message;
        confirm.action = action;
        confirm.confirmLabel = confirmLabel || "Confirmer";
        confirm.open();
    }

    // Journal d'une exécution passée.
    Dialog {
        id: logViewer
        property alias text: logText.text
        anchors.centerIn: parent
        modal: true
        width: window.dialogWidth
        height: window.largeDialogHeight
        footer: RowLayout {
            Item { Layout.fillWidth: true }
            FlatButton {
                text: "Fermer"
                Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                Layout.bottomMargin: Kirigami.Units.largeSpacing * 2
                onClicked: logViewer.close()
            }
        }
        MonoText {
            id: logText
            anchors.fill: parent
        }
    }
    function showLog(title, path) {
        logViewer.title = title;
        logViewer.text = backend.readLog(path);
        logViewer.open();
    }

    header: ToolBar {
        // Fond légèrement plus foncé que le contenu, à la place du trait :
        // la barre se détache sans ligne (comme le panneau du bas, teinté).
        background: Rectangle { color: Qt.alpha(Kirigami.Theme.textColor, 0.05) }
        // Côtés : la marge de la fenêtre ; haut et bas plus serrés, la barre
        // reste basse.
        leftPadding: window.margin
        rightPadding: window.margin
        topPadding: Kirigami.Units.smallSpacing * 1.5
        bottomPadding: Kirigami.Units.smallSpacing * 1.5
        contentItem: RowLayout {
            spacing: Kirigami.Units.smallSpacing
            TabBar {
                id: tabs
                Layout.fillWidth: true
                // Onglets à plat (FlatTab) : pas de fond ni de ligne du style.
                background: Item {}
                // Onglets espacés : le style ignore « spacing », d'où une
                // rangée à nous.
                contentItem: ListView {
                    model: tabs.contentModel
                    currentIndex: tabs.currentIndex
                    orientation: ListView.Horizontal
                    spacing: Kirigami.Units.smallSpacing
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds
                    implicitHeight: contentItem.childrenRect.height
                }
                FlatTab {
                    text: backend.pendingCount > 0 ? "Mises à jour ●" : "Mises à jour ✓"
                }
                FlatTab { text: "Versions installées" }
                FlatTab { text: "Journal" }
                FlatTab { text: "Planification" }
                onCurrentIndexChanged: {
                    if (currentIndex === 1 || currentIndex === 2) backend.refreshGenerations();
                    if (currentIndex === 3) backend.refreshRoutine();
                }
            }
        }
    }

    // Ce qui tourne en ce moment, en bas de la fenêtre (le contenu ne bouge
    // pas) : un bandeau pour Nix (mise à jour, préparation, recherche), un
    // pour les Flatpaks, qui peuvent tourner en même temps. Pas dans l'onglet
    // Journal, qui en montre le détail.
    // Bandeau d'une action en cours : titre et dernière ligne du terminal,
    // avancement, boutons selon l'action ; un clic le déplie vers le haut
    // avec son terminal en direct, sans quitter l'onglet.
    property string expandedStrip: ""
    component StatusStrip: ToolBar {
        id: strip
        property string taskId
        property string kind        // run, prebuild, flatpak, check
        property bool busy: true
        // Arrêtable (une action en attente ne l'est pas, une en pause oui).
        property bool stoppable: true
        property string text
        property real progress: -1
        property bool showProgress: false
        property bool inJournal: true
        readonly property bool expanded: window.expandedStrip === taskId && taskId.length > 0
        position: ToolBar.Footer
        Layout.fillWidth: true
        // Côtés : la marge de la fenêtre plus le retrait des sections, pour
        // que l'indicateur et le texte s'alignent sur leur contenu (et sur la
        // barre d'action), et les icônes sur leurs flèches ; haut et bas
        // comme la barre d'onglets.
        // Fond à plat, légèrement teinté de la couleur d'accent : une action
        // en cours (sans trait).
        // Avancement : un trait au bas du bandeau, pour laisser toute la
        // largeur au titre.
        background: Rectangle {
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.10)
            Rectangle {
                visible: strip.showProgress && strip.progress >= 0
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                width: parent.width * Math.max(0, Math.min(1, strip.progress))
                height: Math.round(Kirigami.Units.smallSpacing / 2)
                color: Kirigami.Theme.highlightColor
            }
        }
        leftPadding: window.margin + Kirigami.Units.largeSpacing
        rightPadding: window.margin + Kirigami.Units.largeSpacing
        topPadding: Kirigami.Units.smallSpacing * 1.5
        bottomPadding: Kirigami.Units.smallSpacing * 1.5
        // Terminal de l'action, relu chaque seconde.
        property string log: ""
        // Dernière ligne non vide du terminal, affichée sous le titre.
        readonly property string lastLine: {
            const lines = log.split("\n");
            for (let i = lines.length - 1; i >= 0; i--)
                // Retour chariot (compteur réécrit sur place) : le dernier état.
                if (lines[i].trim().length) return lines[i].trim().split("\r").pop();
            return "";
        }
        function readLog() {
            if (kind === "check") log = backend.checkLogs[taskId.slice("check:".length)] || "";
            else if (kind === "prebuild") { backend.refreshPrebuildLog(); log = backend.prebuildLog; }
            else {
                const path = kind === "flatpak" ? (backend.flatpakRun.log || "")
                           : (((backend.run.parts || []).find(p => "run:" + p.id === taskId)) || {}).log || "";
                log = path ? backend.readLog(path).split("\n").map(l => l.split("\r").pop()).join("\n") : "";
            }
        }
        Timer {
            interval: 1000
            repeat: true
            triggeredOnStart: true
            running: window.visible
            onTriggered: strip.readLog()
        }
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                // Tout ce qui est à gauche des icônes : un clic déplie ou
                // replie le terminal.
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Kirigami.Units.largeSpacing
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: window.expandedStrip = strip.expanded ? "" : strip.taskId }
                    BusyIndicator {
                        opacity: strip.busy ? 1 : 0
                        running: strip.visible && strip.busy
                        implicitHeight: Kirigami.Units.iconSizes.small
                        implicitWidth: implicitHeight
                    }
                    // Titre (l'action) et, dessous, la dernière ligne de son
                    // terminal.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: strip.text
                        }
                        // Masquée quand le terminal entier est affiché.
                        Label {
                            visible: !strip.expanded && strip.lastLine !== ""
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            font: Kirigami.Theme.smallFont
                            textFormat: Text.PlainText
                            opacity: 0.65
                            text: strip.lastLine
                        }
                    }
                }
                // Actions selon le type.
                // Bascule de vitesse : grisée en priorité minimale, en couleur
                // d'accent à pleine vitesse ; un clic change de mode.
                IconAction {
                    visible: strip.kind === "prebuild"
                    // Profils d'énergie d'Adwaita (hérités par Pop) : économie
                    // = priorité minimale, performance = pleine vitesse.
                    iconName: backend.prebuild.boosted === true ? "power-profile-performance-symbolic" : "power-profile-power-saver-symbolic"
                    fallbackName: "media-seek-forward-symbolic"
                    highlighted: backend.prebuild.boosted === true
                    tooltip: backend.prebuild.boosted === true
                        ? "Pleine vitesse : cliquer pour revenir en priorité minimale"
                        : "Priorité minimale : cliquer pour passer à pleine vitesse"
                    onClicked: backend.boostPrebuild(backend.prebuild.boosted !== true)
                }
                IconAction {
                    visible: strip.kind === "prebuild"
                    iconName: backend.prebuild.paused ? "media-playback-start-symbolic" : "media-playback-pause-symbolic"
                    tooltip: backend.prebuild.paused ? "Reprendre la construction" : "Mettre la construction en pause"
                    onClicked: backend.pausePrebuild(!backend.prebuild.paused)
                }
                IconAction {
                    visible: strip.kind === "flatpak"
                    iconName: backend.flatpakPaused ? "media-playback-start-symbolic" : "media-playback-pause-symbolic"
                    tooltip: backend.flatpakPaused ? "Reprendre" : "Mettre en pause"
                    onClicked: backend.pauseFlatpak(!backend.flatpakPaused)
                }
                IconAction {
                    visible: strip.stoppable
                    iconName: "media-playback-stop-symbolic"
                    tooltip: strip.kind === "run" ? "Arrêter la mise à jour (système et utilisateur)" : "Arrêter"
                    onClicked: {
                        if (strip.kind === "run")
                            window.ask("Arrêt de la mise à jour",
                                "L'étape en cours est interrompue, et la mise à jour utilisateur qui suit n'aura pas lieu. Une activation du système déjà lancée va quand même au bout.",
                                () => backend.stopRun());
                        else if (strip.kind === "prebuild") backend.stopPrebuild();
                        else if (strip.kind === "flatpak") backend.stopFlatpak();
                        else backend.stopCheck(strip.taskId.replace(/^check:/, ""));
                    }
                }
                IconAction {
                    visible: strip.inJournal
                    iconName: "view-list-symbolic"
                    tooltip: "Voir dans le Journal"
                    onClicked: { tabs.currentIndex = window.journalTab; journalPage.opened = strip.taskId; }
                }
                // Terminal de l'action, sous le titre ; l'icône reste
                // accentuée tant qu'il est affiché.
                IconAction {
                    iconName: "utilities-terminal-symbolic"
                    highlighted: strip.expanded
                    tooltip: strip.expanded ? "Masquer le terminal" : "Afficher le terminal"
                    onClicked: window.expandedStrip = strip.expanded ? "" : strip.taskId
                }
            }
            // Terminal sous le titre.
            MonoText {
                Layout.bottomMargin: Kirigami.Units.smallSpacing
                visible: strip.expanded
                Layout.fillWidth: true
                Layout.preferredHeight: window.height * 0.4
                follow: true
                text: strip.log.length > 0 ? strip.log : "…"
            }
        }
    }
    // Nom d'une action, le même partout (bandeaux, Journal), en toutes
    // lettres, sans parenthèses ; les recherches : « Action · Ce qui est
    // visé » (« Recherche des mises à jour disponibles · Flatpaks »), comme
    // « Installation · Construction de NixOS ». id : identifiant de
    // la partie ; label : son libellé du moteur (« Flake (a b) »…).
    function actionTitle(id, label) {
        const one = /\((.*)\)$/.exec(label || "");
        switch (id) {
        case "prebuild": return "Préparation · configuration Nix";
        case "flatpak_download": return "Téléchargement · Flatpaks";
        case "system": return "Installation · NixOS";
        case "home": return "Installation · Home Manager";
        case "flake": return one ? "Adoption · " + one[1].split(" ").join(", ") : "Adoption · toutes les entrées du flake";
        case "flatpak": {
            const apps = one ? one[1].split(", ").map(window.flatpakName).join(", ") : "Flatpaks";
            // Version antérieure choisie dans l'historique de l'application.
            const older = /^Version antérieure ?(.*?) \(/.exec(label || "");
            if (/^Désinstallation \(/.test(label || "")) return "Désinstallation · " + apps;
            return older ? "Retour arrière · " + apps + (older[1] ? " (version " + older[1] + ")" : "")
                         : "Installation · " + apps;
        }
        case "rollback_system": case "rollback_home": {
            // Numéro de la génération, à la fin du libellé du moteur.
            const n = /(\d+)$/.exec(label || "");
            return "Retour arrière · " + (id === "rollback_system" ? "NixOS" : "Home Manager")
                + (n ? " (génération " + n[1] + ")" : "");
        }
        case "check:config": case "check:system": case "check:home": return "Recherche · configuration Nix";
        case "check:flake": return "Recherche · entrées du flake";
        case "check:nix": return "Recherche · configuration Nix";
        case "check:flatpak": return "Recherche · Flatpaks";
        default: return "";
        }
    }
    // Nom affiché d'une application Flatpak (celui du lanceur, « Pods »)
    // d'après son identifiant ; l'identifiant s'il est inconnu.
    function flatpakName(id) {
        const f = ((backend.generations || {}).flatpak || []).find(x => x.app === id && x.name);
        return f ? f.name : id;
    }
    // Étape d'une partie Nix, d'après le texte du moteur : Évaluation,
    // Construction ou Activation, les mêmes pour le système et Home Manager.
    function runPhase(step) {
        if (/^Évaluation/.test(step)) return "Évaluation";
        if (/^Construction/.test(step)) return "Construction";
        if (/^(Switch|Activation)/.test(step)) return "Activation";
        // Début de partie (titre du moteur) : avant l'évaluation.
        return "Évaluation";
    }
    // Bandeaux : un par action en cours. Une mise à jour qui enchaîne
    // plusieurs parties (système puis utilisateur…) n'a qu'un bandeau, sur
    // la partie en cours, avec l'action d'où elle vient (« Configuration
    // Nix · Construction (NixOS) · 1 sur 2 ») ; Flatpak et préparation,
    // lancés à part, ont le leur.
    readonly property var stripTasks: {
        const out = [];
        const all = journalPage.runningTasks;
        const parts = all.filter(t => t.part);
        if (parts.length) {
            let cur = parts.find(t => t.part.state === "running") || parts.find(t => t.part.state === "pending");
            // Toutes les parties finies mais la mise à jour pas encore
            // (commit de flake.lock, envoi, nettoyage) : le bandeau reste,
            // sur l'étape en cours, tant que les actions restent bloquées.
            const finishing = !cur && backend.run.active === true;
            if (finishing) {
                const last = parts[parts.length - 1];
                cur = Object.assign({}, last, { state: "running", detail: "", title: backend.run.step || "Finalisation",
                                                part: Object.assign({}, last.part, { id: "finish", state: "running" }) });
            }
            if (cur) {
                out.push(cur);
            }
        }
        for (const t of all) if (!t.part) out.push(t);
        return out;
    }
    // Texte d'un bandeau, le même que dans le tray : « Action · Cible ·
    // étape n/3 » pour NixOS et Home Manager, puis l'état ou le détail.
    function stripText(t) {
        const active = t.state === "running";
        const nix = t.part && (t.part.id === "system" || t.part.id === "home");
        const paused = (t.id === "prebuild" && backend.prebuild.paused === true) || (t.id === "flatpak" && backend.flatpakPaused);
        let s = stripLabel(t);
        if (active && nix) {
            const ph = runPhase(backend.run.step || "");
            s += " · " + ph.toLowerCase() + " " + (["Évaluation", "Construction", "Activation"].indexOf(ph) + 1) + "/3";
            if (buildLine) s += " · " + buildLine;
        }
        // Pas le détail d'une partie Nix : l'étape ci-dessus le dit déjà.
        return s + (paused ? " · en pause" : t.state === "pending" ? " · en attente"
                    : t.detail && !nix ? " · " + t.detail : "");
    }
    // Ce que le tray affiche : le premier bandeau d'une mise à jour ou d'une
    // préparation, sinon rien (le tray garde alors son résumé).
    Binding { target: backend; property: "activeLabel"; value: window.trayLabel }
    readonly property string trayLabel: {
        const t = stripTasks.find(t => t.id.startsWith("run:") || t.id === "prebuild");
        return t ? stripText(t) : "";
    }
    function stripLabel(t) {
        const id = t.part ? t.part.id : t.id === "flatpak" ? ((backend.flatpakRun.parts || [])[0] || {}).id || "flatpak" : t.id;
        const label = (t.part || (backend.flatpakRun.parts || [])[0] || {}).label || "";
        return actionTitle(id, label) || t.title || id;
    }
    // Avancement de la construction pendant une mise à jour.
    readonly property real buildFraction: {
        const b = backend.build.builds || {}, d = backend.build.downloads || {};
        const expected = (b.expected || 0) + (d.expected || 0);
        return expected > 0 ? Math.min(1, ((b.done || 0) + (b.failed || 0) + (d.done || 0)) / expected) : -1;
    }
    // Téléchargement d'une construction sans phases (fetchurl : compteur
    // de curl, dernière ligne de son journal), seul signe qu'il avance ; en
    // bref pour le bandeau, la ligne entière est dans le Journal.
    readonly property string buildLine: {
        const b = (backend.build.building || []).find(b => !b.phase && /^Téléchargement : \d+ %/.test(b.lastLine || ""));
        return b ? b.lastLine.replace(/^Téléchargement : (\d+ %).*/, "↓ $1") : "";
    }
    // Vérifications en cours (hors rapide) : Nix d'un côté, Flatpak de l'autre.
    readonly property var nixChecks: backend.pendingParts.filter(p => p !== "quick" && p !== "flatpak")
    // Actions en cours → état des boutons. Chaque action en cours publie
    // des jetons ; un bouton liste ceux qui le bloquent, sans connaître
    // les actions : enabled: window.idle(["run", "check:nix"]).
    //   run       mise à jour, adoption ou retour arrière (Nix, et Flatpak
    //             si elle en a une partie)
    //   prebuild  préparation Nix
    //   flatpak   installation ou téléchargement Flatpak, seul ou dans run
    //   check:<partie>  recherche : nix ⊃ config ⊃ system, home ; nix ⊃
    //             flake ; flatpak. Une recherche active aussi ses parties et
    //             ses parents (elles se recouvrent) ; « check » : n'importe
    //             laquelle (hors rapide).
    readonly property var activity: {
        const a = {};
        if (window.running) a.run = true;
        if (backend.prebuildActive) a.prebuild = true;
        if (backend.flatpakRun.active === true || (window.running && (backend.run.parts || [])
                .some(p => p.id === "flatpak" && (p.state === "running" || p.state === "pending"))))
            a.flatpak = true;
        const children = { all: ["nix", "flatpak"], nix: ["config", "flake"], config: ["system", "home"] };
        const parent = { config: "nix", flake: "nix", system: "config", home: "config" };
        const mark = k => { a["check:" + k] = true; (children[k] || []).forEach(mark); };
        for (const p of backend.pendingParts) {
            if (p === "quick") continue;
            mark(p);
            for (let q = parent[p]; q; q = parent[q]) a["check:" + q] = true;
            a.check = true;
        }
        return a;
    }
    function idle(blockers) { return !blockers.some(b => window.activity[b] === true); }
    footer: ColumnLayout {
        // Bandeaux empilés séparés par un filet du fond de la fenêtre.
        spacing: 1
        visible: tabs.currentIndex !== window.journalTab
        // Un bandeau par action en cours : celles du Journal (une mise à
        // jour complète : une action par partie), plus les recherches.
        Repeater {
            // Seulement ce qui tourne ou attend : une partie terminée (ou
            // en échec) disparaît, son résultat est dans le Journal.
            model: window.stripTasks
            StatusStrip {
                required property var modelData
                readonly property bool active: modelData.state === "running"
                taskId: modelData.id
                kind: modelData.id.startsWith("run:") ? "run" : modelData.id
                opacity: active ? 1 : 0.6
                readonly property bool paused: (modelData.id === "prebuild" && backend.prebuild.paused === true)
                                             || (modelData.id === "flatpak" && backend.flatpakPaused)
                text: window.stripText(modelData)
                busy: active && !paused
                stoppable: active
                showProgress: active
                progress: modelData.id === "prebuild" ? (backend.prebuild.fraction >= 0 ? backend.prebuild.fraction : -1)
                        : modelData.id.startsWith("run:") ? window.buildFraction : -1
            }
        }
        Repeater {
            // Recherches : un bandeau par recherche Nix en cours (une
            // seconde attend la fin de la première, mais se voit), plus
            // Flatpak.
            model: window.nixChecks.map(k => ({ id: "check:" + k, title:
                        // Le nom de la carte concernée, pour s'y retrouver.
                        ({ system: "Vérification : NixOS", home: "Vérification : Home Manager",
                           config: "Vérification : NixOS et Home Manager", flake: "Recherche : nouvelles versions en ligne",
                           nix: "Recherche : NixOS et Home Manager" }[k]
                         || "Recherche : NixOS et Home Manager") }))
                   .concat(backend.pendingParts.includes("flatpak") ? [{ id: "check:flatpak", title: "Recherche : Flatpaks" }] : [])
            StatusStrip {
                required property var modelData
                taskId: modelData.id
                kind: "check"
                inJournal: false
                text: window.stripLabel(modelData) + "…"
            }
        }
        // Barre d'action de Mises à jour, tout en bas (les bandeaux de suivi
        // s'empilent au-dessus) : ce qui attend, tout installer, tout
        // vérifier. Toujours là sur cet onglet : pendant une installation
        // Nix, l'action principale seule est grisée (le menu dit pourquoi).
        // Fond neutre comme la barre d'onglets ; aligné sur les sections.
        ToolBar {
            id: actionBar
            readonly property var pp: pendingPage
            visible: tabs.currentIndex === 0
            Layout.fillWidth: true
            background: Rectangle { color: Qt.alpha(Kirigami.Theme.textColor, 0.05) }
            leftPadding: window.margin + Kirigami.Units.largeSpacing
            rightPadding: window.margin + Kirigami.Units.largeSpacing
            topPadding: Kirigami.Units.smallSpacing * 1.5
            bottomPadding: Kirigami.Units.smallSpacing * 1.5
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing
                // Ce qui attend, sur une ligne (à la ligne si la place manque).
                Label {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.WordWrap
                    text: actionBar.pp.summary || "Tout est à jour"
                }
                // Rien d'autre que des versions en ligne : l'action
                // principale les adopte et installe.
                SplitButton {
                    visible: actionBar.pp.installable || actionBar.pp.toAdopt > 0
                    mainEnabled: !window.running && window.idle(["flatpak"]) && (actionBar.pp.installable || window.idle(["prebuild"]))
                    iconName: "media-playback-start-symbolic"
                    text: actionBar.pp.installable ? "Tout installer" : "Tout adopter et installer"
                    highlighted: true
                    onClicked: actionBar.pp.installable ? backend.startUpdate([]) : actionBar.pp.adoptAndInstallAll()
                    // Par étape : préparer (rien ne change sur le système),
                    // puis installer.
                    MenuDivider { title: "Préparation" }
                    // Préparer Nix (construire) et les Flatpaks (télécharger)
                    // sans rien installer.
                    MenuEntry {
                        text: "Tout préparer sans installer"
                        enabled: !window.running && window.idle(["prebuild"])
                            && (actionBar.pp.prep === "stale" || (actionBar.pp.flatpaks.length > 0 && !actionBar.pp.fpDownloaded))
                        reason: window.running ? "installation en cours" : !window.idle(["prebuild"]) ? "en cours" : "déjà préparé"
                        onTriggered: backend.startPrebuild()
                    }
                    MenuEntry {
                        text: "Tout adopter et tout préparer"
                        enabled: !window.running && actionBar.pp.toAdopt > 0 && window.idle(["prebuild"])
                        reason: window.running ? "installation en cours" : actionBar.pp.toAdopt === 0 ? "rien à adopter" : "préparation en cours"
                        onTriggered: backend.startPrebuild(["--flake"])
                    }
                    MenuDivider { title: "Installation" }
                    MenuEntry {
                        text: "Tout adopter et tout installer"
                        enabled: !window.running && actionBar.pp.toAdopt > 0 && window.idle(["prebuild"])
                        reason: window.running ? "installation en cours" : actionBar.pp.toAdopt === 0 ? "rien à adopter" : "préparation en cours"
                        onTriggered: actionBar.pp.adoptAndInstallAll()
                    }
                }
                // Tout vérifier (chaque section a aussi le sien) : le
                // backend ne lance que les recherches qui ne tournent pas
                // déjà ; grisée seulement si toutes tournent.
                IconAction {
                    iconName: "view-refresh-symbolic"
                    enabled: window.idle(["run"]) && ["config", "flake", "flatpak"].some(k => window.idle(["check:" + k]))
                    onClicked: backend.refreshPending()
                }
            }
        }
    }

    StackLayout {
        anchors.fill: parent
        // Marge de la fenêtre ; en haut, celle de la barre d'onglets suffit.
        anchors.margins: window.margin
        anchors.topMargin: window.margin
        currentIndex: tabs.currentIndex
        PendingPage { id: pendingPage }
        GenerationsPage {}
        JournalPage { id: journalPage }
        SettingsPage {}
    }
}
