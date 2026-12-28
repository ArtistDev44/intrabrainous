"""Recit de la carte ANTIDOTE : textes, dialogues, objectifs et scenes. Francais et anglais ici, les autres langues du jeu dans langues.py."""
import re
from antidote.etages import ARMURERIE
try: from langues import TRADUCTIONS                 # {code du jeu: {cle: texte}} ; un texte absent s'affiche en anglais (_T du jeu)
except ImportError: TRADUCTIONS = {}
SEAN, STEVE = ("protag2", "portrait_sean"), ("protag", "portrait_steve2")       # noms et portraits du jeu
# --- Introduction : l'ecran de recit du jeu (NarrationBackground), image plein ecran et texte. files/scripts/intro.lua ---
# (image de scripts/story_painter.lua, [(qui parle, francais, anglais)]) ; None = Sean raconte.
INTRO = [
    ("ds_story_city", [
        (None, "La ville est tombée en trois semaines. L'armée a barré les avenues avec ses chars. Puis elle est tombée aussi.", "The city fell in three weeks. The army blocked the avenues with its tanks. Then the army fell too.")]),
    ("ds_story_home", [
        (None, "Steve et moi, on tient dans notre planque, l'ancien centre commercial. Portes fermées, pas un bruit.", "Steve and I are holding out in our hideout, the old mall. Doors shut, not a sound."),
        (None, "Hier, il est sorti chercher de quoi manger. Il en est revenu mordu.", "Yesterday he went out to find food. He came back bitten.")]),
    ("ds_story_bite", [
        (STEVE, "Sean... la morsure a viré au noir. Ça remonte dans l'épaule.", "Sean... the bite's gone black. It's climbing up my shoulder."),
        (SEAN, "Garde ton bras immobile. Ça avance vite : il n'y a pas de temps à perdre.", "Keep that arm still. It's spreading fast: there's no time to lose."),
        (STEVE, "Le bunker militaire, de l'autre côté du canal. Leur labo testait un antidote. La radio en parlait avant de se taire.", "The military bunker, across the canal. Their lab was testing an antidote. The radio talked about it before it went dead.")]),
    ("ds_story_leave", [
        (SEAN, "Pas le temps de préparer un plan. Tout droit : le centre-ville, le barrage de l'armée, le pont, le bunker.", "No time to make a plan. Straight ahead: downtown, the army roadblock, the bridge, the bunker."),
        (STEVE, "Les soldats sont morts l'arme à la main : sers-toi. Et reviens par la même route : c'est la seule que je connais.", "Those soldiers died with their guns in hand: help yourself. And come back by the same road: it's the only one I know."),
        (STEVE, "Si je ne réponds plus quand tu rentres... reste loin de moi.", "If I don't answer when you get back... stay away from me."),
        (SEAN, "Verrouille derrière moi. Je reviens avec l'antidote.", "Lock up behind me. I'll be back with the antidote.")]),
]
# --- La fin heureuse : le meme ecran de recit, apres le soin et avant l'ecran de victoire du jeu. files/scripts/ending.lua ---
FIN = [
    ("ds_end_rest", [
        (None, "Au petit matin, la fièvre est tombée. Les veines noires reculent.", "By early morning the fever broke. The black veins are fading.")]),
    ("ds_end_dawn", [
        (None, "La radio a répondu : une base militaire nous attend. Bientôt, nous leur montrerons l'antidote.", "The radio answered: a military base is waiting for us. Soon we'll show them the antidote.")]),
]
# --- Ce que disent Sean et Steve pendant la partie. Le jeu ne s'arrete jamais : petit cadre en haut a gauche, au calme seulement (radio.lua). ---
# {scene du jeu, muette, qui note le passage : repliques}. Seule la derniere scene passee compte : une remarque depassee n'est plus dite.
# Une remarque peut attendre la fin d'un combat : elle ne decrit que ce qui reste vrai apres (lieux, directions), jamais un infecte ni un objet encore la.
PENSEES = {
    "ds_intro": [(STEVE, "Suis la route vers l'est. Ni bruit ni lumière : ça les attire.", "Follow the road east. No noise, no light: that's what draws them."), (SEAN, "Avec cette tenue, ils auront du mal à me mordre. Tiens bon, je reviens.", "They'll have a hard time biting through this gear. Hang on, I'll be back.")],
    "ds_carambolage": [(SEAN, "Un carambolage ferme la rue. La route continue par l'avenue, au nord. Ou je me faufile entre les voitures, vers l'est.", "A pile-up closed the street. The road goes on up the avenue, north. Or I squeeze between the cars, east.")],
    "ds_centre": [(SEAN, "Le centre-ville. La rue file à l'est, jusqu'à l'avenue du pont. Si ça tourne mal, je coupe par les immeubles.", "Downtown. The street runs east, to the avenue with the bridge. If it goes bad, I cut through the buildings.")],
    "ds_barrage": [(SEAN, "Le barrage de l'armée. Ils avaient des chars, et ça n'a pas suffi. Les soldats sont tombés avec leurs armes.", "The army roadblock. They had tanks, and it wasn't enough. The soldiers fell with their weapons.")],
    "ds_pont": [(SEAN, "Le pont. Après le canal, la route monte jusqu'au camp de l'armée.", "The bridge. Past the canal, the road leads up to the army camp.")],
    "ds_camp": [(SEAN, "Le camp de l'armée. Ils gardaient leurs meilleures armes ici. La route du bunker part vers l'est, jusqu'au portail de la base.", "The army camp. They kept their best weapons here. The bunker road heads east, to the base gate.")],
    "ds_perimetre": [(SEAN, "Le périmètre est tombé. Le bunker ne s'ouvre qu'avec une carte. Les soldats devaient en garder une au baraquement, au nord de la cour.", "The perimeter has fallen. The bunker only opens with an access card. The soldiers must have kept one in the barracks, north of the yard.")],
    "ds_bunker": [(SEAN, "Trois niveaux en dessous : les quartiers, la technique, puis le laboratoire. L'antidote sera tout au fond.", "Three levels below: living quarters, technical, then the laboratory. The antidote will be at the very bottom.")],
    "ds_niveau3": [(SEAN, "Ils se sont enfermés ici avec leurs malades. L'antidote ne doit plus être loin.", "They locked themselves in here with their sick. The antidote can't be far now.")],
    "ds_antidote": [
        (SEAN, "Une dose, encore scellée. C'est bien l'antidote.", "One dose, still sealed. This is the antidote."),
        (SEAN, "Et une carte d'évacuation. Elle ouvre le monte-charge du laboratoire : il monte directement dans l'armurerie, hors du bunker.", "And an evacuation card. It opens the laboratory's freight elevator: it goes straight up into the armory, outside the bunker."),
        (SEAN, "Tiens bon, Steve. Vingt minutes, pas plus : j'arrive.", "Hang on, Steve. Twenty minutes, no more: I'm coming."),
    ],
    "ds_station": [(SEAN, "Une station de dépollution, abandonnée. Je suis le courant : la sortie est au bout.", "A water treatment station, abandoned. I follow the current: the way out is at the end.")],
    "ds_pompage": [(SEAN, "Le local de pompage, au bord du parking. La porte sud, et la planque est juste en face.", "The pump house, at the edge of the car park. Out the south door, and the hideout is right across.")],
    "ds_retour": [(SEAN, "La planque, enfin. Steve est juste de l'autre côté de la porte. Tiens bon.", "The hideout, at last. Steve's right on the other side of the door. Hang on.")],
}
# --- Les deux scenes qui arretent la partie : le centre de securite (puis la marche vers les egouts), et la fin au chevet de Steve ---
SCENES = {
    "ds_securite": [
        (SEAN, "Steve, c'est Sean. J'ai l'antidote. Des vagues se forment dehors : je me suis enfermé. Je passe par les égouts.", "Steve, it's Sean. I have the antidote. Waves are building outside: I've locked myself in. I'm taking the sewers."),
        (STEVE, "Non, pas les égouts... Reste enfermé, attends que la vague se dissipe. Tant pis pour moi.", "No, not the sewers... Stay locked in, wait for the wave to pass. Never mind me."),
        (SEAN, "Pas question. Tiens bon.", "No way. Hang on."),
    ],
    # dites dans la meme scene que ds_securite, a la suite : sans scene ni declencheur a leur nom
    "ds_hallucinations": [
        (STEVE, "Sean... les murs bougent. Je vois des gens qui ne sont pas là. Ça commence.", "Sean... the walls are moving. I'm seeing people who aren't there. It's starting."),
        (SEAN, "Des hallucinations : le virus a atteint ton cerveau. Je n'ai plus le temps d'attendre. Je prends la mitrailleuse et je descends.", "Hallucinations: the virus has reached your brain. No more time to wait. I'm taking the machine gun and going down."),
        (SEAN, "Et l'adrénaline expérimentale, maintenant. Je vais voir rouge, mon cœur va cogner, mais rien ne m'arrêtera. Tiens bon.", "And the experimental adrenaline, now. I'll see red, my heart will pound, but nothing is going to stop me. Hang on."),
    ],
    "ds_soin": [
        (SEAN, "Steve ! Donne-moi ton bras, vite.", "Steve! Give me your arm, quick."),
        (STEVE, "Tu l'as... vraiment trouvé ?", "You really... found it?"),
        (SEAN, "Une seule dose. Elle est pour toi.", "Just one dose. It's yours."),
        (STEVE, "La brûlure recule. Je sens de nouveau mes doigts.", "The burning is fading. I can feel my fingers again."),
        (SEAN, "Repose-toi. Ensuite, on cherchera comment en fabriquer d'autres.", "Get some rest. Then we'll figure out how to make more."),
    ],
}
# --- Steve a la radio : {appel: (lieu en cases x0, y0, x1, y1, replique apres l'antidote ?, repliques)}, dans l'ordre du chemin ---
# Joues par files/scripts/radio.lua dans le petit cadre du jeu (dialogue_mobile), sans arreter le joueur, dans des endroits calmes (audit.py).
RADIO = {
    "ds_radio_rue": ((333, 353, 336, 358), False, [
        (STEVE, "Sean ? J'ai rallumé le talkie-walkie. Tu m'entends ?", "Sean? I switched the walkie-talkie back on. Can you hear me?"),
        (SEAN, "Je t'entends. Garde tes forces.", "I hear you. Save your strength.")]),
    "ds_radio_pont": ((192, 176, 209, 184), False, [
        (STEVE, "Tu es loin ? Je ne sens plus ma main.", "Are you far? I can't feel my hand anymore."),
        (SEAN, "J'ai passé le pont.", "I'm across the bridge.")]),
    "ds_radio_route": ((300, 159, 308, 177), False, [
        (STEVE, "J'ai froid... Continue de parler...", "I'm cold... Keep talking..."),
        (SEAN, "Je vois la route du bunker. Reste éveillé.", "I can see the bunker road. Stay awake.")]),
    "ds_radio_bunker": ((110, 48, 118, 67), False, [
        (STEVE, "Sean... Je suis... encore là...", "Sean... I'm... still here...")]),
}
BUTS = [("ds_but_bunker", "Rejoindre le bunker militaire, de l'autre côté du canal", "Reach the military bunker, across the canal"),
        ("ds_but_niveau3", "Descendre au niveau 3 du bunker", "Go down to level 3 of the bunker"),
        ("ds_but_antidote", "Trouver l'antidote dans le laboratoire", "Find the antidote in the laboratory"),
        ("ds_but_steve", "Rapporter l'antidote à Steve", "Bring the antidote back to Steve")]
