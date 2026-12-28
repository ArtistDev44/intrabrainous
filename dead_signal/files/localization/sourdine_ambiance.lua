-- DEAD SIGNAL — textes de l'ambiance SOURDINE (scripts/sourdine_ambiance.lua) : radios et appels de Steve.
-- Voix : campagne/voix_personnages.md. Les lignes de Steve se défont d'un chapitre à l'autre.
-- @return la liste des clés (sans ds_sd_), pour les déclarer au jeu dès le lancement.
local function add(language, texts)
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	translation.addBulk(language, texts)
end

add('en', {
	ds_sd_radio_amb_c1_barrage = 'All units: the avenues stay closed. Nobody gets out.',
	ds_sd_radio_amb_c1_maison = 'Health notice: this flu is mild. Do not open your door to strangers.',
	ds_sd_radio_amb_c1_rue = 'Evening bulletin. The city is calm. Very calm.',
	ds_sd_radio_amb_c2_rumeurs = 'Rumours of violence are false. Report anyone who spreads them.',
	ds_sd_radio_amb_c2_boucle = '...patients are resting. Patients are resting. Patients are res—',
	ds_sd_radio_amb_c3_secteur = '...sector five... clean up the... no civilians... say again, no civi—',
	ds_sd_steve_amb_fausse = 'Glass? ... Nothing. The wind. Don\'t shoot the wind, you idiot.',
	ds_sd_steve_amb_klaxon = 'Easy. A car alarm. ... So something bumped into it. Move your ass.',
	ds_sd_steve_amb_c2s2 = 'Sean, come in. Bring aspirin while you\'re at it. My skull\'s splitting.',
	ds_sd_steve_amb_c2s3 = 'Sean. It\'s boiling in here. Did you turn the heat on? ... No. Course not.',
	ds_sd_steve_amb_c2s4 = 'Listen, I... what was I saying? Right. Count your rounds. Twice.',
	ds_sd_steve_amb_c2s5 = 'This door... good door. You don\'t open it early. You hear me? Hear me?',
	ds_sd_steve_amb_c3s1 = 'Se— ...kid, you\'re cutting out. Or it\'s me. Keep your... head down.',
	ds_sd_steve_amb_c3s2 = 'Chewed the... the strap. On the radio. Don\'t ask. Walk.',
	ds_sd_steve_amb_c3s3 = 'Sean... my brother was here. Just now. ... No. No, he wasn\'t. Fuck.',
	ds_sd_steve_amb_c3s4 = 'Count with me. One... two... you go. I lost... the next one.',
	ds_sd_steve_amb_c3s5 = 'I can smell you... No. Forget that. The radio. It\'s the radio. Go.',
})

add('fr', {
	ds_sd_radio_amb_c1_barrage = 'À toutes les unités : les avenues restent fermées. Personne ne sort.',
	ds_sd_radio_amb_c1_maison = 'Avis sanitaire : cette grippe est bénigne. N\'ouvrez pas aux inconnus.',
	ds_sd_radio_amb_c1_rue = 'Bulletin du soir. La ville est calme. Très calme.',
	ds_sd_radio_amb_c2_rumeurs = 'Les rumeurs de violences sont fausses. Signalez ceux qui les répandent.',
	ds_sd_radio_amb_c2_boucle = '...les patients se reposent. Les patients se reposent. Les patients se re—',
	ds_sd_radio_amb_c3_secteur = '...secteur cinq... nettoyez le... aucun civil... je répète, aucun civ—',
	ds_sd_steve_amb_fausse = 'Du verre ? ... Rien. Le vent. Tire pas sur le vent, crétin.',
	ds_sd_steve_amb_klaxon = 'Du calme. Une alarme de bagnole. ... Donc un truc l\'a cognée. Bouge.',
	ds_sd_steve_amb_c2s2 = 'Sean, réponds. Ramène de l\'aspirine, tant que t\'y es. J\'ai le crâne en deux.',
	ds_sd_steve_amb_c2s3 = 'Sean. On crève de chaud ici. T\'as mis le chauffage ? ... Non. Évidemment.',
	ds_sd_steve_amb_c2s4 = 'Écoute, je... je disais quoi ? Ouais. Compte tes balles. Deux fois.',
	ds_sd_steve_amb_c2s5 = 'Cette porte... bonne porte. Tu l\'ouvres pas avant. T\'entends ? T\'entends ?',
	ds_sd_steve_amb_c3s1 = 'Se— ...gamin, ça coupe. Ou c\'est moi. Baisse ta... ta tête.',
	ds_sd_steve_amb_c3s2 = 'J\'ai bouffé la... la sangle. De la radio. Demande pas. Avance.',
	ds_sd_steve_amb_c3s3 = 'Sean... mon frère était là. À l\'instant. ... Non. Non. Putain.',
	ds_sd_steve_amb_c3s4 = 'Compte avec moi. Un... deux... continue. J\'ai perdu... le suivant.',
	ds_sd_steve_amb_c3s5 = 'Je te sens... d\'ici... Non. Oublie. La radio. C\'est la radio. File.',
})

return {
	'radio_amb_c1_barrage',
	'radio_amb_c1_maison',
	'radio_amb_c1_rue',
	'radio_amb_c2_rumeurs',
	'radio_amb_c2_boucle',
	'radio_amb_c3_secteur',
	'steve_amb_fausse',
	'steve_amb_klaxon',
	'steve_amb_c2s2',
	'steve_amb_c2s3',
	'steve_amb_c2s4',
	'steve_amb_c2s5',
	'steve_amb_c3s1',
	'steve_amb_c3s2',
	'steve_amb_c3s3',
	'steve_amb_c3s4',
	'steve_amb_c3s5',
}
