-- DEAD SIGNAL — campagne SOURDINE : les deux boss de scène (campagne/boss.md).
--
-- Petite couche au-dessus de scripts/boss.lua (inchangé) : elle lance le boss d'une scène,
-- le fait arriver au point voulu de l'arène, suit ses paliers et dit quand il est vaincu.
-- boss.summon refuse une espèce inconnue ou une partie sans directeur de vagues ; il ne fait
-- avancer le boss que si controller:update appelle boss.update.
--
-- Un combat ne bloque jamais la campagne : un boss perdu (panne, retiré sans mourir) est
-- relancé, puis abandonné ; la scène se poursuit alors comme s'il était vaincu.
local sourdine_bosses = {}

local boss = require('scripts/boss')
local log = require('scripts/log')

local function dlog(msg) log.write('[sourdine boss] ' .. tostring(msg)) end

sourdine_bosses.SCENES = {
	-- La maternité : moins de petits et une ponte moins fréquente que dans les vagues.
	-- Les scènes gardent le combat d'origine : sans les pouvoirs repris aux boss retirés.
	c2s6 = { id = 'couveuse', paliers = { 0.66, 0.33 },
		params = { every = 11, maxBrood = 6, spores = false } },
	-- La sortie du bunker.
	c3s5 = { id = 'blinde', paliers = { 0.5, 0.25 }, params = { charge = false, reseal = false } },
}

sourdine_bosses.RELANCES = 2       -- fois où un boss perdu revient avant qu'on l'abandonne
sourdine_bosses.AIDE = 0.15        -- santé retirée au boss par mort, à partir de la deuxième
sourdine_bosses.PLANCHER = 0.7     -- jamais en dessous de cette part de sa santé

-- morts par scène : gardées tant que le jeu tourne, y compris après un rechargement
sourdine_bosses.morts = {}

local run = nil      -- combat en cours
local finis = {}     -- scène -> 'vaincu' | 'abandonne'

local function try(npc, method)
	if not (npc and npc[method]) then return nil end
	local ok, a = pcall(npc[method], npc)
	if ok then return a end
	return nil
end

--- Part de santé du boss selon le nombre de morts sur la scène.
function sourdine_bosses.facteur(morts)
	local f = 1 - sourdine_bosses.AIDE * math.max(0, (morts or 0) - 1)
	return math.max(sourdine_bosses.PLANCHER, f)
end

local function emettre(nom, valeur)
	if not (run and run.surEvenement) then return end
	local ok, err = pcall(run.surEvenement, nom, run.scene, valeur)
	if not ok then dlog('évènement ' .. nom .. ' : ' .. tostring(err)) end
end

local function rendreApparition(owner)
	local hook = run and run.hook
	if not hook then return end
	if rawget(owner, 'spawnZombie') == hook.ours then rawset(owner, 'spawnZombie', hook.previous) end
	run.hook = nil
end

-- boss.lua fait arriver le boss à un point de vague, à 500 px au moins du joueur : dans une
-- arène, on lui substitue le point de la scène, le temps de son arrivée.
local function prendreApparition(owner)
	local at = run.arrivee
	if not at or run.hook then return end
	local previous = rawget(owner, 'spawnZombie')
	local original = owner.spawnZombie
	local ours = function(self, category, ...)
		if category == 'tank' and self.boss and self.boss.pending then
			return self:spawnZombieAt(category, at.x, at.y)
		end
		return original(self, category, ...)
	end
	rawset(owner, 'spawnZombie', ours)
	run.hook = { previous = previous, ours = ours }
end

-- boss.lua n'essaie rien sans au moins un point de vague.
local function assurerPoint(owner)
	local at = run.arrivee
	if at and #(owner.spawnPoints or {}) == 0 then
		owner.spawnPoints = { { x = at.x, y = at.y, id = 'ds_sourdine_boss' } }
	end
end

local function appeler(owner)
	assurerPoint(owner)
	prendreApparition(owner)
	local ok, summoned = pcall(boss.summon, owner, run.def.id)
	if ok and summoned then return true end
	dlog('boss.summon refuse ' .. run.def.id .. (ok and '' or ' : ' .. tostring(summoned)))
	rendreApparition(owner)
	return false
end

