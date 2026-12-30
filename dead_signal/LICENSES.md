# DEAD SIGNAL — LICENCES ET ORIGINE DES RESSOURCES

## Code du mod

Les scripts Lua du mod (`files/**.lua`), les outils Python (`tools/**.py`),
les scripts shell (`install.sh`, `uninstall.sh`, `tools/tests/run_tests.sh`)
et la documentation sont publiés sous **licence MIT** :

```
MIT License

Copyright (c) 2026 DEAD SIGNAL contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Assets du mod (textures, sprites, icônes, décals, vignette, preview)

### Zombies et tenue du joueur — peints chez le joueur, aucune image livrée

Le paquet ne contient **aucune image du jeu**, ni copiée ni retouchée, **sauf l'image de
présentation** `preview.png` (voir plus bas). Les zombies et la
tenue du joueur sont peints au chargement, en mémoire, par le code du mod, à partir des
images déjà installées avec le jeu de chaque joueur. Rien n'est écrit sur le disque.

- `files/scripts/pixels.lua` lit et repose les pixels ;
  `zombie_painter.lua` peint les zombies, `player_outfit_painter.lua` la tenue. Ce code est
  original (MIT, comme le reste).
- `files/textures/zombies/ds_zombie_*.png` sont des images **vides** (transparentes) : le jeu
  a besoin d'un fichier à charger, le mod le remplit ensuite. Les `.txt` à côté ne
  donnent que des noms et des rectangles, sans aucun pixel.
- Les droits sur les images du jeu restent ceux des auteurs d'Intravenous 2. Les aperçus
  que les outils de `tools/` fabriquent à partir d'elles restent sur la machine de
  développement : ils ne sont ni livrés ni à publier.

### Autres images — originales, licence CC0 1.0 (domaine public)

Dessinées par programme avec `tools/generate_assets.py`, `tools/generate_ambient_clouds.py`
et `tools/generate_visor_glass.py` (Pillow, numpy), sans image du
jeu, sans police de caractères ni ressource tierce :

- `files/textures/ui/ds_icons.png` + `.txt`
- `files/textures/effects/ds_decals.png` + `.txt`, `ds_explosion.png` + `.txt`,
  `ds_ambient_toxic_clouds.png`
- `files/textures/visor/ds_glass_*.png`, `ds_crack_*.png` (verre brisé de la visière)

### Image de présentation — faite avec un tableau du jeu

`preview.png` montre Sean et Steve tels que le jeu les peint dans son menu, agrandis, devant
une horde faite de ses personnages (`tools/apercu.py`). Le titre, la brume et le sol sont
dessinés pour le mod. **Les droits sur les personnages et le tableau d'origine restent ceux
des auteurs d'Intravenous 2** : cette image n'est pas libre de droits et ne sert qu'à présenter
ce mod. L'auteur du mod l'a approuvée le 25/12/2026 ; l'accord des auteurs du jeu n'a pas été
demandé. `tools/provenance.py` n'accepte que cette image exacte.

## Audio du mod (musique et effets)

### Synthèse originale

Les effets de base et la couche grave du Tank sont **originaux, licence CC0 1.0**. Ils sont
synthétisés programmatiquement par `tools/generate_audio.py` (numpy) et encodés
en OGG Vorbis avec ffmpeg — aucune musique commerciale ni bande-son extraite
d'un autre jeu.

- `files/music/ds_ambience_tank.ogg` (boucle de 72 s)
- `files/sounds/**.ogg`, hors les trente-sept fichiers `ds_external_*.ogg`
  ci-dessous (la mèche et l'éclatement de l'explosif, `ds_exploder_fuse.ogg`,
  `ds_exploder_shot.ogg` et `ds_exploder_burst.ogg`, l'inspiration et le cri de secours du hurleur,
  `ds_screamer_inhale.ogg` et `ds_screamer_scream.ogg`, sont donc originaux ; son explosion est le son du jeu,
  joué par le jeu et non copié)

### Musiques du mode zombie

Trois morceaux d'OpenGameArt, préparés par `tools/prepare_music.py` (niveau, raccord de boucle,
encodage) :

| Fichier | Morceau | Auteur | Licence |
| --- | --- | --- | --- |
| `files/music/ds_music_night.ogg` | « Post Apocalyptic Wastelands » (Horror Atmosphere), https://opengameart.org/node/79273 | Juhani Junkala (SubspaceAudio) | CC0 1.0 |
| `files/music/ds_music_menu.ogg` | « Infestation in the Control Room » (Ambience Pack 1), https://opengameart.org/content/ambience-pack-1-sci-fi-horror | Joth | CC0 1.0 |
| `files/music/ds_music_hunt.ogg` | « Dark Ambience Loop », https://opengameart.org/content/dark-ambience-loop | Iwan Gabovitch | **CC-BY 3.0**, https://creativecommons.org/licenses/by/3.0/ |

Le dernier n'est pas CC0 : son auteur doit être cité dans le jeu, sous la forme « Dark Ambience Loop by
Iwan Gabovitch qubodup.net ». C'est fait dans la fiche « Aide des touches » (`files/scripts/help_sheet.lua`),
ici et dans le README. Modifications apportées : niveau baissé, fin fondue sur le début, point de départ de
la boucle déplacé. Il est déclaré `CC_BY`, statut qui bloque `package.sh --workshop` tant que l'auteur du
mod n'a pas accepté cette condition.

### Voix externes libres et dérivés distribués

Les **trente-sept** fichiers `files/sounds/zombies/ds_external_*.ogg` sont des
**transformations de sources externes** ; ils ne sont pas présentés comme des
enregistrements originaux du projet. Ils couvrent les grognements (normal /
sprinter / tank / cracheur / explosif / hurleur), les cris de mort et les pas, tirés au sort
à la lecture par `files/scripts/audio_director.lua` (`voiceVariants`). Licences
revérifiées sur les pages d'origine le 2026-12-23 (lien
creativecommons.org/publicdomain/zero/1.0/ pour les sources Freesound, mention
« public domain » de l'auteur pour la source Wikimedia Commons), et le
2026-12-24 pour les sources **tonsil5** et **Ezcah** (Freesound) et
**OpenGameArt**, toutes en CC0 1.0. Les grognements passent par un compresseur avant la normalisation,
pour que toutes les espèces aient un volume proche.

**Tous les dérivés sont encodés MONO 44,1 kHz** (`-ac 1`) : le moteur ne
positionne dans l'espace 3D (`Source:setPosition`, panning OpenAL) que les
sources mono — preuve par désassemblage : `engine/sound_container.lua:47`
pose `noPosAdjustSpatial = (getChannelCount() > 1)` et `:394` saute
`setPosition` dans ce cas. La version précédente de ces dérivés était stéréo
et ne bénéficiait donc que de l'atténuation de volume, sans panning. La
normalisation est faite en deux passes dans `tools/fetch_external_audio.py`
(peak mesuré puis gain exact vers −2 dBFS, vérifié ≤ 0 dBFS après encodage).

| Fichier distribué | Source et auteur | Licence | Modifications |
|---|---|---|---|
| `ds_external_moan_normal.ogg` | « Zombie moan » — **gregoryweir**, Wikimedia Commons : https://commons.wikimedia.org/wiki/File:Zombie_moan.ogg ; fichier : https://upload.wikimedia.org/wikipedia/commons/e/e0/Zombie_moan.ogg | **Domaine public** (mention de l'auteur) | Mono 44,1 kHz, passe-haut 65 Hz / passe-bas 4800 Hz, gain ×1,179, fondus |
| `ds_external_groan_normal.ogg` | « Zombie Groan » — **ChuckChuckGoof**, Freesound : https://freesound.org/people/ChuckChuckGoof/sounds/559558/ ; aperçu : https://cdn.freesound.org/previews/559/559558_7817976-lq.ogg | **CC0 1.0** | Trim 0,25–2,60 s, passe-haut 70 Hz / passe-bas 5000 Hz, gain ×4,0 (plafond, source très faible), fondus |
| `ds_external_growl_sprinter.ogg` | « zombie growl » — **adharca**, Freesound : https://freesound.org/people/adharca/sounds/323819/ ; aperçu : https://cdn.freesound.org/previews/323/323819_4366671-lq.ogg | **CC0 1.0** | Trim 0,05–1,60 s, hauteur ×1,38 (`asetrate=16000*1.38`, voix aiguë et rauque), passe-haut 180 Hz / passe-bas 7000 Hz, gain ×0,632, fondus |
| `ds_external_screech_sprinter.ogg` | « Evil Screech » — **zombieallen**, Freesound : https://freesound.org/people/zombieallen/sounds/725210/ ; aperçu : https://cdn.freesound.org/previews/725/725210_985232-lq.ogg | **CC0 1.0** | Extrait 0–1,40 s (seule partie sonore du fichier), hauteur ×1,15, passe-haut 300 Hz / passe-bas 9000 Hz, gain ×0,855, fondus |
| `ds_external_moan_tank.ogg` | Même source « Zombie moan » — **gregoryweir** (voir ci-dessus) | **Domaine public** | Hauteur ×0,72 (`asetrate=22050*0.72`, voix grave et lente), passe-bas 1800 Hz, gain ×1,353, fondus |
| `ds_external_growl_tank.ogg` | « Monster growl.mp3 » — **cylon8472**, Freesound : https://freesound.org/people/cylon8472/sounds/366671/ ; aperçu : https://cdn.freesound.org/previews/366/366671_3415022-lq.ogg | **CC0 1.0** | Extrait 1,50–4,50 s, hauteur ×0,72, passe-haut 35 Hz / passe-bas 1600 Hz, gain ×1,483, fondus |
| `ds_external_roar_tank.ogg` | Même source « Dragon: Several roars… » — **Breviceps** (voir ci-dessus) | **CC0 1.0** | Extrait 34,20–37,40 s (rugissement le plus fort, analyse RMS), hauteur ×0,78 (`asetrate=48000*0.78`), passe-haut 30 Hz / passe-bas 2000 Hz, gain ×0,570, fondus |
| `ds_external_death_normal.ogg` | « Zombie Demon Scream » — **Wakerone**, Freesound : https://freesound.org/people/Wakerone/sounds/435651/ ; aperçu : https://cdn.freesound.org/previews/435/435651_7399650-lq.ogg | **CC0 1.0** | Hauteur ×0,92 (`asetrate=96000*0.92`), passe-haut 80 Hz / passe-bas 8000 Hz, gain ×1,267, fondus |
| `ds_external_scream_normal.ogg` | « Zombie Scream » — **Clife**, Freesound : https://freesound.org/people/Clife/sounds/843380/ ; aperçu : https://cdn.freesound.org/previews/843/843380_17605945-lq.ogg | **CC0 1.0** | Hauteur ×0,95 (`asetrate=48000*0.95`), passe-haut 120 Hz / passe-bas 8000 Hz, gain ×1,654, fondus |
| `ds_external_death_sprinter.ogg` | « Zombie dies 1 » — **Breviceps**, Freesound : https://freesound.org/people/Breviceps/sounds/445982/ ; aperçu : https://cdn.freesound.org/previews/445/445982_9159316-lq.ogg | **CC0 1.0** | Hauteur ×1,12, passe-haut 150 Hz / passe-bas 8000 Hz, gain ×0,534 (source à +3,5 dB), fondus |
| `ds_external_death_tank.ogg` | « Rotten Zombie Death » — **scorpion67890**, Freesound : https://freesound.org/people/scorpion67890/sounds/151710/ ; aperçu : https://cdn.freesound.org/previews/151/151710_2389125-lq.ogg | **CC0 1.0** | Hauteur ×0,80 (`asetrate=22050*0.80`, râle de mort grave), passe-haut 40 Hz / passe-bas 2500 Hz, gain ×0,688, fondus |
| `ds_external_step_tank.ogg` | « Big scary Footsteps.aif » — **mmaruska**, Freesound : https://freesound.org/people/mmaruska/sounds/191657/ ; aperçu : https://cdn.freesound.org/previews/191/191657_3046049-lq.ogg | **CC0 1.0** | Extrait 21,05–21,65 s (pas le plus fort, analyse de transitoires), hauteur ×0,70 (`asetrate=48000*0.70`), passe-haut 30 Hz / passe-bas 900 Hz, gain ×1,695, fondus |
| `ds_external_run_sprinter.ogg` | « Creepy/Horror Footsteps (and running) » — **Darklitstudio**, Freesound : https://freesound.org/people/Darklitstudio/sounds/729398/ ; aperçu : https://cdn.freesound.org/previews/729/729398_12786774-lq.ogg | **CC0 1.0** | Extrait 32,55–33,25 s (course, ~3 pas rapides), hauteur ×1,10, passe-haut 150 Hz / passe-bas 7000 Hz, gain ×0,514 (source à +3,8 dB), fondus |
| `ds_external_growl_normal.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-16.wav` | **CC0 1.0** | Passe-haut 60 hz, passe-bas 5000 hz, compression, normalisation, fondus |
| `ds_external_snarl_normal.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-17.wav` | **CC0 1.0** | Passe-haut 60 hz, passe-bas 5000 hz, compression, normalisation, fondus |
| `ds_external_rattle_normal.ogg` | « Zombie moans » — **Darsycho**, OpenGameArt : https://opengameart.org/content/zombie-moans | **CC0 1.0** | Extrait 3,65–5,95 s, passe-haut 70 hz, passe-bas 5500 hz, compression, normalisation, fondus |
| `ds_external_snarl_sprinter.ogg` | « Zombie Growl 1.wav » — **tonsil5**, Freesound : https://freesound.org/people/tonsil5/sounds/555416/ | **CC0 1.0** | Extrait 0,03–2,55 s, hauteur ×1,15, passe-haut 180 hz, passe-bas 8000 hz, compression, normalisation, fondus |
| `ds_external_shriek_sprinter.ogg` | « Zombie Growl 2.wav » — **tonsil5**, Freesound : https://freesound.org/people/tonsil5/sounds/555415/ | **CC0 1.0** | Extrait 0,08–2,85 s, hauteur ×1,20, passe-haut 180 hz, passe-bas 8000 hz, compression, normalisation, fondus |
| `ds_external_yap_sprinter.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-8.wav` | **CC0 1.0** | Hauteur ×1,20, passe-haut 180 hz, passe-bas 8000 hz, compression, normalisation, fondus |
| `ds_external_rumble_tank.ogg` | « Monster Sound Effects Pack » — **Ogrebane**, OpenGameArt : https://opengameart.org/content/monster-sound-effects-pack ; fichier : `monster_sfx_pack/monster-8.wav` | **CC0 1.0** | Hauteur ×0,70, passe-haut 30 hz, passe-bas 1800 hz, compression, normalisation, fondus |
| `ds_external_bellow_tank.ogg` | « Zomby sfx pack » — **saturn91**, OpenGameArt : https://opengameart.org/content/zomby-sfx-pack | **CC0 1.0** | Hauteur ×0,80, passe-haut 30 hz, passe-bas 1800 hz, compression, normalisation, fondus |
| `ds_external_gargle_spitter.ogg` | « Zombie gargles » — **Breviceps**, Freesound : https://freesound.org/people/Breviceps/sounds/445983/ | **CC0 1.0** | Hauteur ×0,76, passe-haut 70 hz, passe-bas 4500 hz, compression, normalisation, fondus |
| `ds_external_gargle2_spitter.ogg` | « Zombie gargles 2 » — **Breviceps**, Freesound : https://freesound.org/people/Breviceps/sounds/445991/ | **CC0 1.0** | Hauteur ×0,80, passe-haut 70 hz, passe-bas 4500 hz, compression, normalisation, fondus |
| `ds_external_bubble_spitter.ogg` | « Zombie Growl 3.wav » — **tonsil5**, Freesound : https://freesound.org/people/tonsil5/sounds/555414/ | **CC0 1.0** | Extrait 0,05–2,20 s, trémolo 19 hz, passe-haut 80 hz, passe-bas 4500 hz, compression, normalisation, fondus |
| `ds_external_retch_spitter.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-19.wav` | **CC0 1.0** | Hauteur ×0,80, passe-haut 80 hz, passe-bas 4500 hz, compression, normalisation, fondus |
| `ds_external_wheeze_exploder.ogg` | « Zombie Growl 5.wav » — **tonsil5**, Freesound : https://freesound.org/people/tonsil5/sounds/555417/ | **CC0 1.0** | Extrait 0,05–2,30 s, hauteur ×0,92, bits réduits (voix brûlée), trémolo 5,5 Hz (halètement), passe-haut 140 Hz, passe-bas 6000 Hz, compression, normalisation, fondus |
| `ds_external_pant_exploder.ogg` | « Zombie Growl 01 » — **Ezcah**, Freesound : https://freesound.org/people/Ezcah/sounds/204821/ | **CC0 1.0** | Extrait 0,10–2,30 s, hauteur ×1,22, bits réduits (voix brûlée), trémolo 6,5 Hz (halètement), passe-haut 140 Hz, passe-bas 6000 Hz, compression, normalisation, fondus |
| `ds_external_rasp_exploder.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-12.wav` | **CC0 1.0** | Hauteur ×0,82, bits réduits (voix brûlée), trémolo 7 Hz (halètement), passe-haut 140 Hz, passe-bas 6000 Hz, compression, normalisation, fondus |
| `ds_external_huff_exploder.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-21.wav` | **CC0 1.0** | Hauteur ×1,30, bits réduits (voix brûlée), trémolo 6 Hz (halètement), passe-haut 140 Hz, passe-bas 6000 Hz, compression, normalisation, fondus |
| `ds_external_death_exploder.ogg` | « Zombies Sound Pack » — **artisticdude**, OpenGameArt : https://opengameart.org/content/zombies-sound-pack ; fichier : `zombies/zombie-18.wav` | **CC0 1.0** | Hauteur ×0,86, bits réduits, passe-haut 70 Hz, passe-bas 3500 Hz, normalisation, fondus |
| `ds_external_whimper_screamer.ogg` | « zombie growl » — **adharca**, Freesound : https://freesound.org/people/adharca/sounds/323819/ | **CC0 1.0** | Extrait 1,55–3,45 s, hauteur ×1,15, vibrato, passe-haut 300 Hz, passe-bas 7000 Hz, normalisation, fondus |
| `ds_external_sob_screamer.ogg` | « Zombie Growl 5.wav » — **tonsil5**, Freesound : https://freesound.org/people/tonsil5/sounds/555417/ | **CC0 1.0** | Extrait 1,15–2,35 s, hauteur ×1,25, vibrato, passe-haut 300 Hz, passe-bas 7000 Hz, normalisation, fondus |
| `ds_external_wail_screamer.ogg` | « Zombie Growl 2.wav » — **tonsil5**, Freesound : https://freesound.org/people/tonsil5/sounds/555415/ | **CC0 1.0** | Extrait 1,50–2,85 s, hauteur ×1,10, vibrato, passe-haut 300 Hz, passe-bas 7000 Hz, normalisation, fondus |
| `ds_external_keen_screamer.ogg` | « Zombie Demon Scream » — **Wakerone**, Freesound : https://freesound.org/people/Wakerone/sounds/435651/ | **CC0 1.0** | Extrait 0,25–1,45 s, hauteur ×0,70, vibrato, passe-haut 250 Hz, passe-bas 3000 Hz, normalisation, fondus |
| `ds_external_scream_screamer.ogg` | « Evil Screech » — **zombieallen**, Freesound : https://freesound.org/people/zombieallen/sounds/725210/ | **CC0 1.0** | Extrait 0–1,55 s, deux hauteurs mélangées (×0,72 et ×0,52), écho, passe-haut 250 Hz, passe-bas 7500 Hz, normalisation, fondus |
| `ds_external_howl_screamer.ogg` | « Zombie Demon Scream » — **Wakerone**, Freesound : https://freesound.org/people/Wakerone/sounds/435651/ | **CC0 1.0** | Extrait 0,10–2,05 s, deux hauteurs mélangées (×1,18 et ×0,84), écho, passe-haut 250 Hz, passe-bas 7500 Hz, normalisation, fondus |
| `ds_external_death_screamer.ogg` | « Zombie Scream » — **Clife**, Freesound : https://freesound.org/people/Clife/sounds/843380/ | **CC0 1.0** | Hauteur ×0,74, passe-haut 150 Hz, passe-bas 6000 Hz, normalisation, fondus |

Empreintes SHA-256 des **sources** épinglées dans `tools/fetch_external_audio.py`
(une source non conforme est refusée avant transformation) :

- `zombie_moan.ogg` : `05d87640fc4a58f15404ab1a670157c6ec9ca2490b955f5602ba2624f7b173f6`
- `zombie_gargles.ogg` : `3c462497324e1182657e4539895c94ad75705a635e59abd1647491f6538552f4`
- `zombie_gargles2.ogg` : `0a2dd53ec9108e9b159510b9a8dac91c41cf34040644ebe87212fe04804f1053`
- `zombie_dies.ogg` : `55a275ede10cfb4cd41338c453f6f058aa372f52e51129a77ef36509b3eb5e2c`
- `dragon_roars.ogg` : `0cc1f3d8e02b6de0fba15a37278d0e4fde831435b24776a24dc2d12b6d879042`
- `zombie_groan_chuck.ogg` : `24bfb25aef0e04b473f59cc977fb9a8cfee7136b2ed632ffc55098b888710515`
- `zombie_growl_adharca.ogg` : `0bbc257b9f50630e3e33930095657e9b9e3cc75bc881957081a6078059207809`
- `monster_growl_cylon.ogg` : `320fe26da9236cbdb8d30787d23cac659eb8f2a8c4655483b14340e2fe1eb2e5`
- `evil_screech.ogg` : `9596c3f00bd982dae5af6227148dc8d5f4f87e1b5032cf80597aeb6b66262c61`
- `zombie_scream_clife.ogg` : `caafbb30627bf8eb9ac89f1064073ac8242214e309847dc8e18522e5e4cba085`
- `zombie_demon_scream.ogg` : `e85f01e38872c5ee9e38a42158cde30584c82c79d16058983712c0c88981ef9a`
- `rotten_zombie_death.ogg` : `4b435e00ad92762deb03e278a57c46e76b8bc7efd2500223c4f652354b0dd55a`
- `big_scary_footsteps.ogg` : `d23b2eecc35cbc3c95216635f774144a91987cbb5ffdc1a2d1f19de468ea8a8e`
- `creepy_footsteps.ogg` : `155787be0a3317f7d1ac636b101f641aa17992dc3e54fe58474c2639cfad3ad0`
- `oga_zombie_16.wav` : `637f8d26b186005246a279fb19def56c81eebcf144c2346460ac1e4fc0075fc7`
- `oga_zombie_17.wav` : `c954b6173399ed574c1c1350b8da4a5b465e0454cc810d6e49779fe121fafa34`
- `oga_zombie_8.wav` : `98dadef79f3cdbf120277e24e95919dfc2e853a45a7d72273a1d3c2cbc1ea823`
- `oga_zombie_19.wav` : `79fa7bb077c0b5c46837a63299a1df3269a2310f25b6a3055dd27a4700c74789`
- `oga_monster_8.wav` : `ac7afb86566808f2d5b2ebf58dc3b68a0d1c2cd64cd8135d09a8d56af62928d7`
- `oga_zombie_moans.ogg` : `49b0bd7a7908f2b3ea61ae93ccf584ab650705d62e8ed6d4c8c9f5b98ad37b05`
- `oga_zombey_06.mp3` : `38d663ff313830139b848e0dcd2b346ddc7309a44ec51f100565973aa253c852`
- `tonsil5_growl_555416.ogg` : `169f710bd290a4e958493b038def474605c676ee0ad0a2e29b94935e5f2ad27c`
- `tonsil5_growl_555415.ogg` : `67cc8851f0c20ed033124674aecbc2384e564cf13e98ef2e06aa8aca7387d89d`
- `tonsil5_growl_555414.ogg` : `5f17dd34f3b609e5b42a1e28b016206b0316b34bbf815a0fbf002ed467a46ad0`
- `oga_zombie_12.wav` : `2b1984e3485715642a1195393fd35227eadc27b8f7eeb968956e18f4e8cb9400`
- `oga_zombie_18.wav` : `91c33adaf9efa32d87c364eb2a679833a24ac5586c52f675f3e9cf8cedfde199`
- `oga_zombie_21.wav` : `d58c26ae8df808238becc3434cf46778fca4582e9fcda138bdc01f720ecbbefc`
- `ezcah_growl_204821.ogg` : `88f1f72c7979388af74f7c6c1487462665c2faa009cc7ac2558c67fc590ebb55`
- `tonsil5_growl_555417.ogg` : `a691ef40056e2e9433d39c9abd1383cd667a5b201f396e4d6475acb4552285fe`

Empreintes SHA-256 des **dérivés distribués** (génération déterministe vérifiée
par double exécution le 2026-12-24 : ffmpeg libvorbis q4, mono 44,1 kHz,
`-fflags +bitexact -flags:a +bitexact -map_metadata -1` — sans ces flags libogg
tire un numéro de série aléatoire et les empreintes changeraient à chaque
reconstruction ; le script les réimprime à chaque run) :

- `ds_external_moan_normal.ogg` : `7d318e83625dcab446e1d0bef61f5f3b223ccffad17a9d7fe17c3a797779cb09`
- `ds_external_groan_normal.ogg` : `b5fa39d33ec30f819bbe30a46cbe49ca02a797f91f414317969b7c947598b07e`
- `ds_external_growl_sprinter.ogg` : `e6385f02255d91ba833284d84baa35bfec08bf590fc6ae221f9b0511aea18df3`
- `ds_external_moan_tank.ogg` : `77261bb0b007c090ca4a5a653d74be3ae652bd7b14480b53988c4e0ef4a3c3c5`
- `ds_external_growl_tank.ogg` : `f3554dab644a17bf29d9b490585a51006672381e2bf57abd5e5a2e797788eb9f`
- `ds_external_screech_sprinter.ogg` : `c873741c461094dadaf14433a82d95a2d9166e30fa4f72cac3305d9377624a31`
- `ds_external_roar_tank.ogg` : `529d46b723ac472e92a3583e627f3652d64d57bfd49540c37f3b11bdd19fc2e8`
- `ds_external_growl_normal.ogg` : `2ba0cc70475a49eef63aae7d1b1628392f66dfca264ca3ba5fbc7281e6cf8600`
- `ds_external_snarl_normal.ogg` : `f74b750718fb0fe0eb0cf0e98a488643a4caed51e47571e6e231269bde0984b8`
- `ds_external_rattle_normal.ogg` : `29369a62a242e698f86be44ab244c3f16f6756afcfc991f5b58d8e5e209a45f8`
- `ds_external_snarl_sprinter.ogg` : `a34a24724b6c8c5dac66a7388199fc974316042dd8990a84237cce92ec0cd593`
- `ds_external_shriek_sprinter.ogg` : `7bcd089011d7e82f0b5a51601a2f74f3354e090b8ea29575bb9592b4fdbc8235`
- `ds_external_yap_sprinter.ogg` : `8cafebf277b9931464b925582f462d640ab388f79dfa9c728e7a57f80fb03754`
- `ds_external_rumble_tank.ogg` : `a08d5b35418e1d7b5b9c11cd601344e6817e55a84850acd110eb7f7e4d387b0b`
- `ds_external_bellow_tank.ogg` : `5ca3950ccfdd07e94bded4dae8ee42e958641405bfc4d3ed0eb4172b456e1093`
- `ds_external_gargle_spitter.ogg` : `0a898fc8dc8aeda8a913702282c519a5e45d5e73754a0db491ce52d952c1ad5f`
- `ds_external_gargle2_spitter.ogg` : `c95df27adfa846833a3b065213bd5831b888cf249ede62126ee43652ef2af529`
- `ds_external_bubble_spitter.ogg` : `4e5cde868a04f5c117edd7c76b409ef24fc27742a86168da965fdbc9303fb221`
- `ds_external_retch_spitter.ogg` : `fb9d548f07146a24c2b4d095cf90ed073793d46447ba8b68edded9a8318a9d56`
- `ds_external_wheeze_exploder.ogg` : `3cfef0645f43f123a2aeaced6d8c595107c881425af2f8e5b6f07eb30bec06d8`
- `ds_external_pant_exploder.ogg` : `6c9d338bbb13ec2db5d8d6a2c3a0ade6d18ff61b07f459d66ae9e55f12439c71`
- `ds_external_rasp_exploder.ogg` : `e38e4463fce6ff2b4a8599329f15883dad8d15636854e1831a6fbaf8746e7530`
- `ds_external_huff_exploder.ogg` : `3632d0b92b598061689d2ac9b9db0a26cf01089f0ec3a2637d59a4bcc62dcb7e`
- `ds_external_death_exploder.ogg` : `44cf8be641a3f4d407896e6e624a04e0b90376822b21c4ae85f6f4a48bc0f819`
- `ds_external_whimper_screamer.ogg` : `f6553812faba545ee54522b6758ec69050f69e8ed3af06571d0228e281fce7c5`
- `ds_external_sob_screamer.ogg` : `45fd5e6ae148762a5bc882be4b998ed813d63322d26eaf80ded67b198cd928b5`
- `ds_external_wail_screamer.ogg` : `5b7c84a8e501fe3ac8bfd83ef7fd14c08e663a56d496b60db0ba2ae165f529db`
- `ds_external_keen_screamer.ogg` : `80e3d5c1f712f1fd2047f4385b4c74ac657fa4b4d2181b1d767720880de256e0`
- `ds_external_scream_screamer.ogg` : `d51a957ccf9d968b3d5d73445d398cb576a67df407cb52de4643f273ac41b5b7`
- `ds_external_howl_screamer.ogg` : `5e850bccf21d893242c29658e3187c120846f6dd0456cd45eb5bdac4fc09d3f5`
- `ds_external_death_screamer.ogg` : `ca282d1d6f1c158f8105f63e2c0591b9c2000dedec68c1c0eb217781746e878c`
- `ds_external_death_normal.ogg` : `cb205e55ffb1c10a735ff59fa9d4ad6b305549d75e668530e823babec567eb0e`
- `ds_external_scream_normal.ogg` : `d345ce6f410f4f7790c34528e7be5aecb850090e979eec8589b3e45fed315e5a`
- `ds_external_death_sprinter.ogg` : `f0ae86a9eb33030e32a5c3f272fb34cc3124f97410a7461134a975fed64a4573`
- `ds_external_death_tank.ogg` : `444356820f4a08c70e5349e961acd050fdd29c7f44b743163c0381efee50ef0b`
- `ds_external_step_tank.ogg` : `2d82081f770f3509ba75d32a804c8501e689e4d418ba3cbe303a76686113ffd7`
- `ds_external_run_sprinter.ogg` : `83b580f1446c9cf42dc195291fa3b5d215002aaf972826c659591a283907a21e`

Le script télécharge les sources dans un cache hors du mod
(`$TMPDIR/dead_signal_audio_sources`), vérifie ces empreintes avant
transformation et ne publie rien. Les fichiers sources ne sont pas inclus dans
le paquet ; seuls les dérivés OGG et cette notice sont distribués. Les voix
synthétisées `ds_growl_normal`, `ds_screech_sprinter`, `ds_growl_tank`,
`ds_death_*`, `ds_run_sprinter` et `ds_step_tank` sont conservées comme
replis : le contrôleur les utilise si `audio_director.failed` marque les voix
externes, et `pickVariant` rend le nom demandé (synthétique) quand aucune
variante externe n'est chargée. Attribution : CC0 n'exige pas de crédit, les
auteurs sont néanmoins crédités ci-dessus et dans `tools/fetch_external_audio.py`.

## Musique et sons du jeu, référencés et non livrés

Dans les égouts d'ANTIDOTE, le mod joue `music/gameplay/iv2/13_side_s4.ogg`, une musique
d'Intravenous 2, lue dans le jeu installé chez le joueur. Le mod n'en contient aucune copie ;
elle reste la propriété de ses auteurs. Fichier absent : la musique en cours continue.

Quand le masque se fêle, le mod joue de même les vitres du jeu, `sounds/impact/window1.ogg` à
`window3.ogg`, et `sounds/ambient/glass_break.ogg`, lus dans l'installation du joueur. Aucun de ces
fichiers n'est copié ni retouché. S'ils manquent, les fêlures de synthèse du mod les remplacent.

## Cartes QUARANTAINE et ANTIDOTE — originales

Les deux cartes sont **construites de zéro** par `tools/map_antidote/`
(`carte_quarantaine.py` et `carte_antidote.py`), sans reprendre la carte d'un tiers.
Elles ne contiennent que des références aux objets et aux tuiles du jeu, comme toute carte
faite avec son éditeur. Licence MIT, comme le code.

Jusqu'à la version 0.8.0, QUARANTAINE reprenait la géométrie d'une carte du Workshop
(« Penthouse », 3383071669), et les planches de zombies et de tenue étaient des images du
jeu retouchées. **Les archives 0.8.0 et antérieures ne doivent donc jamais être publiées
ni partagées.** Tout cela a été remplacé.

Aucun son, aucune musique, aucune image et aucun fichier du jeu de base ne sont livrés.

## SOURDINE — chapitre 1 sur une carte du jeu

Le chapitre 1 ne livre aucune carte : `files/scripts/sourdine_recette_1.lua` ne contient que des
données écrites pour le mod (cases, rectangles, noms d'objets). La carte du jeu `iv2_map12` et la
planque de `iv2_hideout` sont lues chez le joueur et retouchées au chargement
(`files/scripts/sourdine_carte.lua`) ; elles ne sont ni copiées ni redistribuées. Le décor ajouté
désigne des objets du jeu ou les images originales du mod (`ds_world`, `ds_h_*`).

## SOURDINE — chapitre 2 sur une carte du jeu

Même principe : `files/scripts/sourdine_recette_2.lua` ne contient que des données écrites pour le mod. La
carte `iv2_map17` est lue chez le joueur et retouchée au chargement ; les rues viennent de la recette du
chapitre 1. Le métro (`files/scripts/sourdine_brique_metro.lua`) est dessiné par le mod
(`tools/map_sourdine/brique_metro.py`, textures `ds_metro` originales).

## Contrôle avant publication

`ASSET_PROVENANCE.txt` donne l'origine et l'empreinte de chaque ressource livrée.
`tools/provenance.py` vérifie que chacune est déclarée, inchangée et publiable ;
`package.sh --workshop` refuse de faire l'archive sinon.

## Dépendances d'outillage (développement uniquement, non redistribuées)

- **LuaJIT 2.1** (license MIT) — construit localement dans `_reference/` pour
  la validation syntaxique et les tests unitaires ; non inclus dans le mod.
- **Pillow**, **numpy**, **ffmpeg/libvorbis** — outils de génération, licences
  respectives (MIT/HPSD, BSD, LGPL/GPL selon build) ; non inclus dans le mod.
- **bitser** (bibliothèque de sérialisation du jeu) — le décodeur Python
  `_reference/tools/bitser_py.py` est une réimplémentation maison du format,
  écrite pour ce projet (MIT, comme le reste du code-outil).

## Références documentaires (consultées, non redistribuées)

- Page officielle d'Intravenous 2 : https://www.hypetraindigital.com/games/intravenous-2
- Page Steam (appid 2608270) : https://store.steampowered.com/app/2608270/
- Annonce 1.2.0 (éditeur, Workshop, Lua) : https://store.steampowered.com/news/app/2608270/view/515199396908892173
- Guide communautaire Ultimate Modding Guide : https://steamcommunity.com/sharedfiles/filedetails/?id=3414324340
- Discussion Proton/Wine : https://steamcommunity.com/app/2608270/discussions/0/598524246085380756/
- Mod Workshop « SARCOGRAD » (3453830926) : pattern `register.newSoundData`
  observé dans `custom_ost.lua` (consulté comme documentation d'API).
