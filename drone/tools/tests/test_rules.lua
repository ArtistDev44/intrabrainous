local H = require('harness')
local rules = require('scripts/rules')
local c = H.config

local d = rules.new()
H.eq(d.ammo, 6, 'six cartouches')
H.check(rules.canTakeOff(d), 'decollage')
-- batterie
local warned, empty = rules.drain(d, 89, false)
H.check(warned == nil and not empty, 'pas d alerte avant 30 s')
H.eq(rules.drain(d, 2, false), 30, 'alerte 30 s')
H.eq(rules.drain(d, 20, false), 10, 'alerte 10 s')
H.check(select(2, rules.drain(d, 100, false)) and d.battery == 0, 'batterie vide')
local ok, why = rules.canTakeOff(d)
H.check(not ok and why == 'battery', 'pas de decollage a vide')
d.status = 'flying' rules.recharge(d, 10) H.eq(d.battery, 0, 'pas de recharge en vol')
d.status = 'stowed' rules.recharge(d, c.rechargeTime) H.eq(d.battery, c.battery, 'pleine en 3 min')
rules.drain(d, 10, true) H.check(math.abs(d.battery - (c.battery - 7)) < 1e-9, 'silencieux consomme 0,7')
-- portee
H.eq(rules.signal(0), 4, 'signal plein')
H.eq(rules.signal(c.weakRange + 1), 1, 'signal faible')
local bars, out = rules.signal(c.range + 1)
H.check(bars == 0 and out, 'hors portee')
H.check(not rules.outOfRange(d, 2.9, true), '3 s pour revenir')
rules.outOfRange(d, 0.1, false)
H.check(not rules.outOfRange(d, 2.9, true), 'compteur remis a zero')
H.check(rules.outOfRange(d, 0.2, true), 'signal perdu')
d.status, d.x, d.y = 'landed', 5000, 0
H.eq(select(2, rules.canTakeOff(d, 0, 0)), 'range', 'reprise hors portee refusee')

