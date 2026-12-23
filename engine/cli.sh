# @name@ : la ligne de commande du centre de mises à jour.
#
# La mise à jour tourne dans l'unité utilisateur @name@-run (lancée ici par
# systemd-run) : fermer le terminal ou Ctrl+C ne l'interrompt pas, et
# l'interface suit la même exécution. Ce script la lance puis affiche son
# journal jusqu'à la fin.

NAME="@name@"
engine="@engine@"
unit="$NAME-run.service"
state="${XDG_STATE_HOME:-$HOME/.local/state}/$NAME"
run_json="$state/run.json"

usage() {
  cat <<'USAGE'
Usage : @name@ <commande> [arguments]

  install [CIBLE…]   mettre à jour, et suivre la sortie en direct
  status             état de l'exécution et de ce qui attend
  check              chercher les mises à jour (flake update + préparation)
  pending            détail de ce qui attend d'être installé (JSON)
  follow             suivre la mise à jour en cours
  stop               arrêter la mise à jour en cours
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
  --background   lancer sans suivre (l'interface ou « follow » la montrent)
  --here         lancer dans ce terminal, sans unité systemd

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
    check | pending | follow | stop | news | boost) usage | grep -A0 "^  $1 " ;;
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
  local act=false
  ! active || act=true
  local run pend
  run=$(cat "$run_json" 2>/dev/null) || run=null
  pend=$(cat "$state/pending.json" 2>/dev/null) || pend=null
  [ -n "$run" ] || run=null
  [ -n "$pend" ] || pend=null
  local fp out
  fp=$(jq '.flatpaks | length' "$state/flatpaks.json" 2>/dev/null) || fp=null
  out=$(jq -n --argjson run "$run" --argjson pend "$pend" --argjson active "$act" --argjson fp "${fp:-null}" '
    {active: $active,
     run: ($run | if . then {id, state, step, started, finished, parts: [.parts[] | {id, state}]} else null end),
     pending: {system: $pend.apply.system.changed, home: $pend.apply.home.changed,
               flatpaks: $fp, checked: $pend.time}}')
  if [ -n "$json" ]; then
    printf '%s\n' "$out"
  else
    jq -r '
      def yn: if . == true then "à installer" elif . == false then "à jour" else "inconnu" end;
      (if .active then "Mise à jour en cours : \(.run.step)"
       elif .run then "Dernière exécution : \(.run.state)" else "Aucune exécution" end),
      "Configuration Nix (système) : \(.pending.system | yn)",
      "Configuration Nix (Home Manager) : \(.pending.home | yn)",
      "Flatpaks : \(if .pending.flatpaks == null then "inconnu" elif .pending.flatpaks == 0 then "à jour" else "\(.pending.flatpaks) à installer" end)"' <<<"$out"
  fi
}

active() { systemctl --user is-active --quiet "$unit"; }

cmd="${1:-help}"
[ $# -eq 0 ] || shift
for a in "$@"; do
  case "$a" in -h | --help) help_for "$cmd" && exit 0 ;; esac
done

no_args() { [ $# -eq 0 ] || die "$cmd ne prend pas d'argument"; }

# Options du moteur (run) et façon de lancer.
parts=() mode=attach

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
  follow | stop)
    no_args "$@"
    mode="$cmd"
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
  case "$(jq -r .state "$run_json")" in
    success) exit 0 ;;
    stopped) echo "Mise à jour arrêtée." && exit 130 ;;
    running) echo "Mise à jour interrompue." && exit 1 ;;
    *) exit 1 ;;
  esac
}

case "$mode" in
  stop)
    if active; then
      systemctl --user stop "$unit" && echo "Mise à jour arrêtée."
    else
      echo "Aucune mise à jour en cours."
    fi
    exit 0
    ;;
  follow)
    active || { echo "Aucune mise à jour en cours." && exit 0; }
    follow "$(jq -r .id "$run_json")"
    ;;
  here)
    active && { echo "Une mise à jour est déjà en cours : @name@ follow." >&2 && exit 1; }
    exec "$engine" run "${parts[@]}"
    ;;
esac

if active; then
  [ "$mode" = background ] && exit 0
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

[ "$mode" = background ] && exit 0
follow "$id"
