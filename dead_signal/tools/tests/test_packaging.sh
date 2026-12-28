#!/usr/bin/env bash
# DEAD SIGNAL — tests de la politique de packaging, UNIQUEMENT sur copie temporaire.
#
# Garanties de sécurité :
#   - copie dead_signal/ dans un répertoire mktemp ; tous les package.sh /
#     install.sh / uninstall.sh / verify_integration.py exécutés le sont DEPUIS
#     la copie, jamais depuis le vrai repo ;
#   - DS_DIST_DIR redirige les archives vers le temporaire (jamais dist/ réel) ;
#   - DS_GAME_DIR redirige install/uninstall vers un faux jeu ; de PLUS, dans la
#     copie, le GAME_DIR par défaut est neutralisé (sed) pour qu'un éventuel
#     défaut de prise en compte de DS_GAME_DIR échoue au lieu de toucher au
#     vrai jeu ; le défaut réel est vérifié séparément par grep (lecture seule).
#
# Note : les listings unzip sont capturés dans une variable AVANT grep — un
# « unzip -l | grep -q » direct provoquerait un SIGPIPE d'unzip que pipefail
# transformerait en faux échec.
#
# Usage : bash tools/tests/test_packaging.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_MOD="$(cd "$HERE/../.." && pwd)"          # .../dead_signal (vrai repo, lecture seule)
TMP="$(mktemp -d /tmp/ds_packaging_test.XXXXXX)"
cleanup() { find "$TMP" -depth -delete 2>/dev/null || true; }
trap cleanup EXIT

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "OK   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }

# zip_has <zip> <pattern grep -E> : vrai si le pattern matche une entrée du zip
zip_has() {
    local list
    list="$(unzip -l "$1" 2>/dev/null)"
    grep -qE "$2" <<< "$list"
}

echo "== tests packaging (copie temporaire : $TMP) =="

# --- 0. syntaxe bash des vrais scripts (lecture seule) ---
for f in package.sh install.sh uninstall.sh; do
    if bash -n "$SRC_MOD/$f" 2>/dev/null; then ok "bash -n $f"; else bad "bash -n $f"; fi
done

# --- copie temporaire du mod ---
cp -r "$SRC_MOD" "$TMP/dead_signal"
MOD="$TMP/dead_signal"
VERSION="$(grep -m1 "modVersion" "$MOD/files/scripts/config.lua" | sed -E "s/.*'([^']+)'.*/\1/")"
if [ -z "$VERSION" ]; then VERSION="0.0.0"; fi
LOCAL_ZIP_NAME="dead_signal_mod_LOCAL-ONLY_${VERSION}.zip"
STD_ZIP_NAME="dead_signal_mod_${VERSION}.zip"
SRC_ZIP_NAME="dead_signal_sources_${VERSION}.zip"

# sécurité : dans la COPIE uniquement, neutraliser le GAME_DIR par défaut
sed -i 's|^GAME_DIR=.*|GAME_DIR="${DS_GAME_DIR:-/nonexistent-ds-test-default}"|' \
    "$MOD/install.sh" "$MOD/uninstall.sh"
# le vrai repo doit garder son défaut et connaître DS_GAME_DIR (grep lecture seule)
grep -q 'DS_GAME_DIR' "$SRC_MOD/install.sh" \
    && ok "install.sh reel : DS_GAME_DIR present" || bad "install.sh reel : DS_GAME_DIR absent"
grep -qF 'DS_GAME_DIR:-$HOME' "$SRC_MOD/install.sh" \
    && ok "install.sh reel : defaut inchange" || bad "install.sh reel : defaut modifie"
grep -qF 'DS_GAME_DIR:-$HOME' "$SRC_MOD/uninstall.sh" \
    && ok "uninstall.sh reel : defaut inchange" || bad "uninstall.sh reel : defaut modifie"

