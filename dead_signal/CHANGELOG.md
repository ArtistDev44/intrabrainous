# DEAD SIGNAL — CHANGELOG

## Non publié

### Poursuite, armure, masque avec E, repère peint au sol (30/12/2026)

- Un infecté attiré par un coup de feu vous attaque dès que vous êtes devant lui, même dans le noir. Avant,
  il pouvait vous passer à côté pour aller jusqu'à l'endroit du tir. Celui qui vous poursuit déjà ne se
  détourne plus vers un bruit.
- L'armure du jeu protège des morsures : neuve, la plaque arrête 25 % des dégâts et de la contamination,
  le kevlar 45 %, les deux ensemble 60 % ; abîmée, moins. La morsure l'use jusqu'à la briser. Les
  griffures contaminent moins, leurs dégâts ne changent pas (`config.armorGuard`).
- Lanceur : le jet du bras se voit venir. Le geste dure 1,6 s au lieu de 0,6 (il saisit son bras,
  l'arrache, le brandit), la visée se fige 0,35 s avant le jet et le bras vole moins vite. La grappe
  passe à 0,85 s. Il renonce si vous vous cachez avant l'arrachement ; une grenade éclair ou de gaz
  l'interrompt.
- Visière : le sang vert ne se pose plus là où un morceau de verre manque, ou pend si décroché qu'il
  paraît absent. Une goutte qui arrive au bord longe le rebord en descendant et s'amasse au plus bas ;
  ce que la tranche du verre a pris coule à son tour. Le sang lui-même est plus fin et translucide : on
  voit la partie à travers.
- Masque de rechange : il se prend avec la touche d'interaction (E), comme les filtres, et l'animation
  du changement suit. Passer dessus ne le prend plus.
- Le repère vers un masque ou un filtre est peint sur le sol, comme un pochoir usé : éclairé par les
  lampes, sous les corps, teinté par la vision nocturne. Il reste à sa place quand vous bougez ; une autre
  marque apparaît plus loin.
- Un infecté tué alors qu'il est à terre (effondré, rampant, assommé, trébuché, endormi ou tombé d'un
  mur) meurt là où il gît : il ne pivote plus sur lui-même, ne se redresse plus et ne change plus de
  place, même si le coup lui arrache un membre.
- Les infectés ne changent plus de place d'un coup : au contact, au relevé, après une morsure, à une
  fenêtre, en quittant un siège ou contre une porte, ils glissent. Un relevé des sauts restants est
  écrit au journal.

### Musique du mode zombie (30/12/2026)

- Avec le modificateur Vision nocturne : « Post Apocalyptic Wastelands » (Juhani Junkala), en boucle
  pendant toute la partie, sans musique de tension par-dessus.
- Sans lui : le silence. « Dark Ambience Loop » (Iwan Gabovitch) monte quand un infecté vous voit, tient
  tant qu'on vous poursuit, puis retombe.
- Les deux entrent et sortent en fondu, s'effacent à la mort, à la fin de la mission et dans les égouts
  d'ANTIDOTE, qui gardent leur musique. Volumes et durées dans `config.music`.
- Menu du mode zombie : « Infestation in the Control Room » (Joth).
- Les anciennes boucles calme et combat du mod sont retirées. Les auteurs sont cités dans la fiche « Aide
  des touches ».

### Katana : un modificateur, avec du souffle et de l'usure (30/12/2026)

- Le katana n'est plus donné d'office : c'est un modificateur, **Katana**, éteint par défaut, qui ne vaut
  qu'en mode zombie. Coché, il s'ajoute à vos armes sur sa propre touche (mod « Katana » du Workshop ;
  sans lui, un couteau de lancer). Une partie commencée avant garde le sien.
- Souffle : 0,8 s entre deux coups. Après 4 coups d'affilée, Sean est essoufflé : 2 s entre deux coups,
  geste plus lent, respiration courte. Tout revient après 4 s sans frapper.
- Usure : 80 dégâts neuve, 45 après 40 coups portés, et elle ne tranche presque plus. Les tanks, le Blindé,
  les portes et les murs l'usent deux fois plus. La lame s'ébrèche dans la main et sonne plus sourd. Elle
  est neuve à chaque mission et toutes les 5 vagues.
- Lame coincée : 15 % de chances sur un tank ou le Blindé, 1 s pour la dégager.
- Cliquer deux fois de suite n'allonge plus la portée de toutes les armes (défaut du mod « Katana »).
- L'épaulière de la tenue ne déborde plus sur la pointe du katana.

### Tourelles : des munitions à recharger (29/12/2026)

- Les tourelles ne tirent plus sans fin. La mitraillette a 150 balles (une dizaine de classiques),
  la tourelle de zone 12 obus, et 25 % de plus par niveau. Le repérage ne tire pas : rien à recharger.
- Vide, elle se tait, l'annonce, et son voyant passe au rouge.
- À côté d'elle, T ouvre le choix, qui affiche ses munitions ; U la recharge contre de la ferraille :
  6 pour un chargeur entier en Ravitaillement éloigné, 3 ailleurs, moins s'il n'est qu'entamé.
  L'améliorer la remplit aussi.
- Les munitions restantes sont sauvegardées ; une tourelle d'une ancienne sauvegarde repart pleine.

### Achever un zombie à terre, grenades, verre du masque (29/12/2026)

- Zombie à terre : la touche du corps à corps donne un vrai coup de crosse, qui le blesse et le
  garde au sol ; le second le tue. L'exécution au pied est une action à part : tout près, le jeu
  affiche « Achever » et sa touche, comme sur un ennemi assommé.
- Les grenades éclair et de gaz agissent sur tous les infectés : l'éclair les aveugle et les empêche
  de frapper quelques secondes (moins longtemps pour les tanks et les boss), le gaz les ralentit,
  les fait suffoquer à genoux puis les met hors de combat ; les boss y sont seulement ralentis.
- Le verre du masque casse avec le vrai bruit des vitres du jeu : chaque coup qui l'abîme s'entend
  par-dessus les cris et les tirs, de plus en plus fort et grave, jusqu'à l'éclatement.
- Changer de masque se voit : l'ancienne visière se décolle et sort par le haut, un instant à visage
  nu, puis la neuve descend et se cale (1,1 s). Le masque neuf protège dès le premier instant ; un
  coup le plaque aussitôt.
- Rampants : leurs coups blessent de nouveau, un coup au corps à corps les touche, et ils ne perdent
  plus de vue le joueur qui leur fait face. La zone de tir ajoutée devant eux arrêtait tout cela.
- « Achever » un zombie à terre : la touche ne disparaît plus quand vous visez le corps, et elle passe
  avant les munitions ou la carte tombées à côté. Le coup de pied part chaque fois qu'elle s'affiche.
- Un zombie à terre que vous visez garde le contour orangé du jeu, même de tout près.
- Un zombie couché ne disparaît plus par à-coups : le jeu le redessinait debout le temps d'une image.
  Même défaut corrigé pour les dormeurs, les amputés, les sorties de mur et le Lanceur.
- Le bond de l'Écorché et la charge du Blindé ne blessent plus à travers un mur. Le bond dure un
  peu plus longtemps (0,35 s au lieu de 0,25) : on a le temps de sortir du cercle.
- Zombie explosif : il met 3,6 s à éclater au lieu de 1,6 s, son animation et son bruit ralentis
  d'autant. Plus de cercles autour de lui : il enfle, rougit, tremble de plus en plus fort, et des
  spores tombent au sol jusqu'où ira le souffle.
- L'explosif est bien plus rare, et réservé à la fin : un ou deux par niveau, loin du départ (jusqu'à
  neuf avant), six sur ANTIDOTE au lieu de 56, et par vagues seulement à partir de la 6e, en dernier.
- Une balle ne le fait plus sauter d'un coup : il s'arrête et se prépare 2 s, avec son propre bruit,
  avant d'éclater. Le score et le butin restent les vôtres. Les tourelles l'ignorent pendant ce temps.
- Visière : les traces de dents et de main laissées par un infecté qui vous agrippe sont retirées ; le
  verre qui plie, les sons et la secousse suffisent.
- L'explosif ne tue plus à lui seul un joueur à pleine santé : 80 % de la vie au plus, même quand
  plusieurs sautent ensemble et quelle que soit la difficulté.
- Campagne : quand les flèches sont revenues parce que plus personne ne mourait, elles se masquent
  à nouveau dès que vous recommencez à tuer.
- ANTIDOTE est plus fluide : le mod ne s'occupe plus à chaque image des centaines d'infectés endormis
  loin de vous, et plusieurs à-coups pendant la partie ont disparu.
- Sur les grandes cartes, l'arrivée d'un infecté ne provoque plus d'à-coup : 0,5 ms au lieu de 17 sur
  ANTIDOTE. Les premières secondes de la partie sont aussi plus légères : une seule préparation
  avance à la fois.
- Les sons empruntés au jeu s'entendent enfin : 22 bruits de fond de SOURDINE (vent, grillons, feu,
  tonnerre, gouttes, radio…) et la musique des égouts d'ANTIDOTE. Le mod les croyait absents.
- En mode Zombie, le jeu ne se fige plus dans les premières secondes d'une grande carte : le sang de la
  visière, les masques, les colonies, les dormeurs et les festins se préparent peu à peu. Le verre du
  masque et les morts au mur sont prêts d'avance.

### Portes de mission et infectés indécis (29/12/2026)

- Les infectés vont droit sur vous et frappent dès qu'ils sont à portée : plus d'encerclement, de guet,
  d'embuscade ni de distance gardée. Le Lanceur ne s'arrête que pour lancer, le Hurleur que pour crier.
- Un infecté ne reste plus planté à côté de vous sans frapper : le jeu d'origine l'envoyait deux cases
  plus loin quand un autre visait déjà votre place.
- Au contact, ils se serrent côte à côte au lieu de se superposer. Un groupe frappe donc plus souvent
  qu'avant ; les dégâts et la cadence de chacun ne changent pas.
- En mode Zombie, aucune porte n'est incassable : à clé, à carte, blindée ou de garage, elle cède en
  trois coups, un seul pour un tank. Avant, les infectés la frappaient sans fin. Celles dont une
  scène ou un objectif a besoin s'ouvrent au lieu d'être détruites.
- En mode Zombie, vous ouvrez toutes les portes sans clé, sans carte d'accès et sans crochetage.
- ANTIDOTE et SOURDINE gardent leurs portes fermées : leur parcours en dépend.
- Porte de garage : les infectés la frappent à sa vraie place. Le mod la croyait à une demi-largeur
  de là.
- Un infecté qui vous traque vient droit à la porte qui vous sépare et la défonce. Avant, il
  visait parfois un point de son propre côté du mur : il faisait des allers-retours, puis
  restait planté.
- Un infecté coincé dans l'angle d'une porte fermée la force après une seconde. Avant, il cherchait à la
  contourner sans pouvoir bouger et restait collé.
- Un hurleur seul derrière une porte l'enfonce à l'épaule en six secondes environ, au lieu d'y rester.
- Un infecté qui marche sans jamais se rapprocher de vous à cause d'un verrou va le forcer.

### Verre brisé « grandes plaques » (choisi sur planche le 29/12/2026)

- Remplace les fissures « niveau 3 » décrites plus bas. Un premier choc sur le côté, puis de
  longues fissures qui se rejoignent et découpent le verre en plaques : chacune montre l'image
  un peu à côté et a sa propre clarté. Un second choc arrive vers 45 % d'usure.
- Des morceaux tombent près des chocs à partir de 55 % d'usure ; la tranche du verre se voit
  en perspective. Masque détruit : 25 à 40 % du verre manque, des dents restent au cadre.
- Au centre, rien ne tombe, l'image bouge peu et n'est presque pas assombrie.
- Fissures à deux facettes, éclairées par la scène : discrètes dans le noir.
- Trop fin pour être calculé au moment du coup : 60 images livrées (4,8 Mo, textures/visor/),
  3 réseaux droits ou retournés, 10 paliers. Outil : tools/generate_visor_glass.py ; aperçu par
  le vrai shader, hors écran : tools/apercu_visiere.py.

### Visière allégée, sang qui coule, portes (29/12/2026)

- Retirés : la buée sur le verre, les griffures, le reflet de la diode, la jauge et les
  textes de batterie des lunettes (le son et la teinte disent la charge).
- Le sang des infectés est plus épais et coule sur la visière.
- Portes : 3 coups au plus pour toute porte, 1 pour un tank (les planches encaissent en
  plus).
- Les bras d'un zombie qui frappe une porte ne la traversent plus à l'écran.

### Fissures de visière réalistes — niveau 3 « matière & usure » (choisi sur planche)

- Géométrie remplacée : fini le réseau radial partant d'impacts au bord ; les fêlures sont
  un pavage de Voronoi « en écailles » dont les cellules serrent autour du centre (point
  fragilisé) et s'écartent vers les bords. Naissance rayonnante depuis le centre, force
  décroissante avec la distance. Le centre n'est plus protégé des fêlures (view.CLEAR ne
  sert plus de garde-fou) ; seules les brèches gardent leur distance (HOLE_CLEAR).
- Rendu calé sur la photo de référence (diagnostics/masque/reference_verre.png, niveau 3 de
  diagnostics/masque/regles.png) : rainure sombre sur le tracé + lèvre claire décalée du
  côté de la lumière (haut-gauche), peintes toutes les deux — l'inversion selon la
  luminance du fond émerge du compositing alpha (rainure invisible sur fond sombre, lèvre
  invisible sur fond clair), sans échantillonner la scène. Effilement le long de chaque
  arête, éclats localisés (1-2 segments), rainure large et seconde lèvre près du choc,
  poussière dans la rainure.
- Au centre : hackle (fines rayures rayonnantes) dès les premières fêlures, puis zone
  écrasée à partir de 50 % d'usure — trou sombre cerclé de verre broyé qui recouvre les
  fêlures (fini le point lumineux).
- Un coup de plus aggrave ce qui existe déjà : avec l'âge (usure écoulée depuis la
  naissance du segment), une fêlure présente s'élargit (rainure 1 → 2 → 3 cases), s'assombrit
  (alpha ×1 à ×1,35) et sa réfraction s'approfondit (bande 2,6 → 4,5 cases, força 0,5 → 0,75).
  Les nouvelles fêlures, elles, apparaissent fines — le verre se fragilise encore plus
  partout où il a déjà cédé.
- Réfraction (glassBytes) : les deux lèvres de l'image glissent en sens contraire,
  perpendiculairement à chaque fêlure, à amplitudes inégales (verre épais) ; l'image gonfle
  autour du point de choc central. Les disques de facettes autour des impacts sont retirés
  (héritage de l'ancienne géométrie radiale).
- Teinte froide (u_grade) qui croît avec l'usure. Brèches : gameplay inchangé (ouverture à
  48 % d'usure, centre protégé) ; leurs positions par seed changent une fois (flux
  aléatoire dédié, désormais indépendant du dessin des fêlures). Les bords de brèche
  gardent leur ancien tracé clair, non harmonisé avec les nouvelles fêlures.
