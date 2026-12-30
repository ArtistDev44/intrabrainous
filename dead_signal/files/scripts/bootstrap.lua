-- DEAD SIGNAL — bootstrap minimal et activation par les mutators du mod.
--
-- Ce module est volontairement le seul module de gameplay charge au boot :
-- il declare la map et les mutators, puis charge le reste a la demande.
-- Sans activation d'un mutator, aucun require de controller/audio/localisation
-- de gameplay ni aucun enregistrement d'asset n'est effectue.
local bootstrap = {}

-- Mutators independants, dans l'ordre du menu ; l'ID est aussi le nom de feature.
local MUTATORS = {
	{ id = 'zombie', name = 'Zombie',
		description = 'Turn every enemy into an unarmed zombie, with custom sprites and growls. They only attack once they notice you. No waves.' },
	{ id = 'waves', name = 'Waves',
		description = 'Add endless waves that arrive in small groups of 2 to 4. Pick a bonus after each wave, and expect a special wave every five waves. Can be used alone or together with zombie mode.' },
	{ id = 'scavenge', name = 'Far supplies',
		description = 'Waves variant: weapons and ammo wait in caches around the map, the best ones farthest from where you start, with infected guarding them. Restocked between waves. Also turns on Waves. Checked by default in QUARANTINE.' },
	{ id = 'night', name = 'Night vision',
		description = 'Pitch black outside your field of view. Your night vision goggles run on a battery: turn them off to recharge it. Without them you can barely see, and less with distance. Can be used alone or together with the others.' },
	{ id = 'escape', name = 'Breakthrough',
		description = 'Cross the map to the exit along an infested route before the horde closes in from behind: sneak past, shoot your way through or go around. Also turns on Zombie, and replaces Waves. On ANTIDOTE, Steve\'s countdown is off.' },
	{ id = 'infection', name = 'Infection',
		description = 'Contaminated scratches and fungal throws build up: too many and you are infected, for good. No cure: groans of pain that zombies hear, blurred vision, slower running, then health loss. Bandages and medkits only heal wounds. Also turns on Zombie. Can be used together with the others.' },
	{ id = 'rising', name = 'Rising Dead',
		description = 'About one dead zombie in four gets back up, once. The body twitches and groans just before: aim at it (right click) and shoot, hit it or finish it off. Also turns on Zombie. Can be used together with the others.' },
	{ id = 'minimap', name = 'Minimap',
		description = 'A minimap in the top left corner: walls in dark grey on black, living enemies as red dots, you as a blue arrow. It follows you. Can be used alone or together with the others.' },
	{ id = 'katana', name = 'Katana',
		description = 'Zombie mode only. You carry a katana on top of your other weapons, with its own key. Four strikes in a row leave you short of breath, and the blade chips: 80 damage when new, 45 when worn. New blade on every mission and every five waves. It comes from the Katana mod (Steam Workshop); without it, you get a throwing knife.' },
	{ id = 'debug', name = 'Debug (god mode)',
		description = 'For testing: you cannot be hurt or die, you walk through walls, doors and obstacles, and Steve\'s countdown waits. Can be used together with the others.' },
}
local MAP_ID = 'quarantine'
-- Seconde map QUARANTAINE — USINE : recette sur la carte DLC iv1_5 (scripts/quarantaine_recette.lua).
-- Même id que config.mapIDUsine (config.lua) ; chaîne en dur ici car le boot ne charge pas config
-- (chargement paresseux : scripts/config n'est requis qu'au runtime, voir loadRuntime).
local MAP_USINE_ID = 'quarantine_usine'
-- Carte à histoire : ses zombies sont actifs même sans mutator (scripts/antidote.lua).
local STORY_MAP_ID = 'antidote'
-- Groupe de nos cartes dans « Load map » (au lieu de « Miscellaneous »).
local MAP_CATEGORY_ID = 'ds_zombie'
-- Cases cochées d'avance quand le joueur choisit une de nos cartes ; il peut les décocher.
local CHECKED = {
	[MAP_ID] = { 'zombie', 'waves', 'scavenge', 'infection', 'rising' },
	[MAP_USINE_ID] = { 'zombie', 'waves', 'scavenge', 'infection', 'rising' },
	[STORY_MAP_ID] = { 'zombie', 'night', 'infection', 'rising' },
}
-- Cartes de la campagne SOURDINE livrées, enregistrées par main.lua (scripts/sourdine_campaign.lua).
local SOURDINE_MAPS = { 'sourdine_1', 'sourdine_2', 'sourdine_3' }
local IS_SOURDINE = {}
for _, id in ipairs(SOURDINE_MAPS) do IS_SOURDINE[id], CHECKED[id] = true, { 'zombie', 'infection', 'rising' } end

-- Cochées d'avance pour tout niveau ou campagne choisi quand le mode zombie du menu est allumé.
local ZOMBIE_MODE_CHECKED = { 'infection', 'rising' }

