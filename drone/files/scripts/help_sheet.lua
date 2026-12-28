-- DRONE : sa page de la fiche « Aide des touches » (scripts/help_card.lua). Les touches
-- sont lues à l'ouverture : réattributions et touches de repli comprises.
local controller = require('scripts/controller')

local help_sheet = { id = 'drone', order = 2 }

function help_sheet.title() return 'Drone' end

function help_sheet.rows(h)
	local tr, cmd = h.tr, h.command
	local pilot, hover, wheel = cmd(controller.COMMAND), cmd(controller.HOVER), cmd(controller.WHEEL)
	local stick = tr('stick droit 0,5 s', 'right stick 0.5 s')
	return {
		{ tr('Lancer et ramasser', 'Launch and pick up') },
		{ tr('Piloter / revenir / récupérer', 'Fly / come back / pick up'), pilot, stick .. ' (B)' },
		{ tr('Stationnaire / rappeler / redécoller', 'Hover / call back / take off'), hover, 'Y' },
		{ tr('En vol', 'In flight') },
		{ tr('Voler', 'Move'), h.list('UP', 'LEFT', 'DOWN', 'RIGHT'), tr('stick gauche', 'left stick') },
		{ tr('Vol rapide (maintenir)', 'Fast flight (hold)'), cmd('SPRINT'),
			tr('stick gauche enfoncé', 'left stick click') },
		{ tr('Vol silencieux (maintenir)', 'Silent flight (hold)'), cmd('PRONE'),
			tr('stick gauche à peine poussé', 'left stick pushed lightly') },
		{ tr('Curseur', 'Cursor'), tr('souris', 'mouse'), tr('stick droit', 'right stick') },
		{ tr('Choisir / retirer une cible', 'Mark / unmark a target'), cmd('AIM'),
			tr('gâchette gauche, A', 'left trigger, A') },
		{ tr('Utiliser la capacité', 'Use the ability'), cmd('FIRE'), tr('gâchette droite', 'right trigger') },
		{ tr('Briser la vitre proche', 'Break the nearby window'), cmd('INTERACT'), 'X' },
		{ tr('Capacités', 'Abilities') },
		{ tr('Roue : maintenir, pointer, lâcher', 'Wheel: hold, point, release'), wheel, 'LB / RB' },
		{ tr('Capacité précédente (appui bref)', 'Previous ability (tap)'), wheel, 'LB / RB' },
		{ tr('Choisir sans la roue', 'Pick without the wheel'),
			tr('molette, armes 1-6, 7', 'wheel, weapons 1-6, 7'), '—' },
	}
end

return help_sheet
