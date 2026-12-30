# Zombie Mode - Intrabrainous

Mod de survie zombie pour **Intravenous 2** (Steam, appid 2608270). Au menu :
**QUARANTAINE** et **QUARANTAINE — USINE**, des vagues infinies, **ANTIDOTE**, une histoire, et les trois
chapitres de la campagne **SOURDINE**.
QUARANTAINE est un carrefour de ville bouclé, la nuit. Cochez « Vision nocturne » pour y
jouer dans le noir complet : vous ne voyez alors que ce que vos lunettes éclairent devant vous.

- **Dossier et fichiers du mod** : `dead_signal`, son premier nom, gardé pour les sauvegardes
  et les installations déjà faites
- **Version du mod** : 0.10.0
- **Version du jeu ciblée** : 1.4.12HF3
- **Environnement de développement** : Zorin OS 18.1 (Linux), Proton Experimental
- **Langues** : menus et messages en français et en anglais ; histoire d'ANTIDOTE, compte à
  rebours et cris de combat dans les douze langues du jeu
- **Essais** : une grande partie des ajouts récents n'a été vérifiée que hors du jeu (voir
  `CHANGELOG.md`, section « Non publié »)
- **Diffusion** : cartes, images et sons livrés sont originaux ou libres de droits (voir
  `LICENSES.md`). Rien n'a été publié.

---

## 1. Jouer

1. Lancez le jeu.
2. Menu principal → **Load map** → groupe **Zombie** → **QUARANTAINE**. Les mutators
   zombies et **Waves** (**Vagues**) s'activent d'eux-mêmes. Vous pouvez décocher Vagues, ou
   ajouter **Night vision** (**Vision nocturne**) dans le menu **Gameplay Mutators**.
3. **START LEVEL** : vous avez 15 secondes avant la première vague.

Choisir un autre niveau retire ce que le mod a coché, jamais vos propres choix. Une partie
sauvegardée garde les siens.

### L'arbalète

Une arme ajoutée au jeu, avec ou sans le mode zombie : à l'achat dans les campagnes, dans le
menu d'équipement d'ANTIDOTE et de QUARANTAINE, et parfois dans une cache lointaine. Un carreau
à la fois, presque sans bruit, long à réarmer. Passez sur un carreau planté, au sol ou sur un
corps, pour le reprendre ; contre un mur il peut se briser. Elle n'a pas encore été essayée
dans le jeu. Si vous retirez le mod, l'arme disparaît de vos sauvegardes (une arbalète laissée
au sol devient un pistolet).

### QUARANTAINE, l'arène des vagues

Vous partez d'une place éclairée, au croisement de deux rues. Quatre bâtiments l'entourent,
chacun avec sa lumière : la pharmacie en blanc, le garage en jaune, le supermarché en vert
et le bar en rouge. Une ruelle passe derrière eux. Chaque pièce a au moins deux issues, et
tout ramène à la place.

Les zombies arrivent des quatre bouts de rue, éclairés en rouge, et des coins de la ruelle.
Des corps ont encore des munitions ou des bandages à côté d'eux. Toutes les portes sont
fermées au départ, aucune n'est verrouillée, et on peut les barricader.

### QUARANTAINE — USINE

La même arène de vagues sur la carte « Repurposed Factory » du DLC `iv1_campaign_remaster`, qui
est requis ; la carte du jeu est retouchée au chargement, jamais copiée. L'emplacement de
l'avant-poste est calculé automatiquement. Même équipement de départ que QUARANTAINE, sans noms
de rues ni spécialités de caches pour l'instant. Elle n'a pas encore été essayée dans le jeu.

### ANTIDOTE, la carte à histoire

Menu principal → **Load map** → groupe **Zombie** → **ANTIDOTE** → **START LEVEL**.
**Zombie** et **Vision nocturne** se cochent d'eux-mêmes, et la carte coupe les vagues.

L'histoire commence sur un écran à part : cinq illustrations et leurs dialogues. Un clic
avance, Échap (X à la manette) passe tout. Cet écran ne revient ni après une mort, ni sur une
partie rechargée.

Sean et Steve survivent dans leur planque, un ancien centre commercial, en bas à gauche.
Steve s'est fait mordre. Sean traverse toute la ville jusqu'à la base militaire, en haut à
gauche, et descend au fond de son bunker chercher l'antidote. La carte fait 500 × 500 cases.
Environ 420 infectés l'occupent, dont 74 gardés pour le retour ; loin de vous, ils dorment
(70 actifs au plus, réglage `config.horde.far`). Les dialogues et les objectifs guident le
joueur.

**La carte n'a pas encore été essayée dans le jeu.** 500 × 500 est la taille maximale de
l'éditeur, plus grande que toute carte officielle. **Les sauvegardes d'ANTIDOTE faites sur
l'ancienne carte ne sont plus valables : il faut recommencer.**

**À l'aller, aucun compte à rebours.** Quand Sean prend l'antidote, il a **20 minutes pour
le rapporter à Steve** : un message l'annonce et le temps restant s'affiche en haut de
l'écran, en rouge sous 2 minutes, avec un message à 10, 5, 2 et 1 minute. Il s'arrête en
pause, dans les menus et pendant les scènes, et il est gardé dans les sauvegardes. À zéro,
la mission échoue. Une partie rechargée avec moins de 3 minutes en retrouve 3. Réglages :
`config.steve`.

#### La route

La flèche du jeu donne la direction, pas le chemin : elle vise en ligne droite le prochain point
du parcours, dont le nom et la distance sont écrits en haut à droite. La touche M ouvre une vue
d'ensemble de la ville ou de l'étage, sans tracé. Entre deux places, elle se sépare en deux passages qui se regroupent
ensuite : la route principale, large et éclairée, et un passage parallèle, plus étroit et plus sombre, à
travers les bâtiments, les cours ou les tranchées.

La route compte huit tronçons :

1. les embouteillages ;
2. le carambolage géant et l'avenue ;
3. la rue de l'hôpital ;
4. les barricades ;
5. la colonne de chars ;
6. le pont coupé en deux par un char ;
7. la route militaire en forêt, avec le convoi détruit ;
8. la base militaire.

#### Le bunker

Quatre étages reliés par un escalier rond, au centre. Marcher dans la volée fait changer
d'étage ; les infectés tout proches qui vous ont vu partir suivent 1 à 3 secondes après,
quatre au plus, jamais un tank.

| Étage | Lieu | Carte à y trouver |
|---|---|---|
| 0 | poste de contrôle | carte des quartiers |
| -1 | quartiers | carte du niveau technique |
| -2 | niveau technique | carte du laboratoire |
| -3 | laboratoire | l'antidote et la carte du monte-charge |

La première carte, celle qui ouvre le bunker, est dans la cour de la base.

#### Le retour

La carte du monte-charge mène, depuis le laboratoire, dans l'armurerie de la base, qui est aussi
un centre de sécurité sur alimentation de secours : fusils, munitions, grenades, gilets, soins et
écrans. Sean y voit les vagues se former dehors, s'enferme et prévient Steve qu'il passera par
les égouts ; Steve tente de l'en dissuader. La porte du nord reste verrouillée. Un escalier
descend dans les égouts, sept à huit minutes de traversée : un seul chemin, des lieux qui ne se
ressemblent pas (grand collecteur à deux passerelles, conduite étroite en lacets, salle des pompes
ronde, éboulement, station de dépollution abandonnée, citerne à piliers, quartiers des égoutiers,
déversoir en escalier, grande salle finale), un courant d'eau et des lampes à suivre, et 144
infectés. La sortie débouche dans un local de pompage à côté de la planque. Dans le local
technique, après la conduite, Steve dit qu'il a des hallucinations : Sean s'injecte l'adrénaline
expérimentale (le geste de la touche X, ralenti et flash compris, sans rien dépenser). En 7 secondes la musique monte, l'écran tremble, tout le noir disparaît et un
filtre rouge s'installe. Le soin, à la fin, rend la vue normale.
La musique est plus forte dehors qu'à l'intérieur ou dans les égouts.

