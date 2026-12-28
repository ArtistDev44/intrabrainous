#!/usr/bin/env python3
"""DEAD SIGNAL - les deux cartes zombies dans l'editeur du jeu.

L'editeur ne liste que le dossier maps/ du jeu (game.MAP_DIRECTORY, dans les donnees du joueur) : les cartes
du mod n'y sont pas. Elles y sont copiees sous un nom reconnaissable, puis rapportees dans le mod.

Usage : python3 cartes_editeur.py ouvrir    cartes du mod -> editeur
        python3 cartes_editeur.py garder    cartes retouchees dans l'editeur -> mod (depot et jeu installe)

Une carte gardee recoit un temoin dans tools/map_antidote/retouches/ : son generateur ne l'ecrase plus
(moteur.ecrire). Supprimer le temoin rend la main au generateur et perd les retouches."""
import filecmp, os, shutil, sys, time
from pathlib import Path

RACINE = Path(__file__).resolve().parents[2]
CARTES = RACINE / "dead_signal" / "files" / "maps"
TEMOINS = RACINE / "dead_signal" / "tools" / "map_antidote" / "retouches"
SAUVEGARDES = RACINE / "_backups" / "cartes"
STEAM = Path.home() / ".steam" / "steam" / "steamapps"
JEU = STEAM / "common" / "Intravenous 2" / "mods" / "dead_signal" / "files" / "maps"
EDITEUR = STEAM / "compatdata" / "2608270" / "pfx" / "drive_c" / "users" / "steamuser" / "AppData" / "Roaming" / "intravenous2" / "maps"
# nom dans la liste de l'editeur : le 0 les place en tete
NOMS = {"quarantine": "0_zombie_quarantaine", "antidote": "0_zombie_antidote"}


def mettre_de_cote(fichier):
    SAUVEGARDES.mkdir(parents=True, exist_ok=True)
    shutil.copy2(fichier, SAUVEGARDES / f"{time.strftime('%Y%m%d_%H%M%S')}_{fichier.name}")


def ouvrir():
    EDITEUR.mkdir(parents=True, exist_ok=True)
    for carte, nom in NOMS.items():
        source, copie = CARTES / f"{carte}.gdsmap", EDITEUR / f"{nom}.gdsmap"
        if copie.exists() and not filecmp.cmp(source, copie, shallow=False):
            if copie.stat().st_mtime > source.stat().st_mtime:
                print(f"{nom} : retouches pas encore gardees, laissee telle quelle (lancer « garder »)")
                continue
            mettre_de_cote(copie)
        shutil.copy2(source, copie)
        print(f"{nom} : dans l'editeur")


def garder():
    for carte, nom in NOMS.items():
        cible, copie = CARTES / f"{carte}.gdsmap", EDITEUR / f"{nom}.gdsmap"
        if not copie.exists() or filecmp.cmp(cible, copie, shallow=False):
            print(f"{nom} : rien a garder")
            continue
        mettre_de_cote(cible)
        shutil.copy2(copie, cible)
        TEMOINS.mkdir(parents=True, exist_ok=True)
        (TEMOINS / carte).write_text("Retouchee dans l'editeur : ne pas regenerer.\n")
        if JEU.is_dir():
            shutil.copy2(copie, JEU / cible.name)
        print(f"{nom} : gardee dans {cible.relative_to(RACINE)}")


if __name__ == "__main__":
    actions = {"ouvrir": ouvrir, "garder": garder}
    if len(sys.argv) != 2 or sys.argv[1] not in actions:
        sys.exit(__doc__)
    actions[sys.argv[1]]()