- Vérifié hors jeu : tools/tests/test_gasmask_view.lua (24 tests, géométrie, aggravation
  avec l'âge, choc, déterminisme, brèches) et diagnostics/masque/porte_niveau3.png, planche
  composée depuis les vrais octets Lua (tools/apercu_masque_porte.py). À vérifier en jeu.

### Crash de vision « attempt to index local 'obj' » (carte iv1_6)

- Cause racine, trouvée par désassemblage du bytecode du jeu (idle.lua = fichier 70663
  du crashlog, goon.lua = 239953) : `goon.removeEvaluatedEnemy` (goon.lua:6525) retire
  un ennemi de `npc.enemies` **sans** recalculer `npc.singleEnemy`, que `getEnemies`
  (goon.lua:6562) renvoie avec la liste et que seul `filterEnemies` (goon.lua:6560)
  recalcule. Quand l'ennemi retiré était le seul de la liste — le joueur rendu
  « invisible » aux anciens (`elders.blind`), ou tout NPC dont l'unique ennemi sort de
  la map via `goon:remove` (goon.lua:5139) — la liste est vide mais `singleEnemy`
  reste vrai : `checkVisionEnemies` (idle.lua:1340) passe alors `enemies[1] = nil`
  à `_checkVisionEnemy`, qui plante sur `obj:isDead()` (idle.lua:1390).
- Corrigé par `scripts/vision_guard.lua` : `removeEvaluatedEnemy` est enveloppé sur la
  classe goon (héritée par les classes de zombies, les piétons et les followers, par la
  chaîne `mtindex` de `actor.registerNew`) pour réaligner `singleEnemy` après chaque
  retrait, avec le même calcul que `filterEnemies`. Installé au chargement des mods
  (bootstrap, comme les autres garde-fous) et re-tenté à `zombie_types.register` ;
  idempotent, silencieux hors jeu.
- Sans effet sur le gameplay : la valeur écrite est celle que `filterEnemies` écrirait,
  et les deux chemins de `checkVisionEnemies` examinent les mêmes ennemis quand le
  cache est cohérent.
- Vérifié seulement hors du jeu : reproduction du crash puis non-régression
  (`tools/tests/test_vision_guard.lua`, 7 tests). À vérifier en jeu : plus de crash de
  vision sur une session avec des anciens ou des retraits de NPC.

### Trois boss au lieu de sept, chacun avec les meilleures idées des autres

- Il reste la Couveuse, le Blindé et l'Écorché. Le Boucher, le Sonneur, la Goule et le
  Brumeux disparaissent ; leurs pouvoirs passent aux trois autres.
- La Couveuse : après sa première ponte, ou sous la moitié de sa santé, un nuage de spores
  l'enveloppe et brûle les poumons. Le feu le chasse quelques secondes et la met à nu.
- Le Blindé : carapace fendue, il vise puis charge, et reste sonné ensuite. Sans flammes
  pendant douze secondes, sa carapace se ressoude : il faut la rebrûler.
- L'Écorché : la retombée de son bond lance une onde qui blesse autour de lui et presse la
  horde. Un second cercle au sol en montre la portée avant qu'il saute.
- La campagne SOURDINE ne change pas : sa Couveuse et son Blindé n'ont pas ces pouvoirs.
- Un butin laissé sur un boss disparu dans une sauvegarde revient au boss qui a repris son
  idée, et peut toujours être fouillé.
- La tourelle à souffle, que laissait le Sonneur, ne tombe plus des boss (elle reste en vente).
- Vérifié seulement hors du jeu : rythme, portées et difficulté des trois combats.

### Percée : le mode Fuite devient une traversée sous pression

- Le modificateur « Fuite » s'appelle désormais « Percée ». Vous partez de là où vous êtes et
  devez atteindre une sortie par un chemin infesté.
- Trois ou quatre poches d'infectés le long de la route (moins sur un court trajet) : endormis,
  faux morts et quelques éveillés. On passe en silence, on tire (le bruit réveille les voisins)
  ou on contourne ; rien ne barre la route.
- Deux caches d'arme et de munitions sur de petits détours.
- Au plus une étape : parfois, rétablir le courant à mi-parcours, ce qui réveille les infectés
  proches. La clé à trouver ne fait plus partie du tirage.
- Le délai compte les infectés qui vous attendent. À zéro, la horde arrive par derrière et vous
  pousse vers la sortie ; le temps écoulé ne fait pas perdre, seule la mort le fait.
- À l'arrivée : temps, éliminations et meilleur temps de la carte, gardé d'un lancement à
  l'autre. Le niveau du jeu n'est toujours ni validé ni sauvegardé.
- Après le chargement d'une sauvegarde, ni nouvelle poche ni nouvelle cache : les infectés
  sauvegardés reviennent, et comptent toujours dans le plafond de la horde.
- Vérifié seulement hors du jeu : placement des poches, des caches et de la horde sur de vraies
  cartes, et équilibrage.

### Campagne : plus d'indications tant qu'il reste un zombie

- Dans les missions d'Intravenous 1 et 2 en mode zombie, sans rien cocher : plus de flèches ni
  de marques au sol, de texte de début d'objectif, de suivi à l'écran ni de liste d'objectifs
  dans le menu pause. Cinématiques et dialogues ne changent pas.
- Une fois tous les zombies morts, infectés en plus compris, les flèches du jeu reviennent vers
  l'objectif ou la sortie. Un zombie à terre ou assommé, encore vivant, compte toujours.
- Aucun compteur : un message quand il en reste cinq ou moins, un autre quand la zone est
  nettoyée.
- Si un zombie reste introuvable, les indications reviennent après 3 minutes sans mort (cinq
  zombies ou moins), 7 minutes sinon.
- Les fins de mission, la progression et les sauvegardes sont inchangées. La Percée et les
  vagues gardent leurs repères.
- À vérifier en jeu : ce qui reste visible sur une mission, vérifié seulement hors du jeu.

### Un cadran pour trouver le masque

- Le repère vers un masque ou un filtre est un petit cadran : boîtier jaune olive, fond crème,
  un masque à gaz dedans. Un ergot rouge sur son bord montre la
  direction (seize positions). Il remplace le masque cerné de crème et ses deux points.
- Rien ne bouge : le repère est le même en mouvement réduit.
- À vérifier en jeu : sa taille et sa lisibilité en mouvement et sous les lunettes, vérifiées
  seulement hors du jeu.

### Moins de sauts brusques

- Le bond de l'Écorché se voit : il file jusqu'à la marque au lieu d'y apparaître.
- Un infecté endormi sur un siège glisse jusqu'à sa place debout quand il se lève.
- Un zombie abattu en plein saut par une fenêtre retombe d'un côté de la vitre sans y sauter
  d'un coup.
- À vérifier en jeu : ces trois situations, vérifiées seulement hors du jeu.

### Reconnaître un corps encore vivant

- Sous un infecté à terre et vivant poussent des champignons en éventail, clairs, groupés à la
  tête, aux flancs et aux pieds, sur un fin mycélium. Ils frémissent quand il va se relever.
- Autour d'un faux mort, ils restent à moitié fermés et ternes : un cadavre de loin, plus de près.
- Quand on l'achève, ils s'affaissent et brunissent en une seconde, et restent ainsi ; la
  colonisation habituelle du cadavre prend ensuite le relais.
- En mouvement réduit ou visière douce, rien ne frémit : la forme suffit.
- Un amputé à terre remue la tête comme les autres, au lieu d'une image fixe qui le faisait
  passer pour mort.
- À vérifier en jeu : la lisibilité de ces champignons dans le noir et sous les lunettes, son
  calage sous les corps et la tête des amputés, vérifiés seulement hors du jeu.

### Les morts au mur sortent en plusieurs temps

- Un mort au mur qui se réveille ne jaillit plus d'un bloc : il frémit, des fissures courent
  autour de lui, la matière cède en trois morceaux, il tombe en avant, reste face contre terre,
  puis se relève en trois temps avant de chasser.
- Aucune cible offerte : un tir ou un coup à n'importe quel moment de la sortie, ou le joueur
  collé à lui, le dresse aussitôt.
- À vérifier en jeu : le rythme de la sortie, la chute devant le mur, la relevée et le tir
  pendant chacun des temps, vérifiés seulement hors du jeu.

### Visière préchargée

- L'effet de visière et de lunettes est préparé dès le début de la mission, pendant la
  cinématique : plus d'à-coup ni d'image sans ses couleurs à son apparition. La visière reste
  masquée pendant les cinématiques et à la mort.
- À vérifier en jeu : l'apparition de la visière après une cinématique, l'allumage des lunettes
  et la première blessure, vérifiés seulement hors du jeu.

### Portes et infectés

- Un infecté arrêté devant une porte verrouillée dont le seul passage fait un détour, ou devant
  une porte coulissante fermée, va maintenant la défoncer au lieu de rester planté. Les portes
  qui ne cèdent jamais en campagne ne changent pas.
- Entre forcer une porte et la contourner, les infectés se décident franchement et s'y tiennent :
  plus d'allers-retours devant le battant.
- Le craquement d'une porte ou d'une planche qui cède est deux fois moins fort. Les coups sur la
  porte et les autres bruits ne changent pas.
- À vérifier en jeu : les trois points ci-dessus, vérifiés seulement hors du jeu.

### Couleurs de la vision nocturne

- En vision nocturne, l'image va jusqu'aux bords de l'écran : plus de cercle, d'arc tramé ni de
  liseré. Le grain reste.
- La lumière reste verte tant que la batterie tient, puis passe à un ambre franc sous 40 % de
  charge, sans reflets marron. Sous les lunettes faibles, les ombres les plus sombres tombent au
  noir et le sang reste rouge.
- À vérifier en jeu : les deux points ci-dessus, vérifiés seulement hors du jeu.

### Masque au sol et vision nocturne

- Le masque tombé à terre reprend son dessin précédent, debout, ses deux verres bien ronds,
  retouché par petites touches (valve, côté ombré, patine et ombre au sol).
- Lunettes de vision nocturne allumées : plus de diode reflétée au bord du verre, avec ou sans
  masque ; la couleur de l'image dit la charge.
- À vérifier en jeu : les deux points ci-dessus, vérifiés seulement hors du jeu.

### Sons des lunettes

- Les lunettes ne sifflent plus en continu et ne grésillent plus à la recharge ni aux coupures :
  un seul son à l'allumage, à l'extinction, à batterie vide ou pleine, au refus d'allumage, et un
  déclic par cran de batterie perdu. L'image scintille toujours quand la batterie faiblit.
- À vérifier en jeu : les sons n'ont été contrôlés que par les tests, sans écoute.

### La colonie vivante, les portes, le toit et les corrections de jeu

**Champignons**
- Relief et couleurs corrigés (ils sortaient en blanc) ; légère respiration sur les murs (option).
- L'air est plus chargé près des amas : le filtre s'use jusqu'à 3,5 fois plus vite.
- Mycélium qui écoute : marcher debout ou courir sur un tapis de filaments alerte les infectés.
- De rares morts pris au mur se détachent et se lèvent ; les cadavres sont colonisés avec le temps.
- Le feu (Molotov, grenade) détruit colonies, tapis et nids, et assainit l'air.
- Vieux infectés aveugles, qui chassent au bruit.
- Quelques touffes luisent dans le noir et servent de repères.

**Jeu**
- Plongeon : le zombie se jette vraiment sur le joueur.
- Portes : bonne porte choisie, frappes poursuivies, abandon s'il existe un chemin plus court, animation
  faite avec le dessin de la porte.
- Zombies à terre : achèvement animé, zones de tir calées, corps sous le joueur, tous les moyens les tuent.
- Sortie de la planque : la toiture apparaît, Steve avance jusqu'au bord ; laser fin partant du canon ;
  Steve tire seul en combat ; aucun zombie ni champignon près de la planque.

**Image**
- Morsure, infection et batterie des lunettes se lisent sur la visière (sons dédiés).
- Les éléments du mod passent sous l'ombre, la vision nocturne et le joueur ; visière et dialogues
  au-dessus du noir.
- Flèche verte remplacée (icône de masque ou flèche du jeu) ; taches et halos trop opaques adoucis.
- Tenue du personnage reconnue avec IV1 Remaster.
- Gains de fluidité sur ANTIDOTE.
- À vérifier en jeu : tout ce qui précède, vérifié seulement hors du jeu.

### Visière-vie, lanceur, spores, portes et traque

- Le sang rouge des bords indique la vie ; le verre du masque indique l'air : fêlures qui s'aggravent,
  ouvert à partir de la moitié, troué quand il manque (plus de message « Trouvez un masque »).
- Prise : le zombie charge son saut, l'invite apparaît aussitôt, un seul appui le repousse.
- Sursaut du zombie achevé à terre ; le géant couché garde sa carrure. Recul court après un tir
  (les projections à plusieurs mètres sont corrigées).
- Un zombie bloqué par une porte la brise et passe au travers. En mission, les portes verrouillées,
  à clé, coulissantes ou indestructibles ne cèdent pas.
- Le « cracheur » devient le Lanceur : il arrache son bras ou une grappe de champignons, qui laisse
  un tapis toxique. L'explosif éclate en spores et champignons, sans flamme (tank et boss aussi).
- Colonies fongiques bien plus présentes sur les murs, avec des corps pris dans la matière.
- Campagne et ANTIDOTE : les infectés proches vous traquent (option au menu) ; chaque espèce chasse
  à sa manière.
- À vérifier en jeu : tout ce qui précède, vérifié seulement hors du jeu.

### Corrections d'après les vidéos de jeu, champignons et survie

- Zombies au corps plein (plus de « traits blancs »), démarche, attaque et recul propres à chaque type.
- Infection fongique sur les zombies, le décor et le sang ; infectés endormis ; nids à spores.
- Filtres à air à ramasser ; bruit du verre qui se fêle ; respiration de plus en plus difficile.
- Plus aucun HUD, encart ni compteur en mode zombie ; messages brefs en bas.
- Visière sans reflets ; fêlures moins nombreuses, en bordure, qui s'atténuent ; image plus claire.
- Lumière froide dehors (lueur rouge et faisceaux coupés : illisibles) ; nuage de spores visible et message
  à chaque entrée.
- Bonds, plongeons et morsures ralentis : on les voit venir.
- Zombie vivant au sol : seule la tête remue. Crânes rongés par les champignons.
- Sang au sol plus petit et translucide ; éclaboussures visibles sur la visière.
- Combat : répit entre les attaques, écart avec le joueur, moins de signaux, plus d'invite « Carry ».
- Zones de tir et contour des zombies à terre calés sur l'image affichée.
- À vérifier en jeu : tout ce qui précède, vérifié seulement hors du jeu.

### Visière et instruments

- Plus de contour de masque : seulement le verre, aux bords noirs irréguliers et flous.
- Fêlures longues et fines sur tout l'écran, qui déforment l'image ; teinte froide de l'air vicié (`grade`).
- Poussières et carton d'entrée de zone.
- Cercle de repoussée affiné. Zombies à terre : éclaboussures de sang, achevables au corps à corps.
- Courir avec un masque fêlé consume l'air.
- HUD du bas entièrement masqué ; plus de poche de sang ni de manomètre.
- Sang vert, dilué et en éclaboussures, sur le verre quand un ennemi meurt tout près ; il s'efface avec le temps.
- Masques posés au sol redessinés, sans halo vert.
- Fêlures dessinées en pixels.
- Zombie visé : retour à l'affichage d'origine du jeu (le marqueur reste au choix, `targetMarker.enabled`).
- Zombies à terre : ils tombent comme à leur mort et la même chute à l'envers les relève ; plus de cadran ni d'invite à l'écran.
- Plongeon : toute la longueur du corps se touche ; plus de jambes debout sous le corps allongé ni de
  retour d'une image à l'autre à l'image debout.
- À vérifier en jeu : lisibilité, place des instruments face à l'affichage du jeu, fluidité.

### Zombies à terre et faux morts

- Marcheurs et sprinteurs : la première balle les arrête, la seconde les effondre vivants ; à achever
  au sol, sinon ils se relèvent après 5 à 8 s.
- Faux morts posés au sol à l'exécution, qui se relèvent à l'approche, au tir ou au toucher.
- À vérifier en jeu : images couchées, respiration, difficulté des vagues.

### Zombies : portes et réactions

- Ils n'ouvrent plus aucune porte : ils la frappent et restent tournés vers elle jusqu'à la casser ou
  l'abandonner. Les portes verrouillées ou à carte ne cèdent pas. Le hurleur seul la frappe faiblement.
- Ils réagissent aussitôt à ce qu'ils voient ou entendent : ni sursaut, ni soupçon, ni regard autour, ni
  jauge de détection.
- ANTIDOTE : plus de délai avant de partir (sauf approche dans le dos) ni avant que les voisins suivent.
- À vérifier en jeu : portes, réactions, difficulté d'infiltration.

### Arbalète : viseur épuré

- Sur l'icône, le viseur à capot laisse place à un simple cran de hausse ; les vignettes des accessoires suivent.
- Les dix accessoires montés sont redessinés, plus sobres ; les carreaux de rechange sous l'arme disparaissent.
- À vérifier en jeu : icône de l'arme nue et montée.

### Nouvelle carte : QUARANTAINE — USINE

- Ajoutée à côté de QUARANTAINE, qui ne change pas ; les deux sont dans le groupe « Zombie » du menu.
- Recette appliquée au chargement à la carte « Repurposed Factory » (iv1_5) du DLC `iv1_campaign_remaster`,
  requis ; la carte du jeu n'est jamais copiée. L'emplacement de l'avant-poste est calculé automatiquement.
- Même équipement de départ que QUARANTAINE ; pas de noms de rues ni de spécialités de caches pour l'instant.
- À vérifier en jeu : chargement de la carte du DLC et ses textures, position de la base, vagues, jour et nuit,
  sauvegarde et reprise ; et que l'ancienne QUARANTAINE se charge comme avant.

### Mode zombie (les deux QUARANTAINE)

- Dégâts d'un infecté normal alignés sur l'ennemi du jeu : 20 PV par coup, toutes les 0,5 s.
- La crosse enlève environ un tiers de vie : 3 coups pour un normal ou un cracheur, 2 pour un sprinteur ou un
  hurleur ; le tank ne change pas.
- Ouïe à 2500 px (bruit d'un P320), vision à 360°.
- Un zombie sur sept est une « statue » : il ne bouge que s'il voit Sean.
- ANTIDOTE, SOURDINE et les convertis gardent les valeurs d'avant.
- Le tir synchronisé de Steve (laser et marques) n'apparaît plus hors campagne.
- À vérifier en jeu : dégâts, ouïe, vision, statues, fluidité.

### Correctifs : plantages et son manquant

- Mourir avec du sang au sol venant du mod ne fait plus planter le jeu (`scripts/finishload_guard.lua`).
- Une carte dont le fichier manque donne une erreur qui le nomme, au lieu d'un plantage obscur
  (`scripts/map_guard.lua`).
- Se dégager d'une morsure joue la voix du zombie, et non plus un son inexistant.

### SOURDINE : texte, antiviraux et décors

- Les antiviraux ralentissent l'infection sans la guérir ; la notification « Steve est mordu ! » est retirée.
- Quatre répliques qui n'étaient jamais dites le sont.
- Décors accordés aux dialogues : chars, boutique Ferrand, ambulances, lits, plan.
- À vérifier en jeu : antiviraux, grille du badge au chapitre 3.

### Campagne SOURDINE, chapitre 1 : flèche stable, moins de blocages

- La flèche suit la route sans sauter : la route est gardée tant que Sean la suit, le point visé n'est jamais sous
  ses pieds, et la flèche pivote au lieu de basculer (tous les chapitres).
- Entre plusieurs sacs ou rayons, elle garde celui qu'elle visait.
- Six portes du trajet restent ouvertes une fois passées. Se referment encore : la planque, la boutique, la maison et
  les trois du retour.
- Clouer (et activer) : cercle plus large, « restez ici » à l'écran, un pas de côté n'efface plus le travail fait.
- Repli : resté 30 s tout près d'un objet ou d'un but qui ne se déclenche pas, l'étape le tient pour fait.
- Consignes : chacune dit quoi faire et où aller ; celle de la porte à clouer ne demande plus une touche sans effet.

### Campagne SOURDINE, chapitre 3 reconstruit

- Carte du jeu iv2_map16 retouchée au chargement (`scripts/sourdine_recette_3.lua`), jamais copiée ; quatre
  sous-sols composés d'intérieurs du jeu, puis retour par la voie de l'armée, le métro « Saint-Paul », les rues et la
  planque du chapitre 1. L'ancienne carte `sourdine_3.gdsmap` et sa grille sont retirées.
- Un seul badge (celui du soldat) ouvre la grille. Plus de siège. Peu d'arrivées, des infectés cachés.
- Sous terre, la radio de Steve ne passe plus. Compte à rebours de 4 min, annoncé par Steve au retour ; bonne fin
  s'il reste 1 min 30 ; une reprise rend au moins 2 min, et Steve le dit.
- Sauvegardes de l'ancien trajet : le chapitre repart de son début de scène.
- À vérifier en jeu : tout le chapitre (chargement de la carte, portes, monte-charges, Blindé, poursuite, fins).

### SOURDINE, chapitre 1 : Steve sur le toit, tir synchronisé revu

- Après le dialogue du départ, Steve marche jusqu'au point d'accès et monte sur le toit de la planque. De
  dehors on le voit, à l'intérieur on ne le voit plus. Il ne tire qu'une fois en haut.
- Viser un infecté le marque (trois au plus) ; nouvelle touche « Steve : abattre les cibles marquées »
  (K d'origine, Options > Commandes ; manette : Retour/Select s'il y a une marque). I retire les marques.
  Le mode de désignation au clic disparaît.
- Aucun tir ni laser à travers un mur, une façade ou une porte fermée, revérifié au moment du tir : la marque
  reste, l'ordre attend. Vitres, murets et bâtiments sous toit (vus de dehors) ne bloquent pas.
- Laser dessiné avec les lignes de visée du jeu. Correctif : une fonction locale masquait `playerActor`, un
  simple trait le remplaçait. Les pannes du tir s'affichent désormais à l'écran.
- Steve porte à l'écran la tenue du mode Zombie.
- À vérifier en jeu : laser, trajet et échelle, tenue, obstacles depuis le toit.

### Portes : martelage à deux mains avec élan

- Bras armés, le corps se retire de 4 px ; à l'abattage il part vers la porte, de 7 px au plus, sans
  approcher le panneau à moins de 16 px. Seul le dessin bouge : collisions et zone de tir inchangées.
- À vérifier en jeu : ampleur de l'élan, mains contre le battant.

### Correctif : des zombies restaient figés devant des portes

- Campagne et mode zombie : un zombie qui doute (soupçon, fouille, regard autour) et va de l'autre côté
  d'une porte fermée la frappe jusqu'à ce qu'elle cède, même une fois son chemin terminé. Au repos, rien
  ne change (en mission il n'en touche aucune, ailleurs il les ouvre).
- Une porte verrouillée (route de SOURDINE, clé) ou à carte : ils la contournent s'il existe un chemin,
  sinon vont la frapper, sans qu'elle cède, chasseurs comme zombies allant vers un bruit entendu.
- À vérifier en jeu : un bruit derrière une porte fermée, puis derrière une porte verrouillée.

### Colonne d'armes et touche « Weapon #7 »

- À sept cases et plus (katana, drone), la colonne d'armes ne monte plus jusqu'au bord : elle est réduite
  juste assez pour laisser une marge en haut. Six cases et moins : rendu du jeu inchangé.
- Options > Commandes : « Weapon #7 » sous « Weapon #6 » (touche 7 par défaut, réattribuable, dans la
  langue du jeu).

### Campagne SOURDINE, chapitre 2 reconstruit

- Nouvelle carte : la planque et les rues du chapitre 1, le métro (stations Saint-Paul et Hôpital), puis le
  « Poste de Police de Théo » du jeu (iv2_map17) devenu l'hôpital, retouché au chargement.
- Portes du trajet tenues par la campagne, infectés cachés, peu d'arrivées, la Couveuse avant la sortie.
- Sous terre, la radio de Steve ne passe plus.

### Campagne SOURDINE, chapitre 1 reconstruit

- Nouvelle carte : « Ruelles d'Appartements » du jeu (iv2_map12) retouchée au chargement, planque du jeu à
  l'ouest. Treize étapes, des portes qui se referment derrière Sean, peu d'infectés qui attendent.
- Plus de siège dans la maison : on cloue la porte et on sort par derrière. Steve quitte sa lunette après le
  barrage et se fait mordre à la grille.

### Tirs : le corps visible est la cible

- Festin : c'est le zombie qui s'approche du mort, et non plus son dessin qui se décale ; la pose
  penchée est recentrée. Le corps n'avance plus non plus seul à la détente d'un coup.

### Campagne SOURDINE, chapitre 1 (premier retour de jeu)

- Des infectés sont posés dans la carte dès le départ, comme sur ANTIDOTE.
- La flèche du jeu, à l'écran, vise le prochain lieu ; la distance est écrite sous l'objectif.
- Plus de flèches peintes au sol.

### Coups des zombies

- Le choc et son bruit tombent 0,06 s après la détente des griffes, et non plus après elle.

### Équilibrage du Ravitaillement éloigné

Réglé avec un simulateur hors jeu (`tools/simulateur_equilibrage.lua`, `--avant` pour l'ancien
réglage). **Ce n'est pas un essai en jeu** : joueur, trajets et collisions y sont supposés.

- Première nuit plus douce, puis montée : 70 infectés la nuit 1 (97 avant), 164 la 5 (178),
  280 la 10 (288) ; arrivées plus espacées au début (6 s entre groupes, jusqu'à 2 s ensuite) ;
  18 vivants au départ au lieu de 24. Colosses : 2 dès la nuit 4, un de plus toutes les deux
  nuits, 10 au plus (3 à 6 avant).
- Ferraille de départ 60 (50). Tourelles : mitrailleuse 110 (140), zone 160 (180), repérage
  60 (90) ; remise à neuf 30 (25). La mitrailleuse se paie dès le premier jour avec les caches.
- Défenses plus chères, pour avoir à choisir : lignes 120 puis 220 (45, 90), barrières 100 puis
  200 (40, 70), réparer toutes les barrières 40 (20), l'émetteur 20 (8).
- Boss inchangés : dans le simulateur, deux Molotov suffisent si leurs flammes durent au moins 3 s.
- À vérifier en jeu : difficulté des nuits 1 à 4, durée des flammes d'un Molotov sur un boss,
  surplus de ferraille après la nuit 9.

### Ravitaillement éloigné : début guidé et bilan de nuit

- Début guidé en quatre étapes, validées par ce que vous faites : sortir et ramasser, revenir à
  l'avant-poste, poser une tourelle (avec votre touche), défendre l'émetteur. Quelques lignes à
  droite, rien ne bloque. La première nuit attend la troisième étape (cinq minutes au plus).
  Passable à tout moment (Retour arrière, Select à la manette), proposé une seule fois ;
  Options > Commandes > « Début guidé » le remet pour la prochaine partie.
- Après chaque nuit, un bilan : infectés abattus (par vous, par les tourelles), dégâts à
  l'émetteur et aux barricades, ferraille, munitions, boss et leur butin. Un bouton le ferme ; le
  choix du bonus vient ensuite.
- À vérifier en jeu : place des lignes du guide, Retour arrière et Select, texte du bilan dans la
  fenêtre du jeu (retours à la ligne), compte des tués par les tourelles.

### Musique des égouts : un morceau d'action du jeu

- « Hate Bloom » est retiré du mod. Les égouts d'ANTIDOTE jouent `13_side_s4`, une musique de combat
  d'Intravenous 2 (4 min 42, en boucle), lue chez le joueur : aucun fichier du jeu n'est livré.
- Elle suit maintenant le réglage du volume de la musique (à zéro : silence). Fichier absent : la
  musique en cours continue.
- Plus de musique tierce : elle ne bloque plus `package.sh --workshop`.
- À écouter en jeu : niveau face aux tirs et à la horde, raccord de la boucle.

### QUARANTAINE : des quartiers spécialisés

- Huit lieux, chacun son butin, aux mêmes endroits d'une partie à l'autre, plus généreux au loin :
  Pharmacie et Camp d'évacuation (soins), Garage et Station-service (ferraille ; kit de tourelle à la
  cache de pièces la plus lointaine), Bar (Molotov), Supermarché et Port sec (armes, munitions,
  planches), Poste militaire (armes, munitions, grenades). On prend la réserve en passant dessus ;
  elle reste si rien ne tient. Une cache de plus dans chacun des quatre commerces.
- Économie : des armes dans 8 caches sur 24 (20 sur 20 avant) ; partout ailleurs une seule boîte de
  pistolet. Ferraille : 8 / 15 / 25 par cache selon la distance, soit environ 100 par jour en
  ramassant tout. Un kit après les nuits 1, 4, 7... Réglages : `config.scavenge.stash`.
- Objectifs au lieu logique (générateur : dépôt du garage ou station ; radio : poste militaire ;
  balise : camp d'évacuation), annoncé par son nom. La nuit, l'annonce nomme la rue et les infectés
  arrivent de ce côté de l'avant-poste, même si vous êtes ailleurs.
- La carte M écrit les lieux et leur spécialité ; lampes des ailes à la couleur du quart et quelques
  objets au sol devant les commerces. Géométrie inchangée.
- Anciennes sauvegardes reprises : les réserves arrivent au réapprovisionnement suivant. Les cartes
  de la campagne ne changent pas.
- À vérifier en jeu : lisibilité des noms sur la carte M, marque au sol des réserves, ramassage.

### Festins mieux dessinés

- Les mangeurs sont à genoux, dos voûté, tête dans le corps, coudes écartés ; ils arrachent en
  reculant le buste, chacun à son rythme (toujours cinq images).
- Autour d'eux : mare irrégulière avec traînées et éclaboussures, qui grossit SOUS le corps ;
  torse ouvert qui tressaute quand on tire ; lambeaux tendus et morceaux projetés. Les restes
  demeurent après le repas (24 au plus). Images originales, peintes au chargement
  (`scripts/feast_art.lua`). Le sprite du corps, lui, ne bouge pas.
- Mangeurs un peu plus près (19 px) et répartis à parts égales autour du corps.
- « Gore » réduit : petite mare seulement, ni plaie, ni lambeaux, ni morceaux, et moins de
  flaques (elles ignoraient le réglage). Seul un peu de rouge reste aux mains et à la bouche.
- Aperçu avant/après : `tools/apercu_festin.py`. À vérifier en jeu : superposition avec le
  corps, lecture dans le noir et en vision nocturne.

### Boss : déplacements et butin

- Ils gardent leur taille à l'écran mais ont le corps d'un zombie (24 px touchés par les balles) :
  ils ne s'accrochent plus aux angles. Ils marchent environ 1,7 fois plus vite qu'avant.
- Autour de l'avant-poste, ils choisissent leur cible comme les autres infectés.
- **Butin sur le cadavre** (`config.bosses.loot`, propre à chaque boss) : touche d'interaction,
  fouille de 1,6 s, une seule fois, gardé après la vague et dans la sauvegarde. Il remplace le
  largage de munitions à la mort ; score et ferraille de mise à mort inchangés.
- À vérifier en jeu : déplacement, cadavre et invite, clavier et manette. Un boss vivant au moment
  d'une sauvegarde revient toujours en simple colosse (inchangé).

### Festin : des infectés penchés sur les corps

- On ne le voyait presque jamais : seuls les infectés déjà endormis à moins de 44 px d'un corps mangeaient, et aucune carte n'en posait là.
- QUARANTAINE et ANTIDOTE, partie neuve : jusqu'à 6 corps reçoivent 1 à 4 mangeurs (14 au plus). Partout : quand un corps tombe, les infectés calmes à moins de 240 px viennent le manger.
- La pose passe de 3 à 5 images : la tête plonge, les épaules tirent quand une main arrache, la tête se relève un lambeau à la gueule. Sang rouge et vert plafonné, morceaux, mastication.
- Absorbés, ils voient à 170 px au lieu de 420. Repérés, ils lèvent la tête et restent cloués environ 1,3 s avant de se jeter.

### Réglages et touches dans les Options du jeu

- Plus de bouton **Réglages Dead Signal** au menu principal, ni de bouton **?** au menu pause.
- Options > Commandes : section **Dead Signal** (les cinq réglages, déjà enregistrés conservés) et
  ligne « Aide des touches (mods) », aussi présente avec le mod Drone seul.
- Les touches des tourelles (T, Y, U) et des deux plans se réattribuent dans cette section ;
  Retour arrière rend la touche d'origine.
- À vérifier en jeu (placement des lignes, fenêtre d'attribution, fiche par-dessus les Options).

### Correctif : voile vert clair et éblouissement avec la lampe

- Chaque explosion (zombie explosif, baril, grenade) posait l'éclair du jeu, une lueur de
  1000 px qui blanchissait tout l'écran, en rafale pendant les réactions en chaîne. Dans les
  parties Dead Signal il est ramené à une lueur locale et discrète
  (`config.feedback.flashSize`, `flashAlpha`) ; boule de feu, fumée et ondes restent.
- Les nuages toxiques, dessinés après l'éclairage, posaient sur une pièce noire un voile vert
  clair qui allait et venait avec eux. Ils sont assombris en partie (35 % de leur teinte) ;
  le brouillard des vagues spéciales garde son réglage.
- En vision nocturne, les fortes lumières ont un plafond (`nvgGlare.peak`, `zombieGlare.peak`),
  approché en douceur : le bloom du jeu ne peut plus en faire un flash. La lampe reste vive.
- À vérifier en jeu : les causes sont lues dans le code du jeu et comparées aux captures,
  rien n'a été reproduit à l'écran.

### Tourelles : le choix s'ouvre à la demande

- Plus de fantôme ni de bandeaux permanents. À côté d'une tourelle, d'un emplacement ou de
  l'établi, une petite invite ; **T** (croix haut à la manette) ouvre le choix, qui se ferme dès
  qu'on s'éloigne, sur Échap (B), en cinématique, à la mort et en vol de drone. En terrain libre,
  T ouvre le choix, T à nouveau pose.
- Choix ouvert : T pose ou tourne, Y change (croix gauche ou droite), U achète, améliore ou
  répare (A). La manette sert désormais aux tourelles et à l'avant-poste.
- Le choix s'affiche sous Sean et le fantôme, et reste entier à l'écran.
- Sans kit, le choix dit ce qui manque, son prix, la ferraille en main et où est l'établi. Le
  stock de kits quitte le HUD permanent.
- À vérifier en jeu (placement des textes, boutons de la manette).

### QUARANTAINE revue, et rien qui ait l'air de sol n'arrête plus

- Sur les deux cartes du mod, palettes, cartons, sacs poubelle, matelas, buissons, pieds d'arbres et autres objets bas ou plats se traversent.
- QUARANTAINE : cours pavées et herbe à la place des grands vides de terre, épaves rangées le long des trottoirs, place centrale dégagée, plus de passages entre les zones, une file de conteneurs au lieu de deux, soins à la pharmacie et munitions au barrage militaire. Commencez une nouvelle partie.
- ANTIDOTE, chantier de la troisième ligne : la grue ne laisse plus de coin mort.

### For Supplies : l'avant-poste au centre, sur les cartes du jeu aussi

- Hors QUARANTAINE, la base n'est plus posée au départ du joueur mais au plus près du centre de ce qu'on peut parcourir, dedans comme dehors. La distance et la direction sont annoncées, la carte (M) la montre.
- Les postes et les emplacements de tourelle évitent les murs ; une barricade qui enfermerait un bout de carte devient une porte.
- Les caches s'éloignent depuis l'avant-poste.
- Une partie déjà commencée garde sa base. Sans endroit convenable (iv2_map0, iv2_map12_side, iv2_map9_side_2), elle reste au départ.

### Correctif : les portes de l'avant-poste arrêtaient le joueur

- En « Ravitaillement éloigné », les portes s'ouvraient à l'image mais leur corps bloquait le
  joueur : sa catégorie de collision contient aussi celle des infectés. Il les traverse ; les
  infectés restent arrêtés. Une sauvegarde faite contre une porte se débloque au chargement
  (les corps de l'avant-poste ne sont pas enregistrés). À vérifier en jeu.
- Les montants jaunes des portes sont retirés, et une porte s'efface entièrement quand le joueur
  approche : plus rien n'est dessiné dans le passage.

### Plus d'escalade de voitures

- Les zombies ne montent pas sur les voitures et ne glissent pas sur les capots : ils les
  contournent (l'escalade, essayée un temps pendant le développement, est retirée).

### L'arbalète montée se voit

- L'icône de l'arbalète montre les accessoires posés (équipement et affichage en jeu), composée
  par le jeu comme celles de ses armes : arme en bleu, pièces en clair ; arme nue inchangée.
  Vérifié hors du jeu seulement.

### Retours du 26/12

- Menu zombie : la croix orange peinte sur le mur est effacée.
- ANTIDOTE : plus aucune invite « carte d'ensemble » à l'écran ; la touche marche toujours.

### Correctif : le feu en vision nocturne ne fait plus de disque vert

- Sous les lunettes, ce qu'éclaire un feu (bidon, cocktail, fusée) ou une autre lumière très
  chaude garde ses couleurs et son intensité normales, au lieu d'un disque vert opaque qui
  cachait la scène. À vérifier en jeu : la cause est déduite, pas reproduite.
- Ce réglage (et la compression des lumières fortes) survit à un changement de résolution.

### Aide des touches et réglages

- Fiche « Aide des touches » : **P** (F11 ou F10 si P est prise), avec les touches réellement
  attribuées (AZERTY, manette). Une seule fenêtre avec le mod Drone.
- Réglages Dead Signal (dans les Options du jeu) : fréquence des morsures, gore,
  nombre de zombies, difficulté des vagues, dégâts subis par la base. Les valeurs d'origine ne
  changent rien au jeu.

### Repère d'objectif : plus de cercle barré au sol

- La flèche d'ANTIDOTE et celle de la Percée gardent leur direction, sans la marque au sol.

### Zombies : la fenêtre plutôt que la porte

- En chasse ou attirés par un bruit, ils plongent par la fenêtre dès que le plus court chemin
  passe par une porte fermée (même en train de la marteler, barricadée ou non), ou quand la
  vitre épargne du chemin. Ils n'attendent plus d'être immobiles devant la porte. En
  poursuite simulée sur trois missions avec une porte sur le chemin : 52 à 59 % de plongeons
  (les autres n'ont pas de vitre accessible de leur côté, ou elle ne raccourcit rien).

### Correctif : écran noir en relançant le niveau

- Le voile noir d'avant l'introduction d'ANTIDOTE pouvait attendre l'écran de récit jusqu'à 5 s.
  Il se lève maintenant au bout d'une demi-seconde de jeu, ou tout de suite si une fenêtre, un
  dialogue ou le menu pause est affiché.

### Correctif : la prise dans le dos n'est plus coupée par les autres

- Pendant la prise et 0,5 s après, les coups, tirs, crachats et explosions venus d'ailleurs ne
  font plus rien au joueur ni au zombie accroché (coups déjà lancés compris). Les tourelles du
  joueur peuvent toujours abattre le mordeur.

### Correctif : des zombies cessaient de bouger devant le joueur

- Un point vu ou entendu (leurre du mod Drone, vitre brisée, caisse) détournait un chasseur, qui
  s'arrêtait là-bas ou sur place. En chasse, il n'y réagit plus.
- Plafond d'infectés actifs rempli : les 8 plus proches à moins de 300 px ne sont plus endormis
  (un endormi est immobile et aveugle).
- Zombie allant à une fenêtre qui perd le joueur : il abandonne tout de suite.
- Restes d'élan ou de sonnerie effacés après une erreur ou une préparation d'animation.
- Garde-fou (`scripts/stall_guard.lua`) : un chasseur à moins de 400 px, immobile et sans action
  depuis 3 s, est remis en route ; son état est écrit dans le debuglog (`[DS] fige :`).

### Correctif : zombies « invincibles » au couteau et au katana quand ils bondissent

- Le jeu ne cherche une cible de mêlée qu'à portée du centre du joueur, dans un cône devant
  lui et sans obstacle : un zombie en plein bond (encore trop loin, ou retombé sur le joueur)
  ou sur une voiture n'était jamais trouvé. Pour ces zombies (bond, fenêtre, voiture, sonné
  après morsure, ou collés au joueur), la recherche du jeu est complétée ; le coup et les
  dégâts restent ceux du jeu (couteau, katana, crosse, coup de pied).

### For Supplies : l'avant-poste à défendre

- Un émetteur (1500 PV) au centre. La nuit, les vagues marchent dessus ; elles ne s'en prennent
  au joueur qu'à moins de 110 px sans barricade entre eux, ou 5 s après avoir été blessées par
  lui (moins de 360 px). Détruit : partie perdue (`config.emitter.loseOnDestroy`). Réparation
  avec U (8 ferraille pour 500 PV). À côté de lui, une impulsion par vague fait tituber les
  infectés à 220 px pendant 4 s.
- Base agrandie de 50 % (demi-côté 264). Trois lignes fermées, chacune avec ses portes : la
  grande enceinte au départ, puis à l'établi le dernier rempart (45) et la ligne du milieu (90).
  Le joueur franchit les portes, pas les infectés ; balles, regards et grenades passent
  par-dessus.
- Vagues x5 (97 infectés à la première, 187 à la cinquième), 36 vivants au plus, arrivées par
  groupes de 4 à 8. Dégâts x3 sur tronçons, portes et émetteur, x1,5 sur les tourelles.
- Tourelles : 140, 180 et 90 ferraille, une seule achetée par vague ; 12 emplacements,
  6, 9 ou 12 tourelles selon le nombre de lignes. Avant de poser : fantôme avec sa zone réelle,
  coupée par les murs, et trois pictogrammes ; Y change de modèle.
- Poste à cocktails Molotov (3 au plus, 5 avec les réserves agrandies ; réassort gratuit d'un
  par vague, ou 10 ferraille).
- Mini-carte et carte M : portes et émetteur.
- La base est dans la sauvegarde du jeu (`scripts/base_save.lua`, hook `saveGame`) : lignes,
  PV des murs, des portes et de l'émetteur, tourelles, ferraille, kits, réserves, achats et
  impulsion, vague et jour. Une nuit rechargée reprend avec le même nombre d'infectés. Une
  ancienne sauvegarde, ou une sauvegarde relue sans le mod, se charge comme avant.

### Zombies : plongeon moins systématique, passage par les fenêtres

- Le plongeon n'est plus qu'une attaque parmi d'autres : 35 % des attaques possibles, 6 s
  avant qu'un même zombie recommence, jamais deux fois de suite, 2 au plus à la fois et
  1,2 s entre deux. Sinon, coup sur place, annoncé, sans recul (réglages : `config.lunge`).
- Un zombie arrêté par une porte fermée (poursuite ou bruit entendu) cherche une vitre qui
  mène vers sa cible, y va, la brise (casse du jeu, avec son bruit) et la franchit d'un
  saut (réglages : `config.window`). Les barreaux et les vitres infranchissables sont
  exclus ; un zombie qui martèle une barricade continue ; boss et tanks restent dehors.

### Zombies : le plongeon et la morsure dans le dos
- Marcheurs et sprinteurs : l'élan sur place est remplacé par un plongeon en avant (couloir au
  sol, visée figée, 0,5 s), sans aucun pas en arrière ; un pas de côté l'esquive, et le zombie
  reste 0,4 s à terre. Ils le lancent aussi d'un peu plus loin (36 à 72 px). Tanks, boss et
  spéciaux frappent sur place comme avant, sans recul ; les rampants ne bondissent pas.
- Morsure : un marcheur ou un sprinteur resté 0,8 s dans le dos s'accroche (jambes à la taille,
  bras sur la poitrine, tête dans le cou) et bloque tout. Trois appuis sur la touche du coup au
  corps à corps (invite du jeu, X à la manette) le jettent. Ratée : 30 points de vie en tout,
  sans jamais tuer, et l'infection monte. Au plus 3 par mission, 45 s entre deux, aucune les
  20 premières secondes. Réglages : `config.bite`.
- Mode Debug : la touche Inser pose le zombie le plus proche dans le dos et le fait mordre.
- Drone : pas de décollage tant que les commandes sont coupées.
- Planche : `_reference/apercu_prise.gif`. **Non essayé en jeu.**

### Indications de touches : l'invite du jeu
- Tourelles, avant-poste et aide du mode Debug passent par l'élément d'invite du jeu (comme
  « Ouvrir »), vert en mode Zombie : touches et libellés en colonnes, raison grisée sans touche.
- Sans avant-poste, la pose d'une tourelle est proposée en bas de l'écran (au lieu de la lettre
  dans le bloc en haut à droite).
- L'aide du mode Debug se lit au bord gauche, au-dessus des munitions, une ligne par touche.
- **Non essayé en jeu.**

### Carte d'ensemble
- Sur toutes les cartes avec le mutator Mini-carte (campagnes comprises), et en Ravitaillement
  éloigné même sans lui. Sur ANTIDOTE : touche J (M reste au plan du guide), étage de Sean seul.
- Un clic hors des caches pose un repère, suivi par les mêmes flèches.
- Elle ne montre que murs, sols, Sean, ennemis en vie et l'objectif déjà affiché par le mod.
- La touche marquée M ouvre la carte entière vue du ciel, peinte à partir des grilles de la partie.
  Caches à 1 à 3 points selon leur valeur, carré creux une fois l'arme prise ; survol qui éclaire
  le quartier ; clic pour choisir (Sean ne tire pas), clic droit pour annuler. Invites de touches
  du jeu.
- Des flèches au sol suivent ensuite le chemin praticable jusqu'à la cache (à vol d'oiseau si
  aucun chemin n'est connu), avec la distance ; un anneau à l'arrivée.
- La ligne « Machine gun x1 » devient « Kit mitrailleuse x1 (base) » (de même pour les deux autres
  kits).
- **Non essayé en jeu.**

### Arbalète : nouvelle présentation
- Icône d'arme redessinée en profil tactique au trait (branches à cames, carreau, point rouge,
  poignée, crosse ajourée), aux couleurs exactes des icônes d'armes du jeu.
- Vignettes des 10 accessoires (trois états) redessinées sur ces nouveaux points d'ancrage.
  Sprites en main et au sol, icônes d'emplacement et formats de la planche inchangés.
- **Non essayé en jeu.**

### ANTIDOTE : accalmies, rechargement et munitions comptées aux égouts
- Horde réduite d'un tiers : 282 infectés au lieu de 423 ; paliers du compteur tous les 75.
- Accalmies : chaque vague finit avec son dernier infecté, les deux grandes se coupent aussi à
  la moitié. Plus personne debout, aucun mort ne se relève.
- Sean recharge alors tout seul (geste et sons du jeu, boîte, bande et anneau dessinés, visibles
  en vision nocturne) ; la horde attend la fin du geste, les commandes restent libres.
- Munitions limitées : bande de 800 et 6 400 cartouches (AK-47 : 150 et 4 500). Plus rien : une
  bande de secours de 300. Au soin, le surplus repart.
- Prise d'adrénaline : la caméra ne part plus à travers la carte (le recul de la secousse
  s'ajoutait aux plans de la scène). Fondu au noir avant la marche, nom du lieu en arrivant.
- Vision nocturne (mutator ou lunettes du jeu) : la scène de l'armurerie reste en vert jusqu'au
  bout, le rouge de l'adrénaline vient quand la main est rendue (2 s). La batterie ne rallume
  pas les lunettes par-dessus. Sur ANTIDOTE, les lunettes du jeu ne sont plus coupées au début
  des scènes, même sans le mutator.
- **Non essayé en jeu.**

### Zombie explosif : il se désamorce
- Un coup sans arme à feu (poing, crosse, katana, lame en main, coup de pied, porte, égorgement,
  étranglement, tranquillisant) le désamorce : mortel à tout moment, un seul coup qui touche
  suffit pendant la mèche. Clic, anneau pâle, score et butin gardés.
- Balle, carreau, couteau lancé, tourelle, feu et explosion le font sauter ; pendant la mèche,
  même sans le tuer.
- Mèche allongée de 0,9 à 1,6 s.
- **Non essayé en jeu.**

### Zombies : sang vert, démembrements visibles, élan lisible, repos calme
- Tout le sang d'un zombie est vert : flaques, gerbes d'impact des balles, débris, moignons,
  explosion. Sean et les humains saignent toujours rouge.
- Amputations : membres plus gros qui volent en tournoyant, giclées, moignons marqués, éclats de
  la tête, flaques et traînées ; un peu plus fréquentes (`config.maim`).
- Élan avant le coup : 0,5 s (boss 0,65), corps en arrière, bras ouverts puis levés, arc ambré au
  sol, grognement, puis bond avec traînée des griffes. La cadence ne change pas. Il vaut aussi
  pour les amputés et les zombies qui viennent d'apparaître ou d'être convertis.
- Repos : respiration lente et coups d'œil progressifs ; plus de spasmes ni de pas de côté.
- Partie recommencée : les ennemis retrouvent leurs membres.
- Le katana (qui frappe en dégâts de balle) coupe enfin comme une lame, et non plus comme une
  arme à feu ordinaire.
- **Non essayé en jeu.**
- Gore redessiné : membres et moignons dessinés au pixel (manche déchirée, doigts, botte, os, chair), trois formes de flaque et deux traînées de rampant tournées au hasard, gerbes d'impact orientées, éclats de tête, giclées en gouttes étirées.
- Amputations plus lisibles : le membre tombe près du corps sans tournoyer ni s'envoler, une seule giclée à la fois, moins d'éclats.

### ANTIDOTE : la horde visible sur la caméra de secours
- La scène du centre de sécurité montrait une cour vide : le jeu fige les PNJ au début d'une
  cinématique et ne dessine pas ceux que le joueur ne voit pas (la porte est close).
- Pendant la scène, les assiégeants sont remis en activité et montrés ; cinq frappent déjà la
  porte, les autres arrivent de la cour. Aussi en reprenant une partie.
- **Non essayé en jeu.**

### Démembrements et rampants (tous les modes zombie, boss exclus)
- Katana, fusil à pompe, Minigun et explosions peuvent emporter la tête, un bras ou les jambes ;
  une autre arme à feu ne coupe qu'au coup très lourd (ou la tête d'un coup mortel).
- Sans un bras, le zombie frappe à 65 % ; sans les deux, à 40 % ; sans jambes il rampe,
  lentement ; sans tête il est mort. Un classique sur quatorze naît rampant.
- Membres au sol (30 au plus) et sang. Cadavres amputés compris, gardés après sauvegarde.
- Un rampant ne trébuche pas, meurt au lieu d'être assommé et ne s'égorge pas ; un cadavre
  amputé ne se porte pas.
- Réglages : `config.maim`.
- **Non essayé en jeu.**

### ANTIDOTE : le compteur et la fin de la horde des égouts
- Compteur de morts vert, en haut au centre ; un palier bref tous les 75.
- La dernière vague est le sommet : accalmie plus longue avant elle, arrivée d'un bloc (toujours
  50 infectés debout au plus), double coup, secousses plus rapprochées, derniers rescapés ramenés
  plus vite.
- Au dernier mort, silence net (musique, grondement, cris, radio), le total seul à l'écran, puis
  la musique remonte et la mission continue.
- `verify_integration.py` : deux faux positifs corrigés (clés d'infection listées dans `KEYS`,
  `model.config.*` pris pour la configuration du mod).
- **Non essayé en jeu.**

### Animations des zombies : repos, portes, festin
- Au repos, ils ne sont plus figés : balancement, spasmes d'un bras, tête qui tourne.
- Devant une porte ou une barricade, ils martèlent à deux mains, au rythme des coups réels.
- Un zombie calme et immobile près d'un mort (décor ou tombé en jeu) le dévore ; il se redresse
  en sursaut dès qu'il repère le joueur. Rien ne le déplace.
- **Non essayé en jeu.**

### ANTIDOTE : la mitrailleuse des égouts
- Avec le mod « Minigun » (Workshop 3474052846) installé, Sean prend son minigun à l'armurerie ;
  sans lui, l'AK-47 comme avant. Rien n'est copié de ce mod.
- Le temps de la séquence, sur cet exemplaire seulement : grande bande, cadence montée
  d'emblée, dégâts doublés, secousses d'écran contenues, douilles doublées, grosses flammes,
  traçantes, balles qui traversent quatre infectés et les repoussent, arme impossible à lâcher.
  Au soin, elle redevient normale et repart (sauf si Sean l'avait déjà).
- **Non essayé en jeu.**

### Katana en troisième arme
- En mode zombie ou vagues, le katana du mod « Katana » (Workshop 3489887638) est donné par
  défaut, en plus des deux armes, sur la troisième touche d'arme ; les gadgets avancent d'une
  touche. Il ne se lâche pas, et revient après une mort, un chargement, un changement de niveau
  ou un choix d'équipement. Sans ce mod, le couteau de lancer comme avant.
- **Non essayé en jeu.**

### Mode zombie : nouvelle apparence du joueur
- Tenue de survivant par défaut : bandana, foulard, veste rapiécée, sac à dos avec couverture
  roulée (repère en vision nocturne), épaulière de fortune, bras bandé. Elle remplace la tenue
  casquée, trop proche de l'originale.
- Les images du katana (mod) sont habillées aussi.
- L'apparence du jeu revient dès le retour au menu principal.
- **Non essayé en jeu.**

### Arbalète
- Elle n'apparaît plus deux fois dans le choix d'armes (liste partagée par les deux campagnes).
- Accessoires dans l'écran de personnalisation et les préréglages du jeu : viseur, corde,
  branches, crosse, carreaux (deux choix chacun). Offerts sur les cartes du mod.
- Plantage corrigé sur une arbalète posée au sol (échelle absente), et sur la reprise d'une
  arbalète au sol une fois le mod retiré (la sauvegarde ne nomme plus son carreau).
- Plantage corrigé à l’ouverture de la modification de l’arbalète (description d’accessoire au
  mauvais format), et sur les cartes du mod un accessoire offert se pose bien d’un clic ; l’écran est
  désormais testé avec le vrai code du jeu.
- Vignettes des dix accessoires refaites comme celles du jeu : l'arbalète entière en teinte
  sombre et la pièce posée en clair (au repos, au survol, posée). La corde, les branches et les
  carreaux ont leur propre icône d'emplacement.
- Arbalète redessinée, compound noir usiné : branches fendues, poulies à rayons, lunette,
  crosse télescopique. Icône de menu, sprite en main plus grand avec reflets, vue de profil au
  sol comme les armes du jeu ; accessoires et vignettes recalés sur ce dessin.
- **Non essayé en jeu.**

### Mode zombie : variétés des ennemis de la carte
- Les ennemis convertis sont répartis à parts régulières entre les classes (tourniquet pondéré) :
  plus de longues séries de classiques, et toutes les variétés présentes dès une petite carte.
- Les personnages d'histoire non hostiles de la campagne d'Intravenous 1 (frère, dealer,
  marchand...) ne sont plus transformés.
- Un renfort est converti en 0,25 s au lieu d'une seconde.
- **Non essayé en jeu.**

### Tourelles (QUARANTAINE et « Ravitaillement éloigné »)
- T pose ou réoriente une tourelle vers la direction visée, Y change d'article, U achète, améliore,
  répare ou prend. Trois modèles à arc de tir limité : mitraillette, zone, repérage.
- Dessin vu de dessus, corps sarcelle à socle et tête distincts, différent à chaque niveau.
- Payées en ferraille (infectés abattus, vagues nettoyées). Les infectés les attaquent, mais
  préfèrent le joueur. Rien n'est sauvegardé.

### Ravitaillement éloigné : une base
- Un avant-poste au carrefour du départ : une barricade avec un passage sur chacune des quatre rues,
  établi, râtelier à grenades, munitions et soins en stock limité, un emplacement de tourelle par
  rue. Barricades réparables et améliorables. Elles arrêtent les infectés, pas le joueur ni les balles.
- QUARANTAINE : la place dallée laisse la place au croisement des deux rues (marquage, passages
  piétons) ; épaves, blindés, sacs et bâches ferment les angles.
- **Non essayé en jeu.**

### QUARANTAINE : trois fois plus grande
- La carte passe de 228 x 108 à 340 x 216 cases. Autour du quartier, un boulevard en boucle et quatre
  zones : autoroute figée et barrage militaire au nord, parc et camp d'évacuation au sud, port sec à
  l'ouest, parking et station-service à l'est. Douze passages depuis le quartier.
- Départ au centre de la carte ; le muret et les quatre portes de la place sont retirés, la place est
  libre pour la base.
- 20 caches au lieu de 12, classées par distance à pied ; 32 repères d'apparition au lieu de 10. Les
  infectés apparaissent à 1500 px au plus du joueur, les endormis à 1600 px au plus.
- Une partie de QUARANTAINE sauvegardée avant ce changement ne correspond plus à la carte.
- **Non essayé en jeu.**

### ANTIDOTE : les égouts refaits, plus d'infectés
- Les huit galeries en serpentin sont remplacées par dix lieux de formes et de tailles différentes :
  vestibule, grand collecteur à deux passerelles (avec deux réduits), conduite étroite en lacets,
  local technique, salle des pompes ronde, éboulement, station de dépollution, citerne à piliers,
  quartiers des égoutiers en quatre pièces, déversoir en escalier et grande salle finale.
- 144 infectés au lieu de 57, en embuscades ; 20 corps à fouiller au lieu de 10, munitions et soins
  augmentés. Traversée estimée à 7 min (420 s), contre 5 auparavant.
- Sortie des égouts : les marques peintes au sol (goutte d'eau, flèches orange) sont retirées, ainsi
  que leurs images. Le local se reconnaît à ses cuves et à ses lampes.
- **Non essayé en jeu.**

### Une arbalète, avec ou sans le mode zombie
- Nouvelle arme principale, proposée à l'achat (1800) dans les campagnes Intravenous et
  Intravenous 2, gratuite dans le menu d'équipement d'ANTIDOTE et de QUARANTAINE, et trouvable
  dans les caches lointaines (avec 5 carreaux de réserve). Elle est enregistrée au chargement du
  mod, Zombie coché ou non.
- Presque muette, un carreau à la fois, réarmement long, carreau lent et visible, ni douille ni
  flamme. Les carreaux se ramassent en passant dessus, sur le sol ou sur les corps ; contre un
  mur, un sur quatre se brise. Ils sont gardés dans la sauvegarde avec l'arme.
- Sprites, icônes et sons originaux (`tools/generate_crossbow.py`). Textes dans les douze langues.
- Comparaison avec les armes du jeu (valeurs lues dans son code ; dégâts max/min, un goon a 70 PV) :

| Arme | Prix | Chargeur / réserve | Dégâts | Cadence | Rechargement | Vitesse | Perforation | Rayon de bruit |
|---|---|---|---|---|---|---|---|---|
| **Arbalète** | 1800 | 1 / 10 | 95/70 | 100 | 2,8 s | 1378 | 3 | 112 |
| Taser | 0 | 1 / 4 | 0 | 300 | 1,6 s | 1378 | 0 | 250 |
| Fusil tranquillisant | 300 | 1 / 4 | 0 (endort) | 300 | 1,8 s | 1837 | 0 | 250 |
| MP5SD | 1500 | 30 / 90 | 31/25 | 800 | 1,9 à 1,5 s | 2147 | 3 | 1563 |
| USP | 2500 | 12 / 36 | 41/31 | 500 | 2,1 à 1,55 s | 2021 | 4 | 2875 |
| Desert Eagle | 0 | 7 / 21 | 86/50 | 400 | 2 à 1,6 s | 3541 | 7 | 3625 |
| R700 | 2000 | 5 / 25 | 65/58 | 90 | cartouche par cartouche | 5971 | 11 | 3375 |

  (Rechargements des armes à feu : du premier au dernier niveau de compétence.)

  Elle tue d'un carreau, comme une arme de précision, mais paie ce coup : un seul tir, 2,8 s pour
  réarmer, un carreau qu'on voit venir, peu de perforation contre les gilets.
- **Non essayé en jeu.** En main, le personnage prend les gestes du fusil tranquillisant, avec
  l'arc dessiné par-dessus : son placement reste à vérifier à l'écran.

### Mode zombie gardé au redémarrage
- Le « mode zombie » du menu principal se perdait en quittant le jeu : il s'écrivait avec un
  objet que le jeu ne donne pas aux mods. Il est désormais gardé dans les préférences de mods
  (`mod_settings.cfg`). **Non essayé en jeu.**

### ANTIDOTE : la horde vient à l'armurerie, le local technique, la sortie des égouts
- Scène du poste de sécurité : la caméra de secours suit la horde de la cour jusqu'à la porte
  blindée. Les infectés marchent vers elle, s'y pressent et la frappent (on l'entend) tant que Sean
  est dans l'armurerie ; ils ne peuvent ni l'ouvrir, ni le toucher. La porte ne s'ouvre plus dans la
  scène, et n'est plus franchissable par aucun infecté (le jeu la leur ouvrait).
- Égouts : la scène des hallucinations et l'injection se jouent dans un local technique fermé par une
  porte à chaque bout, sans infecté dedans ni à portée.
- Retour à la surface : « Local de pompage » à l'écran et une réplique de Sean, cuves et lampes.
- **Non essayé en jeu.**

### « Load map » : QUARANTAINE et ANTIDOTE réservées au mode Zombie
- Mode Zombie allumé : les deux cartes sont dans un groupe « Zombie » (même nom dans toutes les
  langues), tout en haut de la liste, au-dessus des campagnes terminées aussi, déplié.
- Mode éteint : ni le groupe ni les deux cartes n'apparaissent. La bascule prend effet à la
  prochaine ouverture de l'écran. Les sauvegardes de ces cartes se chargent toujours.
- Corrigé : le groupe restait sous les campagnes terminées avec le mod Workshop « Realism
  Difficulty » (3646493502), qui remplace l'écran après le chargement du nôtre. Il est maintenant
  placé une fois tous les mods chargés.
- **Non essayé en jeu.**

### ANTIDOTE : l'adrénaline dans les égouts
- La musique ne part plus avant que Steve ait dit qu'il a des hallucinations : l'injection attend
  la fin de l'échange radio. Si la radio ne l'a pas dit après 30 s (combat, joueur loin), la
  réplique est dite à ce moment-là, puis seulement vient l'injection.
- L'injection joue le geste complet de la touche X : le bras, puis le ralenti et son flash
  (auparavant coupés), sans dépenser de charge ni de jauge et sans succès. La seringue dessinée
  est retirée.
- Personne ne peut attaquer Sean pendant l'injection, du début du geste à la fin des 7 s : ni
  dégât ni fièvre, infectés figés, ceux qui le chassaient retournent à leur poste, crachats,
  mèches, cris et explosions annulés, ni réveil ni renfort. Tout reprend ensuite.
- La musique varie avec le lieu, en glissant : pleine dehors, plus basse et étouffée sous un
  toit, davantage dans une petite pièce, sourde dans les égouts.
- **Non essayé en jeu.**

### Le bouton « Mode zombie » du menu principal
- Le mode Zombie n'est plus un modificateur : un bouton du menu principal (avant Options)
  l'allume, le même bouton (« Retour au jeu normal ») l'éteint. Le choix est gardé d'un
  lancement à l'autre (`dead_signal_zombie_mode.dat`, dossier de sauvegarde du jeu).
- Allumé : campagne et cartes en mode zombie sans rien cocher, interface verte, autre fond de
  menu (peint chez le joueur à partir des images du menu du jeu) et autre musique (boucle calme
  du mod, au volume « musique » du joueur). Éteint : le jeu d'origine, ANTIDOTE et
  QUARANTAINE retirées de « Load map ».
- Les sauvegardes avec l'ancienne case Zombie se chargent toujours. Une partie jouée et
  sauvegardée en mode zombie reste une partie zombie, même mode éteint.
- **Non essayé en jeu.**

### ANTIDOTE : la flèche renvoyait vers Steve dès le début
- En sortant de la planque vers l'est, on passe à moins de 400 px de l'endroit où débouche la
  sortie des égouts : le guidage croyait le parcours fini jusque-là, pointait Steve et posait la
  croix rouge au sol à côté de lui. Cette détection par la position n'agit plus qu'au retour
  (antidote pris). **Non essayé en jeu.**

### Des zombies trébuchent (mode zombie, toutes les cartes)
- Un zombie qui court trébuche de temps en temps (surtout les sprinters, parfois les normaux,
  plus souvent près d'un mort), glisse, reste à terre puis se relève et reprend la poursuite.
  Un seul à la fois, avec un répit ensuite. À terre, la mêlée frappe trois fois plus fort (règle
  du jeu). Ce n'est pas une mort : ni score, ni vague, ni butin. Réglages : `config.trip`.
  **Non essayé en jeu.**

### QUARANTAINE élargie et « Ravitaillement éloigné »
- **Deux ailes** à l'ouest et à l'est (228 cases de large au lieu de 132) : la grand-rue
  continue, avec relais, entrepôt et dépôt de chaque côté, et deux ruelles en plus de la rue.
- **La place se ferme par quatre portes** à barricader.
- **Caches d'armes et de munitions** avec les Vagues : pistolets et fusil scié près du centre,
  pompe et pistolets-mitrailleurs plus loin, fusils d'assaut tout au bout. Des infectés gardent
  les lointaines. Réapprovisionnées entre deux vagues, sans doublon.
- **Mutator « Ravitaillement éloigné »** pour les autres cartes (active aussi Vagues) :
  emplacements calculés sur la carte chargée, selon le chemin à pied depuis le départ, jamais
  derrière une porte verrouillée. Sans lui, rien ne change hors de QUARANTAINE. Textes dans les
  douze langues. **Non essayé en jeu.**

### Cartes à l'abandon (mode zombie, toutes les cartes)
- Dehors : herbes, broussailles, lierre, mousse, racines et feuilles mortes, surtout au pied des
  murs et par foyers. Dedans : moisissures, taches d'humidité, peinture écaillée. Partout :
  fissures et salissures ; les murs portent lierre, mousse, moisi ou plâtre à nu.
- Décalques originaux (`tools/generate_decay.py`) posés sur les sols et les murs, sous les objets
  et les personnages, éclairés par le jeu comme le reste. Aucune image du jeu modifiée. Meubles,
  objets et toits inchangés.
- Placement stable d'un chargement à l'autre, cuit une fois par carte, retiré hors mode zombie.
  **Non essayé en jeu.**

### Interface verte en mode Zombie
- Les bleus et les rouges de l'interface (menus, HUD du jeu et du mod, invites, textes, images)
  passent au vert, sur toutes les cartes. Un danger reste distinct : le rouge devient un vert
  citron plus clair, le bleu un vert émeraude. Le curseur de la souris (menus compris) et la
  ligne de visée suivent. Rien n'est modifié dans les couleurs du jeu :
  en quittant le mode, l'interface d'origine revient telle quelle.

### Mode zombie : écrans éteints, voitures et billets usés (toutes les cartes)
- **Écrans noirs** : moniteurs, portables et appareils médicaux ; les caméras de surveillance ne
  tournent plus, ne détectent plus et n'ont plus de cône lumineux ; « Voir les caméras » est
  retiré du poste de garde ; le son de télé est coupé. Les ordinateurs d'objectif restent
  utilisables.
- **Voitures** rouillées et sales, vitres ternies ; **billets** jaunis, tachés et pliés (liasses,
  palettes, icône de ramassage).
- Retouches faites en mémoire à partir des planches du joueur (`scripts/zombie_props.lua`) :
  aucune image livrée, tout est rendu hors mode zombie, sauvegardes inchangées.
- **Non essayé en jeu.**

### Portes et batterie des lunettes
- **Une porte casse nettement plus vite à plusieurs** : chaque coup porte +25 % par autre zombie
  à la porte, y compris ceux qui poussent derrière sans pouvoir frapper, jusqu'au double. Planches
  comprises. Porte seule, deux zombies au contact et trois derrière : 4,8 s avant, 2 s après
  (15,5 s et 7,4 s avec trois planches). Un zombie seul : inchangé.
- **Batterie de vision nocturne** : autonomie de 45 s à 180 s, recharge complète de 60 s à 33 s.
- **Non essayé en jeu.**

### Infection : longue à attraper, impossible à guérir
- **Plus aucun remède.** Une fois infecté, ni bandage, ni trousse, ni antidote ne guérit ni ne
  fait reculer le mal ; bandages et trousses soignent toujours les blessures. Les flacons verts
  (au sol, sur les zombies, de secours) sont retirés.
- **Beaucoup plus difficile à attraper** : au lieu d'une seule griffure, environ 12 (7 coups de
  tank, 20 crachats), un seul coup compté toutes les 2,5 s au lieu de 1,2. Une jauge de
  contamination monte avant l'infection et retombe au calme.
- **Évolution plus lente** une fois infecté : 1,5 % par minute au lieu de 3, et un nouveau coup
  n'ajoute qu'un quart de sa valeur. L'infection seule ne tue toujours pas.
- Alertes, fiche, jauge et description du mutator réécrites dans les douze langues.
- Sur ANTIDOTE, la fin guérit Steve, pas Sean. **Non essayé en jeu.**

## Barricades

- L'aide « Barricader » se range sous « Ouvrir », à la hauteur des pastilles du jeu quelle que soit
  la résolution ou la manette.
- Les planches clouées sont de vraies planches en bois dessinées au pixel
  (`tools/generate_planks.py`), dans la largeur de la porte et à peine de travers.
- Textes des barricades dans les douze langues du jeu.

## Difficulté du jeu : réglages et modificateurs suivis par le mod
- **Difficulté personnalisée** : « Dégâts reçus » règle aussi les coups des zombies (le jeu ne
  l'applique qu'aux balles, crachats et explosions) ; « Portée de vue des ennemis » et les deux
  curseurs de bruit règlent les distances de vue et d'ouïe propres au mod. Sans personnalisation,
  rien ne change.
- **« Ennemis toujours en alerte »** : les infectés d'ANTIDOTE partent sans délai, marcher
  lentement ne les trompe plus, et les endormis des autres cartes voient aussi derrière eux. Ils
  restent à leur poste et le plafond de poursuivants tient.
- **God mode du jeu** : la fièvre ne retire plus de santé. **Non essayé en jeu.**

**La nouvelle carte ANTIDOTE n'a pas été essayée dans le jeu.** Elle fait 500 × 500 cases, la
taille maximale de l'éditeur, plus grande que toute carte officielle. **Les anciennes
sauvegardes d'ANTIDOTE ne sont plus valables : il faut recommencer.**

### ANTIDOTE : une fin heureuse
- **Après le soin, avant l'écran de victoire du jeu**, un court récit (30 à 45 s de lecture) sur
  deux tableaux composés chez le joueur à partir de ceux du jeu : Steve debout dans la planque, un
  pansement propre au bras, revient sur son « tant pis pour moi » du centre de sécurité ; puis
  l'aube sur la ville, les hélicoptères des secours et de quoi refaire l'antidote. Douze langues.
- Mêmes commandes que l'introduction, Échap (X à la manette) pour passer. La partie est arrêtée,
  la musique de l'adrénaline et le filtre rouge sont coupés, et la mission se termine ensuite comme
  avant. Si l'écran ne peut pas s'ouvrir, la victoire vient sans lui. **Non essayé en jeu.**

### Guidage d'ANTIDOTE : la direction, pas le chemin
- **La flèche ne suit plus le chemin case par case.** Elle vise en ligne droite le prochain point
  du parcours (carambolage, centre-ville, barrage, pont, camp, portail, carte et entrée du bunker,
  cartes et escaliers de chaque étage, antidote, puis le retour jusqu'à Steve), avec son nom et sa
  distance en haut à droite. Là où la droite égarerait, des repères intermédiaires, à moins de
  900 px de chemin l'un de l'autre, restent au nom du point suivant.
- **Vue d'ensemble, touche M** (N ou J si M est attribuée dans le jeu) : contours de la ville ou de
  l'étage courant, position et regard du joueur, prochain point. Aucun chemin tracé.
- Masqué pendant les cinématiques et en mode Fuite. **Non essayé en jeu.**

### Performances
- **Éclairage (Vision nocturne)** : toutes les 2 s, le mod reparcourait d'un coup les
  ~10 000 objets de la carte et retirait de nouveau les 387 lampes déjà éteintes (774 retraits de
  lumière envoyés au moteur). Une lumière n'est plus retirée qu'une fois par allumage et la carte
  est balayée par tranches de 500 objets : hors du jeu, la pire image passe de 8 ms à 1 ms.
- **Défaut corrigé au passage** : le moteur soustrait une lumière retirée sans vérifier qu'elle
  est posée. Retirée deux fois, la case débordait et devenait pleinement éclairée ou invalide
  (vérifié avec le code de calcul du jeu). C'est une cause possible des zones blanches et des
  positions invalides de zombies ; **à vérifier en jeu**.

### Infectés d'ANTIDOTE : à leur poste
- **Ils n'arrivent plus tous ensemble.** Un infecté reste où il est tant qu'il ne voit pas Sean
  (cône de 120°, sans mur), que Sean ne passe pas tout près, qu'il n'est pas blessé, ou qu'un bruit
  fort et proche ne l'atteint pas. Marcher lentement permet toujours de l'approcher par derrière.
- **En difficulté « Normal » du jeu** : 4 poursuivants à la fois au plus (3 en Easy, 6 en Hard, 7 en
  True) ; un tir s'entend à 320 px au lieu de 700, 160 px derrière un mur, et n'attire que 3 curieux ;
  celui qui part entraîne au plus 1 voisin de sa pièce ; le cri d'un hurleur porte à 360 px au lieu
  de 700 ; un poursuivant qui a perdu Sean reprend son poste après 8 s au lieu de 12.
- **Hordes du retour allégées** : 65 % sortent en « Normal » (50 % en Easy, 80 % en Hard, toutes en
  True).
- Vagues et les autres cartes ne changent pas. **Non essayé en jeu.**

### ANTIDOTE : moins de détours, des infectés dans les pièces
Prend effet à la prochaine génération de la carte. **Non essayé en jeu.**

- **Environ deux fois moins de détours.** Sur une partie de chaque route, les véhicules et les
  barrages sont rangés sur les côtés ; le reste garde son slalom. Route A : 126 changements de
  direction avant, 83 après, longueur en trop par rapport à la ligne droite 12 % avant, 6 % après.
  Passage B : 166 puis 134, 24 % puis 19 %. L'écart de longueur entre A et B reste sous 20 %.
- **Moins de paquets dans la rue.** Entre les lieux de regroupement, 132 infectés attendent sous un
  toit et 109 dehors (75 et 166 auparavant), sans en ajouter. Jamais plus de 4 à moins de 6 cases
  les uns des autres dehors.

### Nouveautés
- **Mutator Debug sur ANTIDOTE : saut de séquence.** Page suivante / Page précédente vont d'une
  étape à l'autre (départ, jalons de la ville, base, étages, antidote, armurerie, égouts, station,
  sortie, retour chez Steve), avec les cartes d'accès, les scènes passées et leurs déclencheurs
  remis en accord ; la suite redevient jouable. Aide discrète en bas à gauche. Un saut ne
  déclenche aucune sauvegarde, et la sauvegarde automatique de l'antidote est alors coupée.
  Les objectifs affichés par le jeu ne sont pas avancés. En mode Debug, le compte à rebours de
  Steve s'affiche désormais, arrêté. **Non essayé en jeu.**
- **Choix de l'équipement au début d'ANTIDOTE et de QUARANTAINE**, avec le menu du jeu, après
  l'introduction, et de nouveau quand on recommence le niveau (pas en reprenant une
  sauvegarde). Au choix : P320, SF19 ou P89 ; Remington 870 ou fusil scié ; trousse de soin,
  antidouleurs, leurre sonore, cocktail Molotov, couteau ; et le gilet. Les réserves restent
  celles de début de partie, la lame est conservée. Sans arme à feu choisie, le P320 est rendu.
  Les armes militaires restent à trouver. **Non essayé en jeu.**
- **Vision nocturne plus lisible.** Le disque visible autour de Sean est élargi de 80 %, le cône
  un peu aussi (46°). Les bords d'ombre sont doux, avec une pénombre qui s'élargit au loin, et ne
  grouillent plus quand on tourne ou qu'on passe un coin. Regard immobile ou rotation sur place :
  quatre fois moins de rayons lancés. Rendu non vérifié en jeu.
- **Retour d'ANTIDOTE par les égouts.** L'armurerie est aussi un centre de sécurité : Sean voit
  les vagues sur les écrans, s'enferme (porte animée) et prévient Steve, qui tente de l'en
  dissuader. La porte nord reste verrouillée ; un escalier mène aux égouts. Quand Steve dit avoir
  des hallucinations, Sean s'injecte l'adrénaline expérimentale (geste et son du ralenti du jeu,
  sans charge dépensée) : musique, puis vision dans le noir en 7 secondes. Les deux scènes des
  hordes sur la route et le dernier appel radio sont retirés.
- **La rage de l'adrénaline**, à la place de la vision dans le noir. En 7 secondes : secousses
  qui montent puis retombent, tout le noir disparaît (ombres, pièces sombres, masque de vision,
  brume ; les infectés hors champ se voient) et un filtre rouge teinte l'image sans rien cacher,
  HUD intact. Les lunettes sont retirées en cours de montée. La musique entre en fondu sur ces
  7 secondes et sort en 5 secondes au soin, qui rend la vue et les lunettes ; à la mort, la vue
  revient aussitôt et la musique s'éteint en 2 secondes. **Rendu non vérifié en jeu.**
- **Égouts refaits, environ cinq minutes de traversée** (estimation : 163 s de course, 106 s de
  combat, 30 s de ramassage) : un seul chemin en serpentin de huit galeries toutes différentes,
  un courant d'eau à suivre, une galerie inondée, une station de dépollution abandonnée, 57
  infectés variés, soins et munitions en route. La sortie débouche dans un local de pompage, à
  côté de la planque de Steve. L'audit de carte échoue si l'estimation sort de 4 à 6 minutes.
  Ni l'eau ni le rythme ne sont vérifiés en jeu.
- **Musique des égouts qui ne partait pas** : à volume de musique nul, tout le canal musique est
  muet, et la scène qui la déclenche pouvait être sautée. Elle est jouée en boucle sur le volume
  « divers » (elle suit le réglage de la musique quand il n'est pas nul) et part aussi quand on a
  avancé loin dans les égouts ou qu'on y est depuis 4 minutes.
- **Musique** « Hate Bloom (Super Slowed) » — Harpazz, composition Thomas Dupuis, ℗ 2026 Black
  Verse Studio. Plus de crédit en grand à l'écran : il est dans la description du Workshop.
  Œuvre tierce sans autorisation enregistrée : elle bloque `package.sh --workshop`.
- **Mutator « Debug (god mode) »**, décoché par défaut, pour les essais : aucune blessure ni mort,
  l'infection et le compte à rebours de Steve attendent, et Sean traverse les murs, portes et
  obstacles sans sortir de la carte. Tout est rendu quand le mutator est retiré.
- **Le compte à rebours d'ANTIDOTE ne court plus que sur le retour** : rien à l'aller, puis
  20 minutes à la prise de l'antidote, annoncées à l'écran et dans la scène. Plus de « +10:00 ».
  Les textes d'introduction et de mission ne donnent plus de délai pour l'aller.
- **Une seule sauvegarde automatique sur ANTIDOTE** : à la prise de l'antidote, au calme. Plus
  aucune au début du niveau ni à chaque étape. La sauvegarde manuelle ne change pas.
- **ANTIDOTE entièrement refaite** : une route fléchée en huit tronçons, des embouteillages à
  la base militaire. Entre deux places, deux passages qui se regroupent.
- **Un bunker à quatre étages** (0, -1 quartiers, -2 technique, -3 laboratoire), reliés par des
  escaliers. Cinq cartes d'accès : bunker, quartiers, technique, laboratoire, monte-charge.
- **Un nouveau retour** : le monte-charge mène à l'armurerie, puis on rentre par la même route,
  où deux hordes attendent. Le tunnel est supprimé.
- **La difficulté choisie dans le jeu** règle les coups au corps à corps, la solidité des
  zombies et le butin (`config.difficulty`).
- **Une introduction plus pressée** : plus de tableau où Sean établit son parcours, alors que
  le temps est compté. Il le dit en sortant. Il reste quatre tableaux.
- **Ambiances sonores du bunker** : ventilation, générateurs, frigo, et des gouttes au -3. Le
  vent s'entend sur toute la carte.

### Blessure et infection
- **On voit quand on est blessé** : le voile rouge et le fondu au noir du jeu sont remplacés par
  un liseré rouge bref sur les bords (`config.hurtView`). La désaturation à faible santé reste.
- **L'infection est expliquée** : une fiche à gauche dit ce qui arrive, et un rappel reste à côté
  de la jauge.
- Voile de fièvre plus léger et cantonné aux bords.

### Équilibrage
- **Les zombies font 1,7 fois plus de dégâts** : coups, crachats et explosions.
- **La batterie de vision nocturne se recharge en 60 s**, au lieu de 120.

### Corrections
- **Carrés rouges sur ANTIDOTE** : la planche du décor militaire (barbelés, chars, camions, sacs
  de sable, caisses) n'était jamais lue en jeu. Elle est lue au démarrage du mod, quand le
  dossier courant est celui du mod, mais était cherchée par `mods/...`. Une partie ou une
  sauvegarde commencée avec les carrés rouges les garde : il faut recommencer. Si une image
  manque encore, le compte rendu de partie le note.
- **Plantage en recommençant après une mort** (`67707:572: attempt to index field 'state'`) :
  un zombie pouvait se retrouver sans état au moment où le jeu le recharge.

## 0.10.0 (2026-12-25) — l'histoire sans coupure, et un nouveau nom

Le mod s'appelle maintenant **Zombie Mode - Intrabrainous**. Le dossier `dead_signal` garde
son nom : les sauvegardes et les installations continuent de fonctionner. Rien n'a été publié.

### Nouveautés
- **ANTIDOTE ne s'arrête plus à chaque étape.** Sean commente ce qu'il voit pendant que vous
  jouez, quand aucun zombie ne vous attaque. Une seule scène arrête encore la partie : la fin.
- **L'introduction a son propre écran** : cinq tableaux peints au chargement à partir de ceux
  du jeu installé, avant de prendre la main. Échap la passe. Elle ne revient ni après une mort,
  ni sur une sauvegarde.
- **15 minutes pour trouver l'antidote, puis 10 de plus pour le retour**, affichées en haut de
  l'écran. Le temps s'arrête en pause et pendant les scènes, et il est gardé dans les
  sauvegardes. Coupé avec le mode Fuite.
- **Modes cochés d'avance** au choix de la carte : Zombie et Vagues pour QUARANTAINE, Zombie et
  Vision nocturne pour ANTIDOTE. Ils se décochent (sauf Zombie sur ANTIDOTE).
- **Les cris de combat parlent des zombies** : le joueur, les civils, les alliés et les radios.
- **Douze langues** pour ces cris, l'histoire d'ANTIDOTE et le compte à rebours. Les menus et
  les autres messages du mod restent en français et en anglais.
- **Nouvelle image de présentation** : Sean et Steve, peints par le jeu, devant la horde. C'est
  la seule image du paquet faite à partir du jeu (voir `LICENSES.md`).

### Corrections
- **Une porte ouverte pouvait barrer un couloir**, dont l'entrée du bunker d'ANTIDOTE : 13
  portes changées de côté, et 3 sur QUARANTAINE. Les sauvegardes déjà faites sont réparées au
  chargement.
- **Une croix rouge restait figée à l'écran** après la prise de la première carte d'accès.
- **Au départ d'ANTIDOTE, une porte séparait Steve et Sean.** Ils sont dans la même pièce, et
  la sortie est devant vous.

## 0.9.1 (2026-12-25) — la vision nocturne tient pendant les cinématiques

### Correction
- **La vision nocturne disparaissait pendant une cinématique, puis revenait.** Le jeu coupe les
  lunettes quand une scène commence. Avec le mutator Vision nocturne, elles restent maintenant
  comme elles étaient, sans coupure ni bruit. Éteintes avant la scène, elles le restent. La
  batterie ne bouge toujours pas pendant une scène.

## 0.9.0 (2026-12-25) — plus rien d'emprunté, nouvelle QUARANTAINE

Le mod ne livre plus aucune image ni carte tirée d'une autre œuvre. Ce qui a été vu à l'écran
est dans `TEST_REPORT.md`. Rien n'a été publié.

### Nouveautés
- **QUARANTAINE refaite de zéro** : une place et deux rues, quatre bâtiments reconnaissables à
  leur lumière (pharmacie, garage, supermarché, bar), une ruelle qui fait le tour. Chaque pièce
  a deux issues au moins. Les parties sauvegardées sur l'ancienne carte sont à recommencer.
- **Nouvelle image de présentation** (`preview.png`), entièrement dessinée pour le mod.

### Corrections
- **Une barricade de trois planches cédait en deux secondes.** Un zombie qui touchait la porte
  l'ouvrait au lieu de la frapper. Il casse maintenant les planches une à une.
- **« No suitable closed door » devant une porte normale.** Le mod prenait pour verrouillées
  toutes les portes d'ANTIDOTE, et environ une sur cinq dans les cartes du jeu. On peut
  maintenant les barricader, et les zombies doivent les enfoncer.
- **La tenue du joueur disparaissait après un changement de résolution** en cours de partie.

### Sous le capot
- Les zombies et la tenue du joueur sont **peints au chargement**, en mémoire, à partir des
  images du jeu installé : 1,5 s au premier chargement. L'aspect ne change pas, sauf le détail
  des taches de sang ; le paquet ne contient plus que du code et des planches vides.
- `package.sh --workshop` contrôle l'origine de **chaque** ressource livrée
  (`ASSET_PROVENANCE.txt`, `tools/provenance.py`), et plus seulement celle de la carte.

## 0.8.0 (2026-12-24) — morts qui se relèvent, radio, banc d'essai

Version essayée dans le jeu pendant son développement. Ce qui a été vu à l'écran, et ce qui
ne l'a pas été, est dans `TEST_REPORT.md`.

### Nouveautés
- **Mutator Rising Dead**, décoché par défaut : environ un zombie tué sur quatre se relève,
  une seule fois, après 8 à 20 secondes. Le corps tressaille et râle avant. Un tir visé (clic
  droit), un coup ou « Achever » le tue pour de bon. Sur ANTIDOTE, trois ou quatre corps posés
  sur la carte se relèvent aussi (`rising.lua`).
- **Steve à la radio** sur ANTIDOTE : quatre appels de plus en plus faibles, puis le silence.
  Ils n'arrêtent pas la partie et attendent qu'aucun zombie ne vous poursuive (`radio.lua`).
- **ANTIDOTE s'entend** : grillons, eau, groupe électrogène, gouttes, frigo, vent. La
  discrétion ne change pas.
- **Compte rendu de partie** lisible hors du jeu : durée, mort, zombies, images par seconde,
  fautes du mod et plantages, avec `python3 tools/rapport.py` (`run_report.lua`).
- **Banc d'essai** : avec l'option de lancement `--debug`, F3 met en place une situation au
  choix, F2 et F4 notent le résultat (`test_bench.lua`). Absent d'une partie normale.

### Corrections
- **Plantage quand une porte enfoncée par un zombie en heurtait un autre.** Le jeu cherchait
  un attaquant qui n'existait pas. Le battant ne blesse plus que le joueur.
- **« Porter » et « Achever » étaient proposés sur un zombie debout**, en pleine attaque.
- **Une balle passait au-dessus d'un corps visé à moins de 370 px.** Corrigé pour les corps
  qui peuvent se relever ; le reste du jeu est inchangé.
- Une sauvegarde rechargée rend les munitions, la charge des lunettes et l'infection qu'elle
  contenait. Avant, la réserve et la batterie revenaient à leur valeur de départ.
- Fenêtre de fin des vagues : les zombies tués sont nommés par type, au lieu de
  « 1 / 1 / 0 / 0 / 0 / 0 ».
- Bonus : la consigne ne promet plus la touche 2, que Proton perd sur un clavier AZERTY.

## 0.7.1 (2026-12-24) — sauvegardes, ravitaillement, explosions

Version de corrections, sans changement d'équilibrage voulu. Chaque défaut a été reproduit
par un test, puis corrigé. Aucun de ces changements n'a encore été vu en jeu.

### Sauvegardes
- **Reprendre une partie après avoir relancé le jeu pouvait planter** : les zombies des
  vagues, leur sang vert et la musique du mod y étaient notés sous des noms que le jeu ne
  connaît pas. Une sauvegarde n'en contient plus aucun et se recharge même sans le mod.
- Les anciennes sauvegardes faites avec un mutator devraient se recharger, mod installé.
  Celles d'ANTIDOTE sans mutator restent illisibles une fois le jeu relancé.
- Avec Waves seul, les zombies d'une sauvegarde sont repris par le mod au lieu d'aller
  chercher une arme.

### Vagues et munitions
- **Le ravitaillement tombait souvent dans un mur, et ne se voyait pas.** Il tombe
  maintenant à un endroit accessible à pied, sous forme de vraies boîtes du jeu.
- Une réserve de fusil pleine n'empêche plus de ramasser les cartouches de pistolet.
- Plus de second Remington à la vague 2 quand le joueur en a déjà un.
- Pas de choix de bonus pendant la fin d'un niveau réussi : la fenêtre pouvait bloquer le
  clavier et la manette sous le tableau des scores.
- Zombie et Waves sur une carte sans point d'apparition : Zombie continue seul.

### Zombies et mutators
- **Infection s'arrêtait dès 25 %** : le premier gémissement demandait un son absent du jeu.
- **Les explosions n'atteignaient que la moitié de leur rayon.** Elles couvrent maintenant
  tout le cercle annoncé, celles des tanks aussi.
- Explosions : la difficulté du jeu comptait deux fois dans les dégâts au joueur.
- Une porte enfoncée par les zombies ôtait 80 points de santé au joueur au lieu de 20.
- Un zombie ne reste plus figé près d'une lampe éteinte dont la lumière est invalide.

### Fonctionnement
- ANTIDOTE sans mutator : le mod s'arrête quand on quitte la carte.
- L'arrêt du mod ne retire plus une fonction posée par un autre mod.
- Six fois moins de mémoire demandée par image avec 90 zombies (84 Ko, puis 14 Ko en
  simulation, sans le moteur du jeu).

## 0.7.0 (2026-12-24) — dans le noir, cracheurs et encerclement

### Nouveautés
- **Mode Fuite**, quatrième mutator : une sortie s'ouvre loin de vous, atteignez-la avant
  l'arrivée d'une horde sans fin. Compte à rebours, alertes, distance, et flèche du jeu en
  vert. La sortie change à chaque partie et ne s'ouvre jamais derrière une porte dont le
  joueur n'a pas la carte. Fonctionne aussi sur ANTIDOTE. La horde remplace ses morts et la sortie reste ouverte. L'écran de
  réussite ne valide aucun niveau et n'écrit aucune sauvegarde (`escape.lua`).
- **Fuite en étapes** : rétablir le courant ou trouver la clé avant que la sortie s'ouvre, une
  ou deux étapes tirées au sort, montrées par la même flèche (`escape_steps.lua`).
- **Mutator Infection**, décoché par défaut : griffures et acide contaminent, quatre paliers,
  soins et doses d'antidote (`infection.lua`).
- **Vagues spéciales** toutes les 5 vagues : ruée de sprinters, brouillard, vague silencieuse,
  lunettes brouillées, meute de tanks (`special_waves.lua`).
- **Bonus entre les vagues** : un choix parmi trois, jusqu'à la fin de la partie
  (`wave_bonus.lua`).
- **Portes et barricades** : une porte fermée retient les zombies selon leur classe et leur
  nombre, et le joueur peut la renforcer avec des planches (`barricade.lua`).
- **Délai idéal** du mode Fuite (30 à 240 s) : calculé selon tous les trajets, le temps des
  étapes, la vitesse du joueur, les murs, les zombies en chemin, la batterie, la difficulté et le rythme du joueur
  (`escape_time.lua`). L'outil `tools/escape_time.lua` fait le même calcul hors du jeu.
- **Zombie explosif**, cinquième classe : à 70 px il s'arrête, siffle et gonfle, puis
  explose 0,9 s après. Abattu, il explose aussitôt et blesse les zombies voisins. Les murs
  protègent, et une explosion ne tue jamais un joueur en pleine santé (`exploder.lua`).
- **Hurleur**, sixième classe : fragile, il ne frappe jamais. S'il vous voit, il inspire une
  seconde puis hurle, et les zombies alentour viennent voir. Le tuer à temps annule le cri.
  Dès la vague 3 (`screamer.lua`).
- **Vision nocturne à batterie** : 45 s d'usage, 120 s de recharge lunettes éteintes, jauge
  et alertes. Lunettes éteintes, le cône est environ huit fois plus sombre en moyenne, et de
  plus en plus avec la distance, cinématiques comprises (`nvg_battery.lua`).
- **Carte ANTIDOTE** (220 × 190 cases) : Steve est mordu, Sean quitte leur cabane cachée en
  forêt et traverse la ville et le canal jusqu'à un bunker à trois niveaux pour trouver
  l'antidote, puis revient par un tunnel. 78 infectés placés, aucune vague, quatre cartes
  d'accès, objectifs et dialogues en français et en anglais. Un seul chemin, bordé de
  façades puis de haies ; la flèche du jeu le suit à pied, d'un but au suivant
  (`guide.lua`). 51 corps, chacun avec du matériel à côté. Aucun mutator à cocher.
- **Tenue de survie du joueur** avec Zombie : manteau, casque, masque, gants et
  protège-bras, dans toutes les animations. L'apparence d'origine revient sans Zombie.
- **Noir complet** hors d'un cône devant le joueur, coupé par les murs
  (`darkness.lua`), avec la **vision nocturne** allumée au chargement.
- **Nuages toxiques** visibles pendant la partie, dans le cône.
- **Cracheur**, quatrième classe : il se gonfle puis crache un projectile d'acide
  esquivable (`spitter.lua`). Dès la vague 1.
- **Six apparences distinctes** : silhouettes, tailles et luminosités différentes,
  bras tendus en avant.
- **Vagues en trois tiers** : arrivants, zombies en attente qui se ruent quand le
  joueur est repéré, zombies immobiles jusqu'à le voir.
- **Repérage graduel des ennemis du niveau**, avec les sens du jeu : un bruit les attire
  à l'endroit du bruit, la lumière et la distance comptent, et seul celui qui voit le
  joueur le charge. Il abandonne s'il le perd de vue.
- **Des grognements propres à chaque classe**, à portée du joueur et jamais tous en même
  temps : 19 enregistrements libres (CC0 ou domaine public) de vraies voix de zombies et de
  monstres, 5 par classe (4 pour le cracheur), ramenés à un volume proche. Le hurleur
  reprend, transformés, des enregistrements déjà utilisés ; aucune autre voix n'est partagée
  entre deux classes. Auteurs et sources : `LICENSES.md`.
- **Grognements placés dans l'espace** : deux fois moins forts, ils montent quand le zombie
  approche et s'éteignent avec la distance. On entend d'où ils viennent ; un mur ou une porte
  fermée les étouffe. Quatre à la fois au plus, les plus proches.
- **Encerclement** à partir de trois zombies proches.
- **HUD contextuel** : vague, zombies, endormis et tanks, seulement quand c'est utile.
- Cinq mutators : **Zombie**, **Waves**, **Escape**, **Infection** et **Night vision** (le
  noir et les lunettes, auparavant liés à Zombie).
- Des tanks explosent en mourant ; les zombies au contact ralentissent le joueur.

### Équilibrage
- Budget des vagues `min(15 + 4,5 × vague, 180)` (19 zombies en vague 1), 30 actifs au
  plus. Ils arrivent par groupes de 2 à 4, espacés de 9 à 5 s.
- Sprinters à ×1,33 au lieu de ×1,65.
- **Classes mélangées dès la vague 1** : 14 classiques, 3 sprinters et 2 cracheurs. Les
  tanks restent à partir de la vague 4.
- Munitions relevées : 51 en réserve au départ, fusil dès la vague 2, ravitaillement
  24 + 6.

### Corrections
- **QUARANTAINE ne se chargeait pas en difficulté personnalisée** (`40795:676: attempt
  to get length of local 'npcData'`) : la carte n'avait pas de liste d'ennemis, que le
  jeu parcourt sans la vérifier. Elle est maintenant présente et vide.
- **Plus de coups de pied** : les zombies enfoncent les portes avec les bras.
- **Couteau de lancer en double** à chaque reprise de sauvegarde.
- **Plantage après une mort** (`652:30: attempt to index a nil value`) : le jeu recharge
  la map pendant sa boucle de dessin, et le mod y retirait ses couches d'affichage.
  Elles restent maintenant enregistrées, inactives.
- **Vague qui ne finissait jamais** : un zombie assommé au corps à corps restait compté
  comme vivant, un zombie touché pouvait rester figé. Une sécurité relance aussi la
  suite après 45 s sans mort.
- **Zombies surpris ou à l'arrêt** : un zombie de vague court toujours vers le joueur.
- **Éblouissement en vision nocturne** : le sol sous un lampadaire devenait blanc. Les
  fortes lumières sont comprimées, les zones sombres ne changent pas.
- **Map visible dans les conduits et les cinématiques** avec Vision nocturne : le noir
  reste posé, le conduit et les répliques s'affichent par-dessus.
- **Plantage « stack overflow » sur un bruit fort** (tir, mêlée, porte enfoncée) près d'un
  ennemi infecté en alerte : le jeu lui renvoyait le bruit sans fin.
- **Grognements presque inaudibles** : chaque voix n'avait qu'une source sonore, qu'un
  zombie lointain prenait à un zombie proche. Il y en a trois, réservées aux zombies à
  portée.
- **Aucun son du mod en jeu** : le jeu relit chaque script à chaque appel, donc le mod
  chargeait ses 59 sons dans une copie et les cherchait dans une autre, vide. Grognements,
  morts, débuts de vague et musique de tank étaient tous refusés. `main.lua` partage
  maintenant les scripts entre eux.
- **Vision nocturne absente** avec le mod « Green Eyed Devil » sans ses lunettes : elle
  est allumée, et remise si ce mod la retire. La coupure par le joueur est respectée.
- Les nuages ne couvrent plus l'écran de titre au début du niveau.
- Les zombies n'allument plus la lampe torche des ennemis qu'ils remplacent.
- **Ennemis d'apparence humaine sur les autres maps**, pour trois raisons :
  - recommencer après une mort rendait aux survivants leur apparence et leur arme.
    Ils sont reconvertis, dans la même classe et sans cumuler leur santé ;
  - un zombie renversé ou assommé ramassait une arme en se relevant. Il n'en prend plus ;
  - chute, étranglement, position assise, réveil et corps porté n'avaient pas d'images
    zombies : 167 ont été ajoutées par classe.
  Une vérification par seconde redonne aussi son allure à un zombie qui l'aurait perdue.
- **Ennemi qui tombe redevenu un « mob normal »** : ces 167 images venaient d'un autre
  personnage du jeu, chauve et torse nu sous un gilet, seulement repeint. Elles ont
  maintenant la tête et le haut du zombie debout, et les traits de sa classe : plaques
  d'os du tank, poches du cracheur, haillons du sprinter.

- **Zombies classiques sans allure de zombie sur QUARANTAINE** : la vague 1 n'avait que
  des classiques, presque noirs et avec la pose du joueur à l'arrêt. Ils ont maintenant le
  crâne dégarni et pâle, le dos déchiré sur les côtes, et les bras tendus même immobiles.

- **Plantage « Box2D assertion failed: r.LengthSquared() > 0 »** pendant une horde : un zombie
  avait une position invalide. Il est maintenant replacé à sa dernière bonne position, et les
  valeurs fautives vont au journal (`body_guard.lua`). La cause première reste à établir.
- **Explosions de tanks en chaîne sans limite** : le jeu diffère les morts, et le compteur
  repartait de zéro à chaque explosion.

### Provenance
- Les sprites de zombies et les images d'aperçu sont désormais déclarés **dérivés
  d'images du jeu** dans `LICENSES.md`, donc réservés à un usage local.

## 0.6.0 (2026-12-23) — mutator Zombie, hordes denses, sprites et voix

### Activation et comportement sans mutator
- `files/main.lua` ne charge plus que `scripts/bootstrap.lua`. Le bootstrap
  déclare QUARANTAINE, sa localisation et le mutator **Zombie** ; le contrôleur,
  la configuration de gameplay, les localisations fr/en, l'audio et les sprites
  ne sont requis que par les callbacks `apply`/`postLoad` du mutator.
- Sans mutator, aucun mode zombie n'est démarré. La map reste visible et
  chargeable, avec une description qui indique l'activation requise. La
  désactivation à chaud arrête hooks/receivers/modes, mais ne prétend pas
  décharger les classes déjà enregistrées par le moteur : redémarrage recommandé.

### Hordes et direction
- Budget `min(10 + 3×vague, 120)`, vivants `min(10 + vague, 40)`, intervalle
  `max(0,25 ; 1,0 − 0,05×vague)` s. La vague 1 contient 13 Normaux ; les
  introductions Sprinter (vague 2) et Tank (vague 4) sont conservées.
- `wave_director` tire `waveDirectional` puis `waveAngle` dans un ordre RNG fixe
  et les transmet dans `wave_start`. Avec `directionalChance=0,82`, le contrôleur
  classe les marqueurs valides par cap depuis le joueur ; 18 % des vagues restent
  dispersées. Distance minimale, plafond d'essais et file de retry sont conservés.
- Ravitaillement d'intermission porté à 8 cartouches 9x19MM + 3 cartouches 12G ;
  drops Normal/Sprinter/Tank ajustés à 14 %/4–6, 8 %/3–5 et 100 %/8–10 ;
  plafond de 12 drops au sol.

### Zombies, sprites, sang et sons
- Les trois catégories réutilisent toujours des acteurs `goon`, mais sont
  désarmés avant l'alerte. `expConfig` est copié sur l'acteur et ses états ;
  `combatStartle` reste une table, `minSightTime=math.huge` neutralise le
  startle et `goToFear` est redirigé vers l'alerte sans toucher aux configs
  vanilla partagées. Protection réappliquée après `makeActive`.
- Sprites originaux top-down générés par `tools/zombie_sprites.py` (dimensions
  lues dans le TXT de référence, aucun pixel rippé). Enregistrement paresseux :
  `parse` → `registerActorSpritesheet` → `registerGoonVariation`, avec filtre des
  animations incomplètes, restauration de `goonAnimations` et `setAnimVariant`
  après activation. Le mapping est validé par mocks ; le rendu reste à tester
  en jeu.
- Vrai `blood_splatter` vert désaturé via `actor:createBlood`, quatre quads
  `ds_blood_green_1..4`, traces pendant le déplacement et plafond de 64 splats
  avec suppression des plus anciens.
- Sons de mêlée branchés sur `meleeSwingSound`/`meleeImpactSound`, voix et pas
  positionnels cadencés. Trois voix externes libres ajoutées : Wikimedia
  « Zombie moan » (gregoryweir, domaine public) pour Normal/Tank et Freesound
  « Zombie gargles » (Breviceps, CC0) pour Sprinter. Sources, SHA-256,
  transformations et licences documentées dans `LICENSES.md` ;
  `tools/fetch_external_audio.py` télécharge les sources hors du mod et
  reconstruit les dérivés dans `files/sounds/zombies/`.

### Validation source (pas un test en jeu)
- **150/150 tests Lua** avec le LuaJIT du projet, dont les nouveaux tests de
  bootstrap, direction, anti-fuite/états, sprites, sang et effets sonores.
- `validate_assets.py` : 0 erreur ; `validate_map.py` : 0 erreur ;
  `validate_audio.py` : **35/35 OGG décodés**, aucun peak au-dessus de 0 dBFS.
- Installation locale effectuée après revue des diffs : ancienne version
  sauvegardée dans `_backups/mod_20261223_183748/` ; `diff -qr` ne signale aucune
  différence sur les **65 fichiers** source/installés. Les **150/150 tests** ont
  été rejoués avec `LUA_PATH` pointant d'abord vers la copie installée.
- `./package.sh` a produit `dist/dead_signal_mod_0.6.0.zip` et
  `dist/dead_signal_sources_0.6.0.zip` ; `unzip -t` ne détecte aucune erreur et
  `verify_integration.py` rapporte **8/8 contrôles OK** (65 fichiers, 22 requires,
  34 sons/35 OGG, 36 chemins de config, archive conforme).
- Commit fonctionnel : `b30e98d`. Aucun lancement du jeu, aucun screenshot et
  aucune publication Workshop dans cette étape ; les tests manuels en jeu
  restent ouverts.

## 0.5.3 (2026-12-23) — correctif du démarrage du contrôleur

### Cause racine
- `files/main.lua` appelle `pcall(controller.start)`, donc **sans argument**.
  Dans `controller.start()`, l'appel `self:installUpdateHook()` utilisait une
  globale `self` absente au lieu du contrôleur : erreur `attempt to index global
  'self' (a nil value)`, avalée par le `pcall` de `main.lua`.
- Le hook `game.updateDynamicObjects` et les abonnements `MAP_LOADED`,
  `FINISHED_LOAD` et `actor.EVENTS.DIED` n'étaient jamais installés. La map
  restait listée car son enregistrement est fait directement dans `main.lua`,
  mais aucun mode zombie ne démarrait et aucun message HUD n'arrivait.

### Correctif et régression couverte
- Dans le corps de `controller.start()`, remplacement par
  `controller:installUpdateHook()`. Aucun autre `self` exécutable ne subsiste
  dans cette fonction ; la convention d'appel de `main.lua` est inchangée.
- Nouveau `tools/tests/test_controller_start.lua` : appelle réellement
  `pcall(controller.start)` avec `_G.self=nil` et des mocks. Le test échouait
  avant le correctif avec l'erreur exacte ci-dessus. Il vérifie maintenant le
  wrapper moteur → mod avec le même `dt` et les deux abonnements d'événements.
- **138 tests Lua verts** et `validate_assets.py` sans erreur. Après
  réinstallation, `diff -qr` ne signale aucune différence repo/installé et
  `verify_integration.py` reste **8/8 vert** ; le même test de démarrage passe
  contre la copie installée. v0.5.2 sauvegardée dans
  `_backups/mod_20261223_175001/`.
- Aucun lancement du jeu dans cette étape. Validation manuelle restant à faire :
  lancer avec `--debug`, charger QUARANTAINE et confirmer les apparitions après
  les 15 s de préparation ainsi que les messages `[DS]`.

## 0.5.2 (2026-12-23) — correctifs API, spawns et cycle de vie

### Corrections critiques étayées par le bytecode
- **Audio positionnel** : `sound:playWorld(name, nil, x, y)` respecte la
  signature réelle `(desiredSound, parent, x, y, ...)`
  (game/sound_effects.lua:254). L'ancien appel plaçait `x` dans le slot
  parent. Un test mock vérifie les quatre arguments et le `parent=nil`.
- **Couche Tank réellement audible et arrêtable** : volume 0,45 au lieu de
  0,0 ; conteneur retourné par `sound:play` conservé ; arrêt via
  `sound.manager:stopSound(container)` (engine/soundmanager.lua:67). Pas de
  double démarrage et conteneur conservé pour réessayer si l'arrêt échoue.
- **Centrage pathfinding corrigé** : `indexToWorld` retourne le bord de la
  cellule ; la chaîne canonique `getBestPFPoint → indexToGrid → setDestPos`
  puis `dest_pos_handler` soustrait la demi-tuile. Le mod utilise donc
  `indexToWorld - tileSize/2` (tuiles 16 px, repli documenté), et non `+8`.
  La double convention zero-based Python / 1-based jeu est explicitée dans
  RECON.md avec l'exemple du spawn `(328,1432)`.
- **Conversion globale sans zombie fantôme** : un `pcall` par NPC avec journal ;
  si `removeWeapon()` échoue, aucune stat/hostilité n'est appliquée et le NPC
  est ignoré. Après un désarmement réussi, une étape non critique en échec ne
  empêche ni les étapes suivantes ni le suivi du NPC dans `controller.zombies`.
  Le ciblage `FIGHTER=true` et l'ignorance des civils par défaut sont préservés.

### Spawns, vagues et anti-blocage
- QUARANTAINE essaie au plus `config.spawn.maxSpawnAttempts` marqueurs (12 par
  défaut), impose **500 px minimum** et échoue fermé si la position joueur est
  inconnue.
- Le flux global revérifie la distance **600–1400 px après `findPFPoint`**, avec
  au plus 12 candidats par demande. Les embuscades de caisses restent volontairement
  proches du joueur. Une série d'échecs allonge son intervalle jusqu'à ×4 ;
  un succès réinitialise cette série sans effacer le total de diagnostic.
- Après un spawn refusé, l'ennemi reste en tête de file et un backoff de
  **0,25 s** s'applique ; l'absence de points ne l'efface plus. Une file déjà
  vide peut toujours passer à COMBAT et terminer la vague sans point disponible.
- Le repositionnement après 15 s ne téléporte rien sans position joueur ou sans
  point hors du rayon de visibilité de 700 px. Il s'agit toujours d'un proxy de
  distance, pas d'une ligne de vue.

### Cycle de vie et économie
- Initialisation sur **MAP_LOADED après `finalizeWorld`** ; FINISHED_LOAD est
  seulement journalisé. Le restart conserve l'ancien GAME_OVER pendant le
  chargement et ne réinitialise que sur le nouveau `worldObject`. Un garde
  `restartPending` bloque les doubles reloads, le popup ne se ferme qu'après
  un restart accepté, et QUARANTAINE refuse aussi une initialisation sans joueur.
- Timers basés sur `controller.gameTime += dt` : `dt=0` fige pause, anti-blocage,
  cooldowns et temps de survie. Compteurs de vague, morts manquées et tracker DIED
  resynchronisés.
- Munitions modélisées en **total chargé, chambre comprise** : P320 17+1 = **18**
  (réserve max 51), Remington 870 5+1 = **6** (réserve max 25). Arme active suivie,
  difficulté appliquée aux dégâts, fusil à la vague 3 une fois par run et largage
  9x19MM puis 12G après déblocage.
- Drops globaux suivis par objet (`_isValid`), expiration par `obj:remove()`,
  plafond libéré au ramassage/expiration, pas de caisse fantôme ni d'embuscade au-dessus
  du plafond. Si `remove()` échoue, une seule tentative est journalisée et le slot
  reste compté tant que l'objet potentiellement visible n'est pas invalidé.

### Vérifications et limites
- `tools/validate_audio.py` : **29/29 OGG décodés**, aucun peak au-dessus de
  0 dBFS (maximum −0,29 dBFS) et aucune discontinuité exceptionnelle détectée
  sur les quatre boucles. `ds_creak_1`, mesuré à +0,43 dBFS avant correction,
  a été régénéré avec peak source 0,70 (−1,82 dBFS) ; original sauvegardé dans
  `_backups/audio_20261223_174210/`. Ce contrôle ne remplace pas une écoute en jeu.
- **137 tests Lua verts** : vagues 27, munitions 18, largages 14, IA 8,
  enregistrement 8, mode global 35, audio 6, cycle de vie 10, gameplay 8, HUD 3.
- `validate_assets.py` et `validate_map.py` : **0 erreur, 0 avertissement** ;
  localisation fr/en : 70 clés identiques.
- `verify_integration.py` après installation/packaging : **8/8 contrôles OK** —
  58 fichiers installés et dans le ZIP identiques à la source, 22 requires,
  28 clés utilisées, 28 sons/29 OGG et 32 chemins de configuration validés.
  Ancienne installation sauvegardée dans `_backups/mod_20261223_174713/`.
- `config.debug=false`. Aucun lancement du jeu, aucun screenshot et aucune
  publication Workshop dans cette version.
- Limites inchangées et explicites : stagger non câblé faute d'API fiable,
  visibilité par proxy de distance, sprites custom non intégrés, tests en jeu
  des versions 0.4.1–0.5.2 restant à effectuer.

## 0.5.1 (2026-12-23) — integration verifiee + affinages du mode global

### Vérification d'intégration (outil dédié `tools/verify_integration.py`)
Contrôles croisés automatisés, tous verts :
- **installé == source** : 58 fichiers identiques (casse + contenu SHA-256) ;
- **22 requires internes** résolus (casse exacte) ;
- **24 clés de localisation utilisées** dans le code (`_T`/`tr`/`loc`),
  toutes définies en fr ET en ;
- **28 sons joués**, tous enregistrés dans `audio_director.registerAll` ;
  **29 fichiers .ogg** déclarés tous présents ;
- **IDs armes/munitions vérifiés contre le jeu réel** (dump) : p320,
  remington_870, throwing_knife, 9x19MM, 12G ;
- **26 chemins `config.*` référencés**, tous définis dans config.lua ;
- **archive zip == source** (58 fichiers, racine `dead_signal/files/`).

### Affinages du mode global
- **Conversion ciblée sur les ennemis** : seuls les NPC au flag de classe
  `FIGHTER=true` (goons — vérifié par désassemblage : pedestrian/follower
  ont FIGHTER=false) sont convertis. Les civils et NPC de scénario sont
  ignorés par défaut (leur IA n'est pas une IA de chasse, et la logique de
  campagne les concernant reste intacte). Option `config.global.
  convertCivilians=true` pour tout convertir. Décision extraite en fonction
  pure `global_mode.shouldConvert` (2 nouveaux tests).
- **Ligne de statut HUD en mode global** (périodique, localisée
  fr/en `ds_hud_status_global`) : infectés vivants | tanks | caisses
  restantes.
- **metadata** du mod mis à jour (titre « DEAD SIGNAL - QUARANTAINE +
  mode global zombie ») ; **WORKSHOP_DRAFT** enrichi (FR + EN) avec le
  mode global.

### Tests
87 tests unitaires verts (dont 21 sur le mode global), validate_map et
validate_assets 0 erreur, parité locales 70/70, verify_integration
8/8 contrôles OK.

## 0.5.0 (2026-12-23) — MODE GLOBAL : toutes les maps deviennent zombie

### Ajouté (demande utilisateur : « sur tous les niveaux chargés »)
- **Mode global** (`scripts/global_mode.lua` + branche de mode dans le
  contrôleur) : sur **n'importe quel niveau chargé** avec le mod actif
  (hors QUARANTAINE qui garde son directeur de vagues) :
  1. **Conversion des ennemis en zombies sans armes** : chaque NPC de la map
     (hors joueur) subit `removeWeapon()` + `verifyUnarmed()` (APIs observees
     actor.lua:1856 / goon.lua:5118), reçoit des stats de catégorie, passe en
     état alerte (séquence canonique npc_spawn), grogne au lieu de parler et
     reçoit sa teinte de peau.
  2. **Ambiance changée** : `musicPlayback:setPlaylistCollection(PLAYLISTS
     ['ds_ambience'])` + `setPlaylist(état d'alerte max, true)` — la playlist
     dark ambient du mod remplace celle de la map (APIs observees
     world.lua:5538, music_playback_shared.lua:115).
  3. **Beaucoup d'ennemis** : flux continu de zombies (1–2 toutes les 2,5 s,
     plafond 14 vivants) apparaissant sur des **points de pathfinding valides**
     (`world:getBestPFPoint` + `floorTileGrid:indexToWorld`, usage canonique
     walls.lua:1813), à 600–1400 px du joueur, répartition pondérée
     normal/sprinter/tank (6/3/1).
  4. **Caisses d'armement à risque** : 3 vraies caisses `ammo_pickup`
     (séquence canonique `objects.create` → `setPos` → `assignID` →
     `setAmmo` → `onPlacedIntoMap`, player_controller.lua:12305 ; ramassage
     automatique du jeu à portée avec LOS) placées à 700–1600 px du départ.
     **Les approcher (70 px) déclenche une embuscade** : 3–6 zombies
     apparaissent autour + alerte (`setSightPos` + `changeSuspicion`) des
     zombies dans un rayon de 500 px + son. Contenu alterné 34×9x19MM /
     12×12G. Les drops de mort sont aussi réalisés en vrais ammo_pickup
     visibles (plafond 12 au sol).
  5. **Lame immédiate** : voir « Limite katana » ci-dessous.
- **Architecture de mode** : `onMapLoaded` dispatche quarantine/global selon
  `game.worldObject:getMapID()`, avec dédup par identité du worldObject
  (recréé à chaque load — game.lua:3056), teardown complet entre les maps,
  initialisation différée à FINISHED_LOAD (+ filet de sécurité 2 s sur
  MAP_LOADED), hook frame installé au boot. Garde « pas de joueur » pour
  ne rien toucher sur les menus.
- **19 nouveaux tests unitaires** (`test_global_mode.lua`) : poids de
  catégories (repartition, determinisme, robustesse), points candidats
  (bornes, determinisme), angles de caisses (repartition), taille
  d'embuscade (bornes, min>max corrige), spawner (intervalle, plafond
  vivants, taille de lot, determinisme complet). **85 tests verts au total.**

