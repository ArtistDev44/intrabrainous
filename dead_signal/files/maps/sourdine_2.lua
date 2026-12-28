--
-- DEAD SIGNAL — descripteur de la map SOURDINE, chapitre 2 « L'hôpital »
-- Carte : celle du jeu iv2_map17, retouchee au chargement (scripts/sourdine_recette_2.lua).
--
return {
	path = 'maps/sourdine_2',
	id = 'sourdine_2',
	descriptionText = 'SOURDINE, chapter 2. The old streets, the dead metro, then the hospital, at night. Steve stays locked in and talks on the radio.',
	descriptionKey = 'sourdine_2_DESCRIPTION',
	nameText = 'The Hospital',
	nameKey = 'sourdine_2_NAME',
	timelineText = '',
	timelineKey = 'sourdine_2_TIMELINE',

	name = _T('sourdine_2_NAME', 'The Hospital'),
	description = _T('sourdine_2_DESCRIPTION', 'SOURDINE, chapter 2. The old streets, the dead metro, then the hospital, at night. Steve stays locked in and talks on the radio.'),
	timeline = _T('sourdine_2_TIMELINE', ''),

	preventAchievements = true,
	showScoreboard = false,
	trackKills = nil,
	backgroundShader = false,
	buildClimbPoints = nil,
	levelListed = true,
}