--- Cree une instance independante (utile pour les tests avec mocks).
-- Les dependances sont injectables ; en jeu elles viennent de MODENV.
function bootstrap.new(deps)
	deps = deps or {}
	local gameAPI = deps.game or game
	local mapsAPI = deps.maps or maps
	local translationAPI = deps.translation or translation
	local translateFn = deps._T or _T
	local eventsAPI = deps.events or events
	local requireFn = deps.require or require
	local printFn = deps.print or print

	local state = {
		bootstrapped = false,
		active = false, -- compat : vrai si AU MOINS une feature est active
		features = { zombie = false, waves = false, night = false, escape = false, infection = false,
			rising = false, debug = false, scavenge = false, minimap = false, katana = false },
		runtimeLoaded = false,
		started = false,
		extension = false, -- « mode zombie » du menu principal (scripts/zombie_state.lua)
		mutator = nil, -- compat : mutator zombie
		mutators = {},
		config = nil,
		controller = nil,
		audio = nil,
		requires = {},
		modDirectory = deps.modDirectory,
	}
	local api = {}

	local function log(msg)
		if printFn then
			pcall(printFn, '[DS] ' .. tostring(msg))
		end
		if state.journal and state.journal.noteError then state.journal.noteError(tostring(msg)) end
	end

	local function safeRequire(name)
		local ok, module = pcall(requireFn, name)
		state.requires[#state.requires + 1] = name
		if not ok then
			log('ERREUR require ' .. name .. ' : ' .. tostring(module))
			return nil
		end
		return module
	end

	local function translate(key, fallback)
		if translateFn then
			local ok, value = pcall(translateFn, key, fallback)
			if ok and value ~= nil then return value end
		end
		return fallback
	end

	local function registerBootstrapTranslations()
		if not (translationAPI and translationAPI.addBulk) then return end
		-- Ces chaînes sont nécessaires dans le menu même quand le runtime n'a
		-- jamais été chargé. Les fichiers fr/en complets restent paresseux.
		pcall(function()
			local en = {}
			for _, mutator in ipairs(MUTATORS) do
				en['ds_mutator_' .. mutator.id .. '_name'] = mutator.name
				en['ds_mutator_' .. mutator.id .. '_description'] = mutator.description
			end
			en.ds_msg_scavenge_restock = 'Caches restocked: the farther, the better'
			translationAPI.addBulk('en', en)
			translationAPI.addBulk('fr', {
				ds_mutator_zombie_name = 'Zombie',
				ds_mutator_zombie_description = 'Transforme tous les ennemis en zombies sans armes, avec leurs sprites et leurs grognements. Ils n\'attaquent que s\'ils vous repèrent. Sans vagues.',
				ds_mutator_waves_name = 'Vagues',
				ds_mutator_waves_description = 'Ajoute les vagues infinies : de petits groupes de 2 à 4. Un bonus au choix après chaque vague, et une vague spéciale sur cinq. Utilisable seul ou avec le mode zombie.',
				ds_mutator_scavenge_name = 'Ravitaillement éloigné',
				ds_mutator_scavenge_description = 'Variante des vagues : armes et munitions attendent dans des caches autour de la carte, les meilleures au plus loin du départ, gardées par des infectés. Réapprovisionnées entre les vagues. Active aussi Vagues. Cochée d\'avance sur QUARANTAINE.',
				ds_msg_scavenge_restock = 'Caches réapprovisionnées : les meilleures sont les plus loin',
				ds_mutator_night_name = 'Vision nocturne',
				ds_mutator_night_description = 'Noir complet hors de votre champ de vision. Vos lunettes de vision nocturne ont une batterie : éteignez-les pour la recharger. Sans elles, vous voyez à peine, et de moins en moins loin. Utilisable seul ou avec les autres.',
				ds_mutator_escape_name = 'Percée',
				ds_mutator_escape_description = 'Traversez la carte jusqu\'à la sortie par une route infestée, avant que la horde arrive par-derrière : en silence, à coups de feu ou par un détour. Active aussi Zombie, et remplace Vagues. Sur ANTIDOTE, le compte à rebours de Steve est coupé.',
				ds_mutator_infection_name = 'Infection',
				ds_mutator_infection_description = 'Griffures et projections fongiques vous contaminent peu à peu : à force, vous êtes infecté, pour de bon. Aucun remède : gémissements que les zombies entendent, vue trouble, course plus lente, puis perte de santé. Bandages et trousses ne soignent que les blessures. Active aussi Zombie. Utilisable avec les autres.',
				ds_mutator_rising_name = 'Morts qui se relèvent',
				ds_mutator_rising_description = 'Environ un zombie tué sur quatre se relève, une seule fois. Le corps tressaille et râle juste avant : visez-le (clic droit) et tirez, frappez-le ou achevez-le au sol. Active aussi Zombie. Utilisable avec les autres.',
				ds_mutator_minimap_name = 'Mini-carte',
				ds_mutator_minimap_description = 'Une mini-carte en haut à gauche : les murs en gris sombre sur fond noir, les ennemis en vie en points rouges, vous en flèche bleue. Elle vous suit. Utilisable seule ou avec les autres.',
				ds_mutator_katana_name = 'Katana',
				ds_mutator_katana_description = 'En mode zombie seulement. Vous portez un katana en plus de vos autres armes, sur sa propre touche. Quatre coups d\'affilée vous essoufflent, et la lame s\'ébrèche : 80 dégâts neuve, 45 usée. Lame neuve à chaque mission et toutes les cinq vagues. Il vient du mod Katana (Workshop Steam) ; sans lui, vous recevez un couteau de lancer.',
				ds_mutator_debug_name = 'Debug (mode dieu)',
				ds_mutator_debug_description = 'Pour les essais : aucune blessure ni mort, vous traversez les murs, portes et obstacles, et le compte à rebours de Steve attend. Utilisable avec les autres.',
			})
		end)
		-- La règle « aucun remède » doit se lire au menu dans toutes les langues du jeu ;
		-- une langue inconnue du jeu ne bloque pas les autres.
		for language, text in pairs({
			ger = 'Kratzer und Speichel verseuchen dich nach und nach: Irgendwann bist du infiziert, und zwar endgültig. Keine Heilung: Stöhnen, das Zombies hören, trübe Sicht, langsameres Rennen, dann Gesundheitsverlust. Verbände und Medkits heilen nur Wunden. Aktiviert auch Zombie. Mit den anderen kombinierbar.',
			spa = 'Arañazos y escupitajos te contaminan poco a poco: al final quedas infectado para siempre. No hay cura: gemidos que los zombis oyen, visión borrosa, carrera más lenta y luego pérdida de salud. Vendas y botiquines solo curan heridas. Activa también Zombie. Se puede usar con los demás.',
			ptbr = 'Arranhões e cusparadas contaminam você aos poucos: uma hora a infecção pega, e é para sempre. Sem cura: gemidos que os zumbis ouvem, visão turva, corrida mais lenta e depois perda de saúde. Bandagens e kits médicos só curam ferimentos. Também ativa Zombie. Pode ser usado com os outros.',
			pl = 'Zadrapania i plwociny skażają cię stopniowo: w końcu jesteś zakażony na dobre. Nie ma leku: jęki słyszane przez zombie, mętny wzrok, wolniejszy bieg, potem utrata zdrowia. Bandaże i apteczki leczą tylko rany. Włącza też Zombie. Można łączyć z innymi.',
			ru = 'Царапины и плевки постепенно заражают вас: в конце концов заражение наступает, и навсегда. Лекарства нет: стоны, которые слышат зомби, муть в глазах, медленный бег, затем потеря здоровья. Бинты и аптечки лечат только раны. Также включает Zombie. Сочетается с остальными.',
			tr = 'Çizikler ve tükürükler seni yavaş yavaş kirletir: sonunda kalıcı olarak enfekte olursun. Tedavi yok: zombilerin duyduğu inlemeler, bulanık görüş, yavaş koşu, sonra sağlık kaybı. Bandaj ve ilk yardım yalnız yaraları iyileştirir. Zombie\'yi de açar. Diğerleriyle kullanılabilir.',
			cns = '抓伤和唾液会逐渐污染你：积累过多就会感染，且无法逆转。无药可救：丧尸能听见的痛苦呻吟、视线模糊、跑速下降，随后生命值流失。绷带和急救包只能治伤口。同时启用 Zombie。可与其他模式同时使用。',
			cn = '抓傷和唾液會逐漸污染你：累積過多就會感染，且無法逆轉。無藥可救：喪屍聽得見的痛苦呻吟、視線模糊、跑速下降，接著生命值流失。繃帶和急救包只能治傷口。同時啟用 Zombie。可與其他模式同時使用。',
			jp = '引っかき傷や唾液で少しずつ汚染され、溜まりきると感染して元に戻れない。治療法はない。ゾンビに聞こえるうめき声、視界のかすみ、走る速度の低下、そして体力の減少。包帯と救急キットは傷を治すだけ。Zombieも有効になる。他と併用可能。',
			kr = '긁힘과 침이 조금씩 몸을 오염시키고, 쌓이면 되돌릴 수 없이 감염됩니다. 치료법 없음: 좀비가 듣는 신음, 흐린 시야, 느려진 달리기, 이어서 체력 감소. 붕대와 구급상자는 상처만 치료합니다. Zombie도 켜집니다. 다른 모드와 함께 사용할 수 있습니다.',
		}) do
			pcall(function()
				translationAPI.addBulk(language, { ds_mutator_infection_description = text })
			end)
		end
		for language, text in pairs({
			ger = { 'Ferne Vorräte',
				'Wellen-Variante: Waffen und Munition liegen in Verstecken rund um die Karte, die besten am weitesten vom Start entfernt und von Infizierten bewacht. Zwischen den Wellen aufgefüllt. Aktiviert auch Wellen. In QUARANTINE vorausgewählt.',
				'Verstecke aufgefüllt: je weiter, desto besser' },
			spa = { 'Suministros lejanos',
				'Variante de oleadas: armas y munición esperan en escondites por el mapa, las mejores lo más lejos del inicio y vigiladas por infectados. Se reponen entre oleadas. Activa también Oleadas. Marcada de entrada en QUARANTINE.',
				'Escondites repuestos: cuanto más lejos, mejor' },
			ptbr = { 'Suprimentos distantes',
				'Variante das ondas: armas e munição esperam em esconderijos pelo mapa, as melhores bem longe do início e vigiadas por infectados. Repostas entre as ondas. Também ativa Ondas. Já vem marcada em QUARANTINE.',
				'Esconderijos reabastecidos: quanto mais longe, melhor' },
			pl = { 'Odległe zapasy',
				'Wariant fal: broń i amunicja czekają w skrytkach na mapie, najlepsze najdalej od startu i pilnowane przez zarażonych. Uzupełniane między falami. Włącza też Fale. Domyślnie zaznaczone w QUARANTINE.',
				'Skrytki uzupełnione: im dalej, tym lepiej' },
			ru = { 'Дальние припасы',
				'Вариант волн: оружие и патроны лежат в тайниках по карте, лучшие — дальше всего от старта под охраной заражённых. Пополняются между волнами. Также включает волны. В QUARANTINE отмечено по умолчанию.',
				'Тайники пополнены: чем дальше, тем лучше' },
			tr = { 'Uzak erzak',
				'Dalga çeşidi: silah ve mermi haritadaki zulalarda bekler, en iyileri başlangıçtan en uzakta ve enfektelerin koruması altında. Dalgalar arasında yenilenir. Dalgaları da açar. QUARANTINE haritasında varsayılan olarak işaretlidir.',
				'Zulalar yenilendi: ne kadar uzak, o kadar iyi' },
			cns = { '远处补给',
				'波次变体：武器和弹药藏在地图各处的补给点，离起点越远越好，并有感染者看守。每波之间补充。同时启用波次。在 QUARANTINE 中默认勾选。',
				'补给点已补充：越远越好' },
			cn = { '遠處補給',
				'波次變體：武器和彈藥藏在地圖各處的補給點，離起點越遠越好，並有感染者看守。每波之間補充。同時啟用波次。在 QUARANTINE 中預設勾選。',
				'補給點已補充：越遠越好' },
			jp = { '遠方の補給',
				'ウェーブの変化形：武器と弾薬はマップ各地の隠し場所にあり、開始地点から遠いほど上質で、感染者が守っている。ウェーブの合間に補充。ウェーブも有効になる。QUARANTINE では初期状態でオン。',
				'隠し場所を補充：遠いほど上物' },
			kr = { '먼 보급품',
				'웨이브 변형: 무기와 탄약이 맵 곳곳의 은닉처에 있으며, 시작점에서 멀수록 좋고 감염자가 지킵니다. 웨이브 사이에 다시 채워집니다. 웨이브도 켜집니다. QUARANTINE에서는 기본으로 선택됩니다.',
				'은닉처 보충: 멀수록 좋습니다' },
		}) do
			pcall(function()
				translationAPI.addBulk(language, { ds_mutator_scavenge_name = text[1],
					ds_mutator_scavenge_description = text[2], ds_msg_scavenge_restock = text[3] })
			end)
		end
	end

	local function loadRuntime()
		if state.runtimeLoaded then return true end
		-- L'ordre est intentional : la config et les textes doivent exister
		-- avant les modules qui les utilisent. Aucun de ces requires n'a lieu
		-- tant que activate() n'a pas été appelé par le mutator.
		state.config = safeRequire('scripts/config')
		safeRequire('localization/fr')
		safeRequire('localization/en')
		state.audio = safeRequire('scripts/audio_director')
		state.controller = safeRequire('scripts/controller')
		if not state.controller then
			log('runtime non charge : controller absent')
			return false
		end
		state.journal = safeRequire('scripts/log')
		state.runtimeLoaded = true
		-- MOD_DIRECTORY a ete remis a nil par le chargeur apres main.lua et
		-- n'est pas visible dans MODENV. maps:getData conserve en revanche le
		-- dossier reel de la map ; le transmettre avant tout enregistrement.
		if state.modDirectory then
			if state.audio and state.audio.setModDirectory then
				state.audio.setModDirectory(state.modDirectory)
			end
			if state.controller.setModDirectory then
				state.controller.setModDirectory(state.modDirectory)
			end
		end
		if state.audio and state.modDirectory then
			pcall(function() state.audio.registerAll() end)
			pcall(function() state.audio.registerPlaylist() end)
		elseif state.audio then
			log('ERREUR : dossier du mod introuvable, audio non enregistre')
		end
		log('runtime DEAD SIGNAL charge à la demande')
		return true
	end

	local function anyFeature()
		local features = state.features
		return features.zombie or features.waves or features.night or features.escape
			or features.infection or features.rising or features.debug or features.scavenge
			or features.minimap -- pas katana : il ne vaut qu'en mode zombie
			or state.extension
	end

	--- Effet réel d'un mutator coché : Percée (escape), Infection et Morts qui se relèvent
	-- activent Zombie, Percée remplace Vagues.
	local function effective(id)
		local features = state.features
		if id == 'zombie' then
			return features.zombie or features.escape or features.infection or features.rising
				or state.extension
		end
		if id == 'waves' then return (features.waves or features.scavenge) and not features.escape end
		if id == 'scavenge' then return features.scavenge and not features.escape end
		return features[id] == true
	end

	local function pushFeatures()
		if not (state.controller and state.controller.setFeature) then return end
		for _, mutator in ipairs(MUTATORS) do
			pcall(function()
				state.controller:setFeature(mutator.id, effective(mutator.id))
			end)
		end
	end

	local function startRuntime(forced)
		if not (forced or anyFeature()) then return false end
		if not loadRuntime() then return false end
		pushFeatures()
		if state.started then return true end
		-- Appel DOT volontaire : controller.start qualifie lui-même le contrôleur.
		local ok, err = pcall(state.controller.start)
		if not ok then
			log('ERREUR au démarrage du contrôleur : ' .. tostring(err))
			return false
		end
		state.started = true
		log('runtime DEAD SIGNAL démarré (zombie=' .. tostring(state.features.zombie)
			.. ', waves=' .. tostring(state.features.waves)
			.. ', night=' .. tostring(state.features.night)
			.. ', escape=' .. tostring(state.features.escape)
			.. ', infection=' .. tostring(state.features.infection)
			.. ', rising=' .. tostring(state.features.rising) .. ')')
		return true
	end

	local function stopRuntime()
		if state.started and state.controller and state.controller.stop then
			local ok, err = pcall(state.controller.stop)
			if not ok then log('ERREUR stop contrôleur : ' .. tostring(err)) end
		end
		state.started = false
		if state.audio and state.audio.setTankLayer then
			pcall(function() state.audio.setTankLayer(false) end)
		end
	end

	local function setFeature(name, enabled, source)
		if state.features[name] == nil then return false end
		enabled = enabled == true
		if enabled and not loadRuntime() then return false end
		state.features[name] = enabled
		state.active = anyFeature()
		pushFeatures()
		if state.active then
			if not state.started then
				if not startRuntime() then return false end
			elseif state.controller and state.controller.onFeaturesChanged then
				pcall(function() state.controller:onFeaturesChanged() end)
			end
		else
			stopRuntime()
		end
		log('feature ' .. name .. '=' .. tostring(enabled)
			.. ' (' .. tostring(source or 'callback') .. ')')
		return true
	end

	--- Le « mode zombie » du menu principal : comme le mutator Zombie, sans case à cocher,
	-- avec l'interface verte. Jamais allumé : rien n'est lu.
	local function setExtension(enabled)
		enabled = enabled == true
		if state.extension == enabled then return true end
		if enabled and not loadRuntime() then return false end
		state.extension = enabled
		state.active = anyFeature()
		local tint = safeRequire('scripts/ui_tint')
		if tint then
			if enabled then tint.apply({ log = log }) else tint.restore() end
		end
		pushFeatures()
		if not state.active then
			stopRuntime()
		elseif not state.started then
			return startRuntime()
		elseif state.controller.onFeaturesChanged then
			pcall(function() state.controller:onFeaturesChanged() end)
		end
		return true
	end
	api.setExtension = setExtension

	--- Une partie jouée en mode zombie note le mutator (retiré du menu) : sa sauvegarde le
	-- rejoue avant de charger ses zombies, même si le mode est éteint depuis.
	local function markPlaythrough(world)
		local playthrough = state.extension and world and gameAPI.playthrough
		if not (playthrough and playthrough.addDifficultyMutator and state.mutators.zombie) then return end
		local ok, err = pcall(playthrough.addDifficultyMutator, playthrough, state.mutators.zombie)
		if not ok then log('mode zombie non noté dans la partie : ' .. tostring(err)) end
	end

	--- Zombie n'est plus une case à cocher. Il reste connu par son identifiant
	-- (game.DIFFICULTY_MUTATORS_BY_ID) pour les sauvegardes et les cartes du mod qui le posent.
	local function hideZombieMutator()
		local list = gameAPI.DIFFICULTY_MUTATORS
		for i = #(list or {}), 1, -1 do
			if list[i] == state.mutators.zombie then table.remove(list, i) end
		end
	end

	--- Bouton du menu principal. Sans menu (tests), rien n'est requis.
	local function installMenu()
		local menu = deps.mainMenu or mainMenu
		if not (menu and menu.addMenuCreator) then return end
		local zombieState, zombieMenu = safeRequire('scripts/zombie_state'), safeRequire('scripts/zombie_menu')
		if not (zombieState and zombieMenu) then return end
		local ok, err = pcall(zombieMenu.install, {
			mainMenu = menu, gui = deps.gui or gui, state = zombieState, sync = setExtension,
			painter = function() return safeRequire('scripts/story_painter') end,
			modDirectory = state.modDirectory, translation = translationAPI, _T = translateFn, log = log,
		})
		if not ok then log('bouton du mode zombie impossible : ' .. tostring(err)) end
	end

	--- Nom affiché de l'antidote. La recherche du jeu (objective_pickup.findByKey)
	-- compare la clé au rang dans la liste : elle ne trouve jamais rien et tous les
	-- objets d'objectif s'appellent « Compromising material ». On pose donc le nom.
	local function nameAntidote(world)
		for _, object in ipairs(world.objects or {}) do
			if object.class == 'objective_pickup' then
				object.nameData = { key = 'ds_antidote_item', name = 'Antidote' }
			end
		end
	end

	--- Flèche du jeu vers le prochain point (scripts/guide.lua) et carte d'ensemble (guide_hud), à chaque chargement.
	local function startGuide(world)
		local guide, data = safeRequire('scripts/guide'), safeRequire('scripts/antidote_data')
		if not (guide and data) then return end
		local hud, floors = safeRequire('scripts/guide_hud'), safeRequire('scripts/floors')
		local points
		if guide.points then
			local okPoints, list = pcall(guide.points, data)
			if okPoints then points = list else log('points du parcours : ' .. tostring(list)) end
		end
		local shown = hud and hud.start and hud.start({ log = log, hidden = function() return state.features.escape end })
		local ok, err = pcall(guide.start, {
			points = points, levelOf = floors and floors.of, show = shown,
			states = deps.gameStateService or gameStateService, scenes = deps.cutscene or cutscene,
			player = deps.getPlayerActor or getPlayerActor, data = data.guide, log = log,
			active = function() return gameAPI.worldObject == world end,
		})
		if not ok then log('flèche de guidage impossible : ' .. tostring(err)) end
	end

	--- La carte ANTIDOTE démarre le runtime même sans mutator coché. Le contrôleur
	-- n'écoutait pas encore : on lui transmet nous-mêmes ce premier chargement.
	local function onMapLoaded()
		local world = gameAPI and gameAPI.worldObject
		markPlaythrough(world)
		local mapID = world and world.getMapID and world:getMapID()
		if mapID ~= STORY_MAP_ID and not IS_SOURDINE[mapID] then
			-- Carte quittée : sans mutator, aucun `remove` n'arrêterait le runtime.
			if state.started and not anyFeature() then stopRuntime() end
			return false
		end
		if mapID == STORY_MAP_ID then
			nameAntidote(world)
			startGuide(world)
		end
		local art = safeRequire('scripts/world_art')
		if art and art.audit then pcall(art.audit, world) end
		if state.started then return false end
		if not startRuntime(true) then return false end
		log('carte ' .. mapID .. ' : runtime démarré sans mutator')
		if state.controller.onMapLoaded then state.controller:onMapLoaded() end
		return true
	end
	api.onMapLoaded = onMapLoaded

	--- ANTIDOTE ne se sauvegarde seule qu'à la prise de l'antidote (scripts/radio.lua) : on
	-- retire ici la sauvegarde de début de niveau, reprise et redémarrage compris. Le jeu la
	-- fait depuis game.nextFrameGameSaveState.update (game.lua:369), ajouté par world.lua:5597
	-- quand la campagne le demande (custom_level : oui). La sauvegarde manuelle et la mise en
	-- mémoire du début de niveau (world.lua:5550, world:save), que reprend la mort, restent.
	--- Groupe « Zombie » de l'écran « Load map », mode zombie allumé seulement. Mode
	-- éteint, les deux cartes ne sont listées nulle part (levelListed, lu par le seul
	-- menu) mais restent enregistrées : leurs sauvegardes se chargent. La liste d'un
	-- groupe ne contient que des identifiants (chaînes), game/maps.lua les relit avec
	-- getData ; le champ campaignCategoryID d'un descripteur y mettrait la table, d'où
	-- un groupe vide : on ne l'utilise pas.
	-- L'état est relu à chaque ouverture de l'écran (main_menu.lua, openMapLoadDialog) :
	-- la bascule du bouton prend effet à chaud. Le jeu dessine les campagnes terminées
	-- avant les groupes : le temps de cette ouverture, on glisse le nôtre devant.
	local function note(text)
		local report = safeRequire('scripts/run_report')
		if type(report) == 'table' and report.writeGroupNote then pcall(report.writeGroupNote, text) end
	end

	--- La liste d'un écran de niveaux sans les cartes d'édition « 0_zombie_… ».
	-- Ses entrées sont des noms de fichier, ou des objets de l'éditeur.
	local function playable(list)
		local shown = {}
		for _, entry in ipairs(list) do
			local name = entry
			if type(entry) ~= 'string' then name = entry.getID and entry:getID() or entry.id end
			if not (type(name) == 'string' and name:find('^0_zombie_')) then shown[#shown + 1] = entry end
		end
		return shown
	end

	local function groupMaps()
		if not (mapsAPI.registerCategory and mapsAPI.getData) then return end
		local ok, err = pcall(function()
			local ids, datas = {}, {}
			-- Les deux QUARANTAINE dans le groupe « Zombie » (quarantine_usine sinon reléguée
			-- dans « Miscellaneous ») ; antidote inchangée.
			for _, id in ipairs({ MAP_ID, MAP_USINE_ID, STORY_MAP_ID }) do
				local data = mapsAPI:getData(id)
				if data then
					ids[#ids + 1] = id
					datas[#datas + 1] = data
				end
			end
			if #ids == 0 then return end
			-- « Zombie » : le même mot dans toutes les langues.
			mapsAPI:registerCategory(MAP_CATEGORY_ID, 'ds_map_category_zombie', 'Zombie', ids)
			local ours
			for index, category in ipairs(mapsAPI.registeredMapCategories) do
				if category.id == MAP_CATEGORY_ID then
					ours = table.remove(mapsAPI.registeredMapCategories, index)
					table.insert(mapsAPI.registeredMapCategories, 1, ours)
					break
				end
			end
			if not ours then return end

			local function show()
				local zombieState = safeRequire('scripts/zombie_state')
				local on = zombieState ~= nil and zombieState.isActive() == true
				-- SOURDINE est enregistrée après ce module : relue à chaque ouverture.
				local all = {}
				for _, data in ipairs(datas) do all[#all + 1] = data end
				for _, id in ipairs(SOURDINE_MAPS) do
					local okData, data = pcall(mapsAPI.getData, mapsAPI, id)
					if okData and data and data.id == id then all[#all + 1] = data end
				end
				for _, data in ipairs(all) do data.levelListed = on end
				-- Une liste vide : le jeu n'affiche pas le titre du groupe.
				ours.levelDataList = on and all or {}
				return on
			end
			-- Le menu plante sans cette liste : on la pose sans attendre le jeu.
			ours.levelDataList = {}

			-- Des mods chargés après le nôtre remplacent openMapLoadDialog en entier
			-- (« Realism Difficulty », Workshop 3646493502) : posé au chargement, notre
			-- habillage disparaissait. On habille donc la méthode en place une fois tous les
			-- mods chargés (game.lua, onGameStartup : steam.LoadMods puis POST_MODS_LOADED).
			local function install()
				local menu = deps.mainMenu or mainMenu
				local open = menu and menu.openMapLoadDialog
				if not open then
					note('écran Load map introuvable')
					return log('écran « Load map » introuvable : groupe Zombie absent')
				end
				-- Nos cartes d'édition (tools/cartes_editeur.py) se modifient dans l'éditeur ;
				-- elles ne se jouent pas : « Load map » ne les liste pas.
				local fill = menu._fillLevels
				if fill then
					menu._fillLevels = function(self, list, ...)
						local okShown, shown = pcall(playable, list)
						return fill(self, okShown and shown or list, ...)
					end
				end
				menu.openMapLoadDialog = function(self, campaign, ...)
					local okShow, on = pcall(show)
					if not okShow then log('groupe Zombie : ' .. tostring(on)) end
					-- Liste d'une seule campagne : le jeu n'y met aucun groupe.
					if campaign or not (okShow and on) then
						note('ouvert sans tri : campagne=' .. tostring(campaign ~= nil) .. ' actif=' .. tostring(on))
						return open(self, campaign, ...)
					end
					local campaignGroup, mapGroup = self.createCampaignLevelCategory, self.createMapListCategory
					if not (campaignGroup and mapGroup) then return open(self, campaign, ...) end
					local placed
					local function first(menuSelf, seen, scroller, levels)
						if placed then return end
						placed = true
						mapGroup(menuSelf, ours, seen, scroller, levels)
					end
					self.createCampaignLevelCategory = function(menuSelf, data, seen, scroller, levels)
						first(menuSelf, seen, scroller, levels)
						return campaignGroup(menuSelf, data, seen, scroller, levels)
					end
					self.createMapListCategory = function(menuSelf, category, seen, scroller, levels)
						first(menuSelf, seen, scroller, levels)
						if category ~= ours then return mapGroup(menuSelf, category, seen, scroller, levels) end
					end
					local opened, why = pcall(open, self, campaign, ...)
					self.createCampaignLevelCategory, self.createMapListCategory = campaignGroup, mapGroup
					note('ouvert, placé=' .. tostring(placed == true))
					if not opened then error(why, 0) end
				end
				note('installé')
			end

			local loaded = gameAPI.EVENTS and gameAPI.EVENTS.POST_MODS_LOADED
			if loaded and eventsAPI and eventsAPI.addDirectReceiver then
				state.modsReceiver = { handleEvent = function()
					local okInstall, errInstall = pcall(install)
					if not okInstall then
						note('installation impossible : ' .. tostring(errInstall))
						log('groupe de cartes Zombie impossible : ' .. tostring(errInstall))
					end
				end }
				if pcall(eventsAPI.addDirectReceiver, eventsAPI, state.modsReceiver, { loaded }, 'handleEvent') then
					return
				end
			end
			install()
		end)
		if not ok then
			note('installation impossible : ' .. tostring(err))
			log('groupe de cartes Zombie impossible : ' .. tostring(err))
		end
	end

	local function skipStartSave()
		local saver = gameAPI.nextFrameGameSaveState
		local update = saver and saver.update
		if not update then return log('sauvegarde de début de niveau : état du jeu absent') end
		saver.update = function(self, dt)
			local world = gameAPI.worldObject
			if not (world and world.getMapID) or world:getMapID() ~= STORY_MAP_ID then
				return update(self, dt)
			end
			local states = deps.gameStateService or gameStateService
			states:removeState(self)
		end
	end

	local function listenToStoryMap()
		local ok, err = pcall(function()
			state.mapReceiver = { handleEvent = function()
				local okLoad, errLoad = pcall(onMapLoaded)
				if not okLoad then log('ERREUR carte ' .. STORY_MAP_ID .. ' : ' .. tostring(errLoad)) end
			end }
			eventsAPI:addDirectReceiver(state.mapReceiver, { gameAPI.EVENTS.MAP_LOADED,
				gameAPI.EVENTS.RETURNED_TO_MAIN_MENU }, 'handleEvent')
		end)
		if not ok then log('écoute de la carte ' .. STORY_MAP_ID .. ' impossible : ' .. tostring(err)) end
	end

	--- Coche d'avance les mutators d'une de nos cartes, choisie dans la liste des niveaux.
	-- Preuves (_reference/api_dump/game) : main_menu/gui/map_selection_button.lua:16 ->
	-- game.lua:3236 setDesiredMap déclenche MAP_SELECTED ; 3313 addDesiredDifficultyMutator
	-- (rend false si la case l'était déjà), 3331 removeDesiredDifficultyMutator ; la case lit
	-- cette liste à chaque image (difficulty_mutator_checkbox.lua:17).
	-- On ne retire que ce qu'on a coché, dès qu'un autre niveau ou une campagne est choisi
	-- (refermer la liste choisit la campagne d'avant : main_menu.lua:820).
	-- Au lancement, loadMap (game.lua:3549) choisit d'abord la campagne nil : on oublie tout.
	-- Il referme ensuite la liste, ce qui rechoisit une campagne AVANT d'appliquer les cases :
	-- sans cet oubli, on les décocherait juste avant la partie.
	local function onMenuChoice(eventID, choice)
		local mapChosen = eventID == gameAPI.EVENTS.MAP_SELECTED
		-- Deuxième clic sur le même niveau : ce que le joueur a décoché le reste.
		if mapChosen and choice ~= nil and choice == state.menuMap then return end
		local ours = state.checked or {}
		state.checked, state.menuMap = {}, mapChosen and choice or nil
		if choice == nil then return end
		state.unchecking = true -- nos propres retraits ne sont pas un refus du joueur
		for _, mutator in ipairs(ours) do gameAPI.removeDesiredDifficultyMutator(mutator) end
		state.unchecking = false
		local wanted = {}
		for _, id in ipairs(mapChosen and CHECKED[choice] or {}) do wanted[#wanted + 1] = id end
		-- Ailleurs, en mode zombie : ce que le joueur a décoché ne revient pas (le jeu
		-- rechoisit la campagne au lancement).
		if state.extension and not (mapChosen and CHECKED[choice]) then
			for _, id in ipairs(ZOMBIE_MODE_CHECKED) do
				if not (state.refused or {})[id] then wanted[#wanted + 1] = id end
			end
		end
		-- Chapitre de SOURDINE terminé : ses modificateurs sont cochés, et peuvent se décocher.
		if mapChosen and IS_SOURDINE[choice] then
			local ok, list = pcall(function()
				return requireFn('scripts/sourdine_progress').removable(tonumber(choice:match('%d+$')))
			end)
			for _, id in ipairs(ok and list or {}) do wanted[#wanted + 1] = id end
		end
		for _, id in ipairs(wanted) do
			local mutator = state.mutators[id]
			if gameAPI.addDesiredDifficultyMutator(mutator) then
				state.checked[#state.checked + 1] = mutator
			end
		end
	end

	--- « Ravitaillement éloigné » coché d'avance rallumerait Vagues à lui seul : quand le
	-- joueur décoche Vagues, on retire aussi notre case. La sienne, cochée à la main, reste.
	local function onMutatorChanged(mutator)
		for _, id in ipairs(ZOMBIE_MODE_CHECKED) do
			if not state.unchecking and mutator == state.mutators[id] then
				state.refused = state.refused or {}
				state.refused[id] = not gameAPI.hasDesiredDifficultyMutator(mutator) or nil
			end
		end
		if mutator ~= state.mutators.waves or gameAPI.hasDesiredDifficultyMutator(mutator) then return end
		for index, ours in ipairs(state.checked or {}) do
			if ours == state.mutators.scavenge then
				table.remove(state.checked, index)
				gameAPI.removeDesiredDifficultyMutator(ours)
				return
			end
		end
	end

	local function listenToMenu()
		local ok, err = pcall(function()
			state.menuReceiver = { handleEvent = function(_, eventID, choice)
				local handle = onMenuChoice
				if eventID == gameAPI.EVENTS.MUTATOR_CHANGED then
					handle = function(_, mutator) return onMutatorChanged(mutator) end
				end
				local okChoice, errChoice = pcall(handle, eventID, choice)
				if not okChoice then log('ERREUR cases cochées d avance : ' .. tostring(errChoice)) end
			end }
			eventsAPI:addDirectReceiver(state.menuReceiver, { gameAPI.EVENTS.MAP_SELECTED,
				gameAPI.EVENTS.CAMPAIGN_SELECTED, gameAPI.EVENTS.MUTATOR_CHANGED }, 'handleEvent')
		end)
		if not ok then log('cases cochées d avance impossibles : ' .. tostring(err)) end
	end

	function api.activate(source, name)
		return setFeature(name or 'zombie', true, source)
	end

	function api.deactivate(source, name)
		return setFeature(name or 'zombie', false, source)
	end

	function api.isActive()
		return anyFeature()
	end

	function api.isFeatureActive(name)
		return state.features[name] == true
	end

	function api.getState()
		return state
	end

	function api.start()
		if state.bootstrapped then return api end
		state.bootstrapped = true
		registerBootstrapTranslations()
		-- Localisation des cartes uniquement : elle fait partie de leur
		-- déclaration et reste nécessaire sans le mutator.
		-- Aucun module de gameplay n'est requis à ce stade.
		safeRequire('maps/quarantine_localization')
		safeRequire('maps/quarantine_usine_localization')
		safeRequire('maps/antidote_localization')

		-- Seule la carte est enregistrée inconditionnellement.
		if mapsAPI and mapsAPI.registerModMap then
			local ok, err = pcall(function()
				mapsAPI:registerModMap('maps/', MAP_ID .. '.gdsmap')
			end)
			log('map quarantine enregistrée : ' .. tostring(ok)
				.. (ok and '' or (' err=' .. tostring(err))))
			-- Seconde map QUARANTAINE — USINE : recette sur la carte DLC iv1_5
			-- « Repurposed Factory » (scripts/quarantaine_recette.lua, appliquée au chargement
			-- par scripts/sourdine_carte.lua) ; aucun .gdsmap n'est copié dans le mod.
			-- DLC iv1_campaign_remaster requis : sans lui, lireJeu lève une erreur qui nomme
			-- la source au chargement de la carte (l'enregistrement, lui, réussit).
			local okUsine, errUsine = pcall(function()
				requireFn('scripts/sourdine_carte').enregistrer('quarantaine_recette',
					MAP_USINE_ID, requireFn('maps/quarantine_usine'))
			end)
			log('map ' .. MAP_USINE_ID .. ' enregistrée (recette iv1_5) : ' .. tostring(okUsine)
				.. (okUsine and '' or (' err=' .. tostring(errUsine))))
			local okStory, errStory = pcall(function()
				mapsAPI:registerModMap('maps/', STORY_MAP_ID .. '.gdsmap')
			end)
			log('map ' .. STORY_MAP_ID .. ' enregistrée : ' .. tostring(okStory)
				.. (okStory and '' or (' err=' .. tostring(errStory))))
			if okStory then
				listenToStoryMap()
				skipStartSave()
			end
			groupMaps()
			-- registerNew (game/maps.lua) copie le vrai MOD_DIRECTORY dans
			-- mapData.modDirectory. getData est exposée dans MODENV, contrairement
			-- a la globale elle-meme : c'est la source de verite pour les assets.
			if ok and mapsAPI.getData then
				local okData, mapData = pcall(function()
					return mapsAPI:getData(MAP_ID)
				end)
				if okData and type(mapData) == 'table' and mapData.modDirectory then
					state.modDirectory = mapData.modDirectory
					log('dossier des assets du mod recupere via maps:getData')
					local art = safeRequire('scripts/world_art') -- avant toute carte : voir ce fichier
					if art and art.load then art.load(state.modDirectory) end
				else
					log('ERREUR : maps:getData n a pas fourni modDirectory')
				end
			end
		else
			log('ERREUR : API maps absente, carte non enregistrée')
		end

		-- Un appel DOT par mutator : registerDifficultyMutators n'accepte qu'une
		-- table à la fois.
		for _, info in ipairs(MUTATORS) do
			local id = info.id
			state.mutators[id] = {
				id = id,
				display = translate('ds_mutator_' .. id .. '_name', info.name),
				description = translate('ds_mutator_' .. id .. '_description', info.description),
				apply = function() return api.activate('apply', id) end,
				postLoad = function() return api.activate('postLoad', id) end,
				remove = function() return api.deactivate('remove', id) end,
			}
		end
		state.mutator = state.mutators.zombie
		if gameAPI and gameAPI.registerDifficultyMutators then
			for _, info in ipairs(MUTATORS) do
				local ok, err = pcall(function()
					gameAPI.registerDifficultyMutators(state.mutators[info.id])
				end)
				log('mutator ' .. info.id .. ' enregistré : ' .. tostring(ok)
					.. (ok and '' or (' err=' .. tostring(err))))
			end
			hideZombieMutator()
			listenToMenu()
			installMenu()
		else
			log('ERREUR : game.registerDifficultyMutators absent')
		end
		return api
	end

	return api
end

--- Point d'entrée unique utilisé par files/main.lua.
function bootstrap.start(deps)
	if not bootstrap._default then
		bootstrap._default = bootstrap.new(deps)
	end
	return bootstrap._default:start()
end

-- Garde-fous de chargement (crashlogs 2026-12-27 14-18-54 et 20-36-31), installés
-- dès que main.lua requiert ce module : à cet instant load_game a déjà chargé
-- game/objects/objects_init, donc les globales `objects` et `game` existent
-- (preuve : load_game.lua requiert objects_init ; game.onGameStartup appelle
-- steam.LoadMods ensuite). Hors jeu (tests, outils) les globales sont absentes :
-- le bloc reste silencieux et sans effet. pcall obligatoire : une erreur ici
-- ferait échouer le require de main.lua et donc tout le mod.
pcall(function()
	if type(objects) == 'table' and type(objects.registeredByID) == 'table' then
		require('scripts/finishload_guard').install(objects, print)
	end
	if type(game) == 'table' and type(rawget(game, 'readMap')) == 'function' then
		require('scripts/map_guard').install(game, print)
	end
	-- Cache d'ennemis coherent (crash _checkVisionEnemy, idle.lua:1390) : game/actor
	-- requiert game/actors/goon dans son chunk principal, donc la classe goon est
	-- enregistree pendant load_game, avant le chargement des mods. Silencieux si
	-- absente ; zombie_types.register re-tente de toute facon (idempotent).
	require('scripts/vision_guard').install()
end)

return bootstrap
