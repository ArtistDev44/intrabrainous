-- DEAD SIGNAL — localisation de la map QUARANTAINE — USINE (fr + en)
-- Format observe dans les mods Workshop officiels :
--   translation.addBulk("<lang>", { CLE = "texte" })
-- Langues supportees par le jeu : en, ru, ger, fr, pl, ptbr, spa, cn, cns, kr, jp, tr
--
-- Seconde map QUARANTAINE : recette sur iv1_5 « Repurposed Factory »
-- (DLC iv1_campaign_remaster requis) — voir scripts/quarantaine_recette.lua.
-- L'ancienne QUARANTAINE (id 'quarantine') garde ses propres textes quarantine_*.

translation.addBulk("en", {
	quarantine_usine_NAME = "QUARANTAINE — USINE",
	quarantine_usine_DESCRIPTION = "A repurposed factory sealed off with the dead inside, built on the Repurposed Factory map (iv1_campaign_remaster DLC required). Enable the Zombie and Waves mutators for endless survival; Far supplies is checked by default. Ammo is scarce, doors can be barricaded. Without mutators, only the map loads.",
	quarantine_usine_TIMELINE = "The factory was repurposed. The dead were not.",
})

translation.addBulk("fr", {
	quarantine_usine_NAME = "QUARANTAINE — USINE",
	quarantine_usine_DESCRIPTION = "Une usine reconvertie bouclée avec les morts dedans, construite sur la carte Repurposed Factory (DLC iv1_campaign_remaster requis). Cochez les mutators Zombie et Vagues pour survivre sans fin ; Ravitaillement éloigné est coché par défaut. Munitions rares, portes à barricader. Sans mutator, seule la carte est chargée.",
	quarantine_usine_TIMELINE = "L'usine a été reconvertie. Pas les morts.",
})