# _min : le jeu dit deja « carte d'acces ${keycard} » devant une porte fermee (NO_KEYCARD_DIALOGUE_SPECIFIC, player_context.lua:42)
TEXTES = [("ds_antidote_item", "Antidote", "Antidote"),
          ("ds_carte_acces", "Carte d'accès au bunker", "Bunker access card"), ("ds_carte_acces_min", "du bunker", "bunker"),
          ("ds_carte_quartiers", "Carte des quartiers", "Living quarters card"), ("ds_carte_quartiers_min", "des quartiers", "living quarters"),
          ("ds_carte_technique", "Carte du niveau technique", "Technical level card"), ("ds_carte_technique_min", "du niveau technique", "technical level"),
          ("ds_carte_labo", "Carte du laboratoire", "Laboratory card"), ("ds_carte_labo_min", "du laboratoire", "laboratory"),
          ("ds_carte_evacuation", "Carte du monte-charge", "Freight elevator card"), ("ds_carte_evacuation_min", "du monte-charge", "freight elevator"),
          ("ds_carte_blindage", "Verrouillage de sécurité", "Security lockdown"), ("ds_carte_blindage_min", "de verrouillage", "lockdown"),
          ("antidote_NAME", "ANTIDOTE", "ANTIDOTE"), ("antidote_TIMELINE", "", ""),
          ("antidote_DESCRIPTION", "Steve a été mordu. Quittez votre planque, un ancien centre commercial, et traversez toute la ville, par la route ou par les ruelles. Passez le barrage de l'armée et le pont, puis trouvez l'antidote au fond du bunker militaire. Une grande carte, sans vagues. Le temps presse : une fois l'antidote en main, vous aurez 20 minutes pour le rapporter à Steve.",
           "Steve has been bitten. Leave your hideout, an old mall, and cross the whole city, by the road or through the alleys. Get past the army roadblock and the bridge, then find the antidote at the bottom of the military bunker. A large map, no waves. Time is short: once you have the antidote, you will have 20 minutes to bring it back to Steve.")]

