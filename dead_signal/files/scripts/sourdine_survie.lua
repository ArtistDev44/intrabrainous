-- DEAD SIGNAL — SOURDINE : documents facultatifs, caches, et la porte d'entrée des dormeurs et de la
-- poursuite. Appelé par scripts/sourdine_campaign.lua ; données : scripts/sourdine_survie_data.lua.
--
-- Une panne ici ne touche pas la campagne. Sauvegarde : les caches suivent le monde rechargé (le
-- matériel pris après la sauvegarde revient) ; un document lu reste lu (mémoire des répliques).
local data = require('scripts/sourdine_survie_data')
local endormis = require('scripts/sourdine_endormis')
local poursuite = require('scripts/sourdine_poursuite')
local game_ui = require('scripts/game_ui')
local log = require('scripts/log')

local survie = {}

survie.READ_RADIUS, survie.SHOW_RADIUS = 48, 260 -- px
survie.SEARCH_RADIUS, survie.SEARCH_TIME = 40, 1.8 -- px, s
survie.AMMO = '9x19MM'

local run -- { chapter, taken = { [id] = true | {balles, soin} }, busy = {cache, t} }
local reported = {}

local function fail(what, err)
	local msg = '[sourdine] survie ' .. what .. ' ERREUR : ' .. tostring(err)
	if not reported[msg] then
		reported[msg] = true
		pcall(log.write, msg)
	end
end

local function safely(what, fn, ...)
	local ok, a = pcall(fn, ...)
	if ok then return a end
	fail(what, a)
end

local function tr(key, default)
	if _T then
		local ok, value = pcall(_T, key, default)
		if ok and type(value) == 'string' then return value end
	end
	return default
end

local function near(ax, ay, bx, by, r) return (ax - bx) ^ 2 + (ay - by) ^ 2 <= r * r end
local function docKey(d) return 'indice_doc_' .. d.id end

local function texts()
	local t = require('localization/sourdine_survie')
	return type(t) == 'table' and t or {}
end

--- Au lancement : textes, et les documents déclarés comme dialogues (une sauvegarde peut en
-- contenir un à l'écran).
function survie.preload()
	safely('textes', function()
		for key, text in pairs(texts().en or {}) do
			local doc = key:match('^ds_sd_(indice_doc_.+)$')
			if doc then game_ui.register(key, 'sean', tr(key, text)) end
		end
	end)
end

local function copy(t)
	local out = {}
	for k, v in pairs(t or {}) do
		if type(v) == 'table' then v = { balles = v.balles, soin = v.soin } end
		out[k] = v
	end
	return out
end

--- @param saved la sauvegarde que ce monde vient de charger (sa clé `survie`), ou nil
function survie.start(mapID, saved)
	survie.stop()
	safely('démarrage', function()
		safely('textes', texts)
		local chapter = data[mapID]
		if not chapter then return end
		saved = type(saved) == 'table' and saved or {}
		run = { chapter = chapter, taken = copy(saved.caches) }
		endormis.start(chapter.endormis, saved.dormeurs)
		poursuite.start(chapter.poursuite, saved.poursuite)
	end)
end

function survie.capture()
	if not run then return nil end
	return { caches = copy(run.taken), dormeurs = endormis.posed(), poursuite = poursuite.state() }
end

function survie.stop()
	run = nil
	endormis.stop()
	poursuite.stop()
end

--- Ce qu'une cache contient encore, ou nil.
local function content(cache)
	local left = run.taken[cache.id]
	if left == true then return nil end
	return left or cache
end

local function give(cache)
	local left = content(cache)
	if not left then return end
	local player = getPlayerActor()
	local balles, soin, got = left.balles or 0, left.soin or 0, {}
	if balles > 0 then
		local ok, rest = pcall(player.giveAmmo, player, survie.AMMO, balles)
		if ok then
			rest = math.max(0, math.min(balles, tonumber(rest) or 0))
			if balles > rest then got[#got + 1] = string.format(tr('ds_surv_balles', '%d x 9 mm'), balles - rest) end
			balles = rest
		else
			fail('munitions', rest)
		end
	end
	if soin > 0 then
		safely('soin', function()
			local health, max = player:getHealth(), player:getMaxHealth()
			if health < max then
				player:setHealth(math.min(max, health + soin))
				soin = 0
				got[#got + 1] = tr('ds_surv_soin', 'bandages')
			end
		end)
	end
	run.taken[cache.id] = balles <= 0 and soin <= 0 or { balles = balles, soin = soin }
	local body = #got > 0 and table.concat(got, ', ') or tr('ds_surv_plein', 'No room: come back later')
	game_ui.notify(tr('ds_surv_cache', 'Stash'), body)
end

local function markers(ctx, px, py)
	local list = ctx.model and ctx.model.markers
	if not list then return end
	local take = tostring(ctx.keyName):upper()
	for _, d in ipairs(run.chapter.documents or {}) do
		if d.x and not ctx.dites[docKey(d)] and near(px, py, d.x, d.y, survie.SHOW_RADIUS) then
			list[#list + 1] = { x = d.x, y = d.y, image = 'Book_1', hint = near(px, py, d.x, d.y, survie.READ_RADIUS)
				and (take .. ' : ' .. tr('ds_surv_lire', 'read')) or nil }
		end
	end
	for _, c in ipairs(run.chapter.caches or {}) do
		if content(c) and near(px, py, c.x, c.y, survie.SHOW_RADIUS) then
			local busy = run.busy and run.busy.cache == c
			list[#list + 1] = { x = c.x, y = c.y, image = 'Backpack_1', progress = busy and run.busy.t / survie.SEARCH_TIME or nil,
				hint = not busy and near(px, py, c.x, c.y, survie.SEARCH_RADIUS)
					and (take .. ' : ' .. tr('ds_surv_fouiller', 'search')) or nil }
		end
	end
end

--- La touche Interagir. @return true si elle a servi
function survie.key(px, py, ctx)
	if not (run and px) then return false end
	return safely('touche', function()
		for _, d in ipairs(run.chapter.documents or {}) do
			if d.x and not ctx.dites[docKey(d)] and near(px, py, d.x, d.y, survie.READ_RADIUS) then
				ctx.say(docKey(d))
				return true
			end
		end
		for _, c in ipairs(run.chapter.caches or {}) do
			if content(c) and near(px, py, c.x, c.y, survie.SEARCH_RADIUS) then
				run.busy = run.busy or { cache = c, t = 0 }
				return true
			end
		end
		return false
	end) == true
end

--- @param ctx { scene, model, keyName, dites, say }
function survie.update(owner, dt, px, py, ctx)
	if not run then return end
	safely('fouille', function()
		local busy = run.busy
		if busy then
			if not near(px, py, busy.cache.x, busy.cache.y, survie.SEARCH_RADIUS + 8) then
				run.busy = nil
			else
				busy.t = busy.t + dt
				if busy.t >= survie.SEARCH_TIME then
					run.busy = nil
					give(busy.cache)
				end
			end
		end
		markers(ctx, px, py)
	end)
	safely('dormeurs', endormis.update, owner, dt, px, py, function()
		game_ui.notify(tr('ds_surv_remue', 'Something stirs: slow down'))
	end)
	safely('poursuite', poursuite.update, owner, dt, px, py, ctx.scene, function(event)
		if event == 'depart' then game_ui.notify(tr('ds_surv_poursuite', 'They are behind you: run!'))
		else game_ui.notify(tr('ds_surv_semes', 'You lost them')) end
	end)
end

return survie
