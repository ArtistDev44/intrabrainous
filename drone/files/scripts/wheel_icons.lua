-- DRONE : pictogrammes de la roue, pixel art 28 x 28 (une lettre par couleur, « . » vide).
-- Dessinés en rectangles : nets à toute échelle, aucune image à charger.
local icons = {}

icons.SIZE = 28

icons.palette = {
	['#'] = { 6, 10, 10 },
	['a'] = { 36, 84, 60 },
	['b'] = { 74, 150, 98 },
	['c'] = { 128, 214, 140 },
	['d'] = { 206, 248, 206 },
	['e'] = { 238, 244, 255 },
	['f'] = { 214, 178, 70 },
	['g'] = { 196, 100, 84 },
	['h'] = { 90, 150, 255 },
	['i'] = { 80, 255, 120 },
	['j'] = { 232, 110, 44 },
	['k'] = { 255, 204, 84 },
	['l'] = { 216, 212, 201 },
}

icons.rows = {
	spot = {
		'',
		'',
		'....#######......#######',
		'....#aaaaa#......#aaaaa#',
		'...##aaaaa##....##aaaaa##',
		'...#baaaaab#....#baaaaab#',
		'...#bcbbbbb#....#bcbbbbb#',
		'...#bcbbbbb#....#bcbbbbb#',
		'...#bcbbbbb######bcbbbbb#',
		'...#bcbbbbb#cccc#bcbbbbb#',
		'...#bbbbbbb#aaaa#bbbbbbb#',
		'..##bbbbbbb#aaaa#bbbbbbb##',
		'..#bbbaaabbbaaaabbbaaabbb#',
		'.##bbaacaabbaaaabbaacaabb##',
		'.#bbaaddcaabaaaabaaddcaabb#',
		'.#bbacddccabb##bbacddccabb#',
		'.#bbacccccabb##bbacccccabb#',
		'.#bbacccccabb##bbacccccabb#',
		'.#bbaacccaabb##bbaacccaabb#',
		'.##bbaacaabb####bbaacaabb##',
		'..#bbbaaabbb#..#bbbaaabbb#',
		'..##bbbbbbb##..##bbbbbbb##',
		'...###bbb###....###bbb###',
		'.....#####........#####',
		'',
		'',
		'',
		'',
	},
	distract = {
		'',
		'',
		'',
		'.............###',
		'............##d#',
		'...........##cd#.....###',
		'..........##ccd#.....#c##',
		'.........##cccd#.....#cc##',
		'........##ccccd#.....##cc##',
		'.########cccccd#.####.##cc#',
		'.#bbbbbbccccccd#.#dd##.#cc##',
		'.#bccccbccccccd#.##dd###ccc#',
		'.#bbbbbbccccccd#..##dd###cc#',
		'.#bbbbbbccccccd#...#dd#.#cc#',
		'.#bbbbbbccccccd#...#dd#.#cc#',
		'.#bbbbbbccccccd#...#dd#.#cc#',
		'.#bbbbbbccccccd#..##dd###cc#',
		'.#bbbbbbccccccd#.##dd###ccc#',
		'.#bbbbbbccccccd#.#dd##.#cc##',
		'.########cccccd#.####.##cc#',
		'........##ccccd#.....##cc##',
		'.........##cccd#.....#cc##',
		'..........##ccd#.....#c##',
		'...........##cd#.....###',
		'............##d#',
		'.............###',
		'',
		'',
	},
	electro = {
		'..............########',
		'.............##dccccc#',
		'.............#dddccc##',
		'............##ddcccc#..###',
		'...........##dddccc##.##e#',
		'..###......#cddcccc#..#e##',
		'..#e##....##dddccc##..###',
		'..##e##...#cddcccc#',
		'...##e#..##ddcccc##',
		'....###.##dddcccc#######',
		'........#cddccccccccccc#',
		'.......##dddcccccccccc##',
		'......##cddccccccccbc##',
		'......#cdddcccccccbcc#',
		'.....##ccdcccccccbcc##',
		'.....#cccccccccccbc##',
		'.....#######ccccbc##',
		'..........#ccdcbc##...###',
		'..........#ccdbc##....#e##',
		'...###....#cdcbc#.....##e##',
		'..##e#...##cdbc##......##e#',
		'..#e##...#cdcc##........###',
		'..###....#cdc##',
		'.........#cc##',
		'........##cc#',
		'.......##cc##',
		'.......#cc##',
		'.......####',
	},
	bomb = {
		'.......##############',
		'.......#bbbbbaabbbbb#',
		'.......#bbbbbaabbbbb#',
		'.......#bbbbbaabbbbb#',
		'.......#bbbbbaabbbbb#',
		'..###..##bbbbaabbbb##..###',
		'..#d#...##bbccccbb##...#d#',
		'..#d#...##cccccccc##...#d#',
		'..#d#...#cccccccccc#...#d#',
		'..#d#..##cddccccccc##..#d#',
		'..#d#..#ccdccccccccc#..#d#',
		'..#d#.##cddccccccccc##.#d#',
		'..###.#ffffffffffffff#.###',
		'......#ffffffffffffff#',
		'......#ffffffffffffff#',
		'......#cccccccccccccc#',
		'......#cccdcccccccaac#',
		'......#cccdcccccccacc#',
		'......##cccdcccccaac##',
		'.......#cccdcccccacc#',
		'.......##cbbbbbbaac##',
		'........#ccbbbbbbcc#',
		'........##cbbbbbbc##',
		'.........###bbbb###',
		'...........#bbbb#',
		'...........##bb##',
		'............#bb#',
		'............####',
	},
	hack = {
		'',
		'',
		'.#####',
		'.#aaa#',
		'.#aaa#',
		'.#aaa#',
		'.#aaa#',
		'.#aaa#####',
		'.#aaa##dd####',
		'.#aaab#ccddd####',
		'.#aabbccccccddd#####',
		'.#aaabcccggccccdddd####',
		'.#aaa#cccggccccccccddd###',
		'.#aaa#ccccccccccccccccdd#',
		'.#aaaccbccccccccccccccac##',
		'.####ccbbbccccccccccccaaa###',
		'....####cbbbbccccccccahhaaa#',
		'.......###ccbbbccccccahhaaa#',
		'.........####cbbbbcccaaaaa##',
		'..........#####ccbbbaaaaaa#',
		'.........##h######cbaaaaa##',
		'.........#h#h#...###c###a#',
		'........##h#h##.###########',
		'..#######h###h###hhhhhhhhh#',
		'..#hhhhhh##.#h##h##########',
		'..########..##hh##',
		'.............#h##',
		'.............###',
	},
	perch = {
		'##########',
		'#aaa#aaab#',
		'#aaa#aaab#',
		'#aaa#aaab#.....#############',
		'#aaa#aaab#.....#ddddbbbdddd#',
		'#aaa#aaab#.....#####bbb#####',
		'########b#........##b###',
		'#aaaaa#ab#.......##bbb#',
		'#aaaaa#ab#......##bbb##',
		'#aaaaa#ab#.######bbb##',
		'#aaaaa#ab#.#ccccccbc#',
		'#aaaaa#ab###cddddddc#',
		'########bdddcccccccc#',
		'#aa#aaaabdddccccciic#',
		'#aa#aaaabdddccccciic#',
		'#aa#aaaabdddcccccccc#',
		'#aa#aaaab###cccccccc#',
		'#aa#aaaab#.#cccccccc#',
		'########b#.########b##',
		'#aaaaa#ab#.......#bbb##',
		'#aaaaa#ab#.......##bbb##',
		'#aaaaa#ab#.....#####bbb#####',
		'#aaaaa#ab#.....#ddddbbbdddd#',
		'#aaaaa#ab#.....#####bbb#####',
		'########b#.........#####',
		'#aaa#aaab#',
		'#aaa#aaab#',
		'##########',
	},
	molotov = {
		'....................#j#',
		'...................##j#',
		'................####jj######',
		'................#j##jjj##jj#',
		'...............##jjjkjjjjj##',
		'..............##jjjkkjjjj##',
		'............###ljjkkkkjjj#',
		'.........####lljjkkkkkjjj#',
		'.........#dddlddjjkkkjjj##',
		'.........#ddddddd#jkjjjj#',
		'.........##bbbbb###j#####',
		'..........#bbbbb#.###',
		'..........#bbbbb#',
		'.........##bbbbb##',
		'........##bbbbbbb##',
		'......###bbbbbbbbb###',
		'.....##bbbbbbbbbbbbb##',
		'.....#bbdbbbbbbbbbbbb#',
		'.....#bbdbbbbbbbbbbbb#',
		'.....#lllllllllllllll#',
		'.....#lllllllllllllll#',
		'.....#lllaaaaaaaaalll#',
		'.....#lllllllllllllll#',
		'.....#lllllllllllllll#',
		'.....#bbdbbbbbbbbbbbb#',
		'.....#bbdbbbbbbbbbbbb#',
		'.....##bbbbbbbbbbbbb##',
		'......##bbbbbbbbbbb##',
	},
	slash = {
		'',
		'',
		'',
		'.......................#',
		'......................g##',
		'.....................ggg##',
		'....................ggg##',
		'...................ggg##',
		'..................ggg##',
		'.................ggg##',
		'................ggg##',
		'...............ggg##',
		'..............ggg##',
		'.............ggg##',
		'............ggg##',
		'...........ggg##',
		'..........ggg##',
		'.........ggg##',
		'........ggg##',
		'.......ggg##',
		'......ggg##',
		'.....ggg##',
		'....ggg##',
		'...ggg##',
		'..ggg##',
		'...g##',
		'....#',
		'',
	},
}

