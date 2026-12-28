--
-- DEAD SIGNAL — descripteur de la map SOURDINE, chapitre 3 « Le bunker »
-- Carte : celle du jeu iv2_map16, retouchee au chargement (scripts/sourdine_recette_3.lua).
--
return {
	path = 'maps/sourdine_3',
	id = 'sourdine_3',
	descriptionText = 'SOURDINE, chapter 3. The army base and its four levels, then back by the metro. Four minutes to reach Steve.',
	descriptionKey = 'sourdine_3_DESCRIPTION',
	nameText = 'The Bunker',
	nameKey = 'sourdine_3_NAME',
	timelineText = '',
	timelineKey = 'sourdine_3_TIMELINE',

	name = _T('sourdine_3_NAME', 'The Bunker'),
	description = _T('sourdine_3_DESCRIPTION', 'SOURDINE, chapter 3. The army base and its four levels, then back by the metro. Four minutes to reach Steve.'),
	timeline = _T('sourdine_3_TIMELINE', ''),

	preventAchievements = true,
	showScoreboard = false,
	trackKills = nil,
	backgroundShader = false,
	buildClimbPoints = nil,
	levelListed = true,
}
