#!/usr/bin/env bash
# DEAD SIGNAL — packaging : archive du mod + archive des sources.
#
# Politique licence (voir LICENSES.md) :
#   tools/provenance.py contrôle CHAQUE ressource livrée (map, images, sons, aperçu)
#   d'après ASSET_PROVENANCE.txt. Un seul fichier dérivé, non
#   déclaré ou modifié depuis sa déclaration (sauf preview.png, approuvée par son
#   empreinte dans tools/provenance.py), et STATUS vaut LOCAL : usage local
#   autorisé, redistribution et publication interdites. Sinon STATUS vaut ORIGINAL.
#
# Modes :
#   ./package.sh              archive mod + archive sources (défaut)
#       status != ORIGINAL -> archive mod nommée dead_signal_mod_LOCAL-ONLY_<version>.zip,
#                             contenant LISEZ-MOI-LOCAL-ONLY.txt (généré hors repo) et
#                             précédée d'un WARNING licence visible.
#       status == ORIGINAL -> nom standard dead_signal_mod_<version>.zip (distribuable).
#   ./package.sh --workshop   paquet destiné à publication : REFUSE (exit 1, message
#                             citant LICENSES.md, AUCUN zip produit) tant que
#                             status != ORIGINAL.
#
# L'archive sources n'embarque JAMAIS : aucune .gdsmap (reconstruites par
# tools/map_antidote/), RECON.md racine (infos machine/personnelles),
#
# Variables d'environnement :
#   DS_DIST_DIR   redirige le dossier de sortie (défaut : <projet>/dist) — utilisé
#                 par tools/tests/test_packaging.sh pour tester sur copie temporaire.
#
# Vérifie le contenu des archives après création.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="${DS_DIST_DIR:-$PROJECT_DIR/dist}"

# version lue dans config.lua
VERSION="$(grep -m1 "modVersion" "$SCRIPT_DIR/files/scripts/config.lua" | sed -E "s/.*'([^']+)'.*/\1/")"
if [ -z "$VERSION" ]; then VERSION="0.0.0"; fi

WORKSHOP=0
for arg in "$@"; do
    case "$arg" in
        --workshop) WORKSHOP=1 ;;
        *) echo "ERREUR : argument inconnu : $arg (usage : ./package.sh [--workshop])" >&2; exit 2 ;;
    esac
done

# --- origine des ressources livrées ; un contrôle qui plante vaut un refus ---
STATUS="LOCAL"
if PROVENANCE="$(python3 "$SCRIPT_DIR/tools/provenance.py" 2>&1)"; then STATUS="ORIGINAL"; fi

# --- refus --workshop si une ressource n'est pas publiable : AVANT toute écriture ---
if [ "$WORKSHOP" = 1 ] && [ "$STATUS" != "ORIGINAL" ]; then
    echo "ERREUR : package.sh --workshop REFUSÉ — aucun zip produit." >&2
    sed 's/^/  /' <<< "$PROVENANCE" >&2
    echo "  Usage local uniquement : remplacer ces fichiers par des originaux avant toute" >&2
    echo "  publication — voir LICENSES.md et ASSET_PROVENANCE.txt." >&2
    exit 1
fi

if [ "$STATUS" = "ORIGINAL" ]; then
    MOD_ZIP="$DIST_DIR/dead_signal_mod_${VERSION}.zip"
else
    MOD_ZIP="$DIST_DIR/dead_signal_mod_LOCAL-ONLY_${VERSION}.zip"
fi
SRC_ZIP="$DIST_DIR/dead_signal_sources_${VERSION}.zip"

mkdir -p "$DIST_DIR"

echo "== DEAD SIGNAL — packaging v$VERSION (ressources : $STATUS) =="
if [ "$WORKSHOP" = 1 ]; then echo "   mode : --workshop (paquet publiable)"; fi
if [ "$STATUS" != "ORIGINAL" ]; then
    echo "ATTENTION : ressources non publiables — usage LOCAL uniquement."
    sed 's/^/  /' <<< "$PROVENANCE"
    echo "  Ne pas redistribuer ni publier cette archive (voir LICENSES.md)."
    # garde-fou : une archive au nom standard pour CETTE version serait un vecteur
    # de redistribution accidentelle — on signale sans supprimer (action utilisateur).
    if [ -f "$DIST_DIR/dead_signal_mod_${VERSION}.zip" ]; then
        echo "ATTENTION : dead_signal_mod_${VERSION}.zip (nom standard) existe déjà dans" >&2
        echo "  $DIST_DIR alors que le mod n'est pas publiable — le supprimer pour éviter" >&2
        echo "  toute redistribution accidentelle." >&2
    fi
fi

# --- archive du mod (installable) ---
# racine dead_signal/ contenant files/ : à extraire dans <jeu>/mods/
echo "-- archive mod : $MOD_ZIP"
rm -f "$MOD_ZIP"
(cd "$PROJECT_DIR" && zip -r -q -X "$MOD_ZIP" dead_signal/files dead_signal/preview.png \
    -x '*/__pycache__/*' '*.pyc')
# note : rm -f sur NOTRE archive dans le dossier de sortie (cible unique et sûre)

# LISEZ-MOI de licence : généré HORS repo (répertoire temporaire mktemp), puis ajouté
# à l'entrée dead_signal/LISEZ-MOI-LOCAL-ONLY.txt de l'archive.
if [ "$STATUS" != "ORIGINAL" ]; then
    TMPD="$(mktemp -d)"
    mkdir -p "$TMPD/dead_signal"
    cat > "$TMPD/dead_signal/LISEZ-MOI-LOCAL-ONLY.txt" <<'EOF'
