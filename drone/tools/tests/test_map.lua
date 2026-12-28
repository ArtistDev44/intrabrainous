local H = require('harness')
local map = require('scripts/map')
H.setup()
local doors = {}
local m = map.new({ tile = 16, size = function() return H.W, H.H end,
	getWallID = function(x, y) return H.grid:getWallID(H.grid:worldToIndex(x, y)) end },
	walls.registeredByID, function() return doors end)
-- un mur vertical en colonne 10, percé d'obstacles de chaque sorte
local function column(id) H.cells = {} for y = 0, H.H - 1 do H.wall(10, y, id) end end
local function cross() return (m.move(130, 100, 80, 0, 5)) end
for id, passes in pairs({ [1] = false, [8] = false, [9] = true, [17] = true, [21] = true, [28] = true,
	[29] = false, [30] = true }) do
	column(id)
	H.eq(cross() > 190, passes, 'mur ' .. id)
end
column(1) H.check(cross() <= 155, 'arret contre le mur')
column(8) H.check(m.clearLine(130, 100, 210, 100), 'on voit a travers la vitre')
column(1) H.check(not m.clearLine(130, 100, 210, 100), 'le mur cache')
H.check(m.ray(130, 100, 0, 320) < 50, 'rayon coupe')
H.cells = {}
H.check(m.move(20, 20, -100, 0, 5) >= 5, 'bord de carte')
-- glissement
column(1)
local x, y = m.move(150, 100, 20, 20, 5)
H.check(x <= 155 and math.abs(y - 120) < 0.01, 'glisse le long du mur')
-- porte
H.cells = {}
doors[1] = { class = 'door', x = 168, y = 100, width = 48, opened = false,
	body = { getAngle = function() return math.pi / 2 end } }
H.check(cross() < 165, 'porte fermee')
H.check(not m.clearLine(130, 100, 210, 100), 'porte fermee cache')
doors[1].opened = true
H.check(cross() > 200, 'porte ouverte')
-- entree par la vitre
column(1) H.wall(10, 6, 8)
H.check(cross() < 160, 'vitre intacte')
local glass = m.glassNear(150, 104, 32)
H.check(glass and glass.x == 168 and glass.y == 104, 'vitre trouvee')
H.check(not m.glassNear(100, 104, 32), 'trop loin')
H.wall(10, 6, 9)
H.check(m.free(168, 104, 5) and m.move(130, 104, 80, 0, 5) > 200, 'entre par la vitre brisee')
-- Vol dehors : murs sans toit autour franchis, batiments non. Au sol : rien ne change.
doors[1] = nil
m.refresh()
local roofs = {}
local out = map.new({ tile = 16, size = function() return H.W, H.H end,
	getWallID = function(x, y) return H.grid:getWallID(H.grid:worldToIndex(x, y)) end,
	roofed = function(x, y) return roofs[math.floor(x / 16)] == true end },
	walls.registeredByID, function() return doors end)
local function go(mm) return (mm.move(130, 100, 80, 0, 5)) end
for _, id in ipairs({ 1, 29, 30 }) do
	column(id)
	H.check(go(out) > 200, 'dehors, on passe par-dessus le mur ' .. id)
end
column(1)
H.check(out.clearLine(130, 100, 210, 100), 'le drone voit par-dessus un mur de dehors')
H.check(not out.clearLine(130, 100, 210, 100, true), 'les ennemis ne voient pas a travers')
H.check(not out.free(168, 100, 5, true), 'pas pose sur un mur')
local gx, gy = out.groundSpot(168, 100, 5)
H.check(out.free(gx, gy, 5, true), 'repose au sol a cote')
-- toit a droite du mur : c'est une facade
roofs = { [11] = true, [12] = true }
out = map.new(out.grid, walls.registeredByID, function() return doors end)
H.check(go(out) <= 155, 'facade : on ne survole pas un batiment')
H.check(not out.clearLine(130, 100, 210, 100), 'facade : cache')
local why = select(2, out.free(168, 100, 5))
H.check(why and why.kind == 'wall' and why.id == 1, 'la cause du blocage est dite')
-- dehors, vitre intacte et porte fermee arretent toujours ; porte de garage : x, y au coin
roofs = {}
out = map.new(out.grid, walls.registeredByID, function() return doors end)
column(8) H.check(go(out) <= 160, 'vitre intacte dehors')
column(21) H.check(go(out) > 200, 'grillage dehors')
H.cells = {}
doors[1] = { class = 'door_garage', x = 112, y = 98, width = 112, opened = false,
	body = { getAngle = function() return math.pi / 2 end, getPosition = function() return 168, 100 end } }
H.check(go(out) < 165, 'portail ferme : arrete a son centre reel')
H.check(out.move(70, 100, 60, 0, 5) > 125, 'pas de mur invisible au coin x, y')
H.check(not out.clearLine(130, 100, 210, 100), 'portail ferme cache')
doors[1].opened = true
H.check(go(out) > 200, 'portail ouvert')
-- grande vitesse : ni mur ni portail traverses
doors[1].opened = false
out.refresh()
H.check(out.move(130, 100, 400, 0, 5) < 165, 'portail tenu a grande vitesse')
H.done('carte')
