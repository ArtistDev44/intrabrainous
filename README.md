# Zombie Mode - Intrabrainous

Mod de survie zombie pour **Intravenous 2** (Steam, appid 2608270) : trois cartes
(deux arènes de vagues et une carte à histoire), une arbalète comme nouvelle arme,
un drone tactique en second mod, et un site vitrine. Version **0.10.0** — rien n'a
encore été publié sur le Steam Workshop.

Menus et messages en français et en anglais ; histoire d'ANTIDOTE dans les douze
langues du jeu. Cartes, images et sons livrés sont originaux ou libres de droits
(voir [Licences](#licences)).

## Contenu du dépôt

| Dossier | Contenu | README |
| --- | --- | --- |
| [`dead_signal/`](./dead_signal/) | Le mod principal (nom de dossier historique, gardé pour les sauvegardes et les installations déjà faites) : les 3 cartes, l'arbalète, les scripts Lua, `install.sh` / `uninstall.sh` | [dead_signal/README.md](./dead_signal/README.md) |
| [`drone/`](./drone/) | Second mod, autonome : un quadricoptère télépiloté choisi comme gadget, qui fonctionne seul et avec le mod principal | [drone/README.md](./drone/README.md) |
| [`site/`](./site/) | Site vitrine one-page FR/EN (Astro, 100 % statique) déployé sur GitHub Pages | [site/README.md](./site/README.md) |
| [`concept_art/`](./concept_art/) | Concept art des cartes et générateurs Python (plans, rendu pixel, vérification) | — |
| [`tools/`](./tools/) | Scripts utilitaires (captures d'écran, test d'isolation Lua) | — |

## Le mod

- **QUARANTAINE**, l'arène des vagues : un carrefour de ville bouclé, la nuit,
  entouré de quatre bâtiments (pharmacie, garage, supermarché, bar). Les zombies
  arrivent des quatre bouts de rue et d'une ruelle ; les portes se barricadent.
  L'option « Vision nocturne » permet d'y jouer dans le noir complet.
- **QUARANTAINE — USINE** : la même arène de vagues sur la carte « Repurposed
  Factory » du DLC `iv1_campaign_remaster` (requis), retouchée au chargement.
- **ANTIDOTE**, la carte à histoire (500 × 500 cases) : Sean traverse la ville
  jusqu'à une base militaire chercher l'antidote pour Steve, qui s'est fait
  mordre — puis a 20 minutes pour le rapporter. Cinq illustrations et des
  dialogues introductifs, objectifs guidés, environ 420 infectés.
- **L'arbalète** : une arme ajoutée au jeu, avec ou sans le mode zombie — un
  carreau à la fois, presque sans bruit, long à réarmer ; les carreaux plantés
  se récupèrent en passant dessus.

Détails complets, commandes et limites connues (certaines cartes n'ont pas encore
été essayées dans le jeu) : [dead_signal/README.md](./dead_signal/README.md).

## Installation

Le mod s'installe dans le dossier `mods` du jeu via un script :

```bash
cd dead_signal
./install.sh        # installe le mod (sauvegarde l'installation précédente)
./uninstall.sh      # le retire
```

Prérequis, emplacement du jeu et fonctionnement détaillé :
[dead_signal/README.md](./dead_signal/README.md) et
[dead_signal/install.sh](./dead_signal/install.sh).

## Site vitrine

[https://ArtistDev44.github.io/intrabrainous/](https://ArtistDev44.github.io/intrabrainous/)

Site one-page FR/EN de présentation du mod (cartes, arbalète, captures, changelog),
généré avec Astro depuis [`site/`](./site/) et déployé sur GitHub Pages à chaque
push sur `main`.

## Licences

Code du mod sous licence MIT ; cartes, images et sons originaux ou libres de
droits, avec leur provenance documentée :

- [dead_signal/LICENSES.md](./dead_signal/LICENSES.md) — licences et origine des ressources
- [dead_signal/ASSET_PROVENANCE.txt](./dead_signal/ASSET_PROVENANCE.txt) — provenance des assets
- `site/LICENSE` — licence MIT du code du site (héritée de son template)

## Liens

- Dépôt GitHub : [github.com/ArtistDev44/intrabrainous](https://github.com/ArtistDev44/intrabrainous)
- Site vitrine : [ArtistDev44.github.io/intrabrainous](https://ArtistDev44.github.io/intrabrainous/)
- Signaler un bug ou proposer une idée : [issues](https://github.com/ArtistDev44/intrabrainous/issues)