-- Suites de pixels d'une même couleur : { x, y, longueur, lettre }, calculées une fois.
local runs = {}
local function compile(name)
	local list = {}
	for y, row in ipairs(icons.rows[name]) do
		local x = 1
		while x <= #row do
			local key, last = row:sub(x, x), x
			while row:sub(last + 1, last + 1) == key do last = last + 1 end
			if key ~= '.' then list[#list + 1] = { x - 1, y - 1, last - x + 1, key } end
			x = last + 1
		end
	end
	runs[name] = list
	return list
end

--- Grise d'une capacité vide (le contour reste sombre).
local function grey(c, key)
	if key == '#' then return c[1], c[2], c[3] end
	local v = math.floor((c[1] * 0.3 + c[2] * 0.55 + c[3] * 0.15) * 0.34 + 24)
	return v, v, v
end

local function paint(g, name, left, top, scale, empty)
	for _, run in ipairs(runs[name] or compile(name)) do
		local c = icons.palette[run[4]]
		if empty then
			local r, gr, b = grey(c, run[4])
			g.setColor(r, gr, b, 255)
		else
			g.setColor(c[1], c[2], c[3], 255)
		end
		g.rectangle('fill', left + run[1] * scale, top + run[2] * scale, run[3] * scale, scale)
	end
end

--- Centré en (x, y) ; scale entier : côté d'un pixel. empty : grisé et barré de rouge.
function icons.draw(g, name, x, y, scale, empty)
	if not icons.rows[name] then return end
	local left = math.floor(x - icons.SIZE / 2 * scale)
	local top = math.floor(y - icons.SIZE / 2 * scale)
	paint(g, name, left, top, scale, empty)
	if empty then paint(g, 'slash', left, top, scale, false) end
end

return icons
