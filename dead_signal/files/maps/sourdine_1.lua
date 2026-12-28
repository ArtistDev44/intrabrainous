--
-- DEAD SIGNAL — descripteur de la map SOURDINE, chapitre 1 « Les provisions »
-- Carte : celle du jeu iv2_map12, retouchee au chargement (scripts/sourdine_recette_1.lua).
--
return {
	path = 'maps/sourdine_1',
	id = 'sourdine_1',
	descriptionText = 'SOURDINE, chapter 1. From the old shopping mall to the grocery and back, before nightfall. Steve covers you from the rooftops.',
	descriptionKey = 'sourdine_1_DESCRIPTION',
	nameText = 'The Supplies',
	nameKey = 'sourdine_1_NAME',
	timelineText = '',
	timelineKey = 'sourdine_1_TIMELINE',

	name = _T('sourdine_1_NAME', 'The Supplies'),
	description = _T('sourdine_1_DESCRIPTION', 'SOURDINE, chapter 1. From the old shopping mall to the grocery and back, before nightfall. Steve covers you from the rooftops.'),
	timeline = _T('sourdine_1_TIMELINE', ''),

	preventAchievements = true,
	showScoreboard = false,
	trackKills = nil,
	backgroundShader = false,
	buildClimbPoints = nil,
	levelListed = true,
}