### Limite katana (honnêteté)
- **Aucun katana n'existe dans Intravenous 2** — vérification exhaustive :
  zéro occurrence « katana » (ni machete/sword/blade) dans tous les fichiers
  Lua du jeu ET du DLC `iv1_campaign_remaster`, arsenal complet inventorie
  (42 armes, toutes à feu ou gadgets). **Repli réel livré** :
  `throwing_knife` donné immédiatement à chaque chargement de niveau —
  seule lame du jeu, avec attaque de mêlée (« stab », ANIM_TKNIFE_MELEE +
  meleeTiming observe) et lancer. Configurable via
  `config.global.bladeWeaponID` / `bladeImmediate`.

### À valider en jeu (consigne : ne pas lancer le jeu)
- Chargement d'un niveau campagne avec le mod actif : ennemis convertis
  sans armes, ambiance dark ambient, flux de zombies, caisses + embuscades,
  lame dans l'inventaire dès le départ.
- Retour au menu puis autre niveau : pas de fuite d'état entre les maps.
- Restart QUARANTAINE : réinitialisation complète (nouveau world).
- Conséquence documentée : en mode global, la logique de campagne
  (dialogues, objectifs liés aux NPC) peut être cassée par la conversion —
  c'est le comportement demandé ; désactiver le mod dans le menu des mods
  pour revenir au vanilla.

