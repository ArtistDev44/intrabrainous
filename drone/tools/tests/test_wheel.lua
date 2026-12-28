-- La roue des capacités : maintenir, viser, relâcher ; aucune action parasite.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
package.path = DRONE_FILES .. '/../tools/tests/?.lua;' .. package.path
local H = require('harness')
local c = H.config
local wheel = require('scripts/wheel')

local mx, my = 640, 360
love.mouse.getPosition = function() return mx, my end
love.graphics.getWidth, love.graphics.getHeight = function() return 1280 end, function() return 720 end

local index = {}
for i, name in ipairs(c.actions) do index[name] = i end

-- secteurs : 1 en haut, sens des aiguilles
for i = 1, #c.actions do
	local a = (i - 1) * 2 * math.pi / #c.actions - math.pi / 2
	H.eq(wheel.sector(math.cos(a), math.sin(a)), i, 'secteur ' .. i)
end
local function aim(i, r)
	local a = (i - 1) * 2 * math.pi / #c.actions - math.pi / 2
	mx, my = 640 + math.cos(a) * (r or 100), 360 + math.sin(a) * (r or 100)
end

local controller, p, w
local function start()
	controller, p, w = H.setup()
	mx, my = 640, 360
	H.run(controller, 0.1) controller.keyPress('n') H.run(controller, 0.1)
end
local state
local function drone() state = controller.state return state.drone end
local function down() H.held.t = true return controller.keyPress('t') end
local function up() H.held.t = nil return controller.handler:handleKeyRelease('t') end

start()
H.eq(keyBinding.bound.mod_drone_wheel, 't', 'touche T par defaut, dans les commandes')
H.check(down(), 'T consomme en vol')
H.check(drone() and state.wheel, 'roue ouverte')
H.run(controller, 0.1) aim(index.bomb) H.run(controller, 0.1)
H.eq(state.wheel.pick, index.bomb, 'souris : secteur vise')
H.check(drone().action == 1, 'rien ne change avant le relachement')
H.check(up() == false, 'le relachement reste au jeu')
H.check(drone().action == index.bomb and not state.wheel, 'relacher choisit')

-- appui bref : precedente
H.advance(1) H.run(controller, 0.1) mx, my = 900, 100
down() up()
H.eq(drone().action, 1, 'appui bref : capacite precedente, souris loin du centre ignoree')
H.advance(1) H.run(controller, 0.1) down() H.run(controller, 0.1) up()
H.eq(drone().action, index.bomb, 'et retour')

-- maintenu sans viser, ou revenu au centre : rien
mx, my = 640, 360
down() H.run(controller, 1) up()
H.eq(drone().action, index.bomb, 'maintien sans viser : rien')
down() H.run(controller, 0.3) aim(index.hack) H.run(controller, 0.1) mx, my = 640, 360 H.run(controller, 0.3) up()
H.eq(drone().action, index.bomb, 'retour au centre : annule')

