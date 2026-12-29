-- DEAD SIGNAL — retours à l'impact : un son quand le joueur touche, un choc sourd quand un
-- zombie tombe, la vue secouée quand quelque chose explose.
--
-- Le jeu n'a pas de secousse d'écran : camera:addRecoil (camera_extension.lua), le recul
-- des armes, qui revient seul au centre. L'explosion est repérée à la classe
-- frag_grenade (performBlast) : grenades du joueur et explosifs du mod (death_effects).
-- Rien avec le réglage « mouvements réduits ».
local feedback = {}

local config = require('scripts/config')
local log = require('scripts/log')
local audio_director = require('scripts/audio_director')
local near_zombies = require('scripts/near_zombies')

local function dlog(msg) log.write('[retours] ' .. tostring(msg)) end
local function cfg() return config.feedback or {} end

local IMPACTS = { sprinter = 'ds_impact_sprinter', tank = 'ds_impact_tank' }
local OUT_AND_BACK = 0.035 -- s entre deux à-coups

local state = { shake = 0, force = 0, side = 1, wait = 0, lastHit = -10, lastKill = -10,
	clock = 0, hooked = false, owner = nil }

local function reduced()
	local overlay = config.hud and config.hud.overlay
	return overlay ~= nil and overlay.reducedMotion == true
end

--- Force de la secousse (px) pour une explosion à `distance` du joueur.
function feedback.forceAt(distance, c)
	c = c or cfg()
	local range = c.shakeRange or 420
	if not distance or distance >= range then return 0 end
	return (c.shakeForce or 10) * (1 - distance / range)
end

--- Une explosion a eu lieu en (x, y).
function feedback.blast(x, y)
	local c, owner = cfg(), state.owner
	if c.enabled == false or c.shake == false or reduced() or not (owner and x and y) then return end
	local px, py = owner:getPlayerPos()
	if not px then return end
	local force = feedback.forceAt(math.sqrt((x - px) ^ 2 + (y - py) ^ 2), c)
	if force > state.force or state.shake <= 0 then
		state.force, state.shake, state.wait = force, force > 0 and (c.shakeTime or 0.35) or 0, 0
	end
end

--- Petite secousse brève (coup porté par le joueur : scripts/stomp.lua).
function feedback.jolt(force, time)
	local c = cfg()
	if c.enabled == false or c.shake == false or reduced() then return end
	if force and time and (force > state.force or state.shake <= 0) then
		state.force, state.shake, state.wait = force, time, 0
	end
end

--- L'éclair du jeu (frag_grenade : createFlash, lens_flare de 1000 px pendant 0,15 s)
-- remplit l'écran d'un voile blanc et orange. Plafonné à une lueur locale.
function feedback.softFlash(create)
	return function(size, duration, col, x, y)
		local c = cfg()
		local r, g, b, a = col:unpack()
		return create(math.min(size, c.flashSize or 260), duration,
			color(r, g, b, math.min(a, c.flashAlpha or 30)), x, y)
	end
end

local function hookFlash(class)
	local original = class.createExplosionEffect
	if not original then return end
	class.createExplosionEffect = function(self, ...)
		local create = state.owner and game and game.createFlash
		if not create then return original(self, ...) end
		-- remplacé le temps de cet effet seulement
		game.createFlash = feedback.softFlash(create)
		local ok, err = pcall(original, self, ...)
		game.createFlash = create
		if not ok then error(err, 0) end
	end
end

local function hookBlasts()
	if state.hooked then return end
	local class = objects and objects.registeredByID and objects.registeredByID['frag_grenade']
	if not (class and class.performBlast) then return end
	state.hooked = true
	hookFlash(class)
	local original = class.performBlast
	class.performBlast = function(self, ...)
		-- hors d'une partie du mod, state.owner est nil : la grenade reste celle du jeu
		pcall(feedback.blast, self.x, self.y)
		return original(self, ...)
	end
end

local function hit(owner, z)
	local c = cfg()
	if c.enabled == false or c.hitSounds == false or z.boss then return end
	if state.clock - state.lastHit < (c.hitEvery or 0.07) then return end
	state.lastHit = state.clock
	local npc = z.actor
	local ok, x, y = pcall(npc.getCenter, npc)
	if ok and x then
		audio_director.play(IMPACTS[z.category] or 'ds_impact_normal', x, y, npc, c.hitVolume or 0.8)
	end
end

local function listen(owner, z)
	local npc = z.actor
	if not npc or npc.__dsFeedback then return end
	npc.__dsFeedback = true
	for _, method in ipairs({ 'onHitBullet', 'onHitMelee' }) do
		local original = npc[method]
		if type(original) == 'function' then
			npc[method] = function(self, ...)
				pcall(hit, owner, z)
				return original(self, ...)
			end
		end
	end
end

--- Un zombie vient de tomber (les boss ont leur propre cri).
function feedback.onKill(owner, z)
	local c = cfg()
	if c.enabled == false or c.killSound == false or not (z and z.actor) or z.boss then return end
	if state.clock - state.lastKill < 0.12 then return end
	state.lastKill = state.clock
	local ok, x, y = pcall(z.actor.getCenter, z.actor)
	if ok and x then audio_director.play('ds_impact_tank', x, y, nil, c.killVolume or 0.7) end
end

function feedback.reset()
	state.shake, state.force, state.wait, state.owner = 0, 0, 0, nil
end

function feedback.update(owner, dt)
	if cfg().enabled == false or not dt or dt <= 0 then return end
	local ok, err = pcall(function()
		state.owner = owner
		state.clock = state.clock + dt
		hookBlasts()
		for _, z in ipairs(near_zombies.list(owner)) do listen(owner, z) end
		if state.shake <= 0 then return end
		state.shake, state.wait = state.shake - dt, state.wait - dt
		if state.wait > 0 then return end
		state.wait, state.side = OUT_AND_BACK, -state.side
		local force = state.force * math.max(0, state.shake / (cfg().shakeTime or 0.35))
		camera:addRecoil(state.side * force, -state.side * force * 0.6)
	end)
	if not ok then
		dlog('ERREUR : ' .. tostring(err))
		state.shake = 0
	end
end

return feedback