# --- état connu dans la copie : tout publiable, sauf les zombies ---
sed -i -E 's/^[A-Z0-9_]+ ([0-9a-f]{64} )/ORIGINAL \1/; /textures\/zombies\//s/^ORIGINAL/DERIVED_GAME/' "$MOD/ASSET_PROVENANCE.txt"
grep -q '^DERIVED_GAME ' "$MOD/ASSET_PROVENANCE.txt" && ok "copie : zombies dérivés" || bad "copie : aucun fichier dérivé"

# --- cas 1 : défaut + derived => LOCAL-ONLY + LISEZ-MOI + map ; sources nettoyées ---
export DS_DIST_DIR="$TMP/dist_case1"; mkdir -p "$DS_DIST_DIR"
OUT1=$("$MOD/package.sh" 2>&1); RC1=$?
[ $RC1 -eq 0 ] && ok "cas1 defaut derived : exit 0" || { bad "cas1 exit=$RC1"; echo "$OUT1" | tail -5; }
[ -f "$DS_DIST_DIR/$LOCAL_ZIP_NAME" ] && ok "cas1 : archive LOCAL-ONLY produite" || bad "cas1 : LOCAL-ONLY absent"
[ ! -f "$DS_DIST_DIR/$STD_ZIP_NAME" ] && ok "cas1 : pas d'archive au nom standard" || bad "cas1 : archive standard presente"
zip_has "$DS_DIST_DIR/$LOCAL_ZIP_NAME" "dead_signal/LISEZ-MOI-LOCAL-ONLY\.txt" \
    && ok "cas1 : LISEZ-MOI dans le zip" || bad "cas1 : LISEZ-MOI absent"
zip_has "$DS_DIST_DIR/$LOCAL_ZIP_NAME" "dead_signal/files/maps/quarantine\.gdsmap" \
    && ok "cas1 : gdsmap present dans LOCAL-ONLY (usage local)" || bad "cas1 : gdsmap absent"
echo "$OUT1" | grep -qi "LOCAL uniquement" \
    && ok "cas1 : WARNING licence affiche" || bad "cas1 : WARNING licence absent"
[ -f "$DS_DIST_DIR/$SRC_ZIP_NAME" ] && ok "cas1 : archive sources produite" || bad "cas1 : sources absentes"
zip_has "$DS_DIST_DIR/$SRC_ZIP_NAME" "\.gdsmap" \
    && bad "cas1 : gdsmap present dans les sources" || ok "cas1 : sources sans gdsmap"
zip_has "$DS_DIST_DIR/$SRC_ZIP_NAME" " RECON\.md$" \
    && bad "cas1 : RECON.md racine dans les sources" || ok "cas1 : sources sans RECON.md racine"
zip_has "$DS_DIST_DIR/$SRC_ZIP_NAME" "ASSET_PROVENANCE\.txt" \
    && ok "cas1 : marqueur present dans les sources" || bad "cas1 : marqueur absent des sources"

# --- cas 2 : --workshop + derived => exit 1, message LICENSES.md, aucun zip ---
export DS_DIST_DIR="$TMP/dist_case2"; mkdir -p "$DS_DIST_DIR"
OUT2=$("$MOD/package.sh" --workshop 2>&1); RC2=$?
[ $RC2 -eq 1 ] && ok "cas2 --workshop derived : exit 1" || bad "cas2 : exit=$RC2 (1 attendu)"
echo "$OUT2" | grep -q "LICENSES.md" \
    && ok "cas2 : message cite LICENSES.md" || bad "cas2 : message sans LICENSES.md"
[ -z "$(ls -A "$DS_DIST_DIR")" ] \
    && ok "cas2 : aucun zip produit" || bad "cas2 : zip produit alors que refuse !"

