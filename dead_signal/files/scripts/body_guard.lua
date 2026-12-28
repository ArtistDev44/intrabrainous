-- DEAD SIGNAL — protège le moteur physique contre les positions invalides.
--
-- Plantage du 24/12 à 17 h 10 (iv2_map6, mode Fuite) :
--   « Box2D assertion failed: r.LengthSquared() > 0.0f »
--   goon.update -> usePath -> scanForDoorInPath -> runGenericRaycastNoObject.
-- generic_height_raycast.lua ligne 143 écarte déjà les rayons trop courts
-- (longueur <= 0.01) ; seule une coordonnée NaN passe ce test puis arrête le jeu.
-- goon.update (ligne 6183) relit sa position dans body:getPosition() : un corps
-- devenu invalide pendant le pas physique suffit donc à planter à l'image d'après.
--
-- Une source reproduite avec le code du jeu (test_real_light_speed.lua) : baisser
-- une lampe déjà éteinte donne à ses cases une couleur négative, donc une
-- visibilité NaN (radiosity.lengthToVisibility) ; goon.updateTopSpeedMultiplier
-- (ligne 5742) en tire la vitesse de marche. Rien ne prouve que c'était elle ce jour-là.
--
-- Quatre protections par zombie : sa vitesse reste valide sur une telle case ; une
-- poussée invalide n'atteint pas le corps ; un corps invalide revient à sa dernière
-- bonne position avant que le jeu le lise ; et une erreur du moteur pendant la
-- recherche de porte ne coupe plus la partie. Les valeurs fautives vont au journal.
local body_guard = { repairs = 0, refused = 0 }

body_guard.LIMIT = 1e7      -- px ou force : au-delà, la valeur n'a aucun sens
body_guard.MAX_REPORTS = 10 -- lignes de journal par partie
local FIELDS = { 'acceleration', 'topSpeedMult' } -- actor.lua lignes 684 et 703
local reports, output = 0, nil

local function good(value)
	return type(value) == 'number' and value == value
		and value > -body_guard.LIMIT and value < body_guard.LIMIT
end
body_guard.isGood = good

local function report(actor, what, a, b)
	if reports >= body_guard.MAX_REPORTS or not output then return end
	reports = reports + 1
	output(string.format('%s : %s, %s ; vitesse %s, accélération %s, multiplicateur %s, dt %s, classe %s',
		what, tostring(a), tostring(b), tostring(actor.moveSpeed), tostring(actor.acceleration),
		tostring(actor.topSpeedMult), tostring(actor.dt), tostring(actor.class)))
end

--- Nouvelle partie : remet le journal à zéro. @param log fonction(texte)
function body_guard.reset(log)
	body_guard.repairs, body_guard.refused, reports, output = 0, 0, 0, log
end

--- Corps valide ? Sinon, le replace à sa dernière bonne position, à l'arrêt.
-- @return true si tout va bien ou si l'acteur n'a plus de corps
function body_guard.check(actor)
	local body = actor and actor.body
	if not body then return true end
	local x, y = body:getPosition()
	if good(x) and good(y) then
		actor.__dsGoodX, actor.__dsGoodY = x, y
		return true
	end
	body_guard.repairs = body_guard.repairs + 1
	report(actor, 'corps invalide replacé', x, y)
	for _, field in ipairs(FIELDS) do
		if actor[field] ~= nil and not good(actor[field]) then actor[field] = 1 end
	end
	if not actor.__dsGoodX then return false end
	if body.setLinearVelocity then body:setLinearVelocity(0, 0) end
	if body.setAngularVelocity then body:setAngularVelocity(0) end
	if body.getAngle and not good(body:getAngle()) then body:setAngle(0) end
	body:setPosition(actor.__dsGoodX, actor.__dsGoodY)
	return false
end

--- Protège une instance de zombie. Sans effet la deuxième fois.
function body_guard.attach(npc)
	if type(npc) ~= 'table' or npc.__dsGuarded then return false end
	local move, update = npc.move, npc.update
	if type(move) ~= 'function' or type(update) ~= 'function' then return false end
	npc.__dsGuarded = true
	npc.move = function(self, x, y, ...)
		if good(x) and good(y) then return move(self, x, y, ...) end
		body_guard.refused = body_guard.refused + 1
		report(self, 'poussée invalide refusée', x, y)
		for _, field in ipairs(FIELDS) do
			if self[field] ~= nil and not good(self[field]) then self[field] = 1 end
		end
	end
	-- Recalculée à chaque pas : la corriger seulement dans move figerait le zombie.
	local speed = npc.updateTopSpeedMultiplier
	if type(speed) == 'function' then
		npc.updateTopSpeedMultiplier = function(self, ...)
			speed(self, ...)
			if good(self.topSpeedMult) then return end
			report(self, 'vitesse invalide, case mal éclairée', self.x, self.y)
			self.topSpeedMult = 1
		end
	end
	npc.update = function(self, ...)
		pcall(body_guard.check, self)
		return update(self, ...)
	end
	local scan = npc.scanForDoorInPath
	if type(scan) == 'function' then
		npc.scanForDoorInPath = function(self)
			local ok, door = pcall(scan, self)
			if ok then return door end
			report(self, 'recherche de porte en erreur (' .. tostring(door) .. ')', self.x, self.y)
			return nil
		end
	end
	pcall(body_guard.check, npc)
	return true
end

return body_guard
