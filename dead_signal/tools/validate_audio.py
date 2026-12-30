#!/usr/bin/env python3
"""Validation audio DEAD SIGNAL, sans modifier les assets.

Pour chaque OGG : décodage FFmpeg complet et peak `astats` (échec si > 0 dBFS).
Pour les cinq boucles : comparaison du saut dernier->premier échantillon au
p99,9 des sauts internes (heuristique de discontinuité, pas une écoute).
Couverture : chaque chemin .ogg litteral de files/scripts/audio_director.lua
(définitions registerAll + contenus de playlist) doit exister dans files/ —
un fichier manquant provoque un « Could not open file ... Does not exist »
in-game (crashlog 2026-12-23 18:54:08).
Mono : chaque one-shot de files/sounds/zombies/ doit avoir 1 canal — le moteur
ne positionne en 3D (soundObj:setPosition, panning) que les sources mono
(engine/sound_container.lua:47 pose noPosAdjustSpatial = canaux > 1 et :394
saute setPosition dans ce cas) ; un zombie stéréo perdrait la spatialisation.

Prérequis : ffmpeg, ffprobe, Python 3 + numpy.
Usage : python3 dead_signal/tools/validate_audio.py
Code de sortie 0 si tous les contrôles passent.
"""

import json
import pathlib
import re
import subprocess
import sys

import numpy as np

PROJECT_DIR = pathlib.Path(__file__).resolve().parent.parent
FILES_DIR = PROJECT_DIR / "files"
AUDIO_DIRECTOR = FILES_DIR / "scripts" / "audio_director.lua"
LOOP_FILES = (
    "music/ds_ambience_tank.ogg",
    "music/ds_music_night.ogg",
    "music/ds_music_hunt.ogg",
    "music/ds_music_menu.ogg",
    "sounds/ambience/ds_wind_loop.ogg",
)
PEAK_RE = re.compile(r"Peak level dB:\s*(-?[0-9.]+)")
# Litteral .ogg, eventuellement precede de `S .. ` (S = 'sounds/' dans
# audio_director.registerAll) : dans ce cas le chemin reel est prefixe.
OGG_LITERAL_RE = re.compile(r"(S\s*\.\.\s*)?'([A-Za-z0-9_./-]+\.ogg)'")
SOUNDS_PREFIX = "sounds/"
LOOP_RATIO_LIMIT = 2.0


def run(command):
    return subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def check_ogg(path):
    proc = run([
        "ffmpeg", "-hide_banner", "-nostdin", "-i", str(path),
        "-af", "astats", "-f", "null", "-",
    ])
    if proc.returncode != 0:
        return None, proc.stderr.decode("utf-8", errors="replace").strip()
    values = [float(value) for value in PEAK_RE.findall(proc.stderr.decode("utf-8", errors="replace"))]
    if not values:
        return None, "peak astats absent"
    return max(values), None


def check_channels(path):
    """Nombre de canaux via ffprobe — (canaux, None) ou (None, erreur)."""
    proc = run([
        "ffprobe", "-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=channels", "-of", "csv=p=0", str(path),
    ])
    if proc.returncode != 0:
        return None, proc.stderr.decode("utf-8", errors="replace").strip()
    try:
        return int(proc.stdout.decode("utf-8", errors="replace").strip()), None
    except ValueError:
        return None, "nombre de canaux illisible"


def check_loop(path):
    probe = run([
        "ffprobe", "-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=channels", "-of", "json", str(path),
    ])
    if probe.returncode != 0:
        return None, probe.stderr.decode("utf-8", errors="replace").strip()
    channels = json.loads(probe.stdout)["streams"][0]["channels"]
    decoded = run([
        "ffmpeg", "-v", "error", "-nostdin", "-i", str(path),
        "-f", "f32le", "-acodec", "pcm_f32le", "-",
    ])
    if decoded.returncode != 0:
        return None, decoded.stderr.decode("utf-8", errors="replace").strip()
    samples = np.frombuffer(decoded.stdout, dtype="<f4").reshape(-1, channels)
    if len(samples) < 2:
        return None, "échantillons insuffisants"
    boundary = np.abs(samples[0] - samples[-1])
    reference = np.percentile(np.abs(np.diff(samples, axis=0)), 99.9, axis=0)
    ratio = np.where(
        reference > 1e-9,
        boundary / reference,
        np.where(boundary > 1e-6, np.inf, 0.0),
    )
    return (float(np.max(ratio)), float(np.max(boundary)), channels), None


