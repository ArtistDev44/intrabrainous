--
-- DEAD SIGNAL — descripteur de la map QUARANTAINE
-- Structure calquee sur les descripteurs de maps des mods Workshop officiels
-- (maps/Penthouse.lua, maps/GNN.lua, etc.) et sur game/maps.lua.
--
return {
	path = 'maps/quarantine',
	id = 'quarantine',
	descriptionText = 'A sealed-off crossroads at night, four buildings around a square. Enable the Zombie and Waves mutators for endless survival. Ammo is scarce, doors can be barricaded. Without mutators, only the map loads.',
	descriptionKey = 'quarantine_DESCRIPTION',
	nameText = 'QUARANTAINE',
	nameKey = 'quarantine_NAME',
	timelineText = '',
	timelineKey = 'quarantine_TIMELINE',

	name = _T('quarantine_NAME', 'QUARANTAINE'),
	description = _T('quarantine_DESCRIPTION', 'A sealed-off crossroads at night, four buildings around a square. Enable the Zombie and Waves mutators for endless survival. Ammo is scarce, doors can be barricaded. Without mutators, only the map loads.'),
	timeline = _T('quarantine_TIMELINE', ''),

	preventAchievements = true,
	showScoreboard = false,
	trackKills = nil,
	backgroundShader = false,
	buildClimbPoints = nil,
	levelListed = true,
}