# --- cas 2b : map originale => les images du jeu bloquent encore ---
workshop_refuse() {   # <nom du cas> <motif attendu dans le message>
    local out rc
    export DS_DIST_DIR="$TMP/dist_refus"; mkdir -p "$DS_DIST_DIR"
    out=$("$MOD/package.sh" --workshop 2>&1); rc=$?
    if [ $rc -eq 1 ] && grep -qE "$2" <<< "$out" && [ -z "$(ls -A "$DS_DIST_DIR")" ]; then
        ok "$1 : --workshop refuse, aucun zip"
    else
        bad "$1 : exit=$rc"; tail -5 <<< "$out"
    fi
}
workshop_refuse "cas2b map originale, images du jeu" "ds_zombie_normal\.png.*DERIVED_GAME"
OUT2B=$("$MOD/package.sh" 2>&1)
[ -f "$DS_DIST_DIR/$LOCAL_ZIP_NAME" ] && [ ! -f "$DS_DIST_DIR/$STD_ZIP_NAME" ] \
    && ok "cas2b : sans --workshop, l'archive reste LOCAL-ONLY" || bad "cas2b : nom d'archive"
find "$DS_DIST_DIR" -type f -delete

# --- cas 3 : tout déclaré ORIGINAL (COPIE uniquement) => --workshop produit du standard ---
sed -i 's/^DERIVED_[A-Z]*/ORIGINAL/' "$MOD/ASSET_PROVENANCE.txt"
printf 'x' > "$MOD/files/textures/inconnu.png"
workshop_refuse "cas3a fichier non déclaré" "inconnu\.png.*non déclarée"
find "$MOD/files/textures/inconnu.png" -delete
cp "$MOD/files/textures/ui/ds_icons.png" "$TMP/icons.png"; printf 'x' >> "$MOD/files/textures/ui/ds_icons.png"
workshop_refuse "cas3b fichier modifié" "ds_icons\.png.*modifié"
cp "$TMP/icons.png" "$MOD/files/textures/ui/ds_icons.png"
mv "$MOD/tools/provenance.py" "$TMP/provenance.py"
workshop_refuse "cas3c contrôle absent" "provenance\.py"
mv "$TMP/provenance.py" "$MOD/tools/provenance.py"
export DS_DIST_DIR="$TMP/dist_case3"; mkdir -p "$DS_DIST_DIR"
OUT3=$("$MOD/package.sh" --workshop 2>&1); RC3=$?
[ $RC3 -eq 0 ] && ok "cas3 --workshop ORIGINAL (faux marqueur) : exit 0" || { bad "cas3 : exit=$RC3"; echo "$OUT3" | tail -5; }
[ -f "$DS_DIST_DIR/$STD_ZIP_NAME" ] && ok "cas3 : archive standard produite" || bad "cas3 : archive standard absente"
[ ! -f "$DS_DIST_DIR/$LOCAL_ZIP_NAME" ] && ok "cas3 : pas de LOCAL-ONLY en ORIGINAL" || bad "cas3 : LOCAL-ONLY present en ORIGINAL"
zip_has "$DS_DIST_DIR/$STD_ZIP_NAME" "LISEZ-MOI" \
    && bad "cas3 : LISEZ-MOI present en ORIGINAL" || ok "cas3 : pas de LISEZ-MOI en ORIGINAL"

# --- cas 4 : défaut + ORIGINAL => nom standard ---
export DS_DIST_DIR="$TMP/dist_case4"; mkdir -p "$DS_DIST_DIR"
"$MOD/package.sh" >/dev/null 2>&1; RC4=$?
if [ $RC4 -eq 0 ] && [ -f "$DS_DIST_DIR/$STD_ZIP_NAME" ] && [ ! -f "$DS_DIST_DIR/$LOCAL_ZIP_NAME" ]; then
    ok "cas4 defaut ORIGINAL : nom standard"
else
    bad "cas4 defaut ORIGINAL : comportement inattendu (rc=$RC4)"
fi

# --- un seul fichier redevient dérivé pour les cas suivants ---
sed -i '/ds_zombie_normal\.png/s/^ORIGINAL/DERIVED_GAME/' "$MOD/ASSET_PROVENANCE.txt"

# --- cas 5 : install.sh / uninstall.sh sur faux jeu via DS_GAME_DIR ---
FAKEGAME="$TMP/fakegame"; mkdir -p "$FAKEGAME"
OUT5=$(DS_GAME_DIR="$FAKEGAME" "$MOD/install.sh" 2>&1); RC5=$?
[ $RC5 -eq 0 ] && ok "cas5 install DS_GAME_DIR : exit 0" || { bad "cas5 install exit=$RC5"; echo "$OUT5" | tail -5; }
[ -f "$FAKEGAME/mods/dead_signal/files/maps/quarantine.gdsmap" ] \
    && ok "cas5 : install copie bien le gdsmap" || bad "cas5 : gdsmap non installe"
