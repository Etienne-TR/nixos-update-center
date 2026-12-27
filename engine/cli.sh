# @name@ : la ligne de commande du centre de mises à jour.
#
# La mise à jour tourne dans l'unité utilisateur @name@-run (lancée ici par
# systemd-run) : fermer le terminal ou Ctrl+C ne l'interrompt pas, et
# l'interface suit la même exécution. Ce script la lance puis affiche son
# journal jusqu'à la fin.

NAME="@name@"
engine="@engine@"
unit="$NAME-run.service"
flatpak_unit="$NAME-flatpak.service"
state="${XDG_STATE_HOME:-$HOME/.local/state}/$NAME"
run_json="$state/run.json"
flatpak_json="$state/flatpak.json"

usage() {
  cat <<'USAGE'
Usage : @name@ <commande> [arguments]

  install [CIBLE…]   mettre à jour, et suivre la sortie en direct
  status             état de l'exécution et de ce qui attend
  check              chercher les mises à jour, sans rien modifier ni télécharger
  pending            détail de ce qui attend d'être installé (JSON)
  follow             suivre la mise à jour en cours, ou le résultat de la dernière
  stop [CIBLE]       arrêter la mise à jour en cours
  rollback system|home N
                     revenir à la génération N
  news               nouveautés Home Manager du dernier switch qui en avait
  boost              passer la préparation en arrière-plan à pleine vitesse
  help [COMMANDE]    cette aide, ou le détail d'une commande
USAGE
}

help_for() {
  case "$1" in
    install)
      cat <<'USAGE'
Usage : @name@ install [CIBLE…] [--input NOM]… [--background | --here]

Cibles (sans cible ni --input : all) :
  system    système NixOS (nixos-rebuild switch)
  home      Home Manager
  config    system et home
  flatpak   Flatpaks (puis retrait des runtimes inutilisés)
  all       config et flatpak (selon la configuration)
  flake     d'abord nix flake update ; flake.lock est committé après une
            application réussie ; seul, ne fait que ça

  --input NOM    comme flake, pour cette seule entrée (répétable)
  --background   lancer sans suivre (l'interface ou « follow » la montrent) ;
                 affiche l'identifiant de l'exécution, code 1 si une
                 autre est déjà en cours
  --here         lancer dans ce terminal, sans unité systemd

L'installation du système demande un mot de passe (fenêtre de la session),
sauf réglage contraire du module NixOS. Sans session graphique (SSH) :
--here, le mot de passe est alors demandé dans le terminal.

La mise à jour tourne dans l'unité utilisateur @name@-run : fermer le
terminal ou Ctrl+C ne l'arrête pas. Chaque cible est lancée même si une
précédente a échoué. Ensuite : push des commits automatiques si tous les
switch ont réussi, nettoyage des anciennes générations si au moins un a
réussi, notification ; code de sortie 1 si une cible a échoué. La
préparation en arrière-plan est d'abord arrêtée : ce qu'elle a construit ou
téléchargé sert tel quel.
USAGE
      ;;
    status)
      cat <<'USAGE'
Usage : @name@ status [--json] [--refresh]

  --json      pour un script
  --refresh   réévalue d'abord la configuration (voit aussi un rebuild fait
              à la main)
USAGE
      ;;
    rollback) echo "Usage : @name@ rollback system|home N [--background | --here]" ;;
    follow)
      cat <<'USAGE'
Usage : @name@ follow

Suit la mise à jour en cours, Flatpaks compris. S'il n'y en a plus, donne le
résultat de la dernière. Code de sortie : 0 réussie (ou aucune), 130
arrêtée, 1 en échec ou interrompue.
USAGE
      ;;
    stop)
      cat <<'USAGE'
Usage : @name@ stop [config|flatpak]

Sans cible : la mise à jour en cours et celle des Flatpaks lancée à part.
Le téléchargement des Flatpaks en préparation n'est pas arrêté.
USAGE
      ;;
    check)
      cat <<'USAGE'
