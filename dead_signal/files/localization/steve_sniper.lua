-- DEAD SIGNAL — textes du tir synchronisé (scripts/steve_sniper.lua).
local function add(language, texts)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	translation.addBulk(language, texts)
end

add('en', {
	ds_sniper_title = 'Synchronized shot',
	ds_sniper_steve = 'Steve',
	ds_sniper_intro = 'Steve covers you. Aim at an infected to mark it. %s: take them down. %s: clear.',
	ds_sniper_wait = 'Order already given: Steve is aiming',
	ds_sniper_cancel = 'Marks cleared',
	ds_sniper_noshot = 'Steve has no shot from here',
	ds_sniper_hint = 'Aim at an infected to mark it (%d orders left)',
	ds_sniper_shot = '%d down, %d orders left',
	ds_sniper_intro_pad = 'Steve covers you. Aim with the right stick to mark. %s: take them down.',
	ds_sniper_window = 'Steve is at the window across the street: he covers you.',
	ds_sniper_mur = 'No shot: a wall is in the way',
	ds_sniper_dedans = 'No shot: it is indoors, Steve cannot see it',
	ds_sd_aide_c1s2_pad = 'Reach the crossroads. Noise draws the infected. Aim at them with the right stick: Steve marks them, {K} takes them down.',
	ds_sd_court_c1s2_pad = 'Aim, then {K}',
	ds_sd_aide_c1s4_pad = 'Get past the first tank. Aim at three infected with the right stick, then {K}: Steve drops them together.',
	ds_sd_court_c1s4_pad = '{K}: synchronized shot',
	ds_sniper_prompt = 'Take them down (%d)',
	ds_sniper_noline = 'Steve waits for a clear line',
	ds_sniper_say_blocked = 'Wall in the way. I\'m waiting.',
	ds_sniper_say_order = 'Hold on...',
	ds_sniper_say_boss = 'Too big for one round.',
	ds_sniper_say_reload = 'Reloading. Hang on.',
	ds_sniper_say_empty = 'I\'m out of rounds.',
	ds_sniper_say_lost = 'Nothing left to shoot. I\'m holding.',
})

add('fr', {
	ds_sniper_title = 'Tir synchronisé',
	ds_sniper_steve = 'Steve',
	ds_sniper_intro = 'Steve te couvre. Vise un infecté pour le marquer. %s : abattre. %s : retirer.',
	ds_sniper_wait = 'Ordre déjà donné : Steve vise',
	ds_sniper_cancel = 'Marques retirées',
	ds_sniper_noshot = 'Steve n’a pas d’angle ici',
	ds_sniper_hint = 'Vise un infecté pour le marquer (%d ordres restants)',
	ds_sniper_shot = '%d abattus, %d ordres restants',
	ds_sniper_intro_pad = 'Steve te couvre. Vise au stick droit pour marquer. %s : abattre.',
	ds_sniper_window = 'Steve est à la fenêtre d’en face : il te couvre.',
	ds_sniper_mur = 'Pas de tir : un mur le cache',
	ds_sniper_dedans = 'Pas de tir : il est à l’intérieur, Steve ne le voit pas',
	ds_sd_aide_c1s2_pad = 'Rejoignez le carrefour. Le bruit attire les infectés. Visez-les au stick droit : Steve les marque, {K} les abat.',
	ds_sd_court_c1s2_pad = 'Visez, puis {K}',
	ds_sd_aide_c1s4_pad = 'Passez le premier char. Visez trois infectés au stick droit, puis {K} : Steve les abat ensemble.',
	ds_sd_court_c1s4_pad = '{K} : tir synchronisé',
	ds_sniper_prompt = 'Abattre (%d)',
	ds_sniper_noline = 'Steve attend une ligne dégagée',
	ds_sniper_say_blocked = 'Y a un mur. J’attends.',
	ds_sniper_say_order = 'Attends...',
	ds_sniper_say_boss = 'Trop gros pour une balle.',
	ds_sniper_say_reload = 'Je recharge. Attends un peu.',
	ds_sniper_say_empty = 'J’ai plus de balles.',
	ds_sniper_say_lost = 'Plus rien à tirer. Je garde la balle.',
})