Les corps qui jalonnent la carte ont du matériel juste à côté. **Une seule sauvegarde
automatique** : à la prise de l'antidote, une fois le calme revenu. Avant elle, mourir fait
reprendre au début du niveau ; la sauvegarde manuelle reste possible. Vous partez avec le P320 ; les autres armes se
prennent près des corps. **Vision nocturne** se décoche et **Percée** reste au choix ;
**Zombie** y est toujours actif et **Vagues** n'a aucun effet. Avec Percée, son délai remplace
le temps de Steve.

#### Sons d'ambiance d'ANTIDOTE

Des fonds sonores tirés du jeu : le vent sur toute la carte, des grillons au parking et en
forêt, l'eau au canal. Dans le bunker : ventilation aux étages 0, -1 et -2, frigo de la cuisine
au -1, groupes électrogènes au -2. Au -3, plus de ventilation : seulement des gouttes d'eau.
Un son de plein air s'arrête quand on entre dans un bâtiment, et l'inverse.

Ces sons ne changent rien à la discrétion : les infectés entendent le joueur comme avant.
Ils restent sous les grognements : de -40 LUFS au pied des groupes électrogènes à -50 pour
les autres, contre -25 environ pour un infecté au contact. Leur volume se règle avec
`config.audio.ambience` (0 les coupe, sauf les gouttes) et avec le volume d'ambiance du
jeu.

#### Sean pense à voix haute

L'histoire n'arrête plus la partie : à chaque étape, Sean dit ce qu'il voit et où aller, dans
le petit cadre du jeu, en haut à gauche. Il attend que plus aucun zombie éveillé ne soit près
de lui. Seule la dernière scène, dans la planque, arrête le jeu.

#### Steve à la radio

Steve appelle Sean quatre fois à l'aller : sur l'avenue avant l'hôpital, après le pont, sur la
route militaire et dans la cour de la base. Sa voix faiblit à chaque appel. Une fois
l'antidote trouvé, ils se parlent au centre de sécurité puis dans les égouts.

L'appel s'affiche dans le même cadre et avance seul : on garde le contrôle de Sean. Il attend qu'aucun infecté ne vous poursuive depuis trois secondes,
et ne se joue qu'une fois, même après une sauvegarde rechargée. Si vous atteignez le lieu
suivant avant qu'il n'arrive, il est abandonné. Réglages : `config.radio.enabled` (false
coupe les appels) et `config.radio.calm` (durée de calme, en secondes).

### La campagne SOURDINE

Trois chapitres, dans le groupe **Zombie** de **Load map**, qui s'enchaînent : les ruelles, puis le
métro et un hôpital, puis les sous-sols et le retour à la planque. Les cartes sont des cartes du jeu
retouchées au chargement. Steve, posté sur le toit de la planque, tire de lui-même quand un combat
s'engage ; vous pouvez aussi marquer trois cibles en les visant et les lui faire abattre (**K**),
**I** retirant les marques. Sous terre, sa radio ne passe plus. La campagne n'a pas été essayée en
entier dans le jeu.

### Les missions d'Intravenous 1 et 2 en mode zombie

Tant qu'il reste un zombie vivant, la mission ne donne plus d'indications : ni flèches ou marques au
sol, ni texte de début d'objectif, ni suivi à l'écran, ni liste d'objectifs en pause. Un message
prévient quand il en reste cinq ou moins, un autre quand la zone est nettoyée ; les flèches du jeu
reviennent alors. Si un zombie reste introuvable, elles reviennent après 3 minutes sans mort (cinq
zombies ou moins), 7 minutes sinon. Objectifs, progression et sauvegardes ne changent pas.
ANTIDOTE, SOURDINE, la Percée et les vagues gardent leurs repères.

### Le mode zombie

Au menu principal, le bouton **Mode zombie** (avant Options) allume le mode ; il devient
**Retour au jeu normal** pour l'éteindre. Le choix est gardé d'un lancement à l'autre.
Allumé, la campagne et toutes les cartes se jouent en zombies sans rien cocher, l'interface
passe au vert, le fond du menu et sa musique changent. La musique suit le réglage **Music
volume** des options : à 0, on ne l'entend pas. Éteint, le jeu est celui d'origine.

Une partie sauvegardée en mode zombie reste une partie zombie, même mode éteint. Pour garder
une campagne normale intacte, sauvegardez dans un autre emplacement pendant que le mode est
allumé.

### Les mutators

Les mutators sont indépendants et se combinent librement, sauf Breakthrough et Waves :

| Mutator | Effet |
|---|---|
| (mode zombie, bouton du menu) | Les ennemis du niveau deviennent des zombies et n'attaquent que s'ils vous repèrent. Nuages toxiques |
| Waves | Des vagues infinies de zombies, par petits groupes. Une vague spéciale sur cinq, un bonus au choix après chacune |
| Night vision | Noir complet hors de votre champ de vision, et lunettes de vision nocturne à batterie |
| Breakthrough (Percée) | Traverser la carte par une route infestée jusqu'à une sortie, avant que la horde arrive par derrière. Active aussi Zombie et remplace Waves |
| Infection | Les griffures et les projectiles fongiques vous infectent. Active aussi Zombie |
| Rising Dead (Morts qui se relèvent) | Un zombie tué sur quatre environ se relève, une seule fois. Active aussi Zombie |
| Katana | Mode zombie seulement : un katana en plus de vos autres armes, qui essouffle et s'ébrèche. Jamais coché d'avance |

Avec **Zombie**, le joueur, les civils, les alliés et les radios parlent des zombies au lieu
des gardes. Réglages : `config.talk`.

Avec **Zombie** (et sur ANTIDOTE), Sean ou Steve prend l'apparence d'un survivant : bandana,
foulard et lunettes, veste rapiécée, sac à dos avec couverture roulée, panneau routier en
épaulière, bras bandé. La tenue couvre aussi les images ajoutées par d'autres mods d'armes
(katana). Sur ANTIDOTE, seul Sean la porte. Deux autres styles existent (`secouriste`,
`ferrailleur`) : `painter.DEFAULT` dans `player_outfit_painter.lua`.

Sans mutator, le jeu est celui d'origine, sauf sur ANTIDOTE ; QUARANTAINE n'est qu'une map.

### La Percée

Aller de A (là où vous êtes) à B (une sortie) par une route infestée.

1. La sortie change à chaque partie. La flèche du jeu, verte, la montre ; la distance et le
   compte à rebours sont en haut de l'écran.
2. Trois ou quatre poches d'infectés attendent le long du chemin (moins s'il est court) :
   des endormis, des faux morts et quelques éveillés, posés hors de vue à mesure que vous
   avancez. Passez en silence, tirez (le bruit réveille les voisins) ou contournez.
3. Deux caches d'arme et de munitions sont posées à quelques pas du chemin.
4. Parfois, à mi-parcours, il faut **rétablir le courant** : restez 6 secondes sur place. Le
   bruit réveille et attire ; vous éloigner met l'action en pause sans rien perdre.
