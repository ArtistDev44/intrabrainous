-- Test de la recette QUARANTAINE (files/scripts/quarantaine_recette.lua) hors jeu :
-- structure des donnees, puis application reelle sur la copie de travail decompressee de iv1_5
-- (diagnostics/quarantaine_refonte/iv1_5.bin) si elle est presente, avec le bitser du jeu.
-- Lance par tools/tests/run_tests.sh ; seul : luajit test_quarantaine_recette.lua
local ROOT = '../../files/'
package.path = ROOT .. '?.lua;' .. package.path
local carte = dofile(ROOT .. 'scripts/sourdine_carte.lua')

local passed, failed = 0, 0
local function check(cond, label)
	if cond then passed = passed + 1 else failed = failed + 1 print('  ECHEC ' .. label) end
end

local recette = dofile(ROOT .. 'scripts/quarantaine_recette.lua')

-- ---- structure (donnees seulement) ----
check(type(recette) == 'table', 'la recette est une table')
check(type(recette.source) == 'string' and recette.source:find('/', 1, true),
	'source = chemin complet avec slash (DLC) : ' .. tostring(recette.source))
check(recette.source == 'dlc/iv1_campaign_remaster/assets/maps/iv1_5', 'source = iv1_5 du DLC')
check(type(recette.etapes) == 'table' and #recette.etapes > 0, 'etapes presents')

local OPS = { vider = true, retirer = true, sol = true, mur = true, toit = true, ceindre = true,
	lumiere = true, porte = true, verrou = true, depart = true, objet = true, greffer = true }
local marqueurs, departs = {}, 0
for n, e in ipairs(recette.etapes) do
	check(type(e) == 'table' and OPS[e[1]], 'etape ' .. n .. ' : op connue (' .. tostring(e[1]) .. ')')
	if e[1] == 'objet' and e.classe == 'position_marker' then
		marqueurs[#marqueurs + 1] = e
		check(type(e.id) == 'string' and e.id:match('^position_marker_u_%d+$'), 'etape ' .. n .. ' : id impose ' .. tostring(e.id))
		check(e.w == 0 and e.h == 0, 'etape ' .. n .. ' : w = 0, h = 0 (pose exacte en x*16)')
		check(type(e.x) == 'number' and type(e.y) == 'number', 'etape ' .. n .. ' : x, y nommes')
	end
	if e[1] == 'depart' then departs = departs + 1 end
end
check(departs == 1, 'un seul depart')
check(#marqueurs == 30, '30 marqueurs poses, trouve ' .. #marqueurs)
for i, e in ipairs(marqueurs) do
	check(e.id == 'position_marker_u_' .. i, 'marqueur ' .. i .. ' numerote sans trou (' .. tostring(e.id) .. ')')
end
check(type(recette.routes) == 'table' and #recette.routes == 26, '26 routes de controle')

-- ---- application reelle sur iv1_5 (si la copie decompressee est la) ----
local BIN = '../../../diagnostics/quarantaine_refonte/iv1_5.bin'
local f = io.open(BIN, 'rb')
if not f then
	print('  SKIP application reelle : ' .. BIN .. ' absent (copie de travail iv1_5)')
else
	f:close()
	local bitser = dofile('../../../_reference/game_extracted/engine/bitser.lua')
	local function lire(nom)
		check(nom == recette.source, 'seule la source de la recette est lue : ' .. tostring(nom))
		local g = assert(io.open(BIN, 'rb'))
		local m = bitser.loads(g:read('*a'))
		g:close()
		return m
	end
	local m = carte.transformer(recette, lire)
	check(m.width == 250 and m.height == 250, 'taille inchangee 250x250')
	check(#m.npcs == 0, 'plus aucun PNJ (44 goon retires)')

	local function objets(classe)
		for _, g in ipairs(m.objects) do
			if g.class == classe then return g.data end
		end
		return {}
	end
	local classes = {}
	for _, g in ipairs(m.objects) do classes[g.class] = true end
	local triggers = 0
	for c in pairs(classes) do if c:find('trigger', 1, true) then triggers = triggers + 1 end end
	check(triggers == 0, 'plus aucun declencheur')
	check(not classes.npc_spawn and not classes.extraction_area, 'plus de npc_spawn ni extraction')
	check(not classes.cover_point and not classes.point_of_interest, 'cover_point et point_of_interest retires')
	check(not classes.security_camera and not classes.security_monitor, 'cameras et moniteurs retires')
	check(#m.cutscenes == 0 and #m.scenes == 0 and #m.objectiveData == 0, 'textes de campagne vides')

	local pm = objets('position_marker')
	check(#pm == 30, '30 position_marker, trouve ' .. #pm)
	local vus = {}
	for _, d in ipairs(pm) do
		local n = tonumber(d.id:match('^position_marker_u_(%d+)$'))
		check(n and not vus[n], 'id ' .. tostring(d.id) .. ' au format u_N unique')
		vus[n] = true
	end
	for i = 1, 30 do check(vus[i], 'position_marker_u_' .. i .. ' present') end
	check(m.objectIDCounter.position_marker == 30, 'compteur position_marker = 30')

	local ps = objets('player_spawn')
	check(#ps == 1 and ps[1].x == 111.125 * 16 and ps[1].y == 69.125 * 16,
		'depart deplace en (1778, 1106) px')
	check(ps[1].startAngle == 2.0, 'angle de depart pose')

	local poignees = objets('interaction_handle')
	check(#poignees == 6, 'six poignees restantes, trouve ' .. #poignees)
	local u5 = false
	for _, d in ipairs(poignees) do if d.id == 'interaction_handle_u_5' then u5 = true end end
	check(not u5, 'poignee du garage nord retiree')
	local garages = objets('door_garage')
	check(#garages == 5, 'cinq door_garage conserves')
	for _, d in ipairs(garages) do
		if d.id == 'door_garage_u_4' then
			check(d.opened == false, 'garage nord toujours ferme')
			check(d.interactionObject == nil, 'reference a la poignee retiree nettoyee')
		end
	end

	-- SMI : ceux des objets poses sont neufs et uniques (iv1_5 a nativement des SMI partages)
	local maxSMI, vusSMI = 0, {}
	for _, g in ipairs(m.objects) do
		for _, d in ipairs(g.data) do
			if d.SMI then
				maxSMI = math.max(maxSMI, d.SMI)
				if d.id and d.id:match('^position_marker_u_') then
					check(not vusSMI[d.SMI], 'SMI du marqueur ' .. d.id .. ' unique')
					vusSMI[d.SMI] = true
				end
			end
		end
	end
	check(m.savedMapIndex > maxSMI, 'savedMapIndex apres le dernier SMI')
	check(m.savedMapIndex == 2414, 'savedMapIndex = 2414 (2383 + 30 poses + 1), trouve ' .. tostring(m.savedMapIndex))

	-- determinisme : deux applications rendent la meme carte
	local function egales(a, b)
		if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
		for k, v in pairs(a) do if not egales(v, b[k]) then return false end end
		for k in pairs(b) do if a[k] == nil then return false end end
		return true
	end
	check(egales(m, carte.transformer(recette, lire)), 'deterministe')
end

print(string.format('quarantaine_recette : %d ok, %d echecs', passed, failed))
os.exit(failed == 0 and 0 or 1)