def check_coverage(failures):
    """Chaque .ogg litteral d'audio_director.lua doit exister dans files/."""
    if not AUDIO_DIRECTOR.is_file():
        failures.append(f"{AUDIO_DIRECTOR.name}: audio_director.lua absent")
        return 0
    text = AUDIO_DIRECTOR.read_text(encoding="utf-8")
    referenced = set()
    for match in OGG_LITERAL_RE.finditer(text):
        prefix, literal = match.group(1), match.group(2)
        referenced.add((SOUNDS_PREFIX if prefix else "") + literal)
    referenced = sorted(referenced)
    missing = 0
    for relative in referenced:
        if not (FILES_DIR / relative).is_file():
            missing += 1
            failures.append(f"audio_director.lua référence {relative} : absent de files/")
    print(f"Couverture audio_director.lua : {len(referenced) - missing}/{len(referenced)} "
          f"chemins présents dans files/")
    return len(referenced)


def main():
    files = sorted(FILES_DIR.rglob("*.ogg"))
    if not files:
        print("ERREUR : aucun OGG trouvé")
        return 1
    failures = []
    peaks = []
    decode_errors = 0
    for path in files:
        peak, error = check_ogg(path)
        relative = path.relative_to(FILES_DIR)
        if error:
            decode_errors += 1
            failures.append(f"{relative}: {error}")
        else:
            peaks.append((peak, relative))
            if peak > 0:
                failures.append(f"{relative}: peak {peak:.2f} dBFS > 0")
    print(f"OGG décodés : {len(files) - decode_errors}/{len(files)}")
    if peaks:
        peak, name = max(peaks, key=lambda item: item[0])
        print(f"Peak maximal : {peak:.2f} dBFS — {name}")
        print(f"Fichiers au-dessus de 0 dBFS : {sum(peak > 0 for peak, _ in peaks)}")

    check_coverage(failures)

    # Spatialisation 3D moteur : seules les sources MONO recoivent
    # soundObj:setPosition (engine/sound_container.lua:47 pose
    # noPosAdjustSpatial = canaux > 1 ; :394 saute setPosition dans ce cas).
    # Tout one-shot zombie stéréo perdrait le panning — contrôle objectif.
    zombie_dir = FILES_DIR / "sounds" / "zombies"
    mono_checked = 0
    for path in sorted(zombie_dir.glob("*.ogg")):
        channels, error = check_channels(path)
        relative = path.relative_to(FILES_DIR)
        if error:
            failures.append(f"{relative}: {error}")
            continue
        mono_checked += 1
        if channels != 1:
            failures.append(
                f"{relative}: {channels} canaux — mono requis pour la 3D "
                "(sound_container.lua:47/394, noPosAdjustSpatial)"
            )
    print(f"One-shots zombie contrôlés mono : {mono_checked} "
          f"dans {zombie_dir.relative_to(FILES_DIR)}/")

    for relative in LOOP_FILES:
        path = FILES_DIR / relative
        if not path.is_file():
            failures.append(f"{relative}: boucle absente")
            continue
        result, error = check_loop(path)
        if error:
            failures.append(f"{relative}: {error}")
            continue
        ratio, boundary, channels = result
        print(
            f"Boucle {path.name} : canaux={channels}, "
            f"saut_frontière/p99.9={ratio:.3f}, saut abs max={boundary:.6f}"
        )
        if ratio > LOOP_RATIO_LIMIT:
            failures.append(
                f"{relative}: discontinuité de boucle {ratio:.3f} > {LOOP_RATIO_LIMIT}"
            )

    for failure in failures:
        print("ERREUR  " + failure)
    if failures:
        print(f"== bilan : {len(failures)} erreur(s) ==")
        return 1
    print("== bilan : décodage, peaks et frontières de boucles VALIDES ==")
    print("Réserve : ce contrôle objectif ne remplace pas une écoute en jeu.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
