-- DEAD SIGNAL — morts explosives différées et dégâts de zone réels.
--
-- La décision et la file sont pures/testables. L'exécution reproduit la
-- séquence observée dans game/cutscenes/actions/create_explosion.lua :
-- objects.create('frag_grenade'), placement, _explode(), puis
-- game.addDynamicObject(obj) EN POINT. Les shrapnels et achievements sont
-- neutralisés sur l'instance ; les dégâts/rayon viennent de config.fx.
local death_effects = {}
local log = require('scripts/log')
local spore_burst = require('scripts/spore_burst')

--- Zombie : la grenade du jeu ne sert plus qu'aux dégâts et au bruit. Retirés, sur cette
-- instance : createExplosionEffect (grenade_explosion, explosion_smoke, éclair orange, trois
-- ondes de choc), la marque de brûlure (scorchMarks) et le son frag_explode. Restent :
-- dégâts, lampes et vitres brisées, noise.emit (blastNoise), secousse (scripts/feedback.lua).
local function makeFungal(blast)
	blast.createExplosionEffect = function() end
	blast.scorchMarks = false
	local sounds = blast.playExplosionSounds
	if not sounds then return end
	blast.playExplosionSounds = function(self, ...)
		-- playExplosionSounds (grenade_base) émet le bruit puis joue le son : seul le son
		-- est rendu muet, le temps de cet appel.
		local real = sound
		if real then
			sound = setmetatable({ playWorld = function() end }, { __index = real })
		end
		local ok, err = pcall(sounds, self, ...)
		sound = real
		if not ok then error(err, 0) end
	end
end

function death_effects.new(cfg, rng)
	return {
		cfg = cfg or {},
		rng = rng or function() return 1 end,
		queue = {},
		totalQueued = 0,
		totalExploded = 0,
		-- Tués par une explosion : acteur -> profondeur. La mort est mise en file
		-- par le moteur (goon:die -> world:addNPCDeathQueue) et DIED part après la
		-- fin de l'explosion : sans cette marque, la chaîne repartirait de zéro.
		victims = setmetatable({}, { __mode = 'k' }),
	}
end

--- Retient une cible que l'explosion de profondeur `depth` vient de tuer.
function death_effects.markVictim(state, target, depth)
	if not state or not state.victims or type(target) ~= 'table' then return false end
	local killed = target.IN_DEATH_QUEUE == true or target.dead == true
		or (type(target.health) == 'number' and target.health <= 0)
	if not killed then return false end
	if state.victims[target] == nil then state.victims[target] = tonumber(depth) or 0 end
	return true
end

--- Profondeur de la mort d'un acteur : 0 pour une mort ordinaire, sinon celle de
-- l'explosion qui l'a tué, plus un.
function death_effects.deathDepth(state, target, activeDepth)
	local depth = activeDepth
	if depth == nil and state and state.victims and target ~= nil then
		depth = state.victims[target]
	end
	return depth and depth + 1 or 0
end

--- Ajoute une mort explosive si la catégorie et la profondeur l'autorisent.
-- depth=0 pour une mort ordinaire, 1 pour une victime d'une première
-- explosion, etc. Retourne true uniquement si une entrée a été fileée.
function death_effects.enqueue(state, category, x, y, depth)
	if not state or type(x) ~= 'number' or type(y) ~= 'number' then return false end
	local cfg = state.cfg or {}
	depth = tonumber(depth) or 0
	if depth < 0 or depth > (cfg.maxChainDepth or 0) then return false end
	local chances = cfg.chances or {}
	local chance = tonumber(chances[category]) or 0
	if chance <= 0 then return false end
	if chance < 1 and (state.rng() >= chance) then return false end
	local cap = math.max(0, math.floor(cfg.maxQueue or 0))
	if cap == 0 or #state.queue >= cap then return false end
	state.queue[#state.queue + 1] = {
		category = category,
		x = x,
		y = y,
		depth = depth,
	}
	state.totalQueued = state.totalQueued + 1
	return true
end

--- Retire la prochaine explosion (FIFO), sans jamais faire croître la file.
function death_effects.next(state)
	if not state or #state.queue == 0 then return nil end
	return table.remove(state.queue, 1)
end

