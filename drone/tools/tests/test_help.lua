-- La fiche « Aide des touches » du drone seul : ses touches réelles, repli compris.
DRONE_FILES = DRONE_FILES or (arg[0]:match('(.*)/tools/') or '.') .. '/files'
package.path = DRONE_FILES .. '/../tools/tests/?.lua;' .. package.path
require('harness')
local H = H

local controller = H.setup()
local sheet = require('scripts/help_sheet')
local bound = { [controller.COMMAND] = 'j', [controller.HOVER] = 'h', [controller.WHEEL] = 't' }
local rows = sheet.rows({ tr = function(fr) return fr end,
	command = function(name) return bound[name] or name end,
	list = function(...) return table.concat({ ... }, ' ') end })

local function find(text) for _, r in ipairs(rows) do if r[1]:find(text, 1, true) then return r end end end
H.eq(find('Piloter')[2], 'j', 'touche de repli reprise telle quelle')
H.eq(find('Stationnaire')[2], 'h', 'stationnaire')
H.eq(find('Roue')[2], 't', 'roue')
H.check(sheet.settings == nil, 'pas de réglages sans Dead Signal')
for _, r in ipairs(rows) do H.check(r[2] == nil or r[3] ~= nil, 'colonne manette : ' .. r[1]) end
H.done('aide des touches')