--- Lance le boss de la scène.
-- @param opts { arrivee = {x, y}, morts = n, surEvenement = function(nom, scene, valeur) }
--   évènements : 'arrive', 'palier' (seuil), 'vaincu', 'abandonne'
-- @return true, ou false et la raison
function sourdine_bosses.lancer(owner, scene, opts)
	opts = opts or {}
	local def = sourdine_bosses.SCENES[scene]
	if not def then return false, 'scene inconnue' end
	if not (owner and owner.director) then return false, 'pas de directeur de vagues' end
	if owner.playerDead then return false, 'joueur mort' end
	if run then
		if run.scene == scene then return true end
		return false, 'un autre boss est en cours'
	end
	-- un boss d'une vague ne doit pas être pris pour celui de la scène
	if owner.boss and (owner.boss.pending or #owner.boss.active > 0) then
		return false, 'un autre boss est en cours'
	end
	if opts.morts then
		sourdine_bosses.morts[scene] = math.max(opts.morts, sourdine_bosses.morts[scene] or 0)
	end
	run = { scene = scene, def = def, arrivee = opts.arrivee, surEvenement = opts.surEvenement,
		relances = 0, palier = 1, ratio = 1 }
	finis[scene] = nil
	if not appeler(owner) then
		run = nil
		return false, 'refus de boss.summon'
	end
	return true
end

local function finir(owner, issue)
	finis[run.scene] = issue
	rendreApparition(owner)
	emettre(issue)
	run = nil
end

-- Réglages propres à la scène, posés sur CE boss : boss_data reste intact pour les vagues.
local function adapter(b)
	if run.def.params then
		local def, params = {}, {}
		for k, v in pairs(b.def) do def[k] = v end
		for k, v in pairs(b.def.params) do params[k] = v end
		for k, v in pairs(run.def.params) do params[k] = v end
		def.params = params
		b.def = def
	end
	local npc = b.z.actor
	local max = math.floor(b.maxHealth * sourdine_bosses.facteur(sourdine_bosses.morts[run.scene]) + 0.5)
	b.fireBudget = b.fireBudget * max / b.maxHealth
	b.maxHealth = max
	-- un boss relancé garde les blessures qu'il avait
	pcall(function()
		npc:setMaxHealth(max)
		npc:setHealth(math.max(1, math.floor(max * run.ratio + 0.5)))
	end)
end

local function arrivant(owner)
	for _, b in ipairs(owner.boss and owner.boss.active or {}) do
		if b.def.id == run.def.id then return b end
	end
end

local function enCombat(owner, b)
	if owner.boss then
		for _, other in ipairs(owner.boss.active) do
			if other == b then return true end
		end
	end
	return false
end

--- À chaque image, à côté de boss.update (avant le retour anticipé sur la mort du joueur).
function sourdine_bosses.update(owner, dt)
	if not run or not dt or dt <= 0 then return end
	if owner.playerDead then
		sourdine_bosses.morts[run.scene] = (sourdine_bosses.morts[run.scene] or 0) + 1
		rendreApparition(owner)
		run = nil -- boss.reset est fait par le contrôleur ; la scène relancera à la reprise
		return
	end
	local b = run.b
	if b then
		local npc = b.z.actor
		local health = try(npc, 'getHealth')
		if try(npc, 'isDead') or (health and health <= 0) then return finir(owner, 'vaincu') end
		if health then run.ratio = math.min(1, health / b.maxHealth) end
		if enCombat(owner, b) then
			local seuil = run.def.paliers[run.palier]
			while seuil and run.ratio <= seuil do
				run.palier = run.palier + 1
				boss.giveMolotovs(2) -- la main est remise à deux cocktails
				emettre('palier', seuil)
				seuil = run.def.paliers[run.palier]
			end
			return
		end
		run.b = nil
	else
		b = arrivant(owner)
		if b then
			run.b = b
			rendreApparition(owner)
			adapter(b)
			emettre('arrive')
			return
		end
		if owner.boss and owner.boss.pending then
			assurerPoint(owner) -- les points dynamiques sont recalculés toutes les 5 s
			return
		end
	end
	-- ni en route ni en combat, et pas mort : perdu
	if run.relances >= sourdine_bosses.RELANCES then
		dlog(run.def.id .. ' perdu : la scène continue sans lui')
		return finir(owner, 'abandonne')
	end
	run.relances = run.relances + 1
	dlog(run.def.id .. ' perdu : relance ' .. run.relances)
	if not appeler(owner) then finir(owner, 'abandonne') end
end

--- Le boss de la scène est-il mort ?
function sourdine_bosses.vaincu(scene) return finis[scene] == 'vaincu' end

--- La scène peut-elle continuer (boss mort, ou abandonné après une panne) ?
function sourdine_bosses.termine(scene) return finis[scene] ~= nil end

--- Scène du combat en cours, ou nil.
function sourdine_bosses.enCours() return run and run.scene or nil end

--- Changement de map ou fin de partie (teardownMode).
function sourdine_bosses.arreter(owner)
	if run and owner then rendreApparition(owner) end
	run = nil
	finis = {}
end

return sourdine_bosses