Usage : @name@ check

Cherche les nouvelles versions des entrées du flake, évalue ce qui reste à
installer et liste les mises à jour Flatpak. flake.lock n'est pas modifié,
rien n'est construit ni installé, aucun Flatpak n'est téléchargé (Nix lit
les sources des nouvelles versions pour les comparer).

Pour adopter les nouvelles versions : « @name@ install flake ».
USAGE
      ;;
    pending | news | boost) usage | grep -A0 "^  $1 " ;;
    *) die "commande inconnue : $1" ;;
  esac
}

die() {
  echo "@name@ : $*" >&2
  echo "Aide : @name@ help" >&2
  exit 2
}

status() {
  local refresh="" json="" a
  for a in "$@"; do
    case "$a" in
      --refresh) refresh=1 ;;
      --json) json=1 ;;
      *) die "argument inconnu pour status : $a" ;;
    esac
  done
  [ -z "$refresh" ] || "$engine" pending --only config >/dev/null 2>&1 || true
  local run pend
  run=$(cat "$run_json" 2>/dev/null) || run=null
  pend=$(cat "$state/pending.json" 2>/dev/null) || pend=null
  [ -n "$run" ] || run=null
  [ -n "$pend" ] || pend=null
  # Exécution restée « running » sans processus : interrompue.
  local act=false fpact=false fprun
  if active || run_alive "$run_json"; then act=true; fi
  ! flatpak_updating || fpact=true
  fprun=$(cat "$flatpak_json" 2>/dev/null) || fprun=null
  [ -n "$fprun" ] || fprun=null
  local fp out
  fp=$(jq '.flatpaks | length' "$state/flatpaks.json" 2>/dev/null) || fp=null
  out=$(jq -n --argjson run "$run" --argjson pend "$pend" --argjson active "$act" --argjson fp "${fp:-null}" \
    --argjson fprun "$fprun" --argjson fpactive "$fpact" '
    def summary($on): if . then {id, state: (if .state == "running" and ($on | not) then "interrupted" else .state end),
      step, started, finished, parts: [.parts[] | {id, state}]} else null end;
    {active: ($active or $fpactive),
     run: ($run | summary($active)),
     flatpakRun: ($fprun | summary($fpactive)),
     pending: {system: $pend.apply.system.changed, home: $pend.apply.home.changed,
               flatpaks: $fp, checked: $pend.time}}')
  if [ -n "$json" ]; then
    printf '%s\n' "$out"
  else
    jq -r '
      def yn: if . == true then "à installer" elif . == false then "à jour" else "inconnu" end;
      (if .run.state == "running" then "Mise à jour en cours : \(.run.step)"
       elif .run then "Dernière exécution : \(.run.state)" else "Aucune exécution" end),
      (if .flatpakRun.state == "running" then "Flatpaks en cours à part : \(.flatpakRun.step)"
       elif .flatpakRun.state == "failed" then "Dernière mise à jour des Flatpaks à part : échec" else empty end),
      "Configuration Nix (système) : \(.pending.system | yn)",
      "Configuration Nix (Home Manager) : \(.pending.home | yn)",
      "Flatpaks : \(if .pending.flatpaks == null then "inconnu" elif .pending.flatpaks == 0 then "à jour" else "\(.pending.flatpaks) à installer" end)"' <<<"$out"
  fi
}

active() { systemctl --user is-active --quiet "$unit"; }

run_alive() { # fichier d'état : exécution « running » dont le processus existe
  local pid
  [ "$(jq -r '.state // ""' "$1" 2>/dev/null)" = running ] || return 1
  pid=$(jq -r '.pid // 0' "$1")
  [ "$pid" -gt 0 ] && kill -0 "$pid" 2>/dev/null
}

# Mise à jour des Flatpaks à part (le téléchargement de la préparation,
# même unité, n'en est pas une).
flatpak_updating() {
  systemctl --user is-active --quiet "$flatpak_unit" &&
    ! { run_alive "$flatpak_json" && [ "$(jq -r '.parts[0].id' "$flatpak_json")" = flatpak_download ]; }
}

