-- DEAD SIGNAL — la mitrailleuse des égouts (ANTIDOTE, scripts/sewer_march.lua).
--
-- L'arme est celle du mod « Minigun » (Workshop 3474052846), dépendance facultative : rien n'en
-- est copié ni modifié, on demande au jeu l'arme qu'il a enregistrée. Sans lui, l'AK-47.
-- Tout ce qui la rend « épique » est posé sur le SEUL exemplaire de Sean, le temps de la
-- séquence, et retiré au soin : grand chargeur et rechargement plus court (munitions comptées,
-- scripts/sewer_reload.lua), cadence, dégâts, recul d'écran
-- contenu, douilles doublées, grosses flammes, traçantes, balles qui traversent et
-- repoussent les infectés. Ces champs ne sont pas sauvegardés par le jeu : apply() se
-- rappelle à chaque image sans rien doubler, y compris après une reprise.
--
-- API du jeu (_reference/api_dump/game) : weapon.lua createMuzzleFlash, createShellCasing,
-- setupBulletBuffer, setROF ; objects/bullet.lua _onHitBullet (child19), onBecomeInactive.
-- minigun.lua (Workshop) : sa cadence monte d'un tour par image entre startValue et maxValue,
-- et getFireSound lit self.uptime.
local gun = {}
local world_layer = require('scripts/world_layer')

gun.ID = 'minigun'          -- mod Workshop « Minigun »
gun.CLASS = 'ds_mg_bullet'
gun.ROF = 1800              -- coups/min en pleine rotation
gun.ROF_START = 900         -- le minigun part de 20 : trois secondes entre deux coups
gun.ROF_FALLBACK = 1000     -- AK-47
gun.SPIN = 15               -- coups/min gagnés par image
gun.DAMAGE = 2              -- multiplicateur
gun.RECOIL_DAMPING = 4      -- la secousse d'écran est divisée d'autant
gun.PIERCE = 4              -- infectés touchés par balle
gun.PUSH = 6                -- px de recul par balle
gun.PRIORITY = -0.39        -- avant la composition ; flamme et traçantes marquées lumineuses
gun.FLASH_FRAMES = 2
gun.MAG = 800               -- cartouches par bande
gun.MAG_FALLBACK = 150      -- AK-47 : chargeur tambour
gun.RELOAD = 4.5            -- s
-- Sons enregistrés du jeu : le mod Minigun n'en a aucun pour le rechargement.
gun.RELOAD_SOUNDS = { magOutSound = 'ar15_magout', magOutEmptySound = 'ar15_magout_empty',
	magInSound = 'ar15_magin', boltSound = 'ar15_boltclose', boltPullSound = 'ar15_boltback',
	boltReleaseSound = 'ar15_boltforward', magTapSound = 'ar15_magtap' }

-- Champs de l'exemplaire remis comme avant à la fin.
local FIELDS = { 'shotDelay', 'rateOfFire', 'startValue', 'maxValue', 'rateOfFireMultiplier',
	'uptime', 'damage', 'damageMin', 'cameraRecoilDamageDivider', 'canDrop', 'createMuzzleFlash',
	'createShellCasing', 'setupBulletBuffer', 'bulletBuffer', 'magSize', 'reloadDuration',
	'reloadDurationFull', '__calculateFullReloadTime' }
