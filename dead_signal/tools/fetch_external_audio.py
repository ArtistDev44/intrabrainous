#!/usr/bin/env python3
"""Reconstruit les voix zombie derivees de sources libres verifiees.

Sources (aucun fichier source n'est distribue dans le mod ; le cache reste
hors du dossier `files` et hors du paquet) — licences vérifiées sur les
pages d'origine le 2026-12-23 (lien creativecommons.org/publicdomain/zero/1.0/
ou mention « public domain » de l'auteur) :

- Wikimedia Commons, « Zombie moan », gregoryweir, domaine public :
  https://commons.wikimedia.org/wiki/File:Zombie_moan.ogg
- Freesound, « Zombie gargles », Breviceps, CC0 1.0 :
  https://freesound.org/people/Breviceps/sounds/445983/
- Freesound, « Zombie gargles 2 », Breviceps, CC0 1.0 :
  https://freesound.org/people/Breviceps/sounds/445991/
- Freesound, « Zombie dies 1 », Breviceps, CC0 1.0 :
  https://freesound.org/people/Breviceps/sounds/445982/
- Freesound, « Dragon: Several roars, growls and snarls », Breviceps, CC0 1.0 :
  https://freesound.org/people/Breviceps/sounds/479380/
- Freesound, « Zombie Groan », ChuckChuckGoof, CC0 1.0 :
  https://freesound.org/people/ChuckChuckGoof/sounds/559558/
- Freesound, « zombie growl », adharca, CC0 1.0 :
  https://freesound.org/people/adharca/sounds/323819/
- Freesound, « Monster growl.mp3 », cylon8472, CC0 1.0 :
  https://freesound.org/people/cylon8472/sounds/366671/
- Freesound, « Evil Screech », zombieallen, CC0 1.0 :
  https://freesound.org/people/zombieallen/sounds/725210/
- Freesound, « Zombie Scream », Clife, CC0 1.0 :
  https://freesound.org/people/Clife/sounds/843380/
- Freesound, « Zombie Demon Scream », Wakerone, CC0 1.0 :
  https://freesound.org/people/Wakerone/sounds/435651/
- Freesound, « Rotten Zombie Death », scorpion67890, CC0 1.0 :
  https://freesound.org/people/scorpion67890/sounds/151710/
- Freesound, « Big scary Footsteps.aif », mmaruska, CC0 1.0 :
  https://freesound.org/people/mmaruska/sounds/191657/
- Freesound, « Creepy/Horror Footsteps (and running) », Darklitstudio, CC0 1.0 :
  https://freesound.org/people/Darklitstudio/sounds/729398/
- Freesound, « Zombie Growl 1, 2, 3 et 5 », tonsil5, CC0 1.0 (vérifié le 2026-12-24) :
  https://freesound.org/people/tonsil5/sounds/555416/ (et 555415, 555414, 555417)
- Freesound, « Zombie Growl 01 », Ezcah, CC0 1.0 (vérifié le 2026-12-24) :
  https://freesound.org/people/Ezcah/sounds/204821/
- OpenGameArt, « Zombies Sound Pack », artisticdude, CC0 1.0 (2026-12-24) :
  https://opengameart.org/content/zombies-sound-pack
- OpenGameArt, « Zombie moans », Darsycho, CC0 1.0 (2026-12-24) :
  https://opengameart.org/content/zombie-moans
- OpenGameArt, « Zomby sfx pack », saturn91, CC0 1.0 (2026-12-24) :
  https://opengameart.org/content/zomby-sfx-pack
- OpenGameArt, « Monster Sound Effects Pack », Ogrebane, CC0 1.0 (2026-12-24) :
  https://opengameart.org/content/monster-sound-effects-pack

POURQUOI MONO : le moteur ne positionne dans l'espace 3D (Source:setPosition,
panning + attenuation OpenAL) que les sources MONO. Preuve par desassemblage
LuaJIT : engine/sound_container.lua:47 (setSoundObject) pose
soundData.noPosAdjustSpatial = (getChannelCount() > 1), et
engine/sound_container.lua:394 (_updateSound) saute soundObj:setPosition quand
ce drapeau est vrai. Les dérivés sont donc encodés `-ac 1` ; un dérivé stéréo
serait refusé par le contrôle de sortie de ce script.

Normalisation deux passes : le peak du signal filtré est mesuré (numpy), le
gain exact est calculé pour viser -2 dBFS, puis le fichier est encodé et re-décodé
pour vérifier peak <= 0 dBFS et canaux == 1. Les fondus évitent les clics aux
extrémités et ne font que atténuer (le peak mesuré reste une borne supérieure).

FFmpeg et numpy doivent déjà être installés ; ce script n'installe aucun paquet,
ne lance pas le jeu et ne publie rien. Les empreintes SHA-256 ci-dessous sont
épinglées : une source qui ne correspond pas est refusée avant transformation.
"""
from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
import re
from pathlib import Path
import shutil
import subprocess
import tempfile
import urllib.request
import zipfile

