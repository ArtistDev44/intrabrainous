#!/usr/bin/env bash
# DRONE — installation locale dans <jeu>/mods/drone. Ne touche à aucun autre mod.
# DRONE_GAME_DIR redirige le dossier du jeu ; un argument .zip installe depuis l'archive.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GAME="${DRONE_GAME_DIR:-$HOME/.steam/steam/steamapps/common/Intravenous 2}"
MOD="$GAME/mods/drone"
[ -d "$GAME" ] || { echo "ERREUR : dossier du jeu introuvable : $GAME" >&2; exit 1; }
mkdir -p "$GAME/mods"
if [ -d "$MOD" ]; then
	BACKUP="$ROOT/../_backups/drone_$(date +%Y%m%d_%H%M%S)"
	mkdir -p "$BACKUP" && cp -r "$MOD" "$BACKUP/"
	echo "ancienne installation sauvegardée dans $BACKUP"
	find "$MOD" -depth -delete
fi
if [ $# -ge 1 ]; then
	unzip -q "$1" 'drone/*' -d "$GAME/mods"
else
	mkdir -p "$MOD" && cp -r "$ROOT/files" "$MOD/files"
fi
find "$MOD" -type f | sort
echo "installé : $MOD (à activer dans le menu Mods du jeu)"
