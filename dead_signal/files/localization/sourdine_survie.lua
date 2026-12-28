-- DEAD SIGNAL — SOURDINE : documents, caches, dormeurs et poursuite (scripts/sourdine_survie.lua).
local texts = { en = {
	ds_surv_lire = 'read',
	ds_surv_fouiller = 'search',
	ds_surv_cache = 'Stash',
	ds_surv_balles = '%d x 9 mm',
	ds_surv_soin = 'bandages',
	ds_surv_plein = 'No room: come back later',
	ds_surv_remue = 'Something stirs: slow down',
	ds_surv_poursuite = 'They are behind you: run!',
	ds_surv_semes = 'You lost them',
	ds_sd_indice_doc_arrete = 'Prefecture order: "Saturday, noon to 6 pm, North, Central and Station avenues closed. Reserved for intervention units."',
	ds_sd_indice_doc_voisine = 'A note: "Paul came home on Saturday, coughing. He said the fog on the avenue smelled of almonds. Sunday he stopped talking. I locked the bedroom."',
	ds_sd_indice_doc_tract = 'A leaflet: "SATURDAY 1 PM, CENTRAL AVENUE. Bring your children. Declared, peaceful march. Heavy police presence expected: stay calm."',
	ds_sd_indice_doc_service = 'Duty sheet: "Vehicles in position by 1:30 pm. Filter masks mandatory for all personnel. None to be handed to civilians."',
	ds_sd_indice_doc_pharmacie = 'Pharmacy log. "Those who only walked through the cloud are feeling better. Those who stood on the avenue have not come back."',
	ds_sd_indice_doc_maison = 'A letter: "Cover your mouths, they say it settles in a few hours. And if someone has been bitten, do not open. Not even to me."',
	ds_sd_indice_doc_livraison = 'Delivery slip: "200 camp beds, hospital basement. Delivered Friday."',
	ds_sd_indice_doc_infirmiere = 'Nurse\'s notebook: "The bitten ones never breathed anything. It passes some other way now."',
	ds_sd_indice_doc_annexe = 'Test report, appendix: "S-7 unstable in open air. Active for a few hours only."',
	ds_sd_indice_doc_sentinelle = 'A sentry\'s notebook: "We were told the crowd would sit down and wait. Nobody planned what to do if it stood up."',
	ds_sd_indice_doc_antiemeute = 'Police report: "Officer lost his mask in the thick of it. Restraints failed. Do not approach."',
}, fr = {
	ds_surv_lire = 'lire',
	ds_surv_fouiller = 'fouiller',
	ds_surv_cache = 'Cache',
	ds_surv_balles = '%d x 9 mm',
	ds_surv_soin = 'bandages',
	ds_surv_plein = 'Plus de place : revenez plus tard',
	ds_surv_remue = 'Quelque chose remue : ralentissez',
	ds_surv_poursuite = 'Ils sont derrière vous : courez !',
	ds_surv_semes = 'Vous les avez semés',
	ds_sd_indice_doc_arrete = 'Arrêté préfectoral : « Samedi, de midi à 18 h, avenues du Nord, Centrale et de la Gare fermées. Réservées aux unités d\'intervention. »',
	ds_sd_indice_doc_voisine = 'Un mot : « Paul est rentré samedi en toussant. Il disait que le brouillard de l\'avenue sentait l\'amande. Dimanche, il ne parlait plus. J\'ai fermé la chambre à clé. »',
	ds_sd_indice_doc_tract = 'Un tract : « SAMEDI 13 H, AVENUE CENTRALE. Venez avec vos enfants. Marche déclarée, pacifique. Gros dispositif annoncé : restons calmes. »',
	ds_sd_indice_doc_service = 'Feuille de service : « Véhicules en place à 13 h 30. Masque filtrant obligatoire pour tout le personnel. N\'en remettre à aucun civil. »',
	ds_sd_indice_doc_pharmacie = 'Registre d\'une pharmacie : « Ceux qui ont seulement traversé le nuage vont mieux. Ceux qui étaient sur l\'avenue ne sont pas revenus. »',
	ds_sd_indice_doc_maison = 'Une lettre : « Couvrez-vous la bouche, il paraît que ça retombe en quelques heures. Et à qui a été mordu, n\'ouvrez pas. Même à moi. »',
	ds_sd_indice_doc_livraison = 'Bon de livraison : « 200 lits de camp, sous-sol de l\'hôpital. Livrés vendredi. »',
	ds_sd_indice_doc_infirmiere = 'Carnet d\'une infirmière : « Les mordus n\'ont rien respiré. Ça passe autrement, maintenant. »',
	ds_sd_indice_doc_annexe = 'Rapport d\'essai, annexe : « S-7 instable à l\'air libre. Actif quelques heures seulement. »',
	ds_sd_indice_doc_sentinelle = 'Carnet d\'une sentinelle : « On nous a dit que la foule s\'assiérait et attendrait. Personne n\'avait prévu qu\'elle se relève. »',
	ds_sd_indice_doc_antiemeute = 'Rapport de police : « L\'agent a perdu son masque au plus épais. Les entraves ont cédé. Ne pas approcher. »',
} }

for language, list in pairs(texts) do
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if translation and translation.addBulk and translation.defaultTexts and translation.defaultTexts[language] then
		pcall(translation.addBulk, language, list)
	end
end

return texts
