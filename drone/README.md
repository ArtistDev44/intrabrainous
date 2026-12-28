# Drone

Mod autonome pour Intravenous 2 : un quadricoptère télépiloté, choisi comme gadget. Il
fonctionne seul et avec Dead Signal, dont il ne modifie aucun fichier.

## Commandes

| Action | Clavier / souris | Manette |
|---|---|---|
| Piloter / revenir (modifiable dans Options > Commandes ; J si un autre mod prend N) | N | stick droit enfoncé 0,5 s (B : revenir) |
| Drone au sol, à portée de main : le récupérer | N (ou Interagir) | A (ou stick droit 0,5 s) |
| Drone en l'air à portée de main : le ranger / reprendre le pilotage | N / H | A / Y |
| Drone posé, à portée de main : redécoller de là | H | Y |
| Voler | touches de déplacement | stick gauche |
| Vol rapide (maintenir) : 1,6 fois plus vite, batterie 1,8 fois, entendu et vu de plus loin | touche Sprint | stick gauche enfoncé |
| Vol silencieux (maintenir) | touche « S'allonger » | stick gauche à peine poussé |
| Curseur (la vue se décale vers lui) | souris | stick droit |
| Choisir la capacité à la roue : maintenir, pointer, relâcher (modifiable ; Y si T est prise) | T maintenue + souris | LB ou RB maintenu + un stick |
| Revenir à la capacité précédente | appui bref sur T | appui bref sur LB ou RB |
| Choisir la capacité sans la roue | molette, touches d'arme 1 à 6, puis 7 | - |
| Viser : choisir / retirer une cible | clic droit (Viser) | gâchette gauche (ou A) |
| Utiliser la capacité : éliminer les cibles, poser la balise, lâcher la bombe ou le cocktail, pirater, s'accrocher | clic gauche (Tirer) | gâchette droite |
| Briser la vitre proche | Interagir | X |
| Laisser le drone en stationnaire et reprendre le personnage (modifiable ; U si H est prise) | H | Y |
| Stationnaire : reprendre les commandes du drone | N | stick droit enfoncé 0,5 s |
| Stationnaire : rappeler le drone (une seconde fois : l'arrêter) | H | Y |

Les touches utiles sont rappelées à l'écran par les invites du jeu (la vraie touche
attribuée, ou le bouton de la manette). Si le drone au sol ne peut pas être pris (mains
occupées, obstacle entre vous), la raison s'affiche.

## Règles

- Un drone par partie, 6 cartouches, batterie de 120 s (silencieux : consomme 0,7), recharge
  très lentement, une fois repris (pleine en 3 min) : une batterie vide n'est pas une perte.
  Portée 40 m, faible au-delà de 32 m, 3 s pour revenir.