-- selection
d = rules.new()
local a, b, e, f = {}, {}, {}, {}
H.eq(rules.toggleTarget(d, a), nil, 'reperage : pas de cible')
rules.select(d, 3)
H.eq(rules.action(d), 'electro', 'electrocution')
H.eq(rules.toggleTarget(d, a), 'added', 'choisie')
H.eq(rules.toggleTarget(d, b), 'added', 'deuxieme')
H.eq(rules.toggleTarget(d, a), 'removed', 'deselection')
rules.toggleTarget(d, a) rules.toggleTarget(d, e)
H.eq(rules.toggleTarget(d, f), 'full', 'trois decharges : pas de quatrieme cible')
H.eq(#d.targets, 3, 'trois cibles')
d.ammo = 6
rules.select(d, 4)
H.eq(#d.targets, 3, 'bombe : 3 au plus, dernieres retirees')
H.eq(d.targets[1].actor, b, 'ordre garde')
H.eq(rules.toggleTarget(d, f), 'full', 'clic en trop refuse')

-- attaque synchronisee
local see = { [a] = { true, true, 100 }, [b] = { true, true, 100 }, [e] = { true, true, 500 } }
local function look(t) return unpack(see[t]) end
rules.prune(d, 0.1, look)
H.eq(#rules.readyTargets(d), 2, 'la lointaine ne sera pas frappee')
H.eq(rules.plannedCost(d), 4, 'cout annonce')
H.eq(rules.order(d), 'strike', 'ordre')
H.eq(d.ammo, 6, 'rien de depense a l ordre')
H.eq(select(2, rules.order(d)), 'busy', 'pas deux ordres')
H.eq(rules.strike(d, 0.2), nil, 'pas avant 0,4 s')
local action, hit = rules.strike(d, 0.3)
H.check(action == 'bomb' and #hit == 2, 'frappe simultanee des cibles valides')
H.eq(d.ammo, 2, 'seules les frappees coutent')
H.eq(#d.targets, 0, 'cibles effacees')
H.eq(select(2, rules.order(d)), 'cooldown', 'delai')
rules.tickCooldowns(d, 10)

-- masquee, morte
rules.select(d, 3)
rules.toggleTarget(d, a) rules.toggleTarget(d, b)
see[a] = { true, false, 100 }
rules.prune(d, 1.5, look) H.eq(#d.targets, 2, 'masquee gardee 2 s')
H.check(not d.targets[1].ready, 'masquee non frappable')
rules.prune(d, 1, look) H.eq(#d.targets, 1, 'masquee retiree apres 2 s')
see[b] = { false, true, 100 }
rules.prune(d, 0.1, look) H.eq(#d.targets, 0, 'morte retiree')
H.eq(select(2, rules.order(d)), 'target', 'sans cible : refus, rien depense')
H.eq(d.ammo, 2, 'rien depense')
-- meurt entre l ordre et la frappe
see[a] = { true, true, 10 }
rules.toggleTarget(d, a) rules.prune(d, 0.1, look) rules.order(d)
see[a] = { false, true, 10 }
rules.prune(d, 0.5, look)
H.eq(rules.strike(d, 0.5), nil, 'cible morte avant la frappe')
H.eq(d.ammo, 2, 'cartouche gardee')
-- cartouches
rules.select(d, 4)
H.eq(rules.order(d), 'drop', 'bombe sous le drone')
H.check(rules.spend(d, 'bomb') and d.ammo == 0, 'depense')
rules.tickCooldowns(d, 10)
H.eq(select(2, rules.order(d)), 'ammo', 'plus de cartouches')
H.check(not rules.spend(d, 'distract'), 'pas de depense a vide')

-- discretion
d = rules.new()
H.eq(rules.detect(d, 0.1, false, true, false), 'heard', 'entendu')
H.check(rules.detect(d, 1.0, true, false, false) ~= 'spotted', 'pas avant 1,5 s')
H.eq(rules.detect(d, 0.6, true, false, false), 'spotted', 'repere')
H.eq(rules.detect(d, 0.1, false, false, false), 'searching', 'on vous cherche')
rules.detect(d, 3, false, false, false)
H.eq(rules.detect(d, 0.1, false, false, false), 'calm', 'discret')
d = rules.new()
H.check(rules.detect(d, 2.5, true, false, true) ~= 'spotted', 'silencieux : 3 s')

-- sauvegarde
d = rules.new() d.status, d.x, d.y, d.ammo, d.battery = 'flying', 10, 20, 3, 50
local saved = rules.snapshot(d, 'm')
local r = rules.restore(saved, 'm')
H.check(r.status == 'landed' and r.ammo == 3 and r.battery == 50 and r.x == 10, 'relu')
H.eq(rules.restore(saved, 'autre').status, 'stowed', 'autre carte : range')
H.eq(rules.restore({ status = 'destroyed', map = 'm' }, 'm').status, 'destroyed', 'detruit reste detruit')
H.eq(rules.restore({ status = 'destroyed', map = 'm' }, 'n').status, 'stowed', 'mission suivante : neuf')
H.eq(rules.restore({ ammo = 99, battery = -5 }, 'm').ammo, 6, 'bornes')
local old = rules.restore({ ammo = 2, action = 4, map = 'm' }, 'm')
H.check(old.electro == 3 and old.hack == 3 and old.molotov == 2 and old.action == 4, 'ancienne sauvegarde')
d = rules.new() d.electro, d.hack, d.molotov = 1, 0, 1
r = rules.restore(rules.snapshot(d, 'm'), 'm')
H.check(r.electro == 1 and r.hack == 0 and r.molotov == 1, 'charges relues')
rules.select(d, 7)
H.check(rules.action(d) == 'molotov' and rules.loaded(d) and rules.order(d) == 'molotov', 'cocktail emporte')
H.check(rules.spend(d, 'molotov') and d.molotov == 0 and not rules.loaded(d), 'largue : plus de poids')
rules.select(d, 5)
H.eq(select(2, rules.order(d)), 'ammo', 'plus de piratage')
rules.select(d, 6)
H.check(rules.order(d) == 'perch' and rules.left(d) == nil, 'accroche : ni charge ni delai')
H.done('regles')