DEAD SIGNAL — ARCHIVE LOCAL-ONLY (NE PAS REDISTRIBUER)
=======================================================

Usage LOCAL uniquement (installation dans le dossier mods de VOTRE jeu).
Redistribution ou publication INTERDITES (Steam Workshop ou autre) tant que les
fichiers ci-dessous n'ont pas été remplacés par des originaux.

This archive is LOCAL-ONLY: the files below derive from third-party work.
Local use only — do not redistribute or publish.

EOF
    printf '%s\n' "$PROVENANCE" >> "$TMPD/dead_signal/LISEZ-MOI-LOCAL-ONLY.txt"
    (cd "$TMPD" && zip -q -X "$MOD_ZIP" dead_signal/LISEZ-MOI-LOCAL-ONLY.txt)
    find "$TMPD" -depth -delete
fi

echo "   contenu :"
unzip -l "$MOD_ZIP" | tail -n +2 | head -n -2 | awk '{print "   ", $4}' | sort | sed -n '1,60p'
FILE_COUNT=$(unzip -l "$MOD_ZIP" | tail -n +2 | head -n -2 | wc -l)
echo "   ($FILE_COUNT fichiers)"

# vérifications du paquet mod (liste capturée d'abord : grep -q sur un pipe
# provoquerait un SIGPIPE d'unzip, que pipefail transformerait en faux echec)
MOD_LIST="$(unzip -l "$MOD_ZIP")"
grep -q "dead_signal/files/main.lua" <<< "$MOD_LIST" || {
    echo "ERREUR : main.lua absent de l'archive mod" >&2; exit 1; }
grep -q "dead_signal/files/maps/quarantine.gdsmap" <<< "$MOD_LIST" || {
    echo "ERREUR : quarantine.gdsmap absent de l'archive mod" >&2; exit 1; }
if [ "$STATUS" != "ORIGINAL" ]; then
    grep -q "dead_signal/LISEZ-MOI-LOCAL-ONLY.txt" <<< "$MOD_LIST" || {
        echo "ERREUR : LISEZ-MOI-LOCAL-ONLY.txt absent de l'archive LOCAL-ONLY" >&2; exit 1; }
else
    if grep -q "LISEZ-MOI-LOCAL-ONLY" <<< "$MOD_LIST"; then
        echo "ERREUR : LISEZ-MOI-LOCAL-ONLY présent alors que status=ORIGINAL" >&2; exit 1
    fi
fi
if grep -Eq "\.git|__pycache__|\.pyc|_backups|_reference|tools/|diagnostics|game_extracted|api_dump|engine_.*\.txt|game_.*\.txt" <<< "$MOD_LIST"; then
    echo "ERREUR : fichiers indesrables dans l'archive mod" >&2; exit 1
fi
echo "   verification : main.lua + gdsmap presents, aucun fichier de dev. OK"

# --- archive des sources ---
echo "-- archive sources : $SRC_ZIP"
rm -f "$SRC_ZIP"
# Exclusions licence + hygiène (en plus des binaires régénérables) :
#   - dead_signal/files/maps/*.gdsmap : reconstruites par tools/map_antidote/ ;
#   - pas de RECON.md racine (infos machine/personnelles) — il n'est plus ajouté ;
#   - preview.png (refaite par tools/apercu.py) et preview_zombies.png : images du jeu.
(cd "$PROJECT_DIR" && zip -r -q -X "$SRC_ZIP" dead_signal \
    -x 'dead_signal/files/textures/*' 'dead_signal/files/sounds/*' 'dead_signal/files/music/*' \
       'dead_signal/files/maps/*.gdsmap' \
       'dead_signal/preview.png' 'dead_signal/preview_zombies.png' \
       '*/__pycache__/*' '*.pyc' 'dist/*')
# les images, les sons et les maps sont régénérés par les outils de tools/.

echo "   contenu (sommaire) :"
unzip -l "$SRC_ZIP" | tail -n +2 | head -n -2 | awk '{print $4}' | sed 's|/.*||' | sort | uniq -c | sort -rn | sed -n '1,10p'
SRC_COUNT=$(unzip -l "$SRC_ZIP" | tail -n +2 | head -n -2 | wc -l)
echo "   ($SRC_COUNT fichiers)"

SRC_LIST="$(unzip -l "$SRC_ZIP")"
if grep -Eq "\.git/|_backups/|_reference/|luajit-src|diagnostics|game_extracted|api_dump|engine_.*\.txt|game_.*\.txt|\.gdsmap$| RECON\.md$|test_launch\.sh$|preview(_zombies)?\.png$" <<< "$SRC_LIST"; then
    echo "ERREUR : fichiers indesrables ou soumis a licence dans l'archive sources" >&2; exit 1
fi
echo "   verification : pas de .git/_backups/_reference/.gdsmap/RECON.md racine/outils de dev. OK"

echo
echo "== packaging termine =="
ls -la "$DIST_DIR"
echo
if [ "$STATUS" != "ORIGINAL" ]; then
    echo "RAPPEL : archive mod LOCAL-ONLY — usage local uniquement, ne pas redistribuer ni"
    echo "  publier. package.sh --workshop reste refusé tant que tools/provenance.py signale"
    echo "  un fichier non publiable (voir LICENSES.md)."
fi
echo "Installation depuis l'archive mod :"
echo "  unzip \"$MOD_ZIP\" -d \"<jeu>/mods/\""