def premier(c): return "ds_depart" if c == "ds_intro" else c           # repliques dites apres la scene c : ds_intro_1... sont les textes de l'ecran de recit


def _ecrans(pages, nom): return [(image, qui, "%s_%d" % (nom, n + 1), fr, en) for n, (image, (qui, fr, en)) in enumerate((image, r) for image, l in pages for r in l)]
RECIT = _ecrans(INTRO, "ds_intro")
EPILOGUE = _ecrans(FIN, "ds_fin")
PARLES = [*((c, l) for c, l in SCENES.items()), *((premier(c), l) for c, l in PENSEES.items()), *((c, r[2]) for c, r in RADIO.items())]
DIALOGUES = [{"MAP": True, "id": "%s_%d" % (c, i + 1), "nameID": qui[0], "image": qui[1], "text": en, "textKey": "%s_%d" % (c, i + 1), "oneTime": True, "savefilesOnShow": False,
              "nextQuestion": "%s_%d" % (c, i + 2) if i + 1 < len(l) else ""} for c, l in PARLES for i, (qui, fr, en) in enumerate(l)]


def duree(texte):
    """Secondes d'une replique dans le petit cadre du jeu : 25 signes/s, 0,7 s apres . ! ? suivis d'une espace, puis 1,5 s (text_spooler.lua, dialogue_box_small.lua)."""
    return len(texte) / 25 + .7 * len(re.findall(r"[.!?](?= )", texte)) + 1.5


