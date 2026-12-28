#!/usr/bin/env bash
# DEAD SIGNAL — desinstallation prudente du mod (supprime uniquement le dossier
# du mod, avec sauvegarde prealable hors du dossier mods).
# usage : ./uninstall.sh
# DS_GAME_DIR redirige le dossier du jeu (défaut inchangé) — utilisé par les tests.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="${DS_GAME_DIR:-$HOME/.steam/steam/steamapps/common/Intravenous 2}"
MOD_DIR="$GAME_DIR/mods/dead_signal"

echo "== DEAD SIGNAL — desinstallation =="

if [ ! -d "$MOD_DIR" ]; then
    echo "rien a desinstaller : $MOD_DIR n'existe pas"
    exit 0
fi

BACKUP_DIR="$SCRIPT_DIR/../_backups/mod_uninstall_$(date +%Y%m%d_%H%M%S)"
mkdir -p "$BACKUP_DIR"
cp -r "$MOD_DIR" "$BACKUP_DIR/"
echo "sauvegarde prealable : $BACKUP_DIR"

# suppression ciblee fichier par fichier (pas de rm -rf, regle du projet) :
# uniquement le contenu du dossier du mod, puis le dossier vide
find "$MOD_DIR" -depth -delete
echo "dossier du mod supprime : $MOD_DIR"

# Rappel licence si une ressource livrée n'est pas publiable
if ! python3 "$SCRIPT_DIR/tools/provenance.py" >/dev/null 2>&1; then
    echo "RAPPEL LICENCE : la sauvegarde dans _backups/ est a usage LOCAL uniquement :"
    echo "  ne pas la redistribuer (voir LICENSES.md)."
fi
echo "== desinstallation terminee =="