--- Exécute une explosion avec l'API réelle du jeu. `api` est injectable pour
-- les tests : { objects=..., game=..., player=... }. Les shrapnels et les
-- achievements sont neutralisés sur cette instance ; les effets visuels et
-- lumineux vanilla de l'explosion sont conservés.
-- cfg.damageFor(cible, distance), facultatif, fixe les dégâts d'une cible : un
-- nombre, false pour l'épargner, nil pour garder le calcul du jeu.
-- cfg.onVictim(cible), facultatif, est appelé après chaque cible touchée.
-- cfg.fungal, facultatif : éclosion de spores (scripts/spore_burst.lua) à la place du feu.
-- Sans lui (tonneaux des égouts), l'explosion reste celle du jeu.
-- PREUVE : game.dealExplosionDamage appelle inflictor:onBlast(cible, distance)
-- (game src 2395) ; frag_grenade:calculateDamage (src 34) vaut min(damage,
-- max(minDamage, ...)), donc damage quand les deux champs sont égaux.
function death_effects.explode(entry, cfg, api)
	if not entry then return false end
	cfg = cfg or {}
	api = api or {}
	local objectsAPI = api.objects or objects
	local gameAPI = api.game or game
	local player = api.player
	if player == nil and getPlayerActor then
		local ok, result = pcall(getPlayerActor)
		if ok then player = result end
	end
	player = player or (gameAPI and gameAPI.playerActor) or nil
	if not (objectsAPI and objectsAPI.create and gameAPI) then return false end

	local ok, err = pcall(function()
		local blast = objectsAPI.create('frag_grenade')
		if not blast then error('objects.create(frag_grenade) a retourné nil') end
		blast:setPos(entry.x, entry.y)
		if blast.setThrowPosition then blast:setThrowPosition(entry.x, entry.y) end
		blast:assignID()
		blast:onPlacedIntoMap()
		if blast.setDepth then blast:setDepth(0) end
		if blast.setZ then blast:setZ(0) end
		if blast.setVirtualHeight then blast:setVirtualHeight(0) end
		if blast.setThrower then blast:setThrower(player) end
		if blast.setUsePhysObjectAngle then blast:setUsePhysObjectAngle(false) end

		blast.damage = tonumber(cfg.damage) or 35
		blast.minDamage = tonumber(cfg.minDamage) or 8
		blast.damageAdd = 0
		blast.blastRange = tonumber(cfg.radius) or 110
		blast.armorPenetration = tonumber(cfg.armorPenetration) or 0
		blast.killsToAchievements = {}
		blast.shrapnelCfg = {
			amount = 0,
			damage = 0,
			armorPenetration = 0,
			flammableSequence = 0,
			speed = { 0, 0 },
			height = { 0, 0 },
		}
		if cfg.sound then
			blast.blastSound = cfg.sound
			blast.blastSoundIndoor = cfg.sound
		end
		if cfg.noiseRadius then blast.blastNoise = cfg.noiseRadius end
		-- Le jeu cherche ses cibles dans un carré de CÔTÉ blastRange centré sur
		-- l'explosion (grenade_base src 71) : au-delà de la moitié du rayon, presque
		-- personne n'était touché. Le carré couvre ici tout le rayon ; onBlast écarte
		-- ce qui en sort par les coins.
		local range, performBlast = blast.blastRange, blast.performBlast
		if performBlast then
			blast.performBlast = function(self)
				return performBlast(self, self.x - range, self.y - range, range * 2)
			end
		end
		local onBlast, damage, minDamage = blast.onBlast, blast.damage, blast.minDamage
		if onBlast then
			blast.onBlast = function(self, target, distance)
				if distance > range then return end
				local amount = nil
				if cfg.damageFor then amount = cfg.damageFor(target, distance) end
				if amount == false then return end
				self.damage, self.minDamage = amount or damage, amount or minDamage
				onBlast(self, target, distance)
				self.damage, self.minDamage = damage, minDamage
				if cfg.onVictim then cfg.onVictim(target) end
			end
		end

		if cfg.fungal then makeFungal(blast) end

		blast:_explode()
		if gameAPI.addDynamicObject then
			gameAPI.addDynamicObject(blast)
		end
	end)
	if not ok then
		if log and log.write then log.write('[DS] explosion échouée : ' .. tostring(err)) end
		return false
	end
	if cfg.fungal then spore_burst.spawn(entry.x, entry.y) end
	return true
end

return death_effects
