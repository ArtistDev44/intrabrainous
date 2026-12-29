# Rapport du 29/12 (après la série `.agents/prompts`, prompts 01 à 15)

## État

- Les prompts 01 à 16 sont faits, puis relus le 29/12 au soir. Le premier bilan (« aucune
  régression ») était faux : les tests qui se servent du code extrait du jeu étaient sautés, faute
  de `_reference/`. Ces fichiers sont maintenant liés (`_reference/`, ignoré par git) et les tests
  tournent.
- Corrigé pendant la relecture : portes de mission verrouillées, infectés indécis, bond et charge
  de boss à travers les murs, flèches de campagne qui ne se remasquaient plus, verre du masque lu
  au moment du coup, morts au mur peints à l'approche, fausse alerte de la couche tank, tests périmés.
- Corrigé ensuite : rampants inoffensifs, intouchables au corps à corps et aveugles de face ; contour
  orangé des corps au sol ; munitions des tourelles (`config.turrets`, recharge en ferraille).
- ANTIDOTE : 3,6 à 5,5 ms de calcul par image au lieu de 7,6 à 11,6 (banc hors jeu, sans carte
  graphique). Gels du départ étalés (`scripts/spread.lua`) : la pire image après la première passe
  de 1 200 à 40 ms, avec exactement les mêmes masques, nids, corps et dormeurs.
- Relecture du 29/12 au soir : les calculs étalés passent dans l'ordre d'arrivée (les dormeurs après
  les colonies, dont ils évitent les spores) ; festins et colonies tiennent compte de la place du
  joueur au moment de la pose.
- Sons du jeu jamais joués : un mod n'a de `love.filesystem` que `isFile`, donc
  `audio_director.gameFileExists` répondait toujours non. 22 ambiances de SOURDINE et la musique des
  égouts d'ANTIDOTE s'enregistrent maintenant ; leurs volumes n'ont jamais été écoutés.
- Les tests des cartes (`ds_test_antidote_*`, `ds_test_quarantaine_map`, `ds_test_fleches`) étaient
  sautés faute de `_reference/cat.json` : lié, ils passent tous. Ils prennent 30 s à 2 min chacun.
- Restent connus : 5 écarts de lisibilité dans `ds_test_zombie_sprites.py`, présents avant la série
  (contrastes de 0,0005 à 0,014 sous le seuil ; bras gauche caché sur deux images du classique).
- Les corrections de la relecture sont dans les sources ; pour les jouer :
  `bash dead_signal/install.sh`, jeu fermé.
- Commité sur la branche `feat/serie-prompts-12-2026`, pas sur `main` : un push sur `main` publie le site,
  qui **n'est pas mis en ligne**.
- **Rien des nouveautés n'a été essayé en jeu.** Version toujours 0.10.0.

Le détail des changements est dans `dead_signal/CHANGELOG.md`, section « Non publié ».

## À vérifier en jeu

Série de prompts :

- Visière : dessin du masque au sol, plus de diode ni de cercle en vision nocturne, ambre sous 40 %.
- Sons des lunettes (un seul par changement d'état), jamais écoutés.
- Apparition de la visière après une cinématique (préchargement).
- Portes : défonçage (portes verrouillées de mission comprises), détour, craquement moins fort.
- Infectés en traque : ils viennent droit à la porte qui les sépare de vous et la défoncent.
- Zombie à terre : coup de crosse (deux pour le tuer), « Achever » et sa touche affichée.
- Grenades éclair et de gaz sur chaque espèce, un ancien et un boss ; sons du verre qui casse.
- Morts au mur : rythme de la sortie, tir pendant chaque temps (`config.wallWake.chance = 1`).
- Champignons sous les corps à terre : lisibilité dans le noir et sous les lunettes, amputés.
- Téléportations : bond de l'Écorché, lever d'un siège, abattu en plein saut par une fenêtre.
- Cadran du masque : taille et lisibilité.
- Campagne sans indications : ce qui reste visible sur une mission.
- Percée : poches, caches, horde, équilibrage.
- SOURDINE et égouts d'ANTIDOTE : bruits de fond et musique, volume à juger.
- Rampant : ses coups blessent, un coup de crosse le touche, il vous suit de face.
- Tourelles : chargeur, voyant rouge à vide, recharge avec U, prix.
- Trois boss : rythme, portées, difficulté.

Déjà en attente avant la série :

- Couleurs et relief des champignons, mycélium, touffes luisantes ; feu contre la colonie.
- Plongeon, achèvement au sol, zombies à terre sous le joueur.
- Toiture de la planque, laser de Steve. Steve peut abattre des cibles avant que le tutoriel vous
  ait fait essayer la salve à trois.
- Vieux infectés ; sons de la visière, du mycélium et des vieux infectés.
- Sauvegarde puis rechargement après un feu ou un réveil.
- Fluidité sur ANTIDOTE : jouer une partie puis `python3 dead_signal/tools/rapport.py -n 1`, qui donne
  les ms du mod par image. S'il est bas et que le jeu reste lent, le reste vient du moteur ou de la
  carte graphique : passer `config.perf.probe` à `true` pour une partie.

## Choix qui vous reviennent

- **Image principale du site** : encore l'ancienne (titre rouge), elle jure avec l'affiche.
- **Galerie et cartes du site** : captures anciennes, qui ne montrent pas l'état actuel. Aucune
  capture en jeu des nouveautés n'existe : `diagnostics/visuels/` ne contient que des rendus hors jeu.
- **Site, contenu** : ni carte pour QUARANTAINE — USINE (il faut une capture), ni présentation de la
  campagne SOURDINE. Une entrée « En préparation » du journal signale les nouveautés non essayées ;
  la garder, la dater ou la retirer. La description d'ANTIDOTE et le reste de la page sont inchangés.
- **Affiches Open Graph** : « 3 cartes » (`site/src/data/og-images.json`) ne compte pas SOURDINE.
- **Version** : rester en 0.10.0 ou monter avant publication.
- **Tenue** : Gideon, et Steve sur ANTIDOTE, n'ont pas la tenue de survie.
- **Zombies à terre** : un objet lancé les tue aussi.
- **Portes à clé, à carte, de garage ou blindées des missions** : elles ne cèdent pas. Les portes
  simplement verrouillées cèdent depuis le 29/12/2026 (311 sur 340 en campagne).
- **« Plus de batterie »** : comportement inchangé.
- **Erreur de type** dans l'ancien fichier `site/src/lib/og-image.ts` (`npm run check`) ; la
  construction du site passe.

## Pour reprendre les tests

LuaJIT est dans `_reference/luajit-src/src/luajit` ; `dead_signal/tools/tests/run_tests.sh` dit comment
le reconstruire. Sans `_reference/game_extracted`, les tests `test_real_*` s'annoncent « ignorés » :
ce n'est pas une réussite.
