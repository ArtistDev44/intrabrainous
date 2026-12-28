-- DEAD SIGNAL — écrit une table au format bitser (gvx/bitser), que les fils du pathfinding
-- relisent. Le jeu ne donne pas `bitser` aux mods (la globale vaut nil). Écriture seule, sans
-- références ni métatables : nombres, chaînes, booléens et tables, ce que contient une carte.
local floor, frexp, ldexp, char, concat = math.floor, math.frexp, math.ldexp, string.char, table.concat

local function octets(n, combien)
	local r = {}
	for i = 1, combien do
		r[i] = n % 256
		n = floor(n / 256)
	end
	return char(unpack(r))
end

local function double(v)
	if v ~= v then return '\0\0\0\0\0\0\248\127' end
	local signe = 0
	if v < 0 or (v == 0 and 1 / v < 0) then signe, v = 128, -v end
	local exposant, mantisse = 0, 0
	if v == math.huge then
		exposant = 2047
	elseif v ~= 0 then
		local m, e = frexp(v) -- v = m * 2^e, m dans [0.5, 1[
		exposant = e + 1022
		if exposant > 0 then
			mantisse = ldexp(2 * m - 1, 52)
		else -- dénormalisé
			exposant, mantisse = 0, ldexp(m, e + 1074)
		end
	end
	local bas = mantisse % 2 ^ 48
	return octets(bas, 6) .. char((exposant % 16) * 16 + floor(mantisse / 2 ^ 48), signe + floor(exposant / 16))
end

local function ecrire(v, sortie, n, ouvertes)
	local t = type(v)
	if t == 'number' then
		if v == floor(v) and v >= -2147483648 and v <= 2147483647 then
			if v >= -27 and v <= 100 then
				sortie[n] = char(v + 27)
			elseif v >= -32768 and v <= 32767 then
				sortie[n] = '\250' .. octets(v % 65536, 2)
			else
				sortie[n] = '\245' .. octets(v % 4294967296, 4)
			end
		else
			sortie[n] = '\246' .. double(v)
		end
		return n + 1
	elseif t == 'string' then
		if #v < 32 then
			sortie[n] = char(192 + #v) .. v
			return n + 1
		end
		sortie[n] = '\244'
		n = ecrire(#v, sortie, n + 1)
		sortie[n] = v
		return n + 1
	elseif t == 'boolean' then
		sortie[n] = v and '\249' or '\248'
		return n + 1
	elseif t == 'table' then
		ouvertes = ouvertes or {}
		assert(not ouvertes[v], 'sourdine_bitser : table qui se contient')
		ouvertes[v] = true
		local liste = 0
		while rawget(v, liste + 1) ~= nil do liste = liste + 1 end
		local cles = 0
		for k in pairs(v) do
			if not (type(k) == 'number' and k == floor(k) and k >= 1 and k <= liste) then cles = cles + 1 end
		end
		sortie[n] = '\240'
		n = ecrire(liste, sortie, n + 1)
		for i = 1, liste do n = ecrire(v[i], sortie, n, ouvertes) end
		n = ecrire(cles, sortie, n)
		for k, x in pairs(v) do
			if not (type(k) == 'number' and k == floor(k) and k >= 1 and k <= liste) then
				n = ecrire(x, sortie, ecrire(k, sortie, n, ouvertes), ouvertes)
			end
		end
		ouvertes[v] = nil
		return n
	end
	error('sourdine_bitser : type non écrit : ' .. t)
end

return {
	dumps = function(v)
		local sortie = {}
		ecrire(v, sortie, 1)
		return concat(sortie)
	end,
}