import numpy as np

HERE = Path(__file__).resolve().parent
DEFAULT_FILES = HERE.parent / 'files'
DEFAULT_CACHE = Path(os.environ.get('TMPDIR', '/tmp')) / 'dead_signal_audio_sources'

# Cible de peak avant encodage (marge pour le dépassement du codec Vorbis) et
# plafond de gain pour ne pas amplifier le bruit de fond des sources faibles.
TARGET_PEAK_DB = -2.0
MAX_GAIN = 4.0  # +12 dB
MAX_GAIN_LEVELED = 9.0  # +19 dB : le compresseur a déjà baissé le signal
ENCODE_PEAK_LIMIT_DB = 0.0  # échec si le fichier produit dépasse 0 dBFS

SOURCES = {
    'zombie_moan.ogg': {
        'url': 'https://upload.wikimedia.org/wikipedia/commons/e/e0/Zombie_moan.ogg',
        'sha256': '05d87640fc4a58f15404ab1a670157c6ec9ca2490b955f5602ba2624f7b173f6',
        'author': 'gregoryweir',
        'page': 'https://commons.wikimedia.org/wiki/File:Zombie_moan.ogg',
        'license': 'Domaine public (mention de l\'auteur sur la page Commons)',
        'sample_rate': 22050,
    },
    'zombie_gargles.ogg': {
        'url': 'https://cdn.freesound.org/previews/445/445983_9159316-lq.ogg',
        'sha256': '3c462497324e1182657e4539895c94ad75705a635e59abd1647491f6538552f4',
        'author': 'Breviceps',
        'page': 'https://freesound.org/people/Breviceps/sounds/445983/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'zombie_gargles2.ogg': {
        'url': 'https://cdn.freesound.org/previews/445/445991_9159316-lq.ogg',
        'sha256': '0a2dd53ec9108e9b159510b9a8dac91c41cf34040644ebe87212fe04804f1053',
        'author': 'Breviceps',
        'page': 'https://freesound.org/people/Breviceps/sounds/445991/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'zombie_dies.ogg': {
        'url': 'https://cdn.freesound.org/previews/445/445982_9159316-lq.ogg',
        'sha256': '55a275ede10cfb4cd41338c453f6f058aa372f52e51129a77ef36509b3eb5e2c',
        'author': 'Breviceps',
        'page': 'https://freesound.org/people/Breviceps/sounds/445982/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'dragon_roars.ogg': {
        'url': 'https://cdn.freesound.org/previews/479/479380_9159316-lq.ogg',
        'sha256': '0cc1f3d8e02b6de0fba15a37278d0e4fde831435b24776a24dc2d12b6d879042',
        'author': 'Breviceps',
        'page': 'https://freesound.org/people/Breviceps/sounds/479380/',
        'license': 'CC0 1.0',
        'sample_rate': 48000,
    },
    'zombie_groan_chuck.ogg': {
        'url': 'https://cdn.freesound.org/previews/559/559558_7817976-lq.ogg',
        'sha256': '24bfb25aef0e04b473f59cc977fb9a8cfee7136b2ed632ffc55098b888710515',
        'author': 'ChuckChuckGoof',
        'page': 'https://freesound.org/people/ChuckChuckGoof/sounds/559558/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'zombie_growl_adharca.ogg': {
        'url': 'https://cdn.freesound.org/previews/323/323819_4366671-lq.ogg',
        'sha256': '0bbc257b9f50630e3e33930095657e9b9e3cc75bc881957081a6078059207809',
        'author': 'adharca',
        'page': 'https://freesound.org/people/adharca/sounds/323819/',
        'license': 'CC0 1.0',
        'sample_rate': 16000,
    },
    'monster_growl_cylon.ogg': {
        'url': 'https://cdn.freesound.org/previews/366/366671_3415022-lq.ogg',
        'sha256': '320fe26da9236cbdb8d30787d23cac659eb8f2a8c4655483b14340e2fe1eb2e5',
        'author': 'cylon8472',
        'page': 'https://freesound.org/people/cylon8472/sounds/366671/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'evil_screech.ogg': {
        'url': 'https://cdn.freesound.org/previews/725/725210_985232-lq.ogg',
        'sha256': '9596c3f00bd982dae5af6227148dc8d5f4f87e1b5032cf80597aeb6b66262c61',
        'author': 'zombieallen',
        'page': 'https://freesound.org/people/zombieallen/sounds/725210/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'zombie_scream_clife.ogg': {
        'url': 'https://cdn.freesound.org/previews/843/843380_17605945-lq.ogg',
        'sha256': 'caafbb30627bf8eb9ac89f1064073ac8242214e309847dc8e18522e5e4cba085',
        'author': 'Clife',
        'page': 'https://freesound.org/people/Clife/sounds/843380/',
        'license': 'CC0 1.0',
        'sample_rate': 48000,
    },
    'zombie_demon_scream.ogg': {
        'url': 'https://cdn.freesound.org/previews/435/435651_7399650-lq.ogg',
        'sha256': 'e85f01e38872c5ee9e38a42158cde30584c82c79d16058983712c0c88981ef9a',
        'author': 'Wakerone',
        'page': 'https://freesound.org/people/Wakerone/sounds/435651/',
        'license': 'CC0 1.0',
        'sample_rate': 96000,
    },
    'rotten_zombie_death.ogg': {
        'url': 'https://cdn.freesound.org/previews/151/151710_2389125-lq.ogg',
        'sha256': '4b435e00ad92762deb03e278a57c46e76b8bc7efd2500223c4f652354b0dd55a',
        'author': 'scorpion67890',
        'page': 'https://freesound.org/people/scorpion67890/sounds/151710/',
        'license': 'CC0 1.0',
        'sample_rate': 22050,
    },
    'big_scary_footsteps.ogg': {
        'url': 'https://cdn.freesound.org/previews/191/191657_3046049-lq.ogg',
        'sha256': 'd23b2eecc35cbc3c95216635f774144a91987cbb5ffdc1a2d1f19de468ea8a8e',
        'author': 'mmaruska',
        'page': 'https://freesound.org/people/mmaruska/sounds/191657/',
        'license': 'CC0 1.0',
        'sample_rate': 48000,
    },
    'creepy_footsteps.ogg': {
        'url': 'https://cdn.freesound.org/previews/729/729398_12786774-lq.ogg',
        'sha256': '155787be0a3317f7d1ac636b101f641aa17992dc3e54fe58474c2639cfad3ad0',
        'author': 'Darklitstudio',
        'page': 'https://freesound.org/people/Darklitstudio/sounds/729398/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_16.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-16.wav',
        'sha256': '637f8d26b186005246a279fb19def56c81eebcf144c2346460ac1e4fc0075fc7',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_17.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-17.wav',
        'sha256': 'c954b6173399ed574c1c1350b8da4a5b465e0454cc810d6e49779fe121fafa34',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_8.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-8.wav',
        'sha256': '98dadef79f3cdbf120277e24e95919dfc2e853a45a7d72273a1d3c2cbc1ea823',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_19.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-19.wav',
        'sha256': '79fa7bb077c0b5c46837a63299a1df3269a2310f25b6a3055dd27a4700c74789',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_monster_8.wav': {
        'url': 'https://opengameart.org/sites/default/files/monster_sfx_pack.zip',
        'member': 'monster_sfx_pack/monster-8.wav',
        'sha256': 'ac7afb86566808f2d5b2ebf58dc3b68a0d1c2cd64cd8135d09a8d56af62928d7',
        'author': 'Ogrebane',
        'page': 'https://opengameart.org/content/monster-sound-effects-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_moans.ogg': {
        'url': 'https://opengameart.org/sites/default/files/darsycho__zombie-moans_0.ogg',
        'sha256': '49b0bd7a7908f2b3ea61ae93ccf584ab650705d62e8ed6d4c8c9f5b98ad37b05',
        'author': 'Darsycho',
        'page': 'https://opengameart.org/content/zombie-moans',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombey_06.mp3': {
        'url': 'https://opengameart.org/sites/default/files/06_zombey.mp3',
        'sha256': '38d663ff313830139b848e0dcd2b346ddc7309a44ec51f100565973aa253c852',
        'author': 'saturn91',
        'page': 'https://opengameart.org/content/zomby-sfx-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'tonsil5_growl_555416.ogg': {
        'url': 'https://cdn.freesound.org/previews/555/555416_8247784-lq.ogg',
        'sha256': '169f710bd290a4e958493b038def474605c676ee0ad0a2e29b94935e5f2ad27c',
        'author': 'tonsil5',
        'page': 'https://freesound.org/people/tonsil5/sounds/555416/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'tonsil5_growl_555415.ogg': {
        'url': 'https://cdn.freesound.org/previews/555/555415_8247784-lq.ogg',
        'sha256': '67cc8851f0c20ed033124674aecbc2384e564cf13e98ef2e06aa8aca7387d89d',
        'author': 'tonsil5',
        'page': 'https://freesound.org/people/tonsil5/sounds/555415/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'tonsil5_growl_555414.ogg': {
        'url': 'https://cdn.freesound.org/previews/555/555414_8247784-lq.ogg',
        'sha256': '5f17dd34f3b609e5b42a1e28b016206b0316b34bbf815a0fbf002ed467a46ad0',
        'author': 'tonsil5',
        'page': 'https://freesound.org/people/tonsil5/sounds/555414/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_12.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-12.wav',
        'sha256': '2b1984e3485715642a1195393fd35227eadc27b8f7eeb968956e18f4e8cb9400',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_18.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-18.wav',
        'sha256': '91c33adaf9efa32d87c364eb2a679833a24ac5586c52f675f3e9cf8cedfde199',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'oga_zombie_21.wav': {
        'url': 'https://opengameart.org/sites/default/files/zombies.zip',
        'member': 'zombies/zombie-21.wav',
        'sha256': 'd58c26ae8df808238becc3434cf46778fca4582e9fcda138bdc01f720ecbbefc',
        'author': 'artisticdude',
        'page': 'https://opengameart.org/content/zombies-sound-pack',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'ezcah_growl_204821.ogg': {
        'url': 'https://cdn.freesound.org/previews/204/204821_1900515-lq.ogg',
        'sha256': '88f1f72c7979388af74f7c6c1487462665c2faa009cc7ac2558c67fc590ebb55',
        'author': 'Ezcah',
        'page': 'https://freesound.org/people/Ezcah/sounds/204821/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
    'tonsil5_growl_555417.ogg': {
        'url': 'https://cdn.freesound.org/previews/555/555417_8247784-lq.ogg',
        'sha256': 'a691ef40056e2e9433d39c9abd1383cd667a5b201f396e4d6475acb4552285fe',
        'author': 'tonsil5',
        'page': 'https://freesound.org/people/tonsil5/sounds/555417/',
        'license': 'CC0 1.0',
        'sample_rate': 44100,
    },
}

# Dérivés : (sortie, source, filtres avant volume, fondu entrée (s), fondu sortie
# (début s, durée s)). Les `asetrate` utilisent la fréquence RÉELLE de la source
# (champ sample_rate ci-dessus) : asetrate=SR*facteur puis aresample=44100 décale
# la hauteur de `facteur` et allonge la durée de 1/facteur. Les segments des
# compilations (dragon_roars, footsteps, moans) ont été choisis par analyse
# RMS/transitoires (fenêtres 0,1-1 s) : pas le plus fort à 21,1 s, course à
# 32,6-34,4 s, rugissement à 34,2-37,4 s, râle à 3,7-5,9 s.
# L'ordre des filtres compte : atrim (timeline source) -> asetrate/aresample
# (timeline de sortie) -> filtrages -> volume (calculé) -> fondus (timeline finale).
DERIVATIVES = (
    # --- grognements : premiers enregistrements ---
    ('ds_external_moan_normal.ogg', 'zombie_moan.ogg',
     'highpass=f=65,lowpass=f=4800', 0.04, (1.94, 0.14)),
    ('ds_external_groan_normal.ogg', 'zombie_groan_chuck.ogg',
     'atrim=start=0.25:end=2.60,asetpts=PTS-STARTPTS,highpass=f=70,lowpass=f=5000',
     0.05, (2.20, 0.15)),
    ('ds_external_growl_sprinter.ogg', 'zombie_growl_adharca.ogg',
     'atrim=start=0.05:end=1.60,asetpts=PTS-STARTPTS,'
     'asetrate=16000*1.38,aresample=44100,highpass=f=180,lowpass=f=7000',
     0.02, (0.95, 0.15)),
    ('ds_external_moan_tank.ogg', 'zombie_moan.ogg',
     'asetrate=22050*0.72,aresample=44100,lowpass=f=1800', 0.08, (2.62, 0.28)),
    ('ds_external_growl_tank.ogg', 'monster_growl_cylon.ogg',
     'atrim=start=1.50:end=4.50,asetpts=PTS-STARTPTS,'
     'asetrate=44100*0.72,aresample=44100,highpass=f=35,lowpass=f=1600',
     0.08, (3.67, 0.50)),
    # --- variantes de grognement (câblées via voiceVariants) ---
    ('ds_external_screech_sprinter.ogg', 'evil_screech.ogg',
     'atrim=start=0:end=1.40,asetpts=PTS-STARTPTS,'
     'asetrate=44100*1.15,aresample=44100,highpass=f=300,lowpass=f=9000',
     0.01, (1.00, 0.20)),
    ('ds_external_roar_tank.ogg', 'dragon_roars.ogg',
     'atrim=start=34.20:end=37.40,asetpts=PTS-STARTPTS,'
     'asetrate=48000*0.78,aresample=44100,highpass=f=30,lowpass=f=2000',
     0.06, (3.60, 0.50)),
    # --- grognements ajoutés le 2026-12-24 : des enregistrements par espèce ---
    # normal : râles humains graves
    ('ds_external_growl_normal.ogg', 'oga_zombie_16.wav',
     'highpass=f=60,lowpass=f=5000', 0.02, (1.20, 0.20)),
    ('ds_external_snarl_normal.ogg', 'oga_zombie_17.wav',
     'highpass=f=60,lowpass=f=5000', 0.02, (1.35, 0.20)),
    ('ds_external_rattle_normal.ogg', 'oga_zombie_moans.ogg',
     'atrim=start=3.65:end=5.95,asetpts=PTS-STARTPTS,highpass=f=70,lowpass=f=5500',
     0.04, (2.05, 0.22)),
    # sprinter : grognements aigus et nerveux
    ('ds_external_snarl_sprinter.ogg', 'tonsil5_growl_555416.ogg',
     'atrim=start=0.03:end=2.55,asetpts=PTS-STARTPTS,'
     'asetrate=44100*1.15,aresample=44100,highpass=f=180,lowpass=f=8000',
     0.02, (1.95, 0.22)),
    ('ds_external_shriek_sprinter.ogg', 'tonsil5_growl_555415.ogg',
     'atrim=start=0.08:end=2.85,asetpts=PTS-STARTPTS,'
     'asetrate=44100*1.20,aresample=44100,highpass=f=180,lowpass=f=8000',
     0.02, (2.05, 0.22)),
    ('ds_external_yap_sprinter.ogg', 'oga_zombie_8.wav',
     'asetrate=44100*1.20,aresample=44100,highpass=f=180,lowpass=f=8000',
     0.01, (0.50, 0.12)),
    # tank : voix très basse
    ('ds_external_rumble_tank.ogg', 'oga_monster_8.wav',
     'asetrate=44100*0.70,aresample=44100,highpass=f=30,lowpass=f=1800',
     0.05, (0.95, 0.30)),
    ('ds_external_bellow_tank.ogg', 'oga_zombey_06.mp3',
     'asetrate=44100*0.80,aresample=44100,highpass=f=30,lowpass=f=1800',
     0.05, (1.30, 0.30)),
    # cracheur : gargouillis, hauteur abaissée dans le fichier
    ('ds_external_gargle_spitter.ogg', 'zombie_gargles.ogg',
     'asetrate=44100*0.76,aresample=44100,highpass=f=70,lowpass=f=4500',
     0.02, (0.95, 0.18)),
    ('ds_external_gargle2_spitter.ogg', 'zombie_gargles2.ogg',
     'asetrate=44100*0.80,aresample=44100,highpass=f=70,lowpass=f=4500',
     0.02, (1.20, 0.20)),
    ('ds_external_bubble_spitter.ogg', 'tonsil5_growl_555414.ogg',
     'atrim=start=0.05:end=2.20,asetpts=PTS-STARTPTS,'
     'tremolo=f=19:d=0.6,highpass=f=80,lowpass=f=4500',
     0.03, (1.90, 0.24)),
    ('ds_external_retch_spitter.ogg', 'oga_zombie_19.wav',
     'asetrate=44100*0.80,aresample=44100,highpass=f=80,lowpass=f=4500',
     0.02, (1.00, 0.20)),
    # explosif : voix brûlée (acrusher) qui halète (tremolo lent et profond)
    ('ds_external_wheeze_exploder.ogg', 'tonsil5_growl_555417.ogg',
     'atrim=start=0.05:end=2.30,asetpts=PTS-STARTPTS,asetrate=44100*0.92,'
     'aresample=44100,acrusher=bits=7:mode=log:aa=1:mix=0.4,'
     'tremolo=f=5.5:d=0.8,highpass=f=140,lowpass=f=6000',
     0.03, (2.10, 0.25)),
    ('ds_external_pant_exploder.ogg', 'ezcah_growl_204821.ogg',
     'atrim=start=0.10:end=2.30,asetpts=PTS-STARTPTS,asetrate=44100*1.22,'
     'aresample=44100,acrusher=bits=6:mode=log:aa=1:mix=0.5,'
     'tremolo=f=6.5:d=0.85,highpass=f=140,lowpass=f=6000',
     0.03, (1.50, 0.25)),
    ('ds_external_rasp_exploder.ogg', 'oga_zombie_12.wav',
     'asetrate=44100*0.82,aresample=44100,acrusher=bits=7:mode=log:aa=1:mix=0.4,'
     'tremolo=f=7:d=0.7,highpass=f=140,lowpass=f=6000',
     0.02, (0.70, 0.20)),
    ('ds_external_huff_exploder.ogg', 'oga_zombie_21.wav',
     'asetrate=44100*1.30,aresample=44100,acrusher=bits=6:mode=log:aa=1:mix=0.5,'
     'tremolo=f=6:d=0.85,highpass=f=140,lowpass=f=6000',
     0.02, (0.60, 0.20)),
    # désamorcé ou assommé : un râle qui se vide
    ('ds_external_death_exploder.ogg', 'oga_zombie_18.wav',
     'asetrate=44100*0.86,aresample=44100,acrusher=bits=7:mode=log:aa=1:mix=0.4,'
     'highpass=f=70,lowpass=f=3500',
     0.02, (0.70, 0.50)),
    # hurleur : plaintes aiguës qui tremblent (vibrato), jamais graves
    ('ds_external_whimper_screamer.ogg', 'zombie_growl_adharca.ogg',
     'atrim=start=1.55:end=3.45,asetpts=PTS-STARTPTS,asetrate=16000*1.15,'
     'aresample=44100,vibrato=f=6.5:d=0.6,highpass=f=300,lowpass=f=7000,'
     'afade=t=in:st=0:d=0.12',
     0.05, (1.35, 0.28)),
    ('ds_external_sob_screamer.ogg', 'tonsil5_growl_555417.ogg',
     'atrim=start=1.15:end=2.35,asetpts=PTS-STARTPTS,asetrate=44100*1.25,'
     'aresample=44100,vibrato=f=8:d=0.7,highpass=f=300,lowpass=f=7000',
     0.03, (0.72, 0.22)),
    ('ds_external_wail_screamer.ogg', 'tonsil5_growl_555415.ogg',
     'atrim=start=1.50:end=2.85,asetpts=PTS-STARTPTS,asetrate=44100*1.10,'
     'aresample=44100,vibrato=f=5:d=0.7,highpass=f=300,lowpass=f=7000',
     0.03, (0.95, 0.26)),
    ('ds_external_keen_screamer.ogg', 'zombie_demon_scream.ogg',
     'atrim=start=0.25:end=1.45,asetpts=PTS-STARTPTS,asetrate=96000*0.70,'
     'aresample=44100,vibrato=f=6:d=0.5,highpass=f=250,lowpass=f=3000',
     0.10, (1.35, 0.34)),
    # le cri : la même voix sur deux hauteurs qui jurent, et sa traîne
    ('ds_external_scream_screamer.ogg', 'evil_screech.ogg',
     'atrim=start=0:end=1.55,asetpts=PTS-STARTPTS,asplit[a][b];'
     '[a]asetrate=44100*0.72,aresample=44100[a1];'
     '[b]asetrate=44100*0.52,aresample=44100[b1];'
     '[a1][b1]amix=inputs=2:duration=longest:weights=1 0.8:normalize=0,'
     'aecho=0.8:0.5:90|170:0.25|0.15,highpass=f=250,lowpass=f=7500,'
     'atrim=end=2.35',
     0.02, (1.70, 0.60)),
    ('ds_external_howl_screamer.ogg', 'zombie_demon_scream.ogg',
     'atrim=start=0.10:end=2.05,asetpts=PTS-STARTPTS,asplit[a][b];'
     '[a]asetrate=96000*1.18,aresample=44100[a1];'
     '[b]asetrate=96000*0.84,aresample=44100[b1];'
     '[a1][b1]amix=inputs=2:duration=longest:weights=1 0.7:normalize=0,'
     'aecho=0.8:0.5:90|170:0.25|0.15,highpass=f=250,lowpass=f=7500,'
     'atrim=end=1.9',
     0.02, (1.30, 0.55)),
    ('ds_external_death_screamer.ogg', 'zombie_scream_clife.ogg',
     'asetrate=48000*0.74,aresample=44100,highpass=f=150,lowpass=f=6000',
     0.01, (0.70, 0.27)),
    # --- cris de mort (variantes de ds_death_*, repli synthèse conservé) ---
    ('ds_external_death_normal.ogg', 'zombie_demon_scream.ogg',
     'asetrate=96000*0.92,aresample=44100,highpass=f=80,lowpass=f=8000',
     0.02, (2.10, 0.30)),
    ('ds_external_scream_normal.ogg', 'zombie_scream_clife.ogg',
     'asetrate=48000*0.95,aresample=44100,highpass=f=120,lowpass=f=8000',
     0.01, (0.60, 0.17)),
    ('ds_external_death_sprinter.ogg', 'zombie_dies.ogg',
     'asetrate=44100*1.12,aresample=44100,highpass=f=150,lowpass=f=8000',
     0.015, (1.35, 0.25)),
    ('ds_external_death_tank.ogg', 'rotten_zombie_death.ogg',
     'asetrate=22050*0.80,aresample=44100,highpass=f=40,lowpass=f=2500',
     0.03, (2.10, 0.34)),
    # --- déplacements (variantes de ds_step_tank / ds_run_sprinter) ---
    ('ds_external_step_tank.ogg', 'big_scary_footsteps.ogg',
     'atrim=start=21.05:end=21.65,asetpts=PTS-STARTPTS,'
     'asetrate=48000*0.70,aresample=44100,highpass=f=30,lowpass=f=900',
     0.005, (0.70, 0.15)),
    ('ds_external_run_sprinter.ogg', 'creepy_footsteps.ogg',
     'atrim=start=32.55:end=33.25,asetpts=PTS-STARTPTS,'
     'asetrate=44100*1.10,aresample=44100,highpass=f=150,lowpass=f=7000',
     0.005, (0.50, 0.13)),
)


# Les sources vont de -24 à -10 dB de niveau moyen : à pic égal, un râle restait
# deux à quatre fois moins fort qu'un aboiement. Un compresseur les rapproche.
LEVELER = ('acompressor=threshold=0.06:ratio=5:attack=4:release=140:knee=4')
GROWL = re.compile(r'_(moan|groan|growl|snarl|rattle|screech|shriek|yap|roar|rumble|'
                   r'bellow|gargle2?|bubble|retch|wheeze|pant|rasp|huff|'
                   r'whimper|sob|wail|keen)'
                   r'_(normal|sprinter|tank|spitter|exploder|screamer)\.ogg$')


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def fetch_source(name: str, cache: Path) -> Path:
    meta = SOURCES[name]
    destination = cache / name
    if destination.is_file() and digest(destination) == meta['sha256']:
        print(f'  cache valide : {name}')
        return destination
    cache.mkdir(parents=True, exist_ok=True)
    request = urllib.request.Request(
        meta['url'], headers={'User-Agent': 'DEAD-SIGNAL-mod-asset-builder/1.0'})
    # Ecriture atomique dans le cache : une coupure reseau ne laisse pas un
    # fichier partiel qui serait ensuite confondu avec la source attendue.
    with tempfile.NamedTemporaryFile(dir=cache, prefix=name + '.', delete=False) as tmp:
        temporary = Path(tmp.name)
        try:
            with urllib.request.urlopen(request, timeout=45) as response:
                shutil.copyfileobj(response, tmp)
        except Exception:
            temporary.unlink(missing_ok=True)
            raise
    if meta.get('member'):
        # Un seul fichier de l'archive est lu ; rien d'autre n'est extrait.
        try:
            with zipfile.ZipFile(temporary) as archive:
                content = archive.read(meta['member'])
        finally:
            temporary.unlink(missing_ok=True)
        temporary = cache / (name + '.part')
        temporary.write_bytes(content)
    if digest(temporary) != meta['sha256']:
        temporary.unlink(missing_ok=True)
        raise RuntimeError(f'SHA-256 inattendu pour {name} ; source non utilisee')
    temporary.replace(destination)
    print(f'  source telechargee : {name} ({meta["author"]}, {meta["license"]})')
    return destination


def decode_filtered(source: Path, filters: str) -> np.ndarray:
    """Décode la source filtrée en mono f32le 44,1 kHz (passe de mesure)."""
    command = [
        'ffmpeg', '-v', 'error', '-nostdin', '-i', str(source),
        '-af', filters, '-f', 'f32le', '-acodec', 'pcm_f32le',
        '-ac', '1', '-ar', '44100', '-',
    ]
    proc = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.decode('utf-8', errors='replace').strip())
    return np.frombuffer(proc.stdout, dtype='<f4')


def peak_db(samples: np.ndarray) -> float:
    peak = float(np.max(np.abs(samples))) if len(samples) else 0.0
    return 20.0 * np.log10(peak + 1e-12)


def build_derivative(output: Path, source: Path, filters: str,
                     fade_in: float, fade_out: tuple[float, float],
                     max_gain: float = MAX_GAIN) -> dict:
    """Normalise (2 passes), encode en MONO et vérifie le fichier produit."""
    measured = decode_filtered(source, filters)
    if len(measured) < 256:
        raise RuntimeError(f'{output.name} : signal filtré trop court')
    duration = len(measured) / 44100.0
    source_peak = peak_db(measured)
    gain = min(10.0 ** ((TARGET_PEAK_DB - source_peak) / 20.0), max_gain)
    # Fondus bornés à la durée réelle mesurée (jamais au-delà du fichier).
    out_start, out_dur = fade_out
    out_start = max(0.0, min(out_start, duration - out_dur - 0.01))
    fade_chain = (f'volume={gain:.6f},'
                  f'afade=t=in:st=0:d={fade_in},'
                  f'afade=t=out:st={out_start:.3f}:d={out_dur}')
    # volume en linéaire, appliqué après les filtres ; les fondus ne font
    # qu'atténuer, le peak visé reste tenu.
    attempt = 0
    while True:
        attempt += 1
        command = [
            'ffmpeg', '-nostdin', '-y', '-i', str(source),
            '-af', filters + ',' + fade_chain,
            '-ar', '44100', '-ac', '1',
            '-c:a', 'libvorbis', '-q:a', '4',
            # Sortie déterministe : sans bitexact, libogg tire un numéro de
            # série aléatoire par flux et le SHA-256 du dérivé change à chaque
            # reconstruction (les empreintes documentées dans LICENSES.md
            # seraient alors irreproductibles).
            '-fflags', '+bitexact', '-flags:a', '+bitexact', '-map_metadata', '-1',
            str(output),
        ]
        subprocess.run(command, check=True, stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL)
        check = decode_filtered(output, 'anull')
        channels = int(subprocess.run([
            'ffprobe', '-v', 'error', '-select_streams', 'a:0',
            '-show_entries', 'stream=channels', '-of', 'csv=p=0', str(output),
        ], stdout=subprocess.PIPE, check=True).stdout.decode().strip())
        produced_peak = peak_db(check)
        if channels != 1:
            raise RuntimeError(f'{output.name} : {channels} canaux, mono requis (3D)')
        if produced_peak <= ENCODE_PEAK_LIMIT_DB:
            return {
                'duration': len(check) / 44100.0,
                'peak_db': produced_peak,
                'gain': gain,
                'source_peak_db': source_peak,
                'sha256': digest(output),
            }
        if attempt >= 3:
            raise RuntimeError(
                f'{output.name} : peak {produced_peak:.2f} dBFS > 0 après 3 essais')
        # Dépassement du codec : on reduit le gain et on re-encode.
        gain *= 0.8
        fade_chain = (f'volume={gain:.6f},'
                      f'afade=t=in:st=0:d={fade_in},'
                      f'afade=t=out:st={out_start:.3f}:d={out_dur}')


def build(files_dir: Path, cache: Path) -> None:
    output_dir = files_dir / 'sounds' / 'zombies'
    output_dir.mkdir(parents=True, exist_ok=True)

    def produce(item):
        output_name, source_name, filters, fade_in, fade_out = item
        growl = GROWL.search(output_name) is not None
        return build_derivative(
            output_dir / output_name, sources[source_name],
            filters + (',' + LEVELER if growl else ''), fade_in, fade_out,
            MAX_GAIN_LEVELED if growl else MAX_GAIN)

    with ThreadPoolExecutor(max_workers=6) as pool:
        sources = dict(zip(SOURCES, pool.map(lambda n: fetch_source(n, cache), SOURCES)))
        results = list(pool.map(produce, DERIVATIVES))
    print('  dérivés produits (mono 44,1 kHz, peak <= 0 dBFS) :')
    for (output_name, source_name, *_), info in zip(DERIVATIVES, results):
        print(f'  {output_name} <- {source_name}')
        print(f'    duree={info["duration"]:.3f}s peak={info["peak_db"]:.2f} dBFS '
              f'(source {info["source_peak_db"]:.2f} dB, gain x{info["gain"]:.3f})')
        print(f'    sha256={info["sha256"]}')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--files', type=Path, default=DEFAULT_FILES)
    parser.add_argument('--cache', type=Path, default=DEFAULT_CACHE)
    args = parser.parse_args()
    print('== DEAD SIGNAL — voix externes libres (mono, spatialisation 3D) ==')
    build(args.files, args.cache)
    print('== voix externes generees ; voir LICENSES.md ==')


if __name__ == '__main__':
    main()