def portee(cle, repliques, course=90):
    """Pixels courus pendant qu'on dit cle_1, cle_2..., dans la langue la plus longue."""
    langues = [[r[1] for r in repliques], [r[2] for r in repliques], *([t.get("%s_%d" % (cle, i + 1), r[2]) for i, r in enumerate(repliques)] for t in TRADUCTIONS.values())]
    return round(course * max(sum(map(duree, l)) for l in langues))


LIEU = "id = '%s_1', x0 = %d, y0 = %d, x1 = %d, y1 = %d"
def radio_lua(): return "{\n" + "".join("\t\t{ " + LIEU % (c, *(v * 16 for v in lieu)) + (", back = true" if retour else "") + " },\n" for c, (lieu, retour, _) in RADIO.items()) + "\t}"
def pensees_lua(C):
    """ds_antidote n'a pas de zone : la scene demarre quand on prend l'antidote."""
    a = C.obj["objective_pickup"][0]; lieux = {z["cutsceneID"]: (z["x"], z["y"], z["x"] + z["w"], z["y"] + z["h"]) for z in C.obj["cutscene_trigger"]}; lieux["ds_antidote"] = (a["x"], a["y"]) * 2
    return "{\n" + "".join("\t\t{ scene = '%s', " % c + LIEU % (premier(c), *lieux[c]) + " },\n" for c in PENSEES) + "\t}"


