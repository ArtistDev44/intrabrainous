#!/usr/bin/env bash
# DEAD SIGNAL — installation locale du mod dans le dossier mods du jeu.
# usage : ./install.sh
# DS_GAME_DIR redirige le dossier du jeu (défaut inchangé) — utilisé par les tests
# sur copie temporaire (tools/tests/test_packaging.sh), jamais en production.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME_DIR="${DS_GAME_DIR:-$HOME/.steam/steam/steamapps/common/Intravenous 2}"
MOD_DIR="$GAME_DIR/mods/dead_signal"

echo "== DEAD SIGNAL — installation =="
echo "jeu   : $GAME_DIR"
echo "mod   : $MOD_DIR"

if [ ! -d "$GAME_DIR" ]; then
    echo "ERREUR : dossier du jeu introuvable : $GAME_DIR" >&2
    exit 1
fi

# creation du dossier mods si absent (le jeu ne le cree pas tout seul)
mkdir -p "$GAME_DIR/mods"

# sauvegarde de linstallation precedente du mod (hors mods/ : dans _backups)
if [ -d "$MOD_DIR" ]; then
    BACKUP_DIR="$SCRIPT_DIR/../_backups/mod_$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    cp -r "$MOD_DIR" "$BACKUP_DIR/"
    echo "ancienne installation sauvegardee dans $BACKUP_DIR"
fi

mkdir -p "$MOD_DIR"
# remplacement des fichiers du mod uniquement (pas de rm -rf : suppression
# ciblee fichier par fichier dans le sous-dossier files du mod)
if [ -d "$MOD_DIR/files" ]; then
    find "$MOD_DIR/files" -depth -delete
fi
cp -r "$SCRIPT_DIR/files" "$MOD_DIR/files"
# Même aperçu racine que dans l'archive mod (pas nécessaire au chargeur Lua,
# mais utile au menu et pour que installation locale et zip soient alignés).
if [ -f "$SCRIPT_DIR/preview.png" ]; then
    cp "$SCRIPT_DIR/preview.png" "$MOD_DIR/preview.png"
fi

echo "fichiers installes :"
find "$MOD_DIR" -type f | sort

# Rappel licence si une ressource livrée n'est pas publiable
if ! PROVENANCE="$(python3 "$SCRIPT_DIR/tools/provenance.py" 2>&1)"; then
    echo "RAPPEL LICENCE : $(tail -n 1 <<< "$PROVENANCE")"
    echo "  Usage LOCAL uniquement : ne pas redistribuer ni publier ce dossier"
    echo "  (liste : python3 tools/provenance.py ; voir LICENSES.md)."
fi

echo "== installation terminee =="
echo "pour lancer : steam steam://rungameid/2608270"
