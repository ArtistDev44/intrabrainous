#!/usr/bin/env bash
# Vérification LuaJIT de tous les fichiers puis tests hors du jeu.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LUA="${LUAJIT:-$ROOT/../_reference/luajit-src/src/luajit}"
[ -x "$LUA" ] || LUA="$(command -v luajit)" || { echo "luajit introuvable"; exit 1; }
status=0
while IFS= read -r file; do
	"$LUA" -e "assert(loadfile([[$file]]))" || status=1
done < <(find "$ROOT/files" "$ROOT/tools/tests" -name '*.lua' | sort)
for test in "$ROOT"/tools/tests/test_*.lua; do
	"$LUA" -e "DRONE_FILES=[[$ROOT/files]] package.path=[[$ROOT/tools/tests/?.lua;]]..package.path" "$test" || status=1
done
"$LUA" "$ROOT/../tools/test_isolation.lua" "$ROOT/.." || status=1
exit $status