def recit_lua(ecrans=RECIT): return "{\n" + "".join("\t\t{ image = '%s', key = '%s' },\n" % (image, cle) for image, _, cle, _, _ in ecrans) + "\t}"
def fin_lua(): return recit_lua(EPILOGUE)


def OBJECTIFS(objet):
    def t(i, **k): return {"startStringText": BUTS[i][2], "startStringLocKey": BUTS[i][0], "trackProgress": False, "trackStringText": BUTS[i][2], "trackStringLocKey": BUTS[i][0], "cutsceneOnFinish": "", "actionBlacklist": {}, "actionUnblacklist": {}, **k}
    return [t(0, id="trigger_area", objectID="ds_zone_bunker"), t(1, id="trigger_area", objectID="ds_zone_niveau3"),
            t(2, id="take_objective_item", objectid=objet, cutsceneOnFinish="ds_antidote"), t(3, id="finish_cutscene", cutsceneID="ds_soin")]


def cinematiques(vues, mitrailleuse, haut, bas):
    """Une scene sans action finit d'elle-meme en une image : elle ne cache rien, n'arrete personne, et le jeu retient qu'elle est passee (cutscene_part.lua, update).
    vues : les points de la camera de secours (antidote/siege.py), en px. mitrailleuse : id de l'arme posee ; haut, bas : points de la marche dans
    l'armurerie puis les egouts, en px (antidote/etages.py)."""
    muette = lambda c, *a: {"id": c, "entryTime": 1, "parts": [{"actions": list(a)}]}
    # une seule fleche, posee ici devant la planque ; files/scripts/guide.lua l'adopte et la deplace le long de la route
    repere = {"id": "mark_position", "entityID": "ds_repere_route", "fadeDistance": 60, "markerDuration": -1, "countForFinish": True}
    pause = {"actions": [{"id": "wait", "waitPeriod": .3, "countForFinish": True}, {"id": "center_camera_on_player", "snap": False, "countForFinish": False}]}
    tourne = {"actions": [{"id": "face_actor", "actorID": "", "player": True, "faceTarget": "steve", "countForFinish": False}, {"id": "face_actor", "actorID": "steve", "faceTarget": "", "facePlayer": True, "countForFinish": False}, {"id": "wait", "waitPeriod": .6, "countForFinish": True}]}
    parle = {"actions": [{"id": "dialogue_action", "dialogueID": "ds_soin_1", "countForFinish": True}]}
    sortie = {"actions": [{"id": "enable_extraction", "entityID": "extraction_area_u_1", "countForFinish": True}]}
    # le centre de securite : la camera de secours montre la cour, suit la horde jusqu'a la porte blindee, puis revient. La porte reste
    # fermee d'un bout a l'autre ; files/scripts/armory_siege.lua fait marcher les infectes et leur interdit de l'ouvrir.
    cour, approche, porte = vues
    camera = lambda p: {"id": "move_camera_action", "coords": [p[0], p[1]], "countForFinish": True, "approachSpeed": 64}
    attendre = lambda s: {"id": "wait", "waitPeriod": s, "countForFinish": True}
    dire = lambda d: {"actions": [{"id": "dialogue_action", "dialogueID": d, "countForFinish": True}]}
    centrer = lambda snap: {"id": "center_camera_on_player", "snap": snap, "countForFinish": False}
    vitesse = 100                                       # un pas decide ; au-dela de 120 le jeu passe a la course
    # Sean marche d'un point a l'autre, la camera avec lui. walk_action deplace par setPos : rien ne le retient ; passee, la scene le pose au bout
    def pas(a, b): return {"actions": [{"id": "walk_action", "player": True, "actorID": "", "coords": [*a, *b], "approachSpeed": vitesse, "countForFinish": True},
                                       {**camera(b), "approachSpeed": vitesse, "countForFinish": False}]}
    # Sean peut declencher la scene a plusieurs cases du depart de la marche : walk_action l'y poserait d'un coup, a vue. Fondu au noir d'abord.
    marche = [{"actions": [{"id": "screen_fade", "setViewOnFinish": False, "countForFinish": True}]},
              {"actions": [{"id": "snap_actor", "player": True, "actorID": "", "pos": list(haut[0]), "countForFinish": True}, centrer(True)]},
              pas(haut[0], haut[1]), {"actions": [{"id": "remove_object", "objectID": mitrailleuse, "countForFinish": True}, attendre(1.2)]},
              pas(haut[1], haut[2]), pas(haut[2], haut[3]),
              {"actions": [{"id": "screen_fade", "setViewOnFinish": False, "countForFinish": True}]},
              {"actions": [{"id": "snap_actor", "player": True, "actorID": "", "pos": list(bas[0]), "countForFinish": True}, centrer(True)]},
              {"actions": [attendre(.6)]}, *[pas(a, b) for a, b in zip(bas, bas[1:])], {"actions": [centrer(False)]}]
    ecrans = {"id": "ds_securite", "entryTime": 1, "parts": [
        {"actions": [camera(cour)]},
        {"actions": [attendre(2.5)]},
        {"actions": [camera(approche)]},
        {"actions": [attendre(2.5)]},
        {"actions": [camera(porte)]},
        {"actions": [attendre(1.5), {"id": "play_sound", "sound": "elevator_door_close", "centerOnPlayer": True, "pos": [0, 0], "countForFinish": True}]},
        {"actions": [{"id": "center_camera_on_player", "snap": False, "countForFinish": False}]},
        dire("ds_securite_1"), {"actions": [attendre(.8)]}, dire("ds_hallucinations_1"), *marche]}
    return [muette(c, *([repere] if c == "ds_intro" else [])) for c in PENSEES] + [ecrans, {"id": "ds_soin", "entryTime": 1, "parts": [pause, tourne, parle, sortie]}]