for field in pairs(gun.RELOAD_SOUNDS) do FIELDS[#FIELDS + 1] = field end

local state = { flying = setmetatable({}, { __mode = 'k' }), flash = 0 }
gun.state = state

local function log(msg) print('[DS] mitrailleuse : ' .. tostring(msg)) end

local function read(fn)
	local ok, value = pcall(fn)
	if ok then return value end
end

--- L'arme à donner : le minigun s'il est installé, sinon `fallback`.
function gun.pick(fallback)
	return read(function() return weapons.registeredByID[gun.ID] end) and gun.ID or fallback
end

-- ---------------------------------------------------------------------------
-- Balles : traversent et repoussent
-- ---------------------------------------------------------------------------

local function entryOf(npc)
	for _, z in ipairs(state.owner and state.owner.zombies or {}) do
		if z.actor == npc then return z end
	end
end

--- Recul d'un infecté dans l'axe de la balle (scripts/recoil.lua : court, progressif, sans
-- cumul à la cadence de cette arme, jamais dans un mur).
function gun.push(npc, ux, uy)
	require('scripts/recoil').push(npc, ux, uy, gun.PUSH, entryOf(npc))
end

local function bulletClass()
	local class = { class = gun.CLASS, canSave = false }
	local function base(name, self, ...)
		local method = class.baseClass[name]
		if method then return method(self, ...) end
	end
	function class:setCanSave() self.canSave = false end
	function class:getDrawColor() return 255, 225, 130, 255 end
	function class:setWeapon(weapon)
		base('setWeapon', self, weapon)
		self.dsStartX, self.dsStartY = self.x, self.y
		self.dsHit, self.dsCount = {}, 0
		state.flying[self] = true
	end
	--- Le chemin parcouru à cette image est signalé (fûts de scripts/sewer_carnage.lua).
	function class:update(...)
		local x, y = self.x, self.y
		local result = base('update', self, ...)
		if gun.onTravel and x and self.x then pcall(gun.onTravel, x, y, self.x, self.y) end
		return result
	end
	function class:_onHitBullet(target, hit)
		if not (target and target.NPC) then return base('_onHitBullet', self, target, hit) end
		self.dsHit = self.dsHit or {}
		if self.dsHit[target] then return end
		self.dsHit[target] = true
		local dx, dy = self.x - (self.dsStartX or self.x), self.y - (self.dsStartY or self.y)
		local length = math.sqrt(dx * dx + dy * dy)
		local ux, uy = 0, 0
		if length > 0 then ux, uy = dx / length, dy / length end
		target:onHitBullet(self, hit)
		gun.push(target, ux, uy)
		self.dsCount = (self.dsCount or 0) + 1
		if self.dsCount >= gun.PIERCE then
			self:makeInactive()
		else
			-- Un rayon parti de l'intérieur d'un corps ne le retouche pas.
			self.x, self.y = self.x + ux * 3, self.y + uy * 3
		end
	end
	function class:onBecomeInactive()
		state.flying[self] = nil
		self.dsHit = nil
		return base('onBecomeInactive', self)
	end
	return class
end

local function bufferFor(world)
	if state.bufferWorld ~= world then
		state.buffer = objectBuffer.new(world)
		state.buffer:setObjectClass(gun.CLASS)
		state.bufferWorld = world
	end
	return state.buffer
end

-- ---------------------------------------------------------------------------
-- Flammes et traçantes
-- ---------------------------------------------------------------------------

local function drawFlash(g, weapon, player, signal)
	local degrees = player:getViewAngle()
	local x, y = weapon:getMuzzlePosition(degrees)
	local angle, size = math.rad(degrees), 0.8 + math.random() * 0.5
	local function tongue(turn, length, width, r, gr, b, a)
		local c, s = math.cos(angle + turn), math.sin(angle + turn)
		g.setColor(r, gr, b, a)
		g.polygon('fill', x - s * width, y + c * width, x + c * length, y + s * length,
			x + s * width, y - c * width)
	end
	g.setColor(255, 150, 40, 70)
	if not signal then g.circle('fill', x, y, 20 * size) end -- le voile ne se marque pas
	tongue(0, 46 * size, 8 * size, 255, 130, 30, 220)
	tongue(0.55, 24 * size, 5 * size, 255, 150, 40, 200)
	tongue(-0.55, 24 * size, 5 * size, 255, 150, 40, 200)
	tongue(0, 28 * size, 4 * size, 255, 240, 180, 255)
end

function gun.draw()
	local g = love.graphics
	if read(function() return cutscene.state:getCutscene() end) then return end
	local player = getPlayerActor and getPlayerActor()
	if not player then return end
	local shader = g.getShader and g.getShader()
	g.setShader()
	g.setBlendMode('add', 'alphamultiply')
	local width = g.getLineWidth and g.getLineWidth()
	g.setLineWidth(2)
	local function tracers(g)
	for bullet in pairs(state.flying) do
		local dx, dy = bullet.x - bullet.dsStartX, bullet.y - bullet.dsStartY
		local length = math.sqrt(dx * dx + dy * dy)
		if length > 8 then
			local tail = math.min(length, 46) / length
			g.setColor(255, 190, 70, 190)
			g.line(bullet.x - dx * tail, bullet.y - dy * tail, bullet.x, bullet.y)
		end
	end
	end
	tracers(g)
	world_layer.emissive(g, tracers)
	local weapon = player.getWeapon and player:getWeapon()
	if state.flash > 0 and weapon and weapon.dsMG and not player.dead then
		state.flash = state.flash - 1
		drawFlash(g, weapon, player)
		world_layer.emissive(g, function(pen) drawFlash(pen, weapon, player, true) end)
	end
	g.setLineWidth(width or 1)
	g.setBlendMode('alpha', 'alphamultiply')
	g.setColor(255, 255, 255, 255)
	if shader then g.setShader(shader) end
end

local renderObject = {
	draw = function()
		if state.drawFailed then return end
		local ok, err = pcall(gun.draw)
		if not ok then
			state.drawFailed = true
			log('dessin impossible : ' .. tostring(err))
		end
	end,
}

local function attach()
	pcall(function()
		local base = tonumber(game.MAIN_FRAMEBUFFER_PRIORITY) or 1000000
		priorityRenderer:add(renderObject, base + gun.PRIORITY) -- sans effet s'il y est déjà
	end)
end

-- ---------------------------------------------------------------------------
-- L'exemplaire de Sean
-- ---------------------------------------------------------------------------

local function cannotDrop() return false end

local function boost(weapon)
	local saved = {}
	for _, field in ipairs(FIELDS) do saved[field] = rawget(weapon, field) end
	weapon.dsMG = saved
	weapon.canDrop = cannotDrop
	weapon.magSize = weapon.id == gun.ID and gun.MAG or gun.MAG_FALLBACK
	weapon.reloadDuration, weapon.reloadDurationFull = gun.RELOAD, gun.RELOAD
	for field, name in pairs(gun.RELOAD_SOUNDS) do weapon[field] = name end
	-- La durée du jeu dépend de l'arme et des talents : ici toujours la même.
	local timing = weapon.__calculateFullReloadTime
	if timing then
		weapon.__calculateFullReloadTime = function(self, ...)
			timing(self, ...)
			self.fullReloadTime, self.fullReloadTimeStart = gun.RELOAD, gun.RELOAD
		end
	end
	for _, field in ipairs({ 'damage', 'damageMin' }) do
		if tonumber(weapon[field]) then weapon[field] = weapon[field] * gun.DAMAGE end
	end
	if tonumber(weapon.cameraRecoilDamageDivider) then
		weapon.cameraRecoilDamageDivider = weapon.cameraRecoilDamageDivider * gun.RECOIL_DAMPING
	end
	local rate = gun.ROF_FALLBACK
	if weapon.id == gun.ID then
		rate = gun.ROF_START
		weapon.startValue, weapon.maxValue = gun.ROF_START, gun.ROF
		weapon.rateOfFireMultiplier, weapon.uptime = gun.SPIN, gun.ROF_START
	end
	if weapon.setROF then weapon:setROF(rate) end
	local flash = weapon.createMuzzleFlash
	if flash then
		weapon.createMuzzleFlash = function(self, ...)
			state.flash = gun.FLASH_FRAMES
			return flash(self, ...)
		end
	end
	local casing = weapon.createShellCasing
	if casing then
		weapon.createShellCasing = function(self, angle, eject, ...)
			casing(self, angle, eject, ...)
			return casing(self, angle, (tonumber(eject) or 0) + math.random(-25, 25), ...)
		end
	end
	if state.installed and objectBuffer and game and game.worldObject then
		weapon.setupBulletBuffer = function(self) self.bulletBuffer = bufferFor(game.worldObject) end
		weapon:setupBulletBuffer()
	end
end

--- À chaque image : pose les réglages s'ils manquent.
function gun.apply(owner, weapon)
	if not weapon then return end
	state.owner = owner
	if not weapon.dsMG then
		local ok, err = pcall(boost, weapon)
		if not ok and not state.boostFailed then
			state.boostFailed = true
			log('réglages : ' .. tostring(err))
		end
		attach()
	end
	if weapon.magSize and weapon.mag and weapon.mag > weapon.magSize then weapon.mag = weapon.magSize end
end

--- Rend l'exemplaire tel qu'il était.
function gun.restore(weapon)
	local saved = weapon and weapon.dsMG
	if not saved then return end
	for _, field in ipairs(FIELDS) do weapon[field] = saved[field] end
	weapon.dsMG, state.flash = nil, 0
end

--- À appeler pendant le main.lua du mod : la classe de balle s'enregistre au démarrage.
function gun.install()
	if state.installed then return true end
	local ok, err = pcall(function()
		local class = bulletClass()
		objects.registerNew(class, 'bullet')
		objects.categorize('bullet', class)
	end)
	state.installed = ok
	if not ok then log('projectile : ' .. tostring(err)) end
	return ok
end

return gun
