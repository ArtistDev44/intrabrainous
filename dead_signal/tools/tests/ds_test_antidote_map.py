"""Carte ANTIDOTE : structure lisible par le jeu, references internes et textes presents."""
import json, os, re, sys, unittest
ICI = os.path.dirname(os.path.abspath(__file__)); MOD = os.path.join(ICI, "..", "..", "files"); REF = os.path.join(ICI, "..", "..", "..", "_reference")
sys.dont_write_bytecode = True; sys.path.insert(0, os.path.join(REF, "tools"))
try: from bitser_py import load_gdsmap
except ImportError: load_gdsmap = None


@unittest.skipUnless(load_gdsmap, "lecteur de cartes local absent")
class CarteAntidote(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.m = load_gdsmap(os.path.join(MOD, "maps", "antidote.gdsmap")); cls.obj = {g["class"]: g["data"] for g in cls.m["objects"]}; cls.npc = {g["class"]: g["data"] for g in cls.m["npcs"]}
        cls.ids = {d["id"] for l in [*cls.obj.values(), *cls.npc.values()] for d in l}; cls.loc = open(os.path.join(MOD, "maps", "antidote_localization.lua"), encoding="utf-8").read(); cls.langues = cls.loc.count("translation.addBulk(")

    def test_dimensions_et_index(self):
        W, H = self.m["width"], self.m["height"]
        for i, _ in self.m["tiles"] + self.m["walls"]:
            self.assertTrue(1 <= i % (W + 1) <= W and 1 <= i // (W + 1) <= H, i)
        self.assertEqual(len(self.m["soundEffectGrid"]), (W * H - 1) * 2)

    def test_listes_lues_sans_verification_par_le_jeu(self):
        """vents.routes absent : plantage au chargement (6616:268, 2026-12-24)."""
        v = self.m["vents"]; self.assertIn("routes", v); self.assertEqual(v["routeCount"], len(v["routes"]))
        for c in ("idlePatrolController", "alertPatrolController"): self.assertIn("routes", self.m[c])

    def test_liste_d_ennemis_presente_sur_les_deux_cartes(self):
        """npcs absent : plantage en difficulté personnalisée (40795:676, 2026-12-23)."""
        quarantaine = load_gdsmap(os.path.join(MOD, "maps", "quarantine.gdsmap"))
        for carte in (self.m, quarantaine): self.assertIsInstance(carte["npcs"], (list, dict))

    def test_identifiants_uniques(self):
        n = sum(len(l) for l in [*self.obj.values(), *self.npc.values()]); self.assertEqual(n, len(self.ids))
        smi = [d["SMI"] for l in self.obj.values() for d in l]; self.assertEqual(len(smi), len(set(smi)))

    def test_depart_en_bas_a_gauche_bunker_en_haut_a_gauche_antidote_au_fond(self):
        """BUNKER.md : entree du bunker a l'ouest de K9 ; les etages -1 a -3 sont poses dans les zones vides, l'antidote au plus profond."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        from antidote.etages import ENTREE, etage_de
        W, H = self.m["width"], self.m["height"]; s, a = self.obj["player_spawn"][0], self.obj["objective_pickup"][0]
        self.assertTrue(s["x"] < W * 16 * .25 and s["y"] > H * 16 * .75); self.assertTrue(ENTREE[0] < W * .25 and ENTREE[1] < H * .25)
        self.assertEqual(etage_de(a["x"] / 16, a["y"] / 16), 3)

    def test_aucune_apparition_programmee(self):
        """PLAN_500.md : environ 230 dehors ; BUNKER.md : environ 120 dans le bunker et 74 dans les hordes du retour (dont les vagues de la cour K9)."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        import carte_antidote; from antidote.etages import etage_de
        self.assertFalse({"npc_spawn"} & set(self.obj)); self.assertEqual(len(self.npc["steve_dummy"]), 1)
        attente = {i for _, _, places in carte_antidote.C.hordes for i in places}; libres = [d for d in self.npc["goon"] if d["id"] not in attente]; dedans = sum(etage_de(d["x"] / 16, d["y"] / 16) is not None for d in libres)
        import audit; egouts = sum(audit.lieu(d["x"] / 16, d["y"] / 16) == "egouts" for d in libres); self.assertTrue(115 <= egouts <= 160, egouts)
        self.assertEqual(len(attente), 74); self.assertTrue(110 <= dedans <= 135, dedans); self.assertTrue(200 <= len(libres) - dedans - egouts <= 300, len(libres) - dedans - egouts)

    def test_chaque_ennemi_a_sa_classe(self):
        lua = open(os.path.join(MOD, "scripts", "antidote_data.lua"), encoding="utf-8").read(); self.assertEqual({d["id"] for d in self.npc["goon"]}, set(re.findall(r"(goon_u_\d+) =", lua)))

    def test_dialogues_chaines_et_traduits(self):
        d = {x["id"]: x for x in self.m["dialogueData"]}
        for x in d.values():
            self.assertTrue(not x["nextQuestion"] or x["nextQuestion"] in d); self.assertEqual(self.loc.count("\t%s = " % x["textKey"]), self.langues, x["textKey"])

    def test_ecran_de_recit_dans_les_douze_langues(self):
        """Chaque texte existe partout, et dit qui parle : l'ecran ne l'affiche pas."""
        lua = open(os.path.join(MOD, "scripts", "antidote_data.lua"), encoding="utf-8").read(); cles = re.findall(r"image = '\w+', key = '(\w+)'", lua); self.assertEqual(cles, ["ds_intro_%d" % i for i in range(1, 11)] + ["ds_fin_1", "ds_fin_2"])
        langues = dict(re.findall(r"translation\.addBulk\('(\w+)', \{\n(.*?)\n\}\)", self.loc, re.S)); self.assertEqual(sorted(langues), sorted("en fr ger spa ptbr pl ru tr cn cns jp kr".split()))
        for code, texte in langues.items():
            for cle in cles: self.assertIn("\t%s = " % cle, texte, code)
            self.assertRegex(texte, r"ds_intro_4 = '(Steve|Стив|史蒂夫|スティーブ|스티브)( :|:|：)", code)

    def test_cinematiques_et_declencheurs(self):
        c = {x["id"] for x in self.m["cutscenes"]}; d = {x["id"] for x in self.m["dialogueData"]}
        for t in self.obj["cutscene_trigger"]: self.assertIn(t["cutsceneID"], c); self.assertTrue(not t["cutsceneRequirement"] or t["cutsceneRequirement"] in c)
        for a in (a for x in self.m["cutscenes"] for p in x["parts"] for a in p["actions"]):
            if "dialogueID" in a: self.assertIn(a["dialogueID"], d)
            for k in ("entityID", "actorID", "faceTarget"):
                if a.get(k): self.assertIn(a[k], self.ids)

    def test_objectifs(self):
        for o in self.m["objectiveData"]:
            self.assertTrue(o["startStringText"]); self.assertEqual(self.loc.count("\t%s = " % o["startStringLocKey"]), self.langues)
            ref = o.get("objectID") or o.get("objectid"); self.assertTrue(ref in self.ids if ref else o["cutsceneID"] in {x["id"] for x in self.m["cutscenes"]})

    def test_portes_a_carte_ouvrables(self):
        # "blindage" : la porte du centre de securite, verrouillee pour de bon (le retour passe par les egouts)
        cartes = {d["keyID"] for d in self.obj["keycard"]}
        self.assertEqual({d["key"] for d in self.obj["keycard_door"]}, cartes | {"blindage"}); self.assertEqual(cartes | {"blindage"}, {k["id"] for k in self.m["keycardNames"]})

    def test_lumiere_cuite(self):
        T = self.m["width"] * self.m["height"] * 16
        for c in ("ceiling_lamp", "burning_barrel"):
            for d in self.obj[c]:
                l = d["lightData"]; self.assertEqual(len(l["lightData"]), 3 * l["lightDataLength"]); self.assertGreater(l["lightDataLength"], 50, d["id"]); self.assertTrue(1 <= min(l["lightData"][::3]) and max(l["lightData"][::3]) <= T)

    def test_jouable_a_la_taille_reelle_du_joueur(self):
        """Reserve du supermarche bouchee et mur manquant au bunker (2026-12-24) : la carte se verifie avec un corps de 15 px, pas un point."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        import audit, carte_antidote
        place = lambda l: sorted((d["id"], d["x"], d["y"]) for d in l); C = carte_antidote.C
        self.assertEqual(place(self.npc["goon"]), place(C.npc["goon"]), "carte non regeneree")
        for c in ("map_obstacle", "keycard", "bandage", "ammo_pickup"): self.assertEqual(place(self.obj[c]), place(C.obj[c]), "carte non regeneree : " + c)
        audit.auditer(C, bavard=False, rythme=False)

    def test_une_porte_ouverte_laisse_toujours_passer(self):
        """Battant ouvert en travers du couloir : joueur bloque (2026-12-25). Part du lieu encore accessible derriere chaque porte ouverte, au pire des deux sens."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        import audit, carte_antidote
        C = carte_antidote.C; T = audit.Terrain(C); retournees = C.retournees
        def pire():
            r = {}
            for x, y, _, part in audit.battants(T, seuil=1.01): r[x, y] = min(part, r.get((x, y), 1))
            return r
        apres = pire(); self.assertGreaterEqual(min(apres.values()), .55)
        C.retournees = set()                                 # les charnieres de la 0.7.1
        try: avant = pire()
        finally: C.retournees = retournees
        self.assertLessEqual({p for p, part in avant.items() if part < .55}, retournees)
        for p in retournees: self.assertGreater(apres.get(p, 1), avant[p], p)
        # Barres avec les vieilles charnieres en 0.7.1 ; la ville a ete degagee depuis, seul l etat actuel compte.
        for p in ((236, 463), (351, 394), (472, 64)): self.assertGreater(apres.get(p, 1), .75, p)

    def test_steve_et_sean_dans_la_meme_piece(self):
        """Ils commencent cote a cote, sans porte ni cloison entre eux ; Sean regarde a l'est, vers la sortie (la route part a l'est)."""
        s, steve = self.obj["player_spawn"][0], self.npc["steve_dummy"][0]; W = self.m["width"] + 1; murs = {i for i, _ in self.m["walls"]}; n = 200
        for i in range(n + 1):
            x, y = (s[k] + (steve[k] - s[k]) * i / n for k in "xy"); self.assertNotIn(int(y // 16 + 1) * W + int(x // 16 + 1), murs)
            self.assertFalse([d["id"] for d in self.obj["door"] if abs(d["x"] - x) < 16 and abs(d["y"] - y) < 16])
        self.assertLessEqual(((s["x"] - steve["x"]) ** 2 + (s["y"] - steve["y"]) ** 2) ** .5, 4 * 16); self.assertEqual(s["startAngle"], 0)

    def test_chaque_corps_a_du_materiel_juste_a_cote(self):
        """Les corps a fouiller (mort()) ont leur materiel ; les autres (corps() : derriere une grille, cadavres entasses du -3, BUNKER.md) sont du decor."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        import carte_antidote; morts = carte_antidote.C.morts
        butin = [d for c in ("bandage", "ammo_pickup", "armor", "dropped_weapon", "keycard") for d in self.obj[c]]; self.assertGreaterEqual(len(morts), 200)
        self.assertGreaterEqual(sum("_death_" in d["quad"] for d in self.obj["map_decor"]), len(morts))
        for x, y, _ in morts:
            self.assertTrue(any(abs(b["x"] - x * 16) < 60 and abs(b["y"] - y * 16) < 60 for b in butin), "corps sans materiel en %d,%d" % (x, y))

    def test_une_seule_fleche_qui_suit_la_route(self):
        """La fleche pointait le bunker a vol d'oiseau, au nord-ouest, alors que la route part a l'est (2026-12-24)."""
        reperes = [(x["id"], a["entityID"]) for x in self.m["cutscenes"] for p in x["parts"] for a in p["actions"] if a["id"] == "mark_position"]; self.assertEqual(reperes, [("ds_intro", "ds_repere_route")])
        lua = open(os.path.join(MOD, "scripts", "antidote_data.lua"), encoding="utf-8").read(); etapes = re.findall(r"(?:key|scene) = '(\w+)'[^}]*?x = (\d+), y = (\d+)", lua)
        cartes = {d["keyID"]: (int(d["x"]), int(d["y"])) for d in self.obj["keycard"]}; self.assertEqual([e[0] for e in etapes], ["acces", "quartiers", "technique", "labo", "ds_antidote", "evacuation", "ds_securite", "ds_soin"])
        for k, x, y in etapes[:4] + etapes[5:6]: self.assertEqual((int(x), int(y)), cartes[k])

    def test_centre_de_securite_et_egouts(self):
        """La scene ds_securite est dans l'armurerie, apres l'antidote ; la porte nord ne s'ouvre plus ; l'escalier mene aux egouts, qui remontent au parking."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        import carte_antidote; from antidote.etages import ARMURERIE
        C = carte_antidote.C
        t = [t for t in self.obj["cutscene_trigger"] if t["cutsceneID"] == "ds_securite"]; self.assertEqual(len(t), 1); self.assertEqual(t[0]["cutsceneRequirement"], "ds_antidote")
        portes = [cle for x, y, sens, cle, _ in C.portes if y == ARMURERIE[1] and ARMURERIE[0] <= x <= ARMURERIE[2]]; self.assertEqual(portes, ["blindage"])
        scene = next(c for c in self.m["cutscenes"] if c["id"] == "ds_securite"); actions = [a for p in scene["parts"] for a in p["actions"]]
        self.assertFalse([a for a in actions if "doorID" in a])          # la porte reste close : la horde se presse derriere
        self.assertGreaterEqual(sum(a["id"] == "move_camera_action" for a in actions), 3)
        # la traversee (seul chemin, lacets et bassins compris) dure six a neuf minutes, combats compris
        import audit
        course, combat, ramassage = audit.temps_egouts(C)
        self.assertTrue(360 <= course + combat + ramassage <= 540, (course, combat, ramassage))
        # l'eau du collecteur, de la citerne et du deversoir se traverse ; celle du bassin du collecteur non
        self.assertTrue(C.gue[295, 150] and C.gue[341, 150] and C.gue[365, 135]); self.assertFalse(C.gue[301, 150])

    def test_la_marche_de_l_armurerie_aux_egouts(self):
        """ds_securite joue les hallucinations puis mene Sean, la mitrailleuse en main, jusqu'a l'entree du collecteur."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        from antidote.etages import ARRIVEE_EGOUTS, MARCHE_EGOUTS, MARCHE_ARMURERIE
        self.assertFalse([t for t in self.obj["cutscene_trigger"] if t["cutsceneID"] == "ds_hallucinations"])
        scene = next(c for c in self.m["cutscenes"] if c["id"] == "ds_securite"); actions = [a for p in scene["parts"] for a in p["actions"]]
        dits = [a["dialogueID"] for a in actions if a["id"] == "dialogue_action"]; self.assertEqual(dits, ["ds_securite_1", "ds_hallucinations_1"])
        arme = next(d for d in self.obj["dropped_weapon"] if d["id"] == "ds_mitrailleuse"); self.assertEqual(arme["weapon"]["id"], "ak47")
        self.assertEqual([a["objectID"] for a in actions if a["id"] == "remove_object"], ["ds_mitrailleuse"])
        self.assertEqual([tuple(a["pos"]) for a in actions if a["id"] == "snap_actor"], [tuple(v * 16 for v in MARCHE_ARMURERIE[0]), tuple(v * 16 for v in ARRIVEE_EGOUTS)])
        # chaque saut de Sean se fait derriere un fondu : au depart de la marche, puis d'un etage a l'autre
        for i, a in enumerate(actions):
            if a["id"] == "snap_actor": self.assertEqual(actions[i - 1]["id"], "screen_fade")
        pas = [a for a in actions if a["id"] == "walk_action"]; self.assertEqual(tuple(pas[-1]["coords"][2:]), tuple(v * 16 for v in MARCHE_EGOUTS[-1]))
        self.assertTrue(all(a["player"] and a["countForFinish"] for a in pas))

    def test_local_a_part_dans_les_egouts(self):
        """Un local ferme barre le chemin entre la conduite et la salle des pompes, sans infecte dedans ni a portee."""
        sys.path.insert(0, os.path.join(ICI, "..", "map_antidote"))
        import carte_antidote; from antidote.etages import CALME, LOCAL
        C = carte_antidote.C; x0, y0, x1, y1 = LOCAL
        self.assertEqual(sorted(x for x, y, *_ in C.portes if y0 <= y <= y1 and x0 <= x <= x1), [x0, x1])
        for x in (x0, x1): self.assertEqual(sum(not C.mur[y, x] for y in range(y0, y1 + 1)), 3, "le mur barre toute la galerie, sauf la porte")
        for d in self.npc["goon"]:
            self.assertFalse((x0 - CALME + 2) * 16 < d["x"] < (x1 + CALME - 2) * 16 and y0 * 16 <= d["y"] <= (y1 + 1) * 16, d["id"])

    def test_abri_tranquille(self):
        """PLAN_500.md : depart dans l'ancien centre commercial entoure d'arbres nus, 3 a 5 infectes isoles sur le parking. Aucun a portee de vue (420 px) au depart, aucun dans la planque."""
        s = self.obj["player_spawn"][0]; loin = lambda d: ((d["x"] - s["x"]) ** 2 + (d["y"] - s["y"]) ** 2) ** .5
        dehors = lambda d: ((d["x"] - 87.5 * 16) ** 2 + (d["y"] - 440 * 16) ** 2) ** .5     # la sortie de la planque, devant le parking
        self.assertGreater(min(map(loin, self.npc["goon"])), 420); self.assertGreater(min(map(dehors, self.npc["goon"])), 420); self.assertTrue(3 <= sum(dehors(d) < 700 for d in self.npc["goon"]) <= 5)
        self.assertGreater(sum(d["quad"] in ("Tree_big_1", "Tree_medium_1", "tree_small_1") and dehors(d) < 900 for d in self.obj["map_decor"]), 30)


if __name__ == "__main__": unittest.main()
