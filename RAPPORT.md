# Rapport du 29/12

## État

- Le mod est **installé** (la version d'avant est dans `_backups/mod_20261229_004446`).
- **Rien n'est commité** depuis `a7a395d`, et le **site n'est pas mis en ligne**.
- Tests : seuls les trois échecs déjà connus restent (`wind_med_loop1.ogg`, `names`,
  `ambiance_1_brume_diffuse.png`). Isolation des mods : 1696 ok, 0 échec.
- **Rien de ce qui suit n'a été vu en jeu.**

## Ce qui a été fait

Le détail est dans `dead_signal/CHANGELOG.md`. En bref :

- **Champignons** : relief et couleurs, respiration discrète, filtre qui s'use plus vite près des amas,
  mycélium qui écoute, morts au mur qui se détachent, cadavres colonisés, feu contre la colonie,
  vieux infectés aveugles, touffes luisantes.
- **Jeu** : plongeon, portes, zombies à terre, sortie de la planque avec la toiture et Steve.
- **Image** : visière (morsure, infection, batterie), éléments sous l'ombre et sous le joueur, flèche
  remplacée, fluidité sur ANTIDOTE, tenue reconnue avec IV1 Remaster.
- **Site** : champignons retirés du site et des affiches, idée archivée dans
  `og-alternatives/idee-colonie/`. Les textes qui décrivent le jeu sont mis à jour.

## À faire en premier : la mesure de fluidité

La sonde est active dans la version installée.

1. Jouez environ 1 minute sur ANTIDOTE, puis revenez au menu.
2. Demandez-moi de lire le résultat (champs `dead_signal.r*_perf*` de `mod_settings.cfg`).
3. Pour éteindre la sonde : `bash dead_signal/install.sh`, jeu fermé.

## À vérifier en jeu

- Couleurs et relief des champignons, lisibilité du mycélium et des touffes luisantes (noir et lunettes).
- Plongeon qui atteint le joueur, achèvement au sol, zombies à terre sous le joueur.
- Portes : bon choix, frappes poursuivies, dessin des débris.
- Toiture à la sortie de la planque, laser de Steve. Steve peut abattre des cibles avant que le
  tutoriel vous ait fait essayer la salve à trois.
- Vieux infectés : ils vous ignorent bien immobile ; en mode vagues, il faut parfois aller les chercher.
- Morts au mur : rien ne les trahit avant le tressaillement. Pour forcer : `config.wallWake.chance = 1`.
- Feu : Molotov et grenades allument bien la matière.
- Sons nouveaux (visière, mycélium, vieux infectés) : je n'ai pas pu les écouter.
- Sauvegarde puis rechargement après un feu ou un réveil.

## Choix qui vous reviennent

- **Image principale du site** : encore l'ancienne (titre rouge), elle jure avec l'affiche.
- **Galerie du site** : captures anciennes, et le site présente comme acquises des nouveautés non
  vérifiées. La carte « QUARANTAINE — USINE » et une entrée de journal n'ont pas été ajoutées.
- **Tenue** : Gideon, et Steve sur ANTIDOTE, n'ont pas la tenue de survie.
- **Zombies à terre** : un objet lancé les tue aussi (mon choix).
- **Portes verrouillées de mission** : elles ne cèdent pas.
- **« Plus de batterie »** : comportement inchangé.
- **Erreur de type** dans l'ancien fichier non suivi `site/src/lib/og-image.ts` (`npm run check`) ;
  la construction du site passe.

## Pour reprendre les tests

`/tmp` est vidé à l'arrêt : LuaJIT est à reconstruire (`dead_signal/tools/tests/run_tests.sh` indique
les commandes).