def localisation():
    q = lambda v: "'" + v.replace("\\", "\\\\").replace("'", "\\'") + "'"
    noms = {"ru": ("Шон", "Стив"), "cn": ("肖恩", "史蒂夫"), "cns": ("肖恩", "史蒂夫"), "jp": ("ショーン", "スティーブ"), "kr": ("숀", "스티브")}; signe = {"fr": " : ", "cn": "：", "cns": "：", "jp": "："}      # noms : ceux du jeu dans cette langue
    parle = {cle: (SEAN, STEVE).index(qui) for _, qui, cle, _, _ in RECIT + EPILOGUE if qui}; devant = lambda code, cle: noms.get(code, ("Sean", "Steve"))[parle[cle]] + signe.get(code, ": ") if cle in parle else ""      # l'ecran de recit n'affiche pas qui parle
    l = [r[2:] for r in RECIT + EPILOGUE] + [("%s_%d" % (c, i + 1), fr, en) for c, v in PARLES for i, (_, fr, en) in enumerate(v)] + BUTS + TEXTES
    langues = {"en": {t[0]: t[2] for t in l}, "fr": {t[0]: t[1] for t in l}, **TRADUCTIONS}; o = "-- DEAD SIGNAL — textes de la carte ANTIDOTE, par langue du jeu. Généré par tools/map_antidote/recit.py.\n"
    for code, textes in langues.items():
        o += "translation.addBulk('%s', {\n" % code + "".join("\t%s = %s,\n" % (t[0], q(devant(code, t[0]) + textes[t[0]])) for t in l if t[0] in textes) + "})\n"
    return o
