--
-- DEAD SIGNAL — descripteur de la map ANTIDOTE (même structure que quarantine.lua)
--
local DESCRIPTION = 'Steve has been bitten. Cross the infected town, the canal and the forest, then search the three levels of the military bunker for the antidote. No waves. Once you have the antidote, you will have 20 minutes to bring it back to Steve.'

return {
	path = 'maps/antidote',
	id = 'antidote',
	descriptionText = DESCRIPTION,
	descriptionKey = 'antidote_DESCRIPTION',
	nameText = 'ANTIDOTE',
	nameKey = 'antidote_NAME',
	timelineText = '',
	timelineKey = 'antidote_TIMELINE',

	name = _T('antidote_NAME', 'ANTIDOTE'),
	description = _T('antidote_DESCRIPTION', DESCRIPTION),
	timeline = _T('antidote_TIMELINE', ''),

	preventAchievements = true,
	showScoreboard = false,
	trackKills = nil,
	backgroundShader = false,
	buildClimbPoints = nil,
	levelListed = true,
}