cmd="${1:-help}"
[ $# -eq 0 ] || shift
for a in "$@"; do
  case "$a" in -h | --help) help_for "$cmd" && exit 0 ;; esac
done

no_args() { [ $# -eq 0 ] || die "$cmd ne prend pas d'argument"; }

# Options du moteur (run) et façon de lancer.
parts=() mode=attach stop_target=all

launch_mode() {
  case "$1" in
    --background) mode=background ;;
    --here) mode=here ;;
    *) die "option inconnue pour $cmd : $1" ;;
  esac
}

case "$cmd" in
  help | -h | --help)
    if [ $# -gt 0 ]; then help_for "$1"; else usage; fi
    exit 0
    ;;
  status)
    status "$@"
    exit 0
    ;;
  check | pending | news | boost)
    no_args "$@"
    exec "$engine" "$cmd"
    ;;
  follow)
    no_args "$@"
    mode=follow
    ;;
  stop)
    mode=stop
    if [ $# -gt 0 ]; then
      [[ $# -eq 1 && "$1" =~ ^(config|flatpak)$ ]] || die "usage : stop [config|flatpak]"
      stop_target="$1"
    fi
    ;;
  install)
    while [ $# -gt 0 ]; do
      case "$1" in
        config) parts+=(--system --home) ;;
        system | home | flatpak | flake | all) parts+=("--$1") ;;
        --input)
          [[ "${2:-}" =~ ^[A-Za-z0-9_-]+$ ]] || die "nom d'entrée invalide : ${2:-}"
          parts+=(--flake-input "$2")
          shift
          ;;
        -*) launch_mode "$1" ;;
        *) die "cible inconnue : $1 (system, home, config, flatpak, all, flake)" ;;
      esac
      shift
    done
    ;;
  rollback)
    [[ "${1:-}" =~ ^(system|home)$ && "${2:-}" =~ ^[0-9]+$ ]] || die "usage : rollback system|home N"
    parts+=("--rollback-$1" "$2")
    shift 2
    for a in "$@"; do launch_mode "$a"; done
    ;;
  *) die "commande inconnue : $cmd" ;;
esac

# Code de sortie selon l'état de la dernière exécution. Si elle a lancé les
# Flatpaks à part, les attend : leur échec est aussi le sien.
finish() {
  local st started
  st=$(jq -r .state "$run_json")
  if [ "$st" = success ] && [ "$(jq -r '.flatpakSplit // false' "$run_json")" = true ]; then
    started=$(jq -r .started "$run_json")
    ! flatpak_updating || echo "Flatpaks encore en cours : j'attends leur fin."
    while flatpak_updating; do sleep 1; done
    st=$(jq -r --argjson since "$started" '
      if (.finished // .started) < $since or .parts[0].id != "flatpak" then "success" else .state end' "$flatpak_json" 2>/dev/null) || st=success
    [ "$st" = success ] || echo "Mise à jour des Flatpaks non réussie (voir le journal : $(jq -r .log "$flatpak_json"))."
  fi
  case "$st" in
    success) exit 0 ;;
    stopped) echo "Mise à jour arrêtée." && exit 130 ;;
    running | interrupted) echo "Mise à jour interrompue." && exit 1 ;;
    *) exit 1 ;;
  esac
}

# Affiche le journal de l'exécution `id` jusqu'à sa fin, puis son résultat.
follow() {
  local id="$1" log pid
  for _ in $(seq 100); do
    [ "$(jq -r .id "$run_json" 2>/dev/null)" = "$id" ] && break
    sleep 0.1
  done
  log=$(jq -r .log "$run_json")
  pid=$(jq -r .pid "$run_json")
  trap 'printf "\nLa mise à jour continue en arrière-plan : « @name@ follow » pour la suivre, « @name@ stop » pour l arrêter.\n"; exit 130' INT
  if kill -0 "$pid" 2>/dev/null; then
    tail -n +1 -F --pid="$pid" "$log" 2>/dev/null
  else
    cat "$log"
  fi
  finish
}

