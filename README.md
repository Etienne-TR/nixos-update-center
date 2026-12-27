# nixos-update-center

Centre de mises à jour pour une machine NixOS configurée par un flake, avec
Home Manager autonome et Flatpak (installation user).

- **Ligne de commande** : `nixos-update-center` met à jour le système
  (nixos-rebuild switch), Home Manager et les Flatpaks, et éventuellement le
  flake (voir plus bas).
- **Préparation en arrière-plan** : service système
  `nixos-update-center-prebuild`, qui construit sans rien activer les
  nouvelles générations système et Home Manager en priorité minimale
  (SCHED_IDLE, nice 19, E/S idle) et télécharge les Flatpaks sans les
  déployer. Une mise à jour l'arrête et reprend à pleine vitesse ; ce qui est déjà
  construit sert tel quel. Reprise au démarrage tant que le travail n'est
  pas fini.
- **Routine** (le mercredi par défaut) : `nix flake update` avec commit de
  flake.lock, puis préparation en arrière-plan, puis notification
  « Mettre à jour ».
- **États en JSON** pour l'interface : `~/.local/state/nixos-update-center/`
  (`run.json`, `history.jsonl`, `pending.json`, `runs/*.log`),
  `/run/nixos-update-center/status.json`, `/var/lib/nixos-update-center/prebuild.json`.

- **Interface** (module Home Manager) : icône dans le tray (anneau
  d'avancement, détail au survol, menu) et fenêtre QML au style KDE, qui suit
  kdeglobals. Onglets : en attente (entrées du flake, paquets qui changent
  avec nvd, Flatpaks, commits non envoyés, préparation avec
  « Pleine vitesse » et « Arrêter »), en cours (parties, étape, avancement,
  journal), historique (exécutions et leurs journaux, générations avec retour
  arrière, nouveautés Home Manager). app_id `nixos-update-center`, pour une
  règle de fenêtre flottante.

- **Réglages de la routine** dans l'interface (onglet Réglages) : activée ou
  non, jour et heure, mise à jour du flake, Flatpaks, notification. Écrits
  dans `~/.config/nixos-update-center/settings.json` (seule la clé `routine`
  est lue) et appliqués sans rebuild ; l'horaire passe par une surcharge
  utilisateur du timer. Les valeurs par défaut viennent du module NixOS.

- **Workflows des entrées** : pour les entrées GitHub, l'état des GitHub Actions
  du commit visé est interrogé (cache dans `input-cache.json`) ; une entrée
  dont un workflow a échoué porte l'étiquette « workflow échoué », une entrée dont un workflow tourne
  encore « workflow en cours ».

Le nom est défini à un seul endroit, `meta.nix`.

## Utilisation

```nix
# flake.nix
inputs.nixos-update-center = {
  url = "github:Etienne-TR/nixos-update-center";
  inputs.nixpkgs.follows = "nixpkgs";
};

# configuration NixOS
imports = [ inputs.nixos-update-center.nixosModules.default ];
services.nixos-update-center = {
  enable = true;
  flake = "/home/alice/nixos";
  user = "alice";
  schedule = "Wed 03:00:00";   # null : pas de routine
  flatpak = true;
  clean = { enable = true; keep = 3; keepSince = "7d"; };
  authorization = "password"; # ou "nopasswd"
};

# configuration Home Manager
imports = [ inputs.nixos-update-center.homeManagerModules.default ];
services.nixos-update-center.enable = true;
```

## Autorisation

Installer une configuration système (ou revenir à une génération précédente)
demande par défaut un mot de passe d'administrateur, par polkit : il faut un
agent polkit dans la session graphique. Sans session graphique (SSH) :
`nixos-update-center install system --here`. Si le mot de passe n'est pas
donné, rien n'est activé et la construction est gardée.

`authorization = "nopasswd"` supprime la demande (règle sudo). Tout programme
lancé par l'utilisateur peut alors devenir root, puisqu'il suffit de
construire une génération système et de la faire activer.

## Ligne de commande

```
nixos-update-center install            # système, Home Manager et Flatpaks
nixos-update-center install config     # système et Home Manager
nixos-update-center install flake all  # nix flake update puis tout
nixos-update-center status [--json]    # exécution en cours, ce qui attend
nixos-update-center check              # chercher les mises à jour, sans rien modifier
nixos-update-center follow             # suivre, ou résultat de la dernière
nixos-update-center stop [config|flatpak]
nixos-update-center rollback system 42
nixos-update-center help [commande]
```

La mise à jour tourne dans l'unité utilisateur `nixos-update-center-run` :
fermer le terminal ne l'arrête pas. `hm-nouveautes` est un raccourci de
`nixos-update-center news`.

## Extras (désactivés par défaut)

Un extra ne bloque jamais la mise à jour.

- `extras.patchedPackages.<nom> = { attr; patch; marker; }` : paquet patché
  construit seul avant le switch ; si le patch ne se construit plus, le
  témoin « version sha256 » est committé et la configuration doit prendre le
  paquet d'origine en le lisant.
- `extras.voxtype.enable` : modèles de dictée Voxtype téléchargés avant le
  switch Home Manager, avec avancement.

## Sous-commandes du moteur

`nixos-update-center-engine run | prebuild | pending | generations | weekly |
news | boost | start-prebuild | stop-prebuild | open-update | open-journal`. Les actions root passent par
`nixos-update-center-root` (arguments limités, tout le reste lu dans
`/etc/nixos-update-center/config.json`) : sudo sans mot de passe pour le
nettoyage et la préparation, pkexec pour activer un système.

## Développer l'interface

`ui/dev.sh` lance une seconde interface, à côté de celle installée, qui lit le
QML dans `ui/qml` et recharge la fenêtre à chaque modification d'un fichier
`.qml` (en cas d'erreur, la fenêtre précédente reste et l'erreur s'affiche
dans le terminal). Le C++ (`ui/src`) et le moteur (`engine/`) sont construits
depuis le dépôt au lancement du script : le relancer après les avoir modifiés.
