--
-- DEAD SIGNAL — descripteur de la map QUARANTAINE — USINE (seconde map)
-- Structure calquee sur les descripteurs de maps des mods Workshop officiels
-- (maps/Penthouse.lua, maps/GNN.lua, etc.) et sur game/maps.lua.
--
-- Cette map est une RECETTE sur la carte DLC iv1_5 « Repurposed Factory »
-- (scripts/quarantaine_recette.lua, appliquee au chargement par scripts/sourdine_carte.lua).
-- Ce descripteur sert de `champs` a sourdine_carte.enregistrer dans scripts/bootstrap.lua.
-- L'ancienne QUARANTAINE (id 'quarantine', maps/quarantine.gdsmap) est conservee a l'identique.
-- DLC iv1_campaign_remaster REQUIS. id = config.mapIDUsine (config.lua).
--
return {
	path = 'maps/quarantine_usine',
	id = 'quarantine_usine',
	descriptionText = 'A repurposed factory sealed off with the dead inside, built on the Repurposed Factory map (iv1_campaign_remaster DLC required). Enable the Zombie and Waves mutators for endless survival; Far supplies is checked by default. Ammo is scarce, doors can be barricaded. Without mutators, only the map loads.',
	descriptionKey = 'quarantine_usine_DESCRIPTION',
	nameText = 'QUARANTAINE — USINE',
	nameKey = 'quarantine_usine_NAME',
	timelineText = 'The factory was repurposed. The dead were not.',
	timelineKey = 'quarantine_usine_TIMELINE',

	name = _T('quarantine_usine_NAME', 'QUARANTAINE — USINE'),
	description = _T('quarantine_usine_DESCRIPTION', 'A repurposed factory sealed off with the dead inside, built on the Repurposed Factory map (iv1_campaign_remaster DLC required). Enable the Zombie and Waves mutators for endless survival; Far supplies is checked by default. Ammo is scarce, doors can be barricaded. Without mutators, only the map loads.'),
	timeline = _T('quarantine_usine_TIMELINE', 'The factory was repurposed. The dead were not.'),

	preventAchievements = true,
	showScoreboard = false,
	trackKills = nil,
	backgroundShader = false,
	buildClimbPoints = nil,
	levelListed = true,
}
