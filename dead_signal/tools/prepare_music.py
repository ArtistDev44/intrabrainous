#!/usr/bin/env python3
"""Zombie Mode Intrabrainous : les trois musiques du mode zombie, à partir des morceaux d'origine.

    prepare_music.py DOSSIER   le dossier où sont les trois fichiers téléchargés sur OpenGameArt

    files/music/ds_music_night.ogg  « Post Apocalyptic Wastelands » (Juhani Junkala, CC0)
    files/music/ds_music_hunt.ogg   « Dark Ambience Loop » (Iwan Gabovitch, CC-BY 3.0)
    files/music/ds_music_menu.ogg   « Infestation in the Control Room » (Joth, CC0)

Les morceaux ne sont pas changés, sauf leur niveau (les deux premiers touchent la saturation, le
troisième est presque inaudible), un encodage plus léger, et leur raccord :
  - le deuxième claquait en bouclant : 0,25 s de la fin fondue sur le début, et la boucle commence à
    son endroit le plus calme ;
  - le troisième est un MP3 : le silence que ce format ajoute aux deux bouts est coupé.
Les transitions en jeu sont dans files/scripts/zombie_music.lua. Prérequis : ffmpeg, numpy.
"""
import pathlib
import subprocess
import sys

import numpy as np

MUSIC = pathlib.Path(__file__).resolve().parent.parent / 'files' / 'music'
RATE = 44100
PEAK = 0.89     # -1 dBFS
# sortie : source ; keep = (premier échantillon, longueur) ; blend = s de la fin fondues sur le début ;
# start = s où la boucle commence ; quality = qualité Vorbis
TRACKS = {
    'ds_music_night.ogg': dict(source='Juhani Junkala - Post Apocalyptic Wastelands [Loop Ready].ogg', quality=4),
    'ds_music_hunt.ogg': dict(source='Iwan Gabovitch - Dark Ambience Loop.ogg', quality=6, blend=0.25, start=27.74),
    # 1057 = retards de l'encodeur (528) et du décodeur (529) MP3 ; la longueur vient de l'étiquette iTunSMPB
    'ds_music_menu.ogg': dict(source='Infestation in the Control Room.mp3', quality=5, keep=(1057, 2098426)),
}


def decode(path):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-i', str(path), '-f', 'f32le', '-ac', '2',
                          '-ar', str(RATE), '-'], check=True, stdout=subprocess.PIPE).stdout
    return np.frombuffer(raw, dtype='<f4').reshape(-1, 2)


def seamless(samples, seconds):
    """La fin se fond dans le début ; la boucle repart juste après, là où le début continue."""
    n = int(seconds * RATE)
    if n == 0:
        return samples
    t = np.linspace(0, np.pi / 2, n, endpoint=False)[:, None]
    blend = samples[-n:] * np.cos(t) + samples[:n] * np.sin(t)
    return np.concatenate([samples[n:-n], blend])


def prepare(folder, track):
    samples = decode(folder / track['source'])
    if 'keep' in track:
        first, length = track['keep']
        samples = samples[first:first + length]
    samples = seamless(samples, track.get('blend', 0))
    samples = np.roll(samples, -int(track.get('start', 0) * RATE), axis=0)
    return samples * PEAK / np.abs(samples).max()


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for name, track in TRACKS.items():
        samples = prepare(pathlib.Path(sys.argv[1]), track)
        subprocess.run(['ffmpeg', '-v', 'error', '-nostdin', '-y', '-f', 'f32le', '-ac', '2', '-ar', str(RATE),
                        '-i', '-', '-map_metadata', '-1', '-c:a', 'libvorbis', '-q:a', str(track['quality']),
                        '-fflags', '+bitexact', '-flags:a', '+bitexact', str(MUSIC / name)],
                       input=samples.astype('<f4').tobytes(), check=True)
        print(name, '%.2f s' % (len(samples) / RATE), '%.1f Mo' % ((MUSIC / name).stat().st_size / 1e6))


if __name__ == '__main__':
    main()