5. Le délai, de 30 à 240 secondes, tient compte du trajet, des poches, de l'équipement, des
   murs à escalader, de la batterie, de la difficulté et de votre rythme. Alertes à 60, 30
   et 10 s. Le temps écoulé ne fait pas perdre : la horde arrive **par derrière**, sans fin,
   et les dormeurs que vous avez dépassés se lèvent avec elle.
6. Restez 2 secondes à la sortie : un écran donne votre temps, vos éliminations et le
   meilleur temps de la carte. Seule la mort fait échouer.

Le mode ne valide jamais un niveau du jeu et n'écrit aucune sauvegarde. Si le départ est
fermé, la sortie peut demander d'escalader un mur ou d'enfoncer une porte. Sur quelques
cartes, aucune sortie n'est atteignable au début : un message le dit et la recherche
continue. Réglages : `config.escape`, la route dans `config.escape.route`, le courant dans
`config.escape.steps` (`max = 0` : jamais).

Sur les cartes du mod, **Infection** et **Morts qui se relèvent** sont cochés d'avance, comme
sur tout niveau choisi quand le mode zombie du menu est allumé. Ils se décochent.

Les zombies font **deux fois plus mal** dans toutes les difficultés : coups, projectiles,
explosions, morsures et boss (`config.zombieDamageFactor`).

### Repousser et plongeons

Certains coups de marcheurs et de sprinteurs venus **de face** s'annoncent par un cercle rouge
autour de vous et l'invite **[C] REPOUSSER** (votre touche du coup au corps
à corps ; X à la manette). À temps, l'ennemi est repoussé et tombe, vulnérable ; sinon le coup
part. Certains se jettent aussi **de loin** : cri, corps qui recule puis s'élance. Écartez-vous,
ou repoussez-les s'ils viennent de face. Raté ou repoussé, le plongeur reste à terre
un instant. Les attaques spéciales ne s'enchaînent pas : un seul assaillant à la fois, et un
répit après chaque coup reçu (`config.pace`). Réglages : `config.shove` (`scripts/shove.lua`).

### L'air toxique et le masque

En mode zombie, l'air est toxique. **Plus aucun HUD** (santé, lumière, bruit, armes, munitions,
compteurs, jauges, encarts et aides). Deux choses se lisent à l'écran : **le sang rouge des bords est
votre vie** (il grandit et avance vers le centre, puis gagne le bas) ; **le verre du masque est votre
air**. Il se fêle aux coups, de longues fissures le découpent en plaques décalées, des morceaux tombent
un peu après la moitié, et il reste béant quand le masque est détruit ou manque. La respiration devient de plus en plus difficile. Un masque de rechange rend un verre
neuf.

Le **filtre** s'use (environ 6 minutes au calme, deux fois plus vite en courant) : un souffle
court prévient, puis vous suffoquez. Des filtres de rechange attendent près du matériel et des
morts ; on les change avec la touche d'interaction (`config.gasmask.filter`).

**Courir** avec un masque fêlé consume l'air, d'autant plus vite qu'il est abîmé ; marcher ou
s'arrêter le refait ; à bout d'air, la santé baisse. **Un infecté abattu près de vous** éclabousse
le verre de son sang vert : il coule puis s'efface en quelques secondes. Rien ne se pose là où un morceau
manque ou pend, décroché : le sang longe le rebord du verre en descendant et s'amasse au plus bas. Un
masque neuf est propre.

| Masque | Effet, en plus des précédents |
|---|---|
| Étanche (au-dessus de 75 %) | Aucun |
| Fêlé | Silhouettes et voix qui n'existent pas, couleurs qui se dédoublent sur les bords |
| Fissuré (sous 50 %) | La vue et la visée tremblent ; un pochoir peint sur le sol, à pointe rouge, montre la direction du masque le plus proche |
| Prêt à céder (sous 30 %) | La santé baisse, de plus en plus vite, jusqu'à la mort |
| Détruit ou absent | 20 s pour en trouver un, puis vous étouffez (environ 12 s) |

Des masques de rechange sont posés près du matériel et des morts. Tout près, le jeu affiche « Changer
de masque » et sa touche d'interaction (E) : appuyez, le changement se voit et dure une seconde, et le
neuf vous protège aussitôt. Passer dessus ne prend rien, et tant que le vôtre est presque neuf (95 %),
rien n'est proposé. S'il n'y en a plus à portée quand vous en avez besoin, un autre apparaît ; entre deux vagues, ceux que vous avez pris reviennent. Soigner vos blessures ne
répare pas le masque. Réglages : `config.gasmask` (`scripts/gasmask.lua`).

### Le mutator Infection

On n'est pas infecté à la première griffure. Chaque coup contamine (griffure 9 points, tank
16, projectile 5, un seul coup compté toutes les 2,5 s) et l'infection se déclare à 100 : environ
12 griffures. Après 20 s sans coup, la contamination retombe de 4 points par minute. En mode
zombie, un liseré qui bat au bord de l'écran remplace la jauge.

**L'armure compte.** Neuve, la plaque arrête 25 % d'une morsure, le kevlar 45 %, plaque et kevlar
60 % ; abîmée, elle protège moins. Elle réduit d'autant la contamination des morsures et des
griffures (21 griffures pour être infecté en kevlar neuf). Chaque morsure l'use, jusqu'à la briser.
Les dégâts des griffures ne changent pas. Réglages : `config.armorGuard`.

