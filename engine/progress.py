# Lit sur l'entrée standard le journal de `nix build --log-format
# internal-json -v` et écrit l'avancement dans un fichier JSON (argument),
# lu par l'icône du tray (home-manager/common/update-prebuild-tray.py).
# Écrit aussi dans le journal du service : chaque construction lancée, un
# point toutes les minutes et les erreurs de Nix.
#
# Format de Nix : lignes « @nix {json} ». Activités (start/stop) dont le
# type dit ce qu'elles sont, et résultats (result) rattachés à une activité :
#   activités : 103 copie de chemins (téléchargements), 104 ensemble des
#               constructions, 105 une construction, 108 une substitution ;
#   résultats : 101 ligne du journal d'une construction, 105 avancement
#               [fait, attendu, en cours, en échec] des activités 103 et
#               104, 106 phase d'une construction.
#
# La dernière ligne du journal de chaque construction est gardée
# (building[].lastLine) : les constructions sans phases, comme fetchurl,
# n'ont que ça pour montrer qu'elles avancent. curl y écrit son compteur
# une fois par seconde, remis en forme par curl_line().

import json
import os
import re
import sys
import time

ACT_COPY_PATHS, ACT_BUILDS, ACT_BUILD, ACT_SUBSTITUTE = 103, 104, 105, 108
RES_BUILD_LOG_LINE, RES_PROGRESS, RES_SET_PHASE = 101, 105, 106

out = sys.argv[1]
ansi = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
# Compteur de curl hors terminal : % total, total, % reçu, reçu, % envoyé,
# envoyé, moyennes réception et envoi, temps total, écoulé, restant,
# vitesse actuelle (les temps sont vides tant qu'ils sont inconnus).
curl_meter = re.compile(
    r"^\s*(\d+)\s+(\S+)\s+\d+\s+(\S+)\s+\d+\s+\S+\s+\S+\s+\S+"
    r"(?:\s+(\S+)\s+(\S+)\s+(\S+))?(?:\s+(\S+))?\s*$"
)

acts = {}  # id -> type
progress = {ACT_BUILDS: {}, ACT_COPY_PATHS: {}}  # type -> {id: [4 entiers]}
building = {}  # id -> {"name", "phase", "lastLine"}
substituting = {}  # id -> nom
phase = "eval"
started = time.time()
last_write = 0.0
last_log = time.time()


def name_of(path):
    base = os.path.basename(path)
    if len(base) > 33 and base[32] == "-":
        base = base[33:]
    return base[:-4] if base.endswith(".drv") else base


def size(v):
    """Taille de curl (« 11.15M ») en français (« 11,15 Mo »)."""
    unit = {"k": "ko", "M": "Mo", "G": "Go", "T": "To"}.get(v[-1:])
    return (v[:-1] if unit else v).replace(".", ",") + " " + (unit or "o")


def curl_line(line):
    """Compteur de curl en clair, None si la ligne n'en est pas un."""
    m = curl_meter.match(line)
    if not m:
        return None
    pct, total, received = m.group(1), m.group(2), m.group(3)
    speed = m.group(7) or m.group(6)
    if total in ("0", "0k") and received in ("0", "0k"):
        return "Téléchargement : connexion…"
    text = (
        f"Téléchargement : {pct} % ({size(received)} sur {size(total)})"
        if total not in ("0", "0k")
        else f"Téléchargement : {size(received)} reçus"
    )
    if speed and re.match(r"^[\d.]+[kMG]?$", speed) and speed not in ("0", "0k"):
        text += f", {size(speed)}/s"
    left = m.group(6) if m.group(7) else None
    if left and ":" in left and set(left) - set("0:-"):
        text += f", encore {left}"
    return text


def log_line(text):
    """Dernière ligne utile d'un résultat 101, None si elle est vide."""
    text = ansi.sub("", text).split("\r")[-1].rstrip()
    if not text.strip() or text.lstrip().startswith(("% Total", "Dload")):
        return None
    return (curl_line(text) or text.strip())[:200]


def totals(kind):
    t = [0, 0, 0, 0]
    for fields in progress[kind].values():
        for i in range(4):
            t[i] += fields[i] if i < len(fields) else 0
    return dict(zip(("done", "expected", "running", "failed"), t))


def state():
    return {
        "phase": phase,
        "builds": totals(ACT_BUILDS),
        "downloads": totals(ACT_COPY_PATHS),
        "building": list(building.values()),
        "substituting": sorted(substituting.values()),
        "started": started,
        "updated": time.time(),
    }


def write(force=False):
    global last_write
    now = time.time()
    if not force and now - last_write < 1:
        return
    last_write = now
    tmp = out + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state(), f)
    os.replace(tmp, out)


def log(msg):
    print(msg, flush=True)


def summary():
    b, d = totals(ACT_BUILDS), totals(ACT_COPY_PATHS)
    log(
        f"Constructions {b['done']}/{b['expected']} ({b['failed']} en échec), "
        f"téléchargements {d['done']}/{d['expected']}"
    )


def handle(e):
    global phase
    action = e.get("action")
    if action == "start":
        t = e.get("type")
        acts[e["id"]] = t
        fields = e.get("fields") or []
        if t in (ACT_BUILD, ACT_SUBSTITUTE, ACT_COPY_PATHS, ACT_BUILDS):
            phase = "build"
        if t == ACT_BUILD and fields:
            name = name_of(fields[0])
            building[e["id"]] = {"name": name, "phase": "", "lastLine": ""}
            log(f"Construction : {name}")
        elif t == ACT_SUBSTITUTE and fields:
            substituting[e["id"]] = name_of(fields[0])
    elif action == "stop":
        acts.pop(e["id"], None)
        building.pop(e["id"], None)
        substituting.pop(e["id"], None)
    elif action == "result":
        t = acts.get(e["id"])
        fields = e.get("fields") or []
        if e.get("type") == RES_PROGRESS and t in progress:
            progress[t][e["id"]] = fields
        elif e.get("type") == RES_SET_PHASE and e["id"] in building and fields:
            building[e["id"]]["phase"] = str(fields[0])
        elif e.get("type") == RES_BUILD_LOG_LINE and e["id"] in building and fields:
            text = log_line(str(fields[0]))
            if text:
                building[e["id"]]["lastLine"] = text
    elif action == "msg" and e.get("level", 9) <= 1:
        log(ansi.sub("", e.get("msg", "")))


write(force=True)
for line in sys.stdin:
    if line.startswith("@nix "):
        try:
            handle(json.loads(line[5:]))
        except (ValueError, KeyError, TypeError):
            pass
    elif line.strip():
        log(ansi.sub("", line.rstrip()))
    write()
    if time.time() - last_log >= 60:
        last_log = time.time()
        summary()

phase = "end"
write(force=True)
summary()