-- le jeu continue, ni tir, ni derive, ni curseur
start() down() H.held.d = true
local x, battery = drone().x, drone().battery
local cursorX = state.cursorWorldX
H.mouseX = 999 H.run(controller, 1)
H.check(drone().x == x and drone().battery < battery, 'immobile, la batterie continue')
H.eq(state.cursorWorldX, cursorX, 'curseur fige')
local ammo = drone().ammo
drone().action = index.bomb
H.check(controller.mouseClick(1) and controller.mouseClick(2), 'clics avales')
controller.keyPress('e') controller.keyPress('r')
H.check(drone().ammo == ammo and #state.bombs == 0 and #drone().targets == 0, 'aucun tir ni visee')
up() H.run(controller, 0.5)
H.check(drone().x > x, 'le vol reprend au relachement') H.held.d = nil H.mouseX = nil
H.check(controller.mouseClick(1) and #state.bombs == 1, 'le tir revient ensuite')

-- molette et chiffres restent ; ils ferment la roue
start() down() aim(index.bomb) H.run(controller, 0.3)
controller.wheel(-1) H.check(drone().action == 2 and not state.wheel, 'molette') up()
H.eq(drone().action, 2, 'le relachement ne revient pas dessus')
start() down() controller.keyPress('4') up() H.eq(drone().action, 4, 'chiffre')
start() controller.wheel(-1) H.run(controller, 0.2) controller.wheel(-1) H.run(controller, 0.2) controller.wheel(-1) H.run(controller, 0.1)
H.eq(drone().action, 4, 'trois crans') down() up()
H.eq(drone().action, 1, 'les crans rapproches comptent pour un changement')

-- relachement perdu : rattrape par la scrutation
start() down() H.run(controller, 0.3) aim(index.perch) H.run(controller, 0.1) H.held.t = nil H.run(controller, 0.1)
H.check(drone().action == index.perch and not state.wheel, 'relachement avale ailleurs')

-- pause, echap, retour au personnage, reset : annulee, rien ne reste
start() down() H.run(controller, 0.3) aim(index.bomb) H.run(controller, 0.1) H.advance(2) up()
H.check(drone().action == 1 and not state.wheel, 'pause : annulee')
start() down() H.run(controller, 0.3) aim(index.bomb) H.run(controller, 0.1)
H.check(not controller.keyPress('escape') and not state.wheel, 'echap : annulee, au jeu') up()
H.eq(drone().action, 1, 'rien choisi')
start() down() controller.keyPress('n') H.run(controller, 0.1)
H.check(not state.wheel and drone().status == 'landed', 'N : revient, roue fermee') up()
H.check(not controller.keyPress('t'), 'au sol : T reste au jeu')
start() down() controller.reset() H.check(not controller.state.wheel, 'reset') up()

-- touche remappee sur un bouton de souris
start() keyBinding.bound.mod_drone_wheel = 4
H.held[4] = true H.check(controller.mouseClick(4), 'bouton de souris') H.run(controller, 0.3)
aim(index.electro) H.run(controller, 0.1) H.held[4] = nil controller.handler:handleMouseRelease(4)
H.eq(drone().action, index.electro, 'souris : relacher choisit')
keyBinding.bound.mod_drone_wheel = 't'

-- manette : bumper tenu + stick
local axes, buttons = {}, {}
local stick = {
	getGamepadAxis = function(_, n) return axes[n] or 0 end,
	isGamepadDown = function(_, b) return buttons[b] == true end,
}
start()
love.joystick.getJoysticks = function() return { stick } end
inputService.isKeyboard = function() return false end
buttons.leftshoulder = true
controller.handler:onJoyPress('leftshoulder')
x = drone().x
axes.leftx = 1 H.run(controller, 0.3)
H.check(drone().x == x and state.wheel.pick, 'manette : stick choisit sans deplacer')
axes.leftx = 0 axes.rightx, axes.righty = 0, -1 H.run(controller, 0.1)
H.eq(state.wheel.pick, 1, 'stick droit, vers le haut')
axes.rightx, axes.righty = 0.9, 0.4 axes.triggerright = 1 H.run(controller, 0.1)
H.eq(#state.bombs, 0, 'gachette sans effet')
local pick = state.wheel.pick
axes.rightx, axes.righty = 0, 0 H.run(controller, 0.1)
buttons.leftshoulder = nil controller.handler:onJoyRelease('leftshoulder')
H.check(drone().action == pick and not state.wheel, 'stick relache : le choix reste')
H.run(controller, 0.1)
H.eq(#state.bombs, 0, 'gachette encore tenue : pas de tir a la fermeture')
love.joystick.getJoysticks = function() return {} end
inputService.isKeyboard = function() return true end

-- dessin : rien fermee, sans erreur ouverte
local calls, printed = 0, {}
local g = setmetatable({}, { __index = function() return function() calls = calls + 1 end end })
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end
start() down() H.advance(0.2)
for _, name in ipairs(c.actions) do drone().ammo, drone().hack = 0, 0 end
wheel.draw(g, 1280, 720, 1, state.wheel, drone(), {}, function() end)
print = realPrint
H.check(calls > 20 and #printed == 0, 'dessin de la roue')
up()

-- dessin fidele : sept secteurs, noms, fiche, touche attribuee, etat vide, aucune panne
do
	local texts = require('localization/texts')
	local icons = require('scripts/wheel_icons')
	for _, name in ipairs(c.actions) do
		H.check(icons.rows[name] and #icons.rows[name] == icons.SIZE, 'pictogramme ' .. name)
		for _, row in ipairs(icons.rows[name]) do
			H.check(#row <= icons.SIZE and not row:gsub('%.', ''):find('[^' .. (function()
				local keys = ''
				for k in pairs(icons.palette) do keys = keys .. k end
				return keys
			end)() .. ']'), 'couleurs connues ' .. name)
		end
		for _, language in ipairs({ 'en', 'fr' }) do
			H.check(texts[language]['MODDRONE_INFO_' .. name:upper()], 'fiche ' .. language .. ' ' .. name)
		end
	end
	for key in pairs(texts.en) do H.check(texts.fr[key], 'texte francais ' .. key) end

	local colors, polygons, convex = {}, 0, true
	local rough, style = false, 'smooth'
	local rec = setmetatable({
		setColor = function(r, gr, b, a)
			colors[#colors + 1] = math.max(r, gr, b, a)
			H.check(r >= 0 and gr >= 0 and b >= 0 and a >= 0 and a <= 255, 'couleur valide')
		end,
		getLineStyle = function() return style end,
		setLineStyle = function(s) style = s rough = rough or s == 'rough' end,
		polygon = function(_, first, ...)
			local p = type(first) == 'table' and first or { first, ... }
			polygons = polygons + 1
			local sign = 0
			for i = 1, #p, 2 do
				local j, k = (i + 1) % #p + 1, (i + 3) % #p + 1
				local z = (p[j] - p[i]) * (p[k + 1] - p[j + 1]) - (p[j + 1] - p[i + 1]) * (p[k] - p[j])
				if math.abs(z) > 1e-6 then
					if sign ~= 0 and (z > 0) ~= (sign > 0) then convex = false end
					sign = z
				end
			end
		end,
	}, { __index = function() return function() end end })
	local written = {}
	local function write(_, str) written[str] = true end
	start() down() H.run(controller, 0.3) aim(index.hack) H.run(controller, 0.1)
	drone().molotov, drone().ammo = 0, 1
	local errors = {}
	local keep = print
	print = function(s) errors[#errors + 1] = tostring(s) end
	for _, size in ipairs({ { 1280, 720 }, { 1920, 1080 }, { 3840, 2160 } }) do
		wheel.draw(rec, size[1], size[2], 2, state.wheel, drone(), {}, write)
	end
	print = keep
	H.eq(errors[1], nil, 'aucune panne de dessin')
	H.check(polygons > 200 and convex, 'polygones convexes seulement')
	H.check(math.max(unpack(colors)) == 255, 'couleurs de 0 a 255')
	H.check(rough and style == 'smooth', 'style de trait rendu')
	for _, name in ipairs(c.actions) do H.check(written[texts.get('MODDRONE_' .. name:upper())], 'nom ' .. name) end
	H.check(written[texts.get('MODDRONE_INFO_HACK')], 'fiche de la capacite visee')
	H.check(written[texts.get('MODDRONE_WHEEL_EMPTY')] and written[texts.get('MODDRONE_WHEEL_SHORT')], 'vide')
	H.check(wheel.hint(state.wheel):find('Release T', 1, true), 'touche attribuee')
	keyBinding.bound.mod_drone_wheel = 'y'
	H.check(wheel.hint(state.wheel):find('Release Y', 1, true), 'touche remappee')
	keyBinding.bound.mod_drone_wheel = 't'
	H.check(wheel.hint({ source = 'pad', button = 'leftshoulder' }):find('LB', 1, true), 'manette')
	up()
end

-- devant les tourelles de Dead Signal (390) : en vol seulement
start()
local first = controller.wheelFirst
H.check(first.INPUT_DEPTH > 390, 'avant les tourelles')
H.check(first:handleKeyPress('y') == false, 'seule la touche de la roue')
H.check(first:handleKeyPress('t') == true and controller.state.wheel, 'en vol : la roue')
controller.closeWheel(false) controller.keyPress('n') H.run(controller, 0.1)
H.check(first:handleKeyPress('t') == false, 'au sol : T reste aux tourelles')

H.done('roue')
