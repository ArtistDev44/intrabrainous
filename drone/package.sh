#!/usr/bin/env bash
# DRONE — tests puis archive du mod : dist/drone_mod_<version>.zip (drone/files/...).
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="$(sed -nE "s/.*modVersion = '([^']+)'.*/\1/p" "$ROOT/files/scripts/config.lua")"
DIST="${DRONE_DIST_DIR:-$ROOT/../dist}"
ZIP="$DIST/drone_mod_${VERSION}.zip"
"$ROOT/tools/tests/run_tests.sh"
python3 "$ROOT/tools/provenance.py"
mkdir -p "$DIST"
rm -f "$ZIP"
(cd "$ROOT/.." && zip -r -q -X "$ZIP" "$(basename "$ROOT")/files")
unzip -l "$ZIP"
unzip -l "$ZIP" | grep -q 'drone/files/main.lua'
echo "archive : $ZIP"