## 0.4.1 (2026-12-23) — correctif d'enregistrement world (crash au quit + IA muette + parole)

### Cause racine (diagnostic par désassemblage, confirmée par le crashlog testeur)
`goon.makeActive` = `worldObject:addNPC(self)` (goon.lua:5108). Or
`world:addNPC` (world.lua child355:964) fait `table.insert(self.npcs, npc)`
**puis** `table.insert(self.npcsByClass[npc:getClassID()], npc)`. La table
`npcsByClass` n'a de sous-liste que pour les classes de `actor.mapListable`
à l'init du world (world.lua ~12820), et `actor.registerNew` n'y ajoute une
classe que si `MAP_PLACEABLE` est truthy (actor.lua child282:200). Nos classes
étaient `MAP_PLACEABLE = false` → sous-liste nil → `addNPC` plantait **après**
l'insertion dans `world.npcs`, et le `pcall` silencieux du spawn avalait
l'erreur. Conséquences observables (toutes trois expliquées par ce seul bug) :
1. **Crash au « Quit to main menu »** : `removeNPC` trouve le zombie dans
   `world.npcs` puis `table.removeObject(nil, npc)` → `ipairs(nil)`
   (extratable.lua:67) — traceback identique au crashlog fourni.
2. **Zombies qui ne chargent pas** : `addActiveNPC` jamais atteint → jamais
   dans `activeNPCs` → machine à états du goon jamais mise à jour.
