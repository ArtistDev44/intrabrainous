-- DEAD SIGNAL — textes du masque à gaz (scripts/gasmask.lua, gasmask_view.lua). Lignes courtes :
-- « titre — précision ». Les autres langues du jeu prennent le texte anglais.
local KEYS = { 'ds_mask_start', 'ds_mask_cracked', 'ds_mask_broken', 'ds_mask_failing', 'ds_mask_none', 'ds_mask_picked',
	'ds_mask_health_ok', 'ds_mask_health_hurt', 'ds_mask_health_bad', 'ds_mask_health_dying', 'ds_mask_word_none',
	'ds_mask_word_failing', 'ds_mask_word_broken', 'ds_mask_word_cracked', 'ds_mask_word_fine', 'ds_mask_choking',
	'ds_mask_countdown', 'ds_mask_title', 'ds_mask_subtitle', 'ds_mask_winded',
	'ds_filter_low', 'ds_filter_empty', 'ds_filter_picked', 'ds_filter_change',
	'ds_mask_take', 'ds_mask_change' }

local function add(language, t)
	if not (translation and translation.defaultTexts and translation.defaultTexts[language]) then return end
	local bulk = {}
	for i, key in ipairs(KEYS) do bulk[key] = t[i] end
	translation.addBulk(language, bulk)
end

add('en', {
	'Toxic air — Hits crack your mask. Spare masks lie near gear and bodies.',
	'Mask cracked — The air is getting in',
	'Mask badly cracked — Find another one',
	'Mask about to fail — You are being poisoned',
	'No mask — Find one now',
	'Fresh mask',
	'Unhurt', 'Hurt', 'Badly hurt', 'Dying',
	'No mask', 'Mask failing', 'Mask badly cracked', 'Mask cracked', 'Mask sealed',
	'You are choking',
	'Find a mask',
	'CONTAMINATED ZONE', 'The air is toxic. Keep your filter.',
	'Running burns your air — Slow down',
	'Filter clogging — Change it', 'Filter saturated — You can barely breathe', 'Fresh filter', 'Change filter',
	'Put on the mask', 'Change mask',
})

add('fr', {
	'Air toxique — Les coups fissurent votre masque. Des rechanges traînent près du matériel et des morts.',
	'Masque fêlé — L\'air passe',
	'Masque fissuré — Trouvez-en un autre',
	'Le masque cède — Vous vous empoisonnez',
	'Sans masque — Trouvez-en un vite',
	'Masque neuf',
	'Indemne', 'Blessé', 'Gravement blessé', 'Mourant',
	'Sans masque', 'Masque qui cède', 'Masque fissuré', 'Masque fêlé', 'Masque étanche',
	'Vous étouffez',
	'Trouvez un masque',
	'ZONE CONTAMINÉE', 'L\'air est toxique. Gardez votre filtre.',
	'Courir brûle votre air — Ralentissez',
	'Filtre encrassé — Changez-le', 'Filtre saturé — Vous suffoquez', 'Filtre neuf', 'Changer le filtre',
	'Mettre le masque', 'Changer de masque',
})
