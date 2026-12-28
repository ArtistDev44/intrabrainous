-- DEAD SIGNAL — noms des étages du bunker d'ANTIDOTE (scripts/floors.lua), dans toutes les
-- langues du jeu. Titres déjà en majuscules : hud_overlay.upper ne connaît pas toutes les lettres.
local function add(language, texts)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	local keys = { 'ds_etage_0', 'ds_etage_1', 'ds_etage_2', 'ds_etage_3', 'ds_armurerie', 'ds_egouts', 'ds_surface' }
	local bulk = {}
	for i, key in ipairs(keys) do bulk[key], bulk[key .. '_lieu'] = texts[2 * i - 1], texts[2 * i] end
	translation.addBulk(language, bulk)
end

add('en', { 'GROUND FLOOR', 'Checkpoint', 'LEVEL -1', 'Living quarters', 'LEVEL -2', 'Machine rooms',
	'LEVEL -3', 'Laboratory', 'ARMORY', 'Base courtyard',
	'SEWERS', 'Under the base', 'PUMP HOUSE', 'Hideout car park: out the south door' })
add('fr', { 'REZ-DE-CHAUSSÉE', 'Poste de contrôle', 'NIVEAU -1', 'Quartiers', 'NIVEAU -2', 'Salles des machines',
	'NIVEAU -3', 'Laboratoire', 'ARMURERIE', 'Cour de la base',
	'ÉGOUTS', 'Sous la base', 'LOCAL DE POMPAGE', 'Parking de la planque : sortez par le sud' })
add('ger', { 'ERDGESCHOSS', 'Kontrollposten', 'EBENE -1', 'Unterkünfte', 'EBENE -2', 'Maschinenräume',
	'EBENE -3', 'Labor', 'WAFFENKAMMER', 'Innenhof der Basis',
	'KANALISATION', 'Unter der Basis', 'PUMPENHAUS', 'Parkplatz am Versteck: durch die Südtür' })
add('spa', { 'PLANTA BAJA', 'Puesto de control', 'NIVEL -1', 'Alojamientos', 'NIVEL -2', 'Salas de máquinas',
	'NIVEL -3', 'Laboratorio', 'ARMERÍA', 'Patio de la base',
	'ALCANTARILLAS', 'Bajo la base', 'ESTACIÓN DE BOMBEO', 'Aparcamiento del refugio: sal por el sur' })
add('ptbr', { 'TÉRREO', 'Posto de controle', 'NÍVEL -1', 'Alojamentos', 'NÍVEL -2', 'Salas de máquinas',
	'NÍVEL -3', 'Laboratório', 'ARSENAL', 'Pátio da base',
	'ESGOTOS', 'Debaixo da base', 'CASA DE BOMBAS', 'Estacionamento do esconderijo: saia pelo sul' })
add('pl', { 'PARTER', 'Punkt kontrolny', 'POZIOM -1', 'Kwatery', 'POZIOM -2', 'Maszynownia',
	'POZIOM -3', 'Laboratorium', 'ZBROJOWNIA', 'Dziedziniec bazy',
	'KANAŁY', 'Pod bazą', 'PRZEPOMPOWNIA', 'Parking przy kryjówce: wyjdź południem' })
add('ru', { 'ПЕРВЫЙ ЭТАЖ', 'Контрольный пункт', 'УРОВЕНЬ -1', 'Жилой отсек', 'УРОВЕНЬ -2', 'Машинные залы',
	'УРОВЕНЬ -3', 'Лаборатория', 'ОРУЖЕЙНАЯ', 'Двор базы',
	'КАНАЛИЗАЦИЯ', 'Под базой', 'НАСОСНАЯ', 'Парковка у укрытия: выход на юг' })
add('tr', { 'ZEMİN KAT', 'Kontrol noktası', 'KAT -1', 'Yaşam alanı', 'KAT -2', 'Makine daireleri',
	'KAT -3', 'Laboratuvar', 'CEPHANELİK', 'Üssün avlusu',
	'LAĞIM', 'Üssün altı', 'POMPA EVİ', 'Sığınağın otoparkı: güneyden çık' })
add('cns', { '地面层', '检查站', '地下一层', '生活区', '地下二层', '机房', '地下三层', '实验室', '军械库', '基地庭院', '下水道', '基地地下', '泵房', '藏身处停车场：从南门出去' })
add('cn', { '地面層', '檢查站', '地下一層', '生活區', '地下二層', '機房', '地下三層', '實驗室', '軍械庫', '基地庭院', '下水道', '基地地下', '泵房', '藏身處停車場：從南門出去' })
add('jp', { '地上階', '検問所', '地下1階', '居住区', '地下2階', '機械室', '地下3階', '研究室', '武器庫', '基地の中庭', '下水道', '基地の地下', 'ポンプ室', 'アジトの駐車場：南の扉から出る' })
add('kr', { '지상층', '검문소', '지하 1층', '생활 구역', '지하 2층', '기계실', '지하 3층', '연구실', '무기고', '기지 안뜰', '하수도', '기지 지하', '펌프실', '은신처 주차장: 남쪽 문으로 나가기' })