echo "$OUT5" | grep -qi "LOCAL uniquement" \
    && ok "cas5 : rappel licence affiche a l'install" || bad "cas5 : rappel licence absent"
OUT5b=$("$MOD/install.sh" 2>&1); RC5b=$?
[ $RC5b -ne 0 ] \
    && ok "cas5 : sans DS_GAME_DIR la copie neutralisee echoue proprement" \
    || bad "cas5 : install sans DS_GAME_DIR a reussi (dangereux !)"
OUT6=$(DS_GAME_DIR="$FAKEGAME" "$MOD/uninstall.sh" 2>&1); RC6=$?
if [ $RC6 -eq 0 ] && [ ! -d "$FAKEGAME/mods/dead_signal" ]; then
    ok "cas6 uninstall DS_GAME_DIR : dossier supprime"
else
    bad "cas6 uninstall : rc=$RC6"
fi

# --- cas 7 : verify_integration.py sur la copie ---
# ré-installer pour que installed==source (qui doit exiger le gdsmap) soit vérifiable
DS_GAME_DIR="$FAKEGAME" "$MOD/install.sh" >/dev/null 2>&1
OUT7=$(DS_DIST_DIR="$TMP/dist_case1" python3 "$MOD/tools/verify_integration.py" --game-dir "$FAKEGAME" 2>&1); RC7=$?
echo "$OUT7" | grep -q "integration COMPLETE" \
    && ok "cas7 verify (LOCAL-ONLY + install locale avec gdsmap) : COMPLETE" \
    || { bad "cas7 verify : rc=$RC7"; echo "$OUT7" | grep -E "ERREUR" | head -5; }
echo "$OUT7" | grep -q "archive sources" \
    && ok "cas7 : controle archive sources present" || bad "cas7 : controle sources absent"
echo "$OUT7" | grep -q "ressources : LOCAL" \
    && ok "cas7 : ressources LOCAL" || bad "cas7 : provenance non lue"
OUT8=$(DS_DIST_DIR="$TMP/dist_case1" python3 "$MOD/tools/verify_integration.py" --game-dir "$FAKEGAME" --workshop 2>&1); RC8=$?
if [ $RC8 -eq 1 ] && echo "$OUT8" | grep -q "workshop refuse"; then
    ok "cas8 verify --workshop derived : refuse (exit 1)"
else
    bad "cas8 verify --workshop derived : rc=$RC8"
fi

# --- cas 9 : verify avec faux marqueur ORIGINAL + archives standard (dist_case3) ---
sed -i 's/^DERIVED_[A-Z]*/ORIGINAL/' "$MOD/ASSET_PROVENANCE.txt"
OUT9=$(DS_DIST_DIR="$TMP/dist_case3" python3 "$MOD/tools/verify_integration.py" --game-dir "$FAKEGAME" 2>&1); RC9=$?
echo "$OUT9" | grep -q "integration COMPLETE" \
    && ok "cas9 verify ORIGINAL : COMPLETE avec archive standard" \
    || { bad "cas9 verify ORIGINAL : rc=$RC9"; echo "$OUT9" | grep -E "ERREUR" | head -5; }
OUT10=$(DS_DIST_DIR="$TMP/dist_case3" python3 "$MOD/tools/verify_integration.py" --game-dir "$FAKEGAME" --workshop 2>&1); RC10=$?
echo "$OUT10" | grep -q "integration COMPLETE" \
    && ok "cas10 verify --workshop ORIGINAL : COMPLETE" \
    || { bad "cas10 verify --workshop ORIGINAL : rc=$RC10"; echo "$OUT10" | grep -E "ERREUR" | head -5; }

echo
echo "== bilan tests packaging : $PASS OK, $FAIL FAIL =="
[ $FAIL -eq 0 ]