- Le drone en vol peut être détruit, définitivement pour la mission (gardé à la reprise) :
  les ennemis armés tirent (0,9 s de réaction, 1,5 s en silencieux, premier tir à côté, moins
  précis si le drone bouge) ; les gardes sans arme à feu et les infectés frappent après un
  élan (tanks et boss de plus loin, l'Écorché bondit) ; les cracheurs crachent un jet qu'on
  peut esquiver. Un drone posé ou tombé n'est pas attaqué.
- Stationnaire : le drone reste en l'air, le personnage marche et agit normalement. Son
  bourdonnement s'entend à 8 m et il se voit à 5 m : les ennemis et infectés qui ne chassent
  pas déjà le joueur le regardent et vont vers lui. Il peut être abattu, consomme sa batterie
  (vide : il tombe, à ramasser) et se perd hors de portée. Rappelé, il revient par les passages
  ouverts et rentre dans le sac. Une partie reprise le retrouve posé.
- Aperçu, il met en alerte les ennemis à 14 m : ils fouillent l'endroit où il a été vu, sans
  connaître la position du joueur. Les zombies déjà en chasse ne changent pas.
- Capacités, toutes sur le même drone (voir le tableau plus bas) : Repérage (gratuit, ennemis
  en points rouges 15 s après le retour), Distraction, Électrocution, Bombe, Piratage, Accroche,
  Incendiaire. Aucune charge n'est rendue en cours de partie.
- Attaque synchronisée : plusieurs cibles au curseur, limitées par les charges ; frappe
  simultanée 0,4 s après l'ordre, portée 6 m. Cible masquée gardée 2 s.
- En vol, dehors, le drone passe par-dessus les murs d'enceinte, murets, clôtures et
  grillages (et voit par-dessus). Il ne survole pas un bâtiment : un mur dont une case voisine
  est sous un toit du jeu arrête, comme les portes et portails fermés et les vitres intactes.
  Les ennemis, les tirs, le lancement et la récupération gardent les murs d'origine.
- Visible : lancé, posé, tombé ou en l'air, tant qu'il est équipé, hors cinématique. Ses
  commandes et attaques : seulement équipé, joueur vivant, hors cinématique et dialogue ;
  un ordre demande en plus le pilotage et le signal.
- Le personnage (Sean, Steve ou Gideon) reste immobile et vulnérable, la tablette à deux
  mains : tout dégât rend la vue et pose le drone. Le jeu n'a pas d'image accroupie : la pose
  est la même debout et accroupi.
- Le drone détruit explose comme la grenade à fragmentation du jeu (feu, fumée, éclair,
  son, trace au sol), sans dégâts ; piloté, la vue reste 1 s dessus. La bombe explose de la
  même façon, avec ses dégâts. Le jeu ne secoue pas l'écran pour ses grenades.
- Des arcs électriques partent du drone dès l'ordre et le suivent tant que les cibles sont
  immobilisées.
- Électrocution : tue les infectés, désamorce l'explosif, immobilise le tank, assomme les
  gardes. Bombe : tue, blesse le tank de moitié, fait sauter l'explosif, blesse Sean.

## Capacités

| Capacité | Charges | Utilisation | Effet et contrepartie |
|---|---|---|---|
| Repérage | - | en vol | ennemis vus gardés en points rouges 15 s |
| Distraction | 6 cartouches, 1 | clic gauche | balise sonore de 8 s |
| Électrocution | 3 décharges, 1 par cible | cibles au clic droit, puis clic gauche | immédiate, portée 6 m |
| Électrocution armée | les mêmes décharges | cibles au clic droit, puis H | le drone frappe 0,3 s après le tir suivant du personnage ; entendu et vu à 3 m, batterie 1,5 fois plus vite ; cible hors des 6 m ou masquée : rien de dépensé |
| Bombe | 6 cartouches, 2 | clic gauche | sur les cibles, ou sous le drone |
| Piratage | 3, 1 par appareil | viser une lampe ou une caméra, clic gauche, rester à 3 m sans mur 2 s | panne de 20 s ; s'éloigner avant ne coûte rien |
| Accroche | - | à 1 m au plus d'un mur : clic gauche ou H | après 1 s : muet, aucun coup, seul un tireur à 2 m peut l'abattre (2 s) ; marque les ennemis à 12 m, 3 s après les avoir perdus ; batterie 10 min |
| Incendiaire | 2 cocktails | clic gauche, sous le drone ; 5 s entre deux | feu du Molotov du jeu après 0,5 s, avec son bruit ; le personnage brûle aussi. Tant que la capacité est choisie et non vide : 3 m/s au lieu de 4,4, entendu à 8 m, vu à 5 m (stationnaire 12 et 6 m) |

Seul détail qui change sur le drone : le voyant du nez (blanc : électrocution, bleu :
piratage, vert : accroche, orange : cocktail). Le HUD ne montre que la capacité choisie et ses
charges. Seules les lampes (plafond, sol) et les caméras sont piratables : le soleil et les
lumières fixes du décor n'ont pas de panne. Le jeu n'a pas de hauteur : l'accroche se fait à un mur.

## Développement

    tools/tests/run_tests.sh      # vérification LuaJIT et tests hors du jeu
    python3 tools/generate_assets.py
    ./package.sh                  # archive dans ../dist/
    ./install.sh [archive.zip]

Les marques de cibles (proposition A) sont isolées dans `files/scripts/marks.lua`.
