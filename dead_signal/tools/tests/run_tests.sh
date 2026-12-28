#!/usr/bin/env bash
# DEAD SIGNAL — lance les tests Lua avec LuaJIT 2.1 puis les tests Python.
# Usage : ./run_tests.sh [chemin_luajit]
# Sans argument, cherche luajit dans : $LUAJIT, puis les emplacements connus
# (build local du projet, luajit systeme).
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../../.." && pwd)"

find_luajit() {
    if [ -n "${1:-}" ]; then echo "$1"; return 0; fi
    if [ -n "${LUAJIT:-}" ]; then echo "$LUAJIT"; return 0; fi
    local candidates=(
        "$PROJECT_DIR/_reference/luajit-src/src/luajit"
        "$(command -v luajit 2>/dev/null)"
        "$(command -v luajit2 2>/dev/null)"
    )
    for c in "${candidates[@]}"; do
        if [ -n "$c" ] && [ -x "$c" ]; then echo "$c"; return 0; fi
    done
    return 1
}

LUAJIT_BIN="$(find_luajit "${1:-}")" || {
    echo "ERREUR : aucun interpréteur LuaJIT trouvé." >&2
    echo "Construire LuaJIT 2.1 localement :" >&2
    echo "  git clone --branch v2.1 --depth 1 https://github.com/LuaJIT/LuaJIT.git _reference/luajit-src" >&2
    echo "  make -C _reference/luajit-src -j4" >&2
    exit 1
}

echo "== DEAD SIGNAL — tests unitaires =="
echo "interpréteur : $LUAJIT_BIN"
"$LUAJIT_BIN" -v 2>&1 | head -1
echo

cd "$SCRIPT_DIR" || exit 1
FAIL=0
for t in test_*.lua; do
    [ "$t" = "test_harness.lua" ] && continue
    echo "--- $t ---"
    if ! "$LUAJIT_BIN" "$t"; then
        FAIL=1
    fi
    echo
done

echo "--- isolation des mods (chacun seul, puis ensemble) ---"
"$LUAJIT_BIN" "$PROJECT_DIR/tools/test_isolation.lua" "$PROJECT_DIR" || FAIL=1
echo

echo "--- tests Python assets/validateurs ---"
if command -v python3 >/dev/null 2>&1; then
    if ! PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover \
        -s "$SCRIPT_DIR" -p 'ds_test_*.py'; then
        FAIL=1
    fi
else
    echo "ERREUR : python3 est requis pour les tests d'assets." >&2
    FAIL=1
fi
echo

if [ "$FAIL" -eq 0 ]; then
    echo "== TOUS LES TESTS PASSENT =="
else
    echo "== DES TESTS ONT ECHOUE ==" >&2
fi
exit $FAIL