**Une fois infecté, il n'y a plus de retour en arrière** : ni bandage, ni trousse, ni antidote.
Bandages et trousses soignent toujours les blessures. L'infection monte seule de 1,5 % par
minute (environ une heure jusqu'à 100 %), et chaque nouveau coup l'accélère un peu.

| Niveau | Effet, en plus des précédents |
|---|---|
| 25 % | Vous gémissez de temps en temps, et les zombies proches vous entendent |
| 50 % | Les bords de l'écran se voilent |
| 75 % | Vous courez moins vite (×0,88) |
| 100 % | Vous perdez lentement de la santé, jusqu'à un quart du maximum : l'infection seule ne tue pas |

Sur ANTIDOTE, l'antidote est pour Steve : il ne guérit pas Sean, même si la mission se termine
bien. Réglages : `config.infection`.

### Le mutator Morts qui se relèvent

Environ un zombie sur quatre, tué par balle, à la lame ou d'un coup, n'est pas vraiment
mort. Il reste au sol de 8 à 20 secondes, puis se relève une seule fois, avec la moitié de
sa santé, et vous prend en chasse.

- **Comment le voir venir** : un vrai mort ne propose jamais l'action « Achever », lui oui.
  Pendant ses 2,5 dernières secondes, il tressaille et râle.
- **Comment l'arrêter** : un tir visé, un coup ou « Achever », et il est mort pour de bon.
  Pour tirer sur un corps, le jeu demande de **viser** : clic droit maintenu, curseur sur le
  corps, qui s'allume en orange. Sans viser, la balle passe au-dessus. Vous
  pouvez aussi le porter ou le jeter dans une benne : il ne se relève pas dans vos bras, ni
  avant de vous avoir prévenu de nouveau une fois reposé.
- **Jamais** après une explosion, le feu, un égorgement ou un étranglement ; jamais un
  explosif ni un hurleur. Le jeu ne distingue pas les balles dans la tête.
- **Vagues et Percée** : il compte comme mort dès sa chute, et ne rapporte score et munitions
  qu'une fois. Relevé, il ne retient pas la fin de la vague. La horde de Percée lui garde sa
  place : elle ne dépasse jamais son plafond.
- **Carte ANTIDOTE** : trois ou quatre des corps posés sur la carte se relèvent aussi quand
  vous venez les fouiller, avec les mêmes signes. Jamais le premier, jamais dans un couloir
  sans issue ; leur matériel reste à prendre.

Un corps au sol dans une sauvegarde redevient, sans le mod, un ennemi assommé ordinaire.
Réglages : `config.rising`.

### Zombies à terre et faux morts

Un marcheur ou un sprinteur ne meurt pas d'une balle. La première coupe son attaque et le fait
reculer ; la seconde l'effondre, **vivant**. Au sol, seule sa tête remue : une balle de plus
l'achève, sinon il se relève après 5 à 8 secondes, avec la moitié de sa santé. Il se touche sur
tout le corps, sans viser. Tant qu'il n'est pas achevé, il compte comme vivant (score, munitions
et vague à sa mort seulement).

- Une explosion, le feu et la lame (katana, coup dans le dos) tuent comme avant. Un carreau
  d'arbalète ou une très grosse balle l'effondre d'un coup.
- Tank, lanceur, explosif, hurleur, boss et rampants meurent comme avant ; tourelles et tir de
  Steve gardent leurs dégâts.
- À terre, le corps reste immobile et **seule la tête remue**, de plus en plus vite avant qu'il se
  relève.
- **Le reconnaître** : des champignons clairs en éventail poussent sous un corps encore vivant et
  frémissent quand il va se relever ; autour d'un faux mort ils restent à moitié fermés et ternes ;
  achevé, ils s'affaissent et brunissent.
- **Coup de crosse** : la touche du corps à corps (C d'origine ; manette : X) le blesse et le garde
  au sol un instant ; le second coup le tue. S'il se relève blessé, une seule balle le recouche.
- **Achever au pied** : tout près, le jeu affiche « Achever » et sa touche d'interaction, comme sur
  un ennemi assommé. Le joueur l'écrase du pied, sans munition. Il ne se relève plus.
- **Faux morts** : quelques infectés couchés sont posés loin de vous, hors de vue. Ils se relèvent
  quand vous approchez, tirez près d'eux ou les touchez ; une seconde balle les achève. Ils ne
  retiennent jamais une fin de vague.

Réglages : `config.downed` et `config.fakeDead`. Pas encore essayé en jeu.

### La colonisation fongique

Les infectés portent des champignons (trois allures, stables par individu), qui gagnent aussi les
murs, les angles et les flaques de sang (`config.fungus`). Chaque type se reconnaît à sa posture, sa
démarche et son geste d'attaque.

- **Endormis dans le décor** : assis, adossés ou recroquevillés, ils respirent. Le contact, la
  course, un tir ou la lampe les réveillent (`config.slumber`, et dans les options).
- **Nids à spores** : au plus 5 par carte, contre un mur, entourés d'un nuage pâle. Dedans, le filtre
  s'use vite : sortez-en ou détruisez le nid. Six balles, le
  feu ou une explosion les détruisent (`config.nests`).
- **Air chargé** : près des amas, le filtre s'use jusqu'à 3,5 fois plus vite (`config.fungusAir`).
- **Mycélium** : marcher debout ou courir sur un tapis de filaments alerte les infectés proches ;
  accroupi ou très lent, on passe (`config.mycelium`).
- **Morts au mur** : quelques-uns se réveillent à votre approche et sortent en plusieurs temps (fissures,
  chute en avant, relevée) ; un tir ou un coup les dresse aussitôt (`config.wallWake`, désactivé pendant SOURDINE).
- **Cadavres** : ils se colonisent en quelques minutes ; marcher dessus lève des spores (`config.corpseRot`).
- **Feu** : un Molotov ou une grenade détruit colonies, tapis et nids, assainit l'air et attire les
  infectés (`config.colonyFire`).
- **Vieux infectés** : grands chapeaux, aveugles, rares. Immobile ou accroupi, ils vous ignorent ; ils
  entendent la course, les tirs et les portes (`config.elders`).
- **Lueur** : de petites touffes vert-bleu au pied des murs servent de repères dans le noir
  (`config.fungusGlow`).
- **Lumières** : froide dehors (`config.zoneMood` ; lueur rouge et faisceaux, coupés par défaut).

### La planque et Steve

À la sortie de la planque de SOURDINE, la toiture apparaît et Steve avance jusqu'au bord. Il tire de
lui-même sur les infectés proches de vous, debout puis à terre (`config.sniperAuto`). Pas de zombie ni
de champignon près de la planque.

### Toutes les maps

Les mutators agissent sur **toutes les maps**, campagne comprise. Pour rejouer
normalement, décochez-les puis rechargez le niveau.

> **Steam sous Linux** : si Steam demande « Launch Game with custom arguments… »,
> cliquez **Continue**. Si « Processing Vulkan shaders… » reste bloqué, cliquez **Skip**.

## 2. Les zombies

| Classe | Apparence | Santé | Vitesse | Coup | Cadence | Munitions laissées | Score |
|---|---|---:|---:|---:|---:|---|---:|
| Classique | Silhouette moyenne | ×1,00 | ×1,00 | 27 % | 1,0 s | 30 %, 4–6 | 100 |
| Sprinter | Mince, très pâle | ×0,55 | ×1,33 | 17 % | 0,65 s | 20 %, 3–5 | 150 |
| Tank | Grand (×1,35), sombre, plaques d'os | ×4,50 | ×0,45 | 85 % | 1,8 s | 100 %, 8–10 | 400 |
| Lanceur | Grappes de champignons sur le dos | ×0,85 | ×0,90 | 20 % | 1,2 s | 35 %, 4–6 | 200 |
| Explosif | Calciné, bras en croix, un cœur orange dans le dos | ×0,70 | ×1,15 | 17 % | 1,2 s | 50 %, 4–6 | 250 |
| Hurleur | Visage blanc, bouche noire, bras pâles rejetés en arrière | ×0,50 | ×1,05 | aucun | — | 50 %, 4–6 | 250 |

Les coups sont exprimés en part de la santé maximale du joueur, en difficulté Normal et avant
le bonus des vagues (voir « Difficulté et réglages »), dégâts doublés compris
(`config.zombieDamageFactor`). Avec Zombie, ils sont plus forts : 38 % pour un classique.

- **Classique** : dès la vague 1.
- **Sprinter** : dès la vague 1 (au moins 2 par vague).
- **Lanceur** : dès la vague 1 (12 % de la vague, 5 au plus). Il alterne son bras arraché
  (repoussé par les champignons) et une grappe de polypores, qui éclate en spores et laisse 2,5 s un
  tapis toxique. Un coup retire 34 % de santé, une seule fois par lancer. Il avance sur vous comme les
  autres et ne s'arrête que pour lancer : 1,6 s pour le bras (il le saisit, l'arrache, le brandit),
  0,85 s pour la grappe. Sa visée se fige juste avant : un pas de côté suffit.
- **Tank** : dès la vague 4, deux au plus par vague. Une fois sur trois, il explose en mourant.

- **Explosif** : le plus dangereux, donc rare et en fin de parcours. Dans un niveau, un ou deux au
  plus, loin du départ ; sur ANTIDOTE, quatre au dernier étage du bunker et deux avant la sortie des
  égouts. Par vagues, à partir de la 6e, un ou deux qui ferment la marche.
  - À 70 px de vous, il s'arrête, grince et gonfle : il explose 3,6 s après. Son sac
    rougit et se fend, il tremble, et des spores tombent au sol jusqu'où ira le souffle (130 px).
  - Touché par une balle, il ne tombe pas : il s'arrête, se prépare 2 s, puis explose. Tirez de loin,
    et reculez. Les balles suivantes n'y changent rien ; assommé par un projectile, il fait de même au sol.
  - Mêlée, katana, égorgement, étranglement ou tranquillisant le désamorcent, même mèche allumée ;
    une autre explosion ou le feu le font sauter aussitôt.
  - Il éclate en spores et en champignons, sans flamme (le nuage n'a pas d'effet de jeu).
  - En Normal et sans armure, l'explosion retire 80 % de votre santé de près, 67 % à 100 px et 27 % au bord. À pleine santé, elle ne tue jamais à elle seule. Elle blesse ou tue les zombies voisins.
    Les murs protègent. S'il explose de lui-même, il ne laisse ni score ni munitions.
- **Hurleur** : dès la vague 3, deux au plus à la fois, et rarement parmi les ennemis du
  niveau. Le plus fragile : il ne frappe jamais, il appelle les autres. Entre deux cris, il marche sur vous.
  - S'il vous voit à moins de 420 px, il s'arrête, inspire 1 s (des cercles se referment sur
    lui), puis hurle. Il recommence au plus toutes les 14 s.
  - Les zombies qui l'entendent (700 px, moins derrière un mur) viennent voir d'où vient le
    cri. Ils n'apprennent pas où vous êtes.
  - Abattez-le, assommez-le ou étranglez-le pendant qu'il inspire : il ne crie pas.

Chaque classe a son grognement. Les zombies calmes grognent moins souvent et moins fort.
Le volume monte quand un zombie approche et s'éteint avec la distance, à 700 px ou plus
selon la classe. On entend de quel côté il vient ; un mur ou une porte fermée l'étouffe.
Quatre grognements au plus à la fois, les plus proches. Volume général : `voiceVolume`
dans `config.audio`.

**Ennemis du niveau (mutator Zombie).** Ils gardent les rondes du jeu, en marchant. Ils
réagissent aussitôt, sans sursaut, ni soupçon, ni jauge de détection : un bruit les fait partir
à l'endroit **du bruit**, et vous entrevoir suffit à déclencher la chasse. Sur ANTIDOTE, une
approche discrète dans le dos laisse 1,2 s. Celui qui vous voit charge, seul : il ne prévient
personne, sauf le hurleur. Alerté par un bruit, il vous attaque dès que vous êtes devant lui, même dans
le noir, au lieu de finir sa route vers le bruit. S'il vous perd de vue, il court à votre dernière position connue,
puis reprend son repos.

**Zombies des vagues (mutator Waves).** Ceux qui arrivent courent droit vers vous.
Chaque vague se partage en trois groupes :

1. un tiers arrive de l'extérieur, par 2 à 4 ;
2. un tiers attend sur la map. Tant qu'un zombie vous voit, les plus proches se ruent
   sur vous, eux aussi par 2 à 4. Un tir proche les attire à l'endroit du bruit ;
3. un tiers reste immobile jusqu'à ce que chacun vous voie lui-même.

Tous vont droit sur vous et frappent dès qu'ils sont à portée : ni attente, ni contournement. Au
contact, ils se serrent côte à côte. Chaque zombie au contact vous ralentit un moment.

Les zombies endormis ne bloquent pas la fin d'une vague : ils restent sur place.

### La visière

La morsure ne dessine rien sur le verre : il plie et grince, l'image tremble, le cœur s'emballe.
L'infection, elle, s'y lit (veines, avec le mutator Infection). Le sang des infectés y coule. La batterie des lunettes se lit à la couleur de l'image et
à ses sons.

### Portes et barricades

Avec Zombie, une porte fermée retient les zombies en chasse : ils la frappent avec les bras
jusqu'à ce qu'elle cède, tournés vers elle. Ils n'ouvrent jamais une porte ; un battant qui les bloque est brisé et
traversé. Ils choisissent la porte sur leur chemin et renoncent si un passage plus court s'ouvre.
Devant une porte fermée, la touche **Interagir** du jeu y cloue une planche, trois par porte. Vous
récupérez les planches si vous rouvrez la porte vous-même.

**Aucune porte n'est incassable, et vous les ouvrez toutes** sans clé, sans carte d'accès et sans
crochetage. Celles dont une scène ou un objectif a besoin s'ouvrent au lieu d'être détruites.
ANTIDOTE et SOURDINE font exception : leurs portes fermées font le parcours, elles le restent.

**Trois coups au plus** ouvrent une porte, quel que soit le zombie ; **un tank l'ouvre du premier coup**.
Chaque planche clouée encaisse en plus.

- À plusieurs, chaque coup porte plus fort : +25 % par autre zombie à la porte, même s'il pousse
  derrière, jusqu'au double à cinq.
- 4 planches au départ, 8 au plus. Puis 2 par vague, ou une tous les 6 zombies tués sans Waves.
- Les planches ne sont pas enregistrées dans les sauvegardes. Réglages : `config.barricade`.
- Les portes sûres (coulissantes, à carte, de garage) cèdent aussi en trois coups. On n'y cloue pas
  de planches.
- Les fausses portes (hors service), les ascenseurs et la porte de la planque restent fermés.

### Bruit et rampants

Les infectés se taisent en approchant : leurs grognements s'entendent de loin et s'éteignent
près de vous (`config.audio.voiceHush`), où il ne reste que leurs pas, deux fois plus discrets
(`config.audio.footstepFactor`). Les cris d'attaque et les signaux de danger restent.
Un rampant se touche sur toute la longueur de son corps.


### Les boss

En Ravitaillement éloigné, un boss accompagne la vague 5, puis toutes les 10 vagues. Très résistants
aux balles, ils craignent le feu, et chacun laisse un butin à fouiller sur son cadavre. Réglages :
`config.bosses`.

| Boss | Ce qu'il fait | Comment le prendre |
|---|---|---|
| La Couveuse | Gonfle et pond trois sprinters ; après sa première ponte ou sous la moitié de sa santé, un nuage de spores brûlant l'enveloppe | Tirer dans ses poches d'œufs quand elle gonfle ; le feu chasse le nuage |
| Le Blindé | Les balles glissent sur sa carapace de face ; fendue, il vise puis charge | Le feu fend la carapace, qui se ressoude après 12 s sans flammes ; il est sonné après sa charge |
| L'Écorché | Bondit sur l'endroit marqué ; l'onde de sa retombée blesse et presse la horde | Sortir des deux cercles ; il reste planté 2 s |

Les deux boss de SOURDINE (Couveuse et Blindé) n'ont ni le nuage, ni la charge, ni la carapace qui
se ressoude.

## 3. Le noir, la vision nocturne et les nuages

Le noir et les lunettes viennent du mutator **Night vision**, les nuages du mutator
**Zombie**.

- Tout est noir sauf un cône devant vous, coupé par les murs, et un petit disque
  autour de vous.
- **Les lunettes ont une batterie**, allumée et pleine au départ. Elle tient 3 min, puis met
  33 s à se recharger, seulement lunettes éteintes. La touche de vision nocturne du jeu
  les allume et les éteint ; une jauge sous l'arme montre la charge.
- L'image va jusqu'aux bords de l'écran. Elle reste verte, puis vire à l'ambre sous 40 % de charge.
- Un son bref à l'allumage, à l'extinction, à batterie vide ou pleine et au refus d'allumage, un
  déclic par cran perdu ; rien en continu.
- Alerte à 25 %, image qui scintille sous 15 %. À 0 %, les lunettes se coupent et ne se
  rallument qu'à partir de 15 %. Coupez-les avant : vous les rallumez quand vous voulez.
- **Lunettes éteintes**, le cône ne garde qu'environ 13 % de sa lumière, et de moins en moins
  avec la distance : on devine à peine un zombie proche, et presque plus rien à 250 px.
- La batterie ne bouge pas en pause ni en cinématique. Elle est pleine après un
  chargement ou un recommencement.
- Les fortes lumières (lampadaires, phares) sont atténuées dans les lunettes. Réglage :
  `nvgGlare` dans `config.lua` (`slope` plus petit = plus sombre).
- Dans un conduit d'aération, vous ne voyez que le conduit et vos abords immédiats.
- Pendant une cinématique, les lunettes restent comme elles étaient : allumées, elles ne se
  coupent pas ; éteintes, le cône reste aussi sombre. Le noir reste aussi, même quand la caméra
  vous quitte. Seule la vue d'une caméra de surveillance que vous utilisez n'est pas masquée.
- Les nuages toxiques sont décoratifs. Dans le noir, on ne les voit que dans le cône.
- Avec le mod « Green Eyed Devil » (Workshop 3538629449), la vision nocturne
  fonctionne avec ou sans ses lunettes.

Réglages : `config.battery` (durées), `config.darkness` (`offNear` et `offFar` : plus grands =
moins sombre lunettes éteintes), `config.lighting` et `config.ambientOverlay`.

## 4. Les vagues

- Budget : `min(15 + 4,5 × vague, 180)`. Un tank coûte 4, les autres 1. La vague 1
  compte donc 19 zombies : 7 qui arrivent, 6 en attente, 6 immobiles.
- Zombies de la vague actifs en même temps : `min(15 + vague, 30)`.
- Arrivées par groupes de 2 à 4 du même côté, séparés de `max(5 ; 9 − 0,4 × vague)` s.
- Apparition à 500 px au moins du joueur ; 82 % des vagues viennent d'un même côté.
- Par vague : santé +3,5 % (max ×1,75), vitesse +1 % (max ×1,15), dégâts +2 % (max ×1,50).
- 15 s de préparation, 20 s d'accalmie entre deux vagues.
- Sécurité : si la fin de vague traîne 45 s sans aucune mort, la suite démarre quand
  même (« Des zombies rôdent encore »).

### Vagues spéciales

Toutes les 5 vagues, une vague spéciale est tirée au sort et annoncée 10 s avant, jamais deux
fois la même d'affilée :

- **Ruée** : que des sprinters, 36 au plus.
- **Brouillard** : on ne voit plus qu'à quelques pas.
- **Vague silencieuse** : aucun grognement.
- **Lunettes brouillées** : des parasites dans les lunettes, avec Night vision. Éteintes,
  elles ne sont plus brouillées.
- **Meute** : 3 à 5 tanks à la suite, à partir de la vague 10.

### Bonus

Après chaque vague, le jeu se met en pause et propose un bonus parmi trois. Souris, flèches
et Entrée, ou manette ; Échap ferme sans rien prendre. Les chiffres marchent sur le pavé
numérique : sous Proton, un clavier AZERTY perd les touches é, è, ç et à, donc le 2.

| Bonus | Effet, cumulable trois fois |
|---|---|
| Autonomie des lunettes | +25 % |
| Recharge des lunettes | +35 % |
| Rechargement des armes | −12 % de temps |
| Santé maximale | +15 |
| Bruit de pas | −20 % |
| Mêlée | +25 % de dégâts |

Premiers soins (+50 de santé) et munitions (réserves pleines) agissent tout de suite. Les
bonus durent jusqu'à la fin de la partie et ne sont jamais écrits dans votre sauvegarde.

Réglages : `config.specialWaves` et `config.bonus`.

## 5. Munitions

- **P320** : 18 cartouches chargées (chambre comprise) et 51 en réserve, le maximum.
- **Remington 870** à la vague 2 : 6 chargées et 6 en réserve, 25 au maximum.
- À chaque accalmie, un ravitaillement de 24 cartouches de pistolet, plus 6 de fusil
  une fois celui-ci débloqué. Il tombe à un endroit accessible à pied : une boîte par
  munition, à ramasser en passant dessus. Ce qui dépasse la réserve reste dedans.
- Les munitions au sol disparaissent après 45 s ; 24 lots au plus.
- Le katana est un mutator à cocher (**Katana**), sur toutes les cartes, en mode zombie seulement :
  il vient du mod « Katana » (Workshop 3489887638), sur la troisième touche d'arme, en plus des
  deux armes, et les gadgets avancent d'une touche. Sans ce mod, un couteau de lancer. Décoché, le
  mod ne donne aucune lame ; le corps à corps du jeu reste disponible. Une partie commencée quand
  il était donné d'office garde le sien.
- Ses limites (`config.katana`), sans aucune jauge :
  - **Souffle** : 0,8 s entre deux coups. Après 4 coups d'affilée Sean est essoufflé : 2 s entre deux
    coups, un geste plus lent, une respiration courte. Tout revient après 4 s sans frapper.
  - **Usure** : 80 dégâts neuve (ceux du mod « Katana »), 45 après 40 coups portés, et elle ne coupe
    presque plus de membres. Un tank, le Blindé, une porte ou un mur l'usent deux fois plus. La lame
    s'ébrèche dans la main et sonne plus sourd. Elle est neuve à chaque mission et toutes les 5 vagues ;
    une sauvegarde garde son usure.
  - **Lame coincée** : 15 % de chances sur un tank ou le Blindé. Il faut 1 s pour la dégager, presque
    sur place, sans frapper ni changer d'arme.
  - Le mod « Katana » n'a pas de parade : son fichier existe, mais il ne le charge jamais.
  - Choisi au menu comme arme principale, sans le mutator, il garde les règles de son mod.
- Sur ANTIDOTE, la mitrailleuse des égouts est le minigun du mod « Minigun » (Workshop
  3474052846) s'il est installé, sinon un AK-47. Ses réglages de puissance ne durent que la
  séquence.

## 6. HUD

Le HUD du mod n'apparaît que lorsqu'il sert : vague, zombies restants, endormis et
tanks en haut à gauche pendant le combat, messages courts au centre, alerte de
munitions basses près de l'arme. **En mode zombie, tout ceci est masqué**, comme le HUD du jeu
(`config.hud.zombie`) ; le reste de cette section vaut hors mode zombie.
S'y ajoutent la jauge des lunettes (Night vision), celle de l'infection (Infection), et le
compte à rebours avec la distance de l'étape ou de la sortie (Percée) ; la flèche du jeu
devient verte. L'écran de mort donne les vagues, le score, le temps, les éliminations par
classe et la graine de la partie.

`config.hud.overlay` permet de le garder affiché (`alwaysVisible`), de réduire les
animations (`reducedMotion`) ou d'agrandir le texte (`largeText`).

## 7. Difficulté et réglages

En mode Zombie, les réglages du mod et les touches des tourelles et des plans sont dans la section
**Dead Signal** d'Options > Commandes.

Les zombies suivent la difficulté choisie dans le jeu. Elle règle les coups au corps à corps,
la solidité des zombies et le butin :

| Difficulté du jeu | Coups au corps à corps | Santé des zombies | Chances de munitions |
|---|---|---|---|
| Easy | ×0,70 | ×0,80 | ×1,5 |
| Normal (défaut) | ×1,00 | ×1,00 | ×1,0 |
| Hard | ×1,25 | ×1,15 | ×0,85 |
| True | ×1,00 | ×1,30 | ×0,75 |
| Retro | ×1,00 | ×1,00 | ×1,0 |

Ce sont les multiplicateurs du mod. Le jeu ajoute les siens : en True les coups sont 1,5 fois
plus forts, en Retro 0,75 fois, et les projectiles comme les explosions suivent. Une difficulté
personnalisée compte comme Normal, et ses curseurs « Dégâts reçus », « Portée de vue des
ennemis » et de bruit s'appliquent aussi aux zombies du mod.

Les zombies sont sans armes : les modificateurs et options qui donnent ou changent les armes,
les radios et les rondes des ennemis ne les concernent pas. « Ennemis toujours en alerte » leur
retire tout délai de réaction, sans les faire quitter leur poste.

En campagne et sur ANTIDOTE, les infectés proches vous **traquent** : ils viennent au pas, puis courent
dès qu'ils vous voient (option « Infectés en traque » ; `config.hunt`). Seule l'allure
change selon l'espèce (`config.species`).

Tous les réglages sont dans **`files/scripts/config.lua`** ; la table ci-dessus est
`config.difficulty`.

Réglages courants : `config.waves` (nombre, rythme, tiers), `config.zombies` (classes),
`config.spitter` (lanceur), `config.exploder` (explosion), `config.screamer` (cri), `config.battery` (lunettes),
`config.escape` (Percée), `config.infection`, `config.armorGuard` (armure contre les morsures), `config.rising`, `config.barricade` (portes), `config.specialWaves`,
`config.bonus`, `config.audio` (voix), `config.darkness`
(largeur et portée du cône). Relancez le jeu après une modification.

## 8. Installation

**Fermez le jeu d'abord**, puis :

```bash
cd dead_signal && ./install.sh
```

Le script copie le mod dans `<jeu>/mods/dead_signal` et sauvegarde l'installation
précédente dans `_backups/mod_<date>/`. À la main : copiez `files/` et `preview.png`
dans ce dossier ; le jeu attend `mods/dead_signal/files/main.lua`.

## 9. Désinstallation et retour arrière

```bash
cd dead_signal && ./uninstall.sh
```

Pour revenir à une version précédente : fermez le jeu, lancez `./uninstall.sh`, puis
recopiez la sauvegarde :

```bash
cp -r "_backups/mod_<date>/dead_signal" "<jeu>/mods/"
```

Le mod ne modifie ni les fichiers du jeu, ni les campagnes, ni les autres mods.

**Vos sauvegardes.** Depuis la 0.7.1, une partie sauvegardée avec le mod se recharge aussi
sans lui : les zombies des vagues y redeviennent des ennemis ordinaires. Les sauvegardes
faites avec une version plus ancienne demandent de garder le mod installé ; celles
d'ANTIDOTE sans mutator ne se rechargent plus une fois le jeu relancé.

La carte ANTIDOTE a été refaite : ses anciennes sauvegardes ne sont plus valables, il faut
recommencer.

Depuis la 0.8.0, une sauvegarde rechargée rend aussi les munitions, la charge des lunettes et
l'infection du moment où elle a été faite.

## 10. Musique et sons

En mode zombie, la musique dépend du modificateur **Vision nocturne** :

- **coché** : une nappe angoissante, en boucle, pendant toute la partie ;
- **décoché** : le silence. Quand un infecté vous voit, une musique de tension monte ; elle retombe
  quand plus aucun ne vous poursuit.

Les deux entrent et sortent en fondu, et suivent le réglage **Music volume** du jeu. Volumes et durées :
`config.music`. Le menu du mode zombie a sa propre musique.

| Où | Morceau | Auteur | Licence |
| --- | --- | --- | --- |
| Vision nocturne | [Post Apocalyptic Wastelands](https://opengameart.org/node/79273) | Juhani Junkala | CC0 |
| Tension | [Dark Ambience Loop](https://opengameart.org/content/dark-ambience-loop) | Iwan Gabovitch, qubodup.net | CC-BY 3.0 |
| Menu | [Infestation in the Control Room](https://opengameart.org/content/ambience-pack-1-sci-fi-horror) | Joth | CC0 |

Le mod livre 180 fichiers OGG : ces 3 musiques, une couche grave pour le Tank (éteinte), une seconde de
silence et 175 effets et voix. La plupart des effets sont synthétisés par `tools/generate_audio.py` ;
les autres viennent de sources libres, citées avec leurs licences dans `LICENSES.md`.

Égouts d'ANTIDOTE : une musique de combat d'Intravenous 2 (`13_side_s4`, 4 min 42, en boucle), lue
chez le joueur et non copiée dans le mod. Elle suit le volume de la musique.

## 11. Limites connues

1. **Apparence liée au jeu installé.** Les zombies et la tenue du joueur sont peints au
   chargement à partir des images de votre jeu. Si une mise à jour du jeu les déplace ou
   si un autre mod les remplace, les zombies deviennent des ennemis teintés et le joueur
   garde son apparence d'origine.
   Les archives 0.8.0 et antérieures ne doivent pas être partagées : elles
   contenaient des images et une carte tirées d'autres œuvres.
2. **Pas de zombie rampant.** Le code en garde des traces, mais aucun n'apparaît.
3. **Tank** : son dessin est plus grand que sa zone touchable, qui reste celle d'un
   zombie normal. Un tir sur le bord du dessin peut passer à côté.
4. **Résistance aux interruptions** : les valeurs `staggerMult` ne sont pas appliquées,
   aucune fonction fiable n'ayant été trouvée dans le jeu.
5. **Munitions au sol** : les boîtes de ravitaillement sont visibles. Sur QUARANTAINE,
   les munitions laissées par les zombies ne sont pas dessinées et se ramassent en
   passant dessus. Sur les autres cartes, elles sont visibles et se ramassent avec la
   touche d'interaction, ou seules avec le mutator de ramassage automatique du jeu.
6. **Katana** : il vient du mod « Katana » (Workshop 3489887638), à installer à part ; le mod
   n'en copie rien. Sur un personnage à quatre cases de gadgets, la dernière case (chargeur)
   n'a plus de touche.
   **Mitrailleuse** : elle vient du mod « Minigun » (Workshop 3474052846), à installer à part.
   Retirer ce mod en cours de séquence laisse une partie sauvegardée avec une arme inconnue.
7. **Campagne** : transformer les ennemis d'un niveau scénarisé peut casser ses
   objectifs. Les civils ne sont pas transformés.
8. **Ralenti (slow motion)** : neutralisé pendant les parties du mod.
9. **Fermeture du jeu** : elle a parfois pris plus de 30 secondes. La cause n'est pas
   établie.
10. **Percée et sauvegarde** : recharger une sauvegarde relance la Percée, avec une nouvelle
    sortie et un nouveau délai. Les infectés sauvegardés reviennent : ni poches ni caches de plus.
11. **Nouvelle carte ANTIDOTE** : elle n'a pas été essayée dans le jeu, à une taille
    (500 × 500) qu'aucune carte officielle n'atteint.
12. **Étiquette « Unconscious »** : c'est celle du jeu pour un corps qui peut se relever
    (mutator Rising Dead). Elle le distingue d'un vrai mort.
13. **Désactivation en cours de partie** : redémarrez le jeu pour un retour complet à
    l'original, le moteur ne déchargeant pas les sons et sprites déjà chargés.

Ce qui a été réellement vérifié en jeu, et ce qui ne l'a pas été, est dans
`TEST_REPORT.md`. Les prochaines tâches possibles, classées, sont dans `IDEES.md`.

## 12. Développement

```bash
bash tools/tests/run_tests.sh          # tests Lua (LuaJIT 2.1)
bash tools/tests/test_packaging.sh     # installation et archives, sur copies
python3 tools/map_antidote/carte_quarantaine.py  # reconstruit QUARANTAINE et contrôle ses passages
python3 tools/map_antidote/carte_antidote.py   # reconstruit ANTIDOTE et contrôle son parcours (audit.py)
python3 tools/player_outfit.py DOSSIER # aperçu de la tenue du joueur, avant et après
python3 tools/apercu.py                # refait preview.png (lit le jeu extrait dans _reference/)
python3 tools/provenance.py            # origine de chaque ressource livrée
python3 tools/validate_assets.py       # images
python3 tools/validate_audio.py        # sons
./package.sh                           # archives dans ../dist/
python3 tools/verify_integration.py    # après install.sh et package.sh
```

LuaJIT est cherché dans `_reference/luajit-src/src/luajit` puis dans le PATH. Les outils
Python demandent Pillow et numpy, plus ffmpeg pour l'audio. Reconstruire les cartes et voir
les aperçus demande les fichiers locaux de `_reference/`, qui ne sont pas distribués.

```
files/
  main.lua, metadata        point d'entrée et métadonnées
  maps/                     QUARANTAINE, ANTIDOTE et leurs textes
  localization/             fr.lua, en.lua ; floors.lua, steve_timer.lua et zombie_talk.lua
  music/, sounds/           sons
  textures/                 effets, icônes, illustrations de l'introduction ; planches de zombies vides, remplies au chargement
  scripts/
    bootstrap.lua           déclare les deux maps et les mutators
    antidote.lua            règles d'ANTIDOTE (antidote_data.lua : classe des ennemis, grille du chemin)
    guide.lua               prochain point d'ANTIDOTE, flèche du jeu
    guide_hud.lua           nom du point et vue d'ensemble (touche M)
    floors.lua              étages du bunker, escalier et monte-charge
    far_sleep.lua           infectés endormis loin du joueur, hordes du retour
    intro.lua               écran d'introduction d'ANTIDOTE
    radio.lua               remarques de Sean et appels de Steve
    steve_timer.lua         les 20 minutes du retour
    map_repairs.lua         répare les portes des sauvegardes faites avant la 0.10.0
    zombie_talk.lua         cris de combat sur les zombies
    player_outfit.lua       pose et retire la tenue du joueur (player_outfit_painter.lua la peint)
    pixels.lua              lit et repose les pixels des images du jeu
    config.lua              tous les réglages
    controller.lua          relie le jeu et les modules ci-dessous
    wave_director.lua       vagues et répartition en tiers
    horde_ai.lua            réveil, course, place au contact, ralentissement
    zombie_ai.lua           détection des zombies bloqués
    zombie_types.lua        les six classes et leur apparence (zombie_painter.lua la peint)
    spitter.lua             lanceur (bras, grappes)
    exploder.lua            mèche et explosion des explosifs
    screamer.lua            préparation et cri des hurleurs
    escape.lua, escape_hud.lua  Percée : déroulé et affichage
    breakthrough.lua        Percée : poches, caches, horde par derrière
    escape_steps.lua        étape de la Percée
    exit_arrow.lua          flèche du jeu, en vert, vers l'étape ou la sortie
    infection.lua, infection_hud.lua  mutator Infection et sa jauge
    rising.lua              mutator Morts qui se relèvent
    barricade.lua           portes qui résistent et planches
    open_doors.lua          portes sans clé ni carte pour le joueur
    gasmask_swap.lua        animation du changement de masque
    visor_blood.lua, visor_flow.lua  sang vert sur la visière, et son trajet au bord du verre brisé
    mask_pointer.lua        repère peint au sol vers le masque ou le filtre le plus proche
    armor_guard.lua         l'armure du jeu contre les morsures et les griffures
    blade.lua, katana.lua   le katana en arme de plus ; son souffle, son usure, la lame coincée
    blade_notch.lua         la lame ébréchée, dessinée dans la main
    jump_watch.lua          relevé des infectés qui changent de place d'un coup
    special_waves.lua       vagues spéciales
    wave_bonus.lua, bonus_window.lua  bonus entre les vagues et leur fenêtre
    nvg_battery.lua         batterie des lunettes
    escape_time.lua         délai idéal de la Percée
    body_guard.lua          protection contre les positions invalides
    frame_probe.lua         relevé de fluidité, au journal et dans le compte rendu
    run_report.lua          compte rendu de partie dans mod_settings.cfg
    test_bench.lua          banc d'essai, chargé seulement en débogage
    death_effects.lua       explosion des tanks
    darkness.lua            noir et cône de vision
    lighting.lua            vision nocturne
    ambient_overlay.lua     nuages
    hud.lua, hud_overlay.lua  messages, écran de mort, HUD
    ammo_economy.lua, supply_drops.lua  munitions
    global_mode.lua         mode Zombie sur toutes les maps
    zombie_music.lua        la musique : nappe de nuit, ou silence puis tension
    audio_director.lua, asset_paths.lua, log.lua
tools/                      générateurs, validateurs, tests
```

### Compte rendu de partie

Le mod résume chaque partie dans `mod_settings.cfg`, le fichier du jeu pour les préférences
de mods : carte, mutators, durée, vague atteinte, fin et cause de la mort, zombies tués,
images par seconde selon le nombre de zombies, mémoire, et les 20 dernières fautes du mod.
Les dix dernières parties sont gardées. L'écriture a lieu à la mort, à la pause, au retour au
menu, au rechargement, et une fois par minute en jeu. Les préférences des autres mods sont
conservées. Rien ne va dans une sauvegarde ; `config.report.enabled = false` coupe tout.

```bash
python3 tools/rapport.py               # trois dernières parties, trois derniers plantages
python3 tools/rapport.py -n 10 -p 0    # dix parties, aucun plantage
python3 tools/rapport.py --dossier CHEMIN   # autre préfixe Proton, ou dossier intravenous2
```

Un mod ne peut lire ni la date ni la mémoire de Lua : les parties sont numérotées, et la
mémoire relevée est celle des images. Si le jeu tourne, `rapport.py` ajoute sa mémoire totale.
Une partie notée « non refermée » continue encore, ou le jeu s'est arrêté net.

### Banc d'essai

Pour vérifier une situation sans l'attendre. Absent d'une partie normale : il faut lancer le
jeu avec l'option `--debug`, ou mettre `config.debug = true`. Avec `--debug`, le jeu réagit
lui-même à d'autres touches : évitez L (écrit une sauvegarde) et F8 (fige les ennemis).

- **F3** ouvre la liste. Gauche et droite changent de page, un chiffre choisit, Échap ferme.
- **F2** note « bon » et **F4** « problème » dans le compte rendu, avec le nom de la situation.

| | Page 1 : zombies | Page 2 : vagues | Page 3 : états | Page 4 : joueur |
|---|---|---|---|---|
| 1 | normal | ruée | infection 25 % | munitions pleines |
| 2 | coureur | brouillard | infection 50 % | santé pleine |
| 3 | tank | silencieuse | infection 75 % | invulnérable (à cocher) |
| 4 | lanceur | parasites | infection 100 % | tuer tous les zombies |
| 5 | explosif | tanks | batterie 20 % | un mort se relève |
| 6 | hurleur | fenêtre de bonus | batterie 0 % | |
| 7 | groupe de 10 | ravitaillement | étape de Percée | |
| 8 | foule de 30 | retenir la vague suivante (à cocher) | sortie de Percée | |
| 9 | porte fermée, trois zombies derrière | | prochain appel radio d'ANTIDOTE | |

Une situation impossible (mutator absent, aucune porte…) affiche la raison. Les zombies posés
ne comptent pas dans la vague en cours.

## 13. Licences

Code : MIT. Origine et licence de chaque ressource : `LICENSES.md`.