3. **Zombies qui parlent** : les bulles de dialogue sont déclenchées par des
   événements physique (collisions), indépendants de la boucle IA.

### Corrigé
- `MAP_PLACEABLE = true` dans `makeClass` (zombie_types.lua) : enregistrement
  canonique dans `actor.mapListable` → l'init du world crée les sous-listes
  nativement (dès que le mod est enregistré avant l'init).
- `zombie_types.ensureWorldNPCLists(npc)` : filet de sécurité appelé à chaque
  spawn **avant** `makeActive` — garantit `world.npcsByClass[classID]`,
  `npcs`, `activeNPCs`, `fighterNPCs` existants, quel que soit l'ordre de
  chargement mod/world. Idempotente, testée unitairement (8 tests).
- **Plus aucun pcall silencieux** sur `onPlacedIntoMap`/`makeActive` : les
  erreurs sont loggées et affichées à l'écran (canal debug). Vérification
  post-spawn de `IN_NPC_LIST` / `IN_ACTIVE_LIST` avec alerte visible si
  l'enregistrement a échoué.
- **Parole → grognements** (`controller:applyZombieVoice`) : `attemptTalk`
  (bulles talkText, actor.lua child37:2147) et `setTalkText` neutralisés
  **par instance** (aucun impact sur les autres NPC du jeu) et remplacés par
  un grognement positionnel de la catégorie (`ds_growl_normal` /
  `ds_screech_sprinter` / `ds_growl_tank`, `sound:playWorld`), cooldown 4 s
  anti-spam.

### Vérifié (statique)
- Sémantique de `passesEnemyFilter` établie **empiriquement** (LuaJIT réel) :
  ennemis quand `bit.band(masks) == 0`. Nos zombies (NPC_ENEMY=2) vs joueur
  (PLAYER=1) → ennemis ✓ ; zombie vs zombie → non ennemis ✓. Le
  `setRelationshipBitmask(NPC_ENEMY)` du spawn est donc correct.
- Syntaxe LuaJIT OK, 58 tests unitaires verts (dont 8 nouveaux de
  régression d'enregistrement).

### Reste à valider en jeu (par le testeur)
- Quit to main menu sans crash après avoir laissé des zombies vivants.
- Zombies qui chargent effectivement le joueur (IA réactivée).
- Plus aucune bulle de dialogue ; grognements audibles à la place.

## 0.4.0 (2026-12-23) — version « testée en jeu » (correctifs issues de sessions réelles)

### Corrigné (causes racines trouvées par désassemblage de l'API + tests en jeu)
- **Crash asynchrone de la boucle de dessin (HUD notifier)** : les appels en
  deux-points (`game:createHUDEventNotifier`, `game:createPopup`) inséraient un
  self implicite qui décalait tous les arguments → quad invalide →
  `allocateSprite` sur struct nil. Tous les appels passent en **DOT** avec les
  signatures exactes observées (keychain.lua, game.lua child165/child168,
  hud_pickup_controller.lua, hud_event_notifier.lua). Quad notifier :
  `hud_pickup_key` (défaut vanilla prouvé). `addButton(font, texte, callback)`
  (font d'abord), `bringUp(1000)`.
- **Spawn joueur enfermé dans l'alcove de l'ascenseur** (map v3) : spawn
  déplacé dans le hall sud ouvert (328,1432), `door_elevator` /
  `door_inoperable` / `door_close_trigger` supprimés (handles d'interaction
  supprimés par le build), **42 portes ouvertes**, nouveau plan de 4 marqueurs
  (NW/N/E/O, 687–1203 px, même composante connexe).
- **Murs invisibles dans la zone jouable** (map v4, signalé par le testeur) :
  suppression automatique de tout `invisible_wall` intersectant la composante
  jouable (`invisible_wall_u_1` supprimé ; bordures conservées).
- **Zombies inertes** : le spawn ne mettait pas le NPC en état alerte. Spawn
  calqué sur le `spawnNPC` canonique (npc_spawn.lua child8) : `goToAlert()` +
  `setAlways(true)` + `setCanSearch(true)` + `changeSuspicion(2)`, chaque
  étape dans son propre pcall.
- **Restart** : `game.loadMap('quarantine', true)` (flux officiel du bouton
  Restart Level vanilla) au lieu de `game:loadMapNew('quarantine')`.
- **Sons positionnels** : `sound:playWorld(name, x, y)` au lieu de
  `sound:play(name, x, y)` — signature elle-même reprise et corrigée en 0.5.2
  avec le slot `parent=nil` (`playWorld(name, nil, x, y)`).
- Suppression de `game:createDroppedMag` (mauvaise signature + second chemin
  de ramassage = risque de duplication de munitions).

### Ajouté
- **Pilote de chase** (`driveChase`, 0.5 s) : `setVisionEnemy(player)` +
  `setEnemyInSight(player)` — les zombies connaissent toujours la position du
  joueur (comportement horde).
- **Stats par catégorie au spawn** (`applyZombieStats`) : vitesses via les
  champs instance `WALK/ALERT/PATROL/RUN/ALERT_RUN_SPEED` (goon.lua:232-241),
  dégâts de mêlée = % de la santé max du joueur **lue au runtime**, cadence
  via copie de `meleeTiming.playback`, portée 33/33/42, anti-fuite/anti-frayeur.
- **Teintes de peau par catégorie** : `goon.registerSkinColor(nom, h, s, v)` +
  `npc:setSkinColor(id)` — Normal gris-vert, Sprinter pâle clair, Tank vert
  sombre (HSV, vertex attributes du shader).
- **Gestion des ennemis bloqués** (`zombie_ai.lua`, logique pure + 8 tests) :
  8 s sans progression → relance pathfinding ; 15 s hors vision → replacement
  discret ; **jamais de téléportation visible** (signal `stuck_visible`).
  Vérifié en jeu : message « zombie replace (bloque 15 s, hors vision) ».
- **Ligne de statut HUD périodique localisée** (10 s) : vague, ennemis
  vivants+file, score, tanks (nouvelle clé `ds_hud_status`, parité fr/en 65/65).
- **Bullet time neutralisé** : `setSlomoCharges(0)` au chargement + toutes les
  5 s (les kills peuvent en redonner).
- **Canal de debug visible à l'écran** (`config.debug`, `controller:dbg`) :
  print() étant avalé par le sandbox MODENV, le notifier HUD est le seul canal
  de sortie observable. Messages d'état périodiques vus en jeu :
  « [DS] vague 1 etat=spawning z=7 file=1 ».
- `validate_map.py` renforcé : modèle de collision étendu aux boîtes d'objets
  (union des conventions d'ancrage), dégagement du spawn, marqueurs hors
  boîtes d'objets, portes toutes ouvertes.

### Vérifié en jeu (preuves dans TEST_REPORT.md section 3)
- Directeur de vagues fonctionnel : « vague 1 etat=spawning z=7 file=1 ».
- Pipeline de spawn fonctionnel (7 zombies vivants).
- Système anti-blocage déclenché en conditions réelles.
- Joueur mobile après correctif de spawn.
- Aucun crashlog depuis le correctif notifier.

### Limites connues (détaillées dans TEST_REPORT.md section 7)
- Pas de spritesheets custom complètes (repli : teintes HSV par catégorie).
- Pas de HUD persistant custom (repli : ligne de statut périodique).
- Drops sans visuel monde (repli : logique + message HUD).
- Correctifs v4/chase/stats/teintes/slo-mo **livrés non re-vérifiés en jeu**
  (consigne utilisateur : plus de lancement) — checklist section 6 du rapport.

## 0.3.0 (2026-12-23) — version « autonome » (développement sans lancement du jeu)

### Ajouté
- `ammo_economy.lua` : modèle pur complet de l'économie de munitions
  (chargeurs/réserves, rechargement partiel, ramassage plafonné avec raison de
  refus, clic à vide sans consommation, reset, resynchronisation anti-dérive).
- `supply_drops.lua` : modèle pur des largages (plafond 8 au sol, fusion,
  expiration 45 s avec clignotement 5 s, pickup sans duplication, tirages par
  catégorie avec multiplicateur de difficulté).
- `hud.lua` : messages d'événements, écran de mort avec statistiques et graine,
  menu pause — tous les appels GUI en pcall avec repli journal documenté.
- `audio_director.lua` : enregistrement de 27 effets + 3 boucles via
  `register.newSoundData` (pattern observé dans un mod Workshop réel) et
  `musicPlayback:registerPlaylist` ; couche musicale « tank ».
- `localization/fr.lua` + `localization/en.lua` : 64 clés identiques.
- Assets originaux générés : spritesheets des 3 zombies (14 frames chacun :
  idle/walk/attack/hit/death) + fichiers TXT de parsing aux conventions du jeu,
  8 icônes UI, 5 décals, vignette 1920×1080, image d'aperçu 512×512.
- Audio original synthétisé : 3 boucles dark ambient de 72 s (calm/combat/tank,
  boucles sans clic vérifiées) + 27 effets OGG Vorbis.
- `tools/validate_map.py` + rapport de navigation ; `tools/validate_assets.py`.
- Tests unitaires : 50 tests (22 directeur de vagues, 17 économie, 11 largages).
- Mort du joueur : GAME_OVER, écran de statistiques, redémarrage.
- Ramassage par proximité avec refus « Réserve pleine », alerte munitions
  basses, largage d'intermission, drops de zombies, sons par catégorie,
  messages d'introduction Sprinter/Tank.

### Corrigé
- `wave_director.lua` : accumulation du `spawnTimer` pendant le plafond
  d'ennemis vivants, qui provoquait une rafale d'apparitions au déblocage.
- `controller.lua` : dotation d'arme via le pattern canonique
  `instantiate` + `setOwner` + `addWeapon` (auparavant `setWeapon` seul,
  qui laissait `weapon.owner` nil et plantait le code caméra du jeu).
- `log.lua` / `main.lua` : suppression de `os`/`io`/`love.filesystem.write`,
  absents du sandbox MODENV des mods (découvert dans `game/steam_envinit.lua`) ;
  journal via `print` + `love.timer.getTime()`.
- `install.sh` : suppression ciblée `find -delete` au lieu de `rm -rf`.
- `config.lua` : vrais identifiants d'armes (`remington_870`, `12G`), magSize
  réel du P320 (17).

### Découvertes API majeures (documentées dans RECON.md)
- Sandbox MODENV complète (`game/steam_envinit.lua`) : pas de `os`/`io`,
  `love.filesystem` réduit à `isFile`.
- `print` du jeu : no-op sans `--debug`, sinon `_print(curTime, ...)` sur stdout.
- Crashlogs automatiques dans `crashlogs/` avec traceback complet.
- Stats réelles du P320 : dégâts 31, chargeur 17, réserve max 51.
- `playerActor:getAmmo(ammoID)`, `game:createPopup(...)`,
  `game:createHUDEventNotifier`, `gui.register(nom, table, base)`,
  `register.newSoundData(...)`, `musicPlayback:registerPlaylist(...)`.

## 0.2.0 (2026-12-23) — map QUARANTAINE v2

- Map v2 : aile ouest jouable (2673 cellules validées par flood-fill),
  4 points d'apparition aux extrémités (345–913 px du spawn joueur),
  campagne retirée (cutscenes, NPCs, objectifs, pickups, tags),
  portes déverrouillées, loadout vide, playlist personnalisée.
- `build_map.py` v2 avec transformations documentées.

## 0.1.0 (2026-12-23) — squelette initial

- Structure du mod, point d'entrée `files/main.lua`, descripteur de map,
  localisation de base fr/en, scripts d'installation.
- Outils : décodeur/encodeur bitser Python (round-trip byte-identique),
  parseur/disassembleur bytecode LuaJIT 2.1.
- RECON.md initial : environnement, chemins, API observées.
- Premier test en jeu réussi : mod chargé, map visible dans Load map,
  .gdsmap généré chargé et jouable.
