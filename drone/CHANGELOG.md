# Journal

## Non publié

- La fiche « Aide des touches » s'ouvre avec **P** ou depuis Options > Commandes (ligne « Aide des
  touches (mods) ») ; le bouton **?** du menu pause est retiré.

- Lancement refait : le drone est posé éteint devant le personnage (orienté comme lui), la
  tablette s'ouvre à la place de la mine, il s'allume, ses hélices démarrent, il monte. Tout
  est dessiné dans les couches du personnage : plus rien ne le transperce. Sol pris devant :
  à côté, jamais derrière un mur.
- Vol : dehors, franchit murs d'enceinte, murets, clôtures et grillages ; ne survole pas un
  bâtiment (toits du jeu). Un drone posé ne reste pas sur un mur.
- Corrigé : portails et portes de garage fermés traversés, et mur invisible à côté (leur
  position était lue au coin au lieu du centre). Le debuglog dit ce qui arrête le drone.
- Vol rapide avec Sprint (le personnage ne court pas) ; le vol silencieux passe sur la touche
  « S'allonger » (manette : stick à peine poussé).
- Corrigé : attaques possibles en cinématique, dialogue, personnage mort, hors signal ou à la
  gâchette ; lancement relancé sans fin par le tir maintenu ; drone détruit encore dessiné au
  lancement ; drone affiché sans être équipé ; arc et décharge armée restés après la perte ;
  bombes et lancement gardés après un chargement ; sauvegarde sous la mauvaise carte.

- Roue des capacités redessinée : anneau à sept secteurs avec pictogrammes en pixel art,
  noms, charges, état vide et capacité en cours ; fiche qui explique la capacité visée et
  rappel de la touche à relâcher. Commandes inchangées.

- Avec Dead Signal, les tourelles prenaient T avant le drone : en vol, T ouvre maintenant la
  roue.

- Fiche « Aide des touches » : **P** ou bouton **?** du menu pause, avec les touches réellement
  attribuées ; une seule fenêtre si Dead Signal est là aussi.

- Le drone ne leurre plus un infecté de Dead Signal déjà en chasse (il s'arrêtait).

## 0.1.0

Première version : drone pilotable (gadget, touche N), vision propre, repérage, distraction,
électrocution, bombe, sélection de plusieurs cibles et attaque synchronisée, entrée par les
vitres, batterie, portée, cartouches, discrétion, sons et icônes originaux.

Les ennemis peuvent détruire le drone (tirs, coups, crachats), et l'aperçu les met en
alerte. Recharge en 3 min. Corrigés : menu d'équipement, relâchement de touche, vol en azerty.

Pendant le pilotage, Sean, Steve ou Gideon tient une tablette à deux mains (écran animé,
lueur). Le drone peut rester en stationnaire (H) : le personnage repart, les ennemis sont
attirés par le drone et peuvent l'abattre ; H le rappelle, N le reprend.

Commandes : clic droit pour viser une cible, clic gauche pour éliminer (manette : gâchettes
gauche et droite ; vol silencieux au stick gauche enfoncé). Drone redessiné (volume, rotors,
lumières, ombre). Destruction et bombe : explosion de grenade du jeu. Arcs électriques qui
suivent le drone. Drone au sol : N le récupère, H le fait redécoller. Touches rappelées par
les invites du jeu.

Testé hors du jeu seulement.

Lancement animé (1,1 s : la tablette sort, le drone paraît, les rotors montent, il s'élève,
puis la vue), annulé sans frais par un dégât, une cinématique, un éloignement ou N. Drone
resté en l'air à portée : N le récupère (petite animation inverse), H reprend le pilotage.
Corrigés : plantage au redémarrage ou au chargement pendant le pilotage ; ralentissements en
vol (rayons de vision, portes, trajet de rappel, dessin du drone) ; vue moins traînante.

Les attaques contre le drone se voient : le tireur se tourne, met en joue et tire avec son
arme (tir du jeu ; simulé, sans balle, si le joueur ou un autre personnage est dans l'axe),
« ! » au-dessus de lui, axe de visée, flèche au bord de l'écran s'il est hors champ. Coup
et crachat des infectés visibles. Ceux qui passent en alerte le disent et sont marqués.

Capacités ajoutées au même drone : piratage d'une lampe ou d'une caméra (3, 20 s), accroche à
un mur avec marquage des ennemis, électrocution armée qui part au tir du personnage, cocktail
Molotov (2). L'électrocution a désormais sa propre réserve de 3 décharges ; les 6 cartouches
restent à la distraction et à la bombe. Une sauvegarde d'avant retrouve les nouvelles réserves
pleines.

Roue des capacités : maintenir T (manette : LB ou RB), pointer un secteur, relâcher. Sept
pictogrammes avec leurs charges, grisés quand ils sont vides ; appui bref : capacité
précédente. Le jeu continue, le drone reste sur place, aucun clic ne tire tant qu'elle est
ouverte. Molette et touches d'arme inchangées ; à la manette, LB et RB ne font plus
défiler les capacités une à une.