case "$mode" in
  stop)
    stopped=""
    if [ "$stop_target" != flatpak ] && active; then
      systemctl --user stop "$unit"
      echo "Mise à jour arrêtée."
      stopped=1
    fi
    if [ "$stop_target" != config ] && flatpak_updating; then
      # Gelée (pause depuis l'interface) : à dégeler pour qu'elle s'arrête.
      systemctl --user thaw "$flatpak_unit" 2>/dev/null || true
      systemctl --user stop "$flatpak_unit"
      echo "Mise à jour des Flatpaks arrêtée."
      stopped=1
    fi
    [ -n "$stopped" ] || echo "Aucune mise à jour en cours."
    exit 0
    ;;
  follow)
    if active || run_alive "$run_json"; then
      follow "$(jq -r .id "$run_json")"
    fi
    if flatpak_updating; then
      echo "Flatpaks en cours à part : j'attends leur fin."
      while flatpak_updating; do sleep 1; done
      [ "$(jq -r .state "$flatpak_json")" = success ] || { echo "Mise à jour des Flatpaks non réussie." && exit 1; }
      [ -s "$run_json" ] || exit 0
    fi
    [ -s "$run_json" ] || { echo "Aucune mise à jour en cours ni passée." && exit 0; }
    echo "Aucune mise à jour en cours. Dernière exécution $(jq -r '"\(.id) : \(.state)"' "$run_json")."
    finish
    ;;
  here)
    active && { echo "Une mise à jour est déjà en cours : @name@ follow." >&2 && exit 1; }
    exec "$engine" run "${parts[@]}"
    ;;
esac

if active; then
  if [ "$mode" = background ]; then
    echo "Une mise à jour est déjà en cours : rien n'a été lancé." >&2
    exit 1
  fi
  echo "Une mise à jour est déjà en cours : je l'affiche (Ctrl+C pour la laisser continuer seule)."
  echo
  follow "$(jq -r .id "$run_json")"
fi

# Environnement de la session transmis à l'unité (PATH avec home-manager,
# agent SSH pour le push, langue).
id=$(date +%Y%m%d-%H%M%S)
env_args=("--setenv=UPDATE_CENTER_RUN_ID=$id")
for v in PATH SSH_AUTH_SOCK LANG LC_ALL LC_MESSAGES WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS NIX_PATH \
  XDG_STATE_HOME XDG_DATA_HOME XDG_CONFIG_HOME UPDATE_CENTER_CONFIG; do
  [ -z "${!v:-}" ] || env_args+=("--setenv=$v=${!v}")
done
[ "$mode" = background ] || [ ! -t 1 ] || env_args+=("--setenv=UPDATE_CENTER_COLOR=1")

mkdir -p "$state"
systemd-run --user --quiet --collect --unit="$unit" --service-type=exec \
  --description="Mise à jour (système, Home Manager, Flatpak)" \
  -p TimeoutStopSec=90 "${env_args[@]}" -- "$engine" run "${parts[@]}" ||
  { echo "Lancement de la mise à jour impossible." >&2 && exit 1; }

if [ "$mode" = background ]; then
  # Rendre la main une fois l'exécution visible par status et follow.
  for _ in $(seq 100); do
    if [ "$(jq -r .id "$run_json" 2>/dev/null)" = "$id" ]; then
      echo "Mise à jour lancée : $id"
      exit 0
    fi
    active || break
    sleep 0.1
  done
  [ "$(jq -r .id "$run_json" 2>/dev/null)" = "$id" ] && echo "Mise à jour lancée : $id" && exit 0
  echo "La mise à jour n'a pas démarré (journalctl --user -u $unit)." >&2
  exit 1
fi
follow "$id"
