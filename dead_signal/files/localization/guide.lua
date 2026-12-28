-- DEAD SIGNAL — noms des points du parcours d'ANTIDOTE et de la carte d'ensemble
-- (scripts/guide.lua, guide_hud.lua), dans toutes les langues du jeu. Déjà en majuscules là
-- où hud_overlay.upper ne connaît pas toutes les lettres (polonais, russe, turc).
local IDS = { 'carambolage', 'centre', 'barrage', 'pont', 'camp', 'perimetre', 'acces', 'bunker', 'quartiers', 'etage1', 'technique', 'etage2', 'labo', 'etage3', 'antidote', 'evacuation', 'monte', 'securite', 'egouts', 'station', 'sortie', 'steve', 'via_stairs', 'via_lift', 'via_sewers', 'via_exit', 'overview', 'close' }
local function add(language, texts)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	local bulk = {}
	for i, id in ipairs(IDS) do bulk['ds_guide_' .. id] = texts[i] end
	translation.addBulk(language, bulk)
end

add('en', { 'Pile-up', 'Downtown', 'Army roadblock', 'Bridge', 'Army camp', 'Base gate', 'Bunker access card', 'Bunker entrance', 'Living quarters card', 'Stairs to level -1', 'Machine rooms card', 'Stairs to level -2', 'Laboratory card', 'Stairs to level -3', 'Antidote', 'Evacuation card', 'Freight elevator', 'Security post', 'Sewer entrance', 'Water treatment station', 'Sewer exit', 'Steve', 'Take the stairs', 'Take the freight elevator', 'Go down into the sewers', 'Climb out of the sewers', 'Overview', 'Close' })

add('fr', { 'Carambolage', 'Centre-ville', 'Barrage de l\'armée', 'Pont', 'Camp militaire', 'Portail de la base', 'Carte d\'accès du bunker', 'Entrée du bunker', 'Carte des quartiers', 'Escalier vers le niveau -1', 'Carte des machines', 'Escalier vers le niveau -2', 'Carte du laboratoire', 'Escalier vers le niveau -3', 'Antidote', 'Carte d\'évacuation', 'Monte-charge', 'Poste de sécurité', 'Entrée des égouts', 'Station de dépollution', 'Sortie des égouts', 'Steve', 'Prenez l\'escalier', 'Prenez le monte-charge', 'Descendez dans les égouts', 'Remontez des égouts', 'Vue d\'ensemble', 'Fermer' })

add('ger', { 'Massenkarambolage', 'Innenstadt', 'Armeesperre', 'Brücke', 'Armeelager', 'Tor der Basis', 'Bunker-Zugangskarte', 'Bunkereingang', 'Karte für die Unterkünfte', 'Treppe zu Ebene -1', 'Karte für die Maschinenräume', 'Treppe zu Ebene -2', 'Laborkarte', 'Treppe zu Ebene -3', 'Gegenmittel', 'Evakuierungskarte', 'Lastenaufzug', 'Sicherheitsposten', 'Kanalisationseingang', 'Kläranlage', 'Kanalisationsausgang', 'Steve', 'Nimm die Treppe', 'Nimm den Lastenaufzug', 'Steig in die Kanalisation', 'Steig aus der Kanalisation', 'Übersicht', 'Schließen' })

add('spa', { 'Choque múltiple', 'Centro', 'Control del ejército', 'Puente', 'Campamento militar', 'Portón de la base', 'Tarjeta del búnker', 'Entrada del búnker', 'Tarjeta de alojamientos', 'Escalera al nivel -1', 'Tarjeta de máquinas', 'Escalera al nivel -2', 'Tarjeta del laboratorio', 'Escalera al nivel -3', 'Antídoto', 'Tarjeta de evacuación', 'Montacargas', 'Puesto de seguridad', 'Entrada a las alcantarillas', 'Estación depuradora', 'Salida de las alcantarillas', 'Steve', 'Toma la escalera', 'Toma el montacargas', 'Baja a las alcantarillas', 'Sal de las alcantarillas', 'Vista general', 'Cerrar' })

add('ptbr', { 'Engavetamento', 'Centro', 'Bloqueio do exército', 'Ponte', 'Acampamento militar', 'Portão da base', 'Cartão do bunker', 'Entrada do bunker', 'Cartão dos alojamentos', 'Escada para o nível -1', 'Cartão das máquinas', 'Escada para o nível -2', 'Cartão do laboratório', 'Escada para o nível -3', 'Antídoto', 'Cartão de evacuação', 'Elevador de carga', 'Posto de segurança', 'Entrada do esgoto', 'Estação de tratamento', 'Saída do esgoto', 'Steve', 'Use a escada', 'Use o elevador de carga', 'Desça ao esgoto', 'Saia do esgoto', 'Visão geral', 'Fechar' })

add('pl', { 'KARAMBOL', 'CENTRUM', 'BLOKADA WOJSKOWA', 'MOST', 'OBÓZ WOJSKOWY', 'BRAMA BAZY', 'KARTA DO BUNKRA', 'WEJŚCIE DO BUNKRA', 'KARTA KWATER', 'SCHODY NA POZIOM -1', 'KARTA MASZYNOWNI', 'SCHODY NA POZIOM -2', 'KARTA LABORATORIUM', 'SCHODY NA POZIOM -3', 'ANTIDOTUM', 'KARTA EWAKUACYJNA', 'WINDA TOWAROWA', 'POSTERUNEK OCHRONY', 'WEJŚCIE DO KANAŁÓW', 'OCZYSZCZALNIA', 'WYJŚCIE Z KANAŁÓW', 'STEVE', 'Idź schodami', 'Użyj windy towarowej', 'Zejdź do kanałów', 'Wyjdź z kanałów', 'Plan ogólny', 'Zamknij' })

add('ru', { 'ЗАТОР', 'ЦЕНТР ГОРОДА', 'АРМЕЙСКИЙ БЛОКПОСТ', 'МОСТ', 'ВОЕННЫЙ ЛАГЕРЬ', 'ВОРОТА БАЗЫ', 'КАРТА БУНКЕРА', 'ВХОД В БУНКЕР', 'КАРТА ЖИЛОГО ОТСЕКА', 'ЛЕСТНИЦА НА УРОВЕНЬ -1', 'КАРТА МАШИННЫХ ЗАЛОВ', 'ЛЕСТНИЦА НА УРОВЕНЬ -2', 'КАРТА ЛАБОРАТОРИИ', 'ЛЕСТНИЦА НА УРОВЕНЬ -3', 'АНТИДОТ', 'КАРТА ЭВАКУАЦИИ', 'ГРУЗОВОЙ ЛИФТ', 'ПОСТ ОХРАНЫ', 'ВХОД В КАНАЛИЗАЦИЮ', 'ОЧИСТНАЯ СТАНЦИЯ', 'ВЫХОД ИЗ КАНАЛИЗАЦИИ', 'СТИВ', 'Идите по лестнице', 'Поднимитесь на грузовом лифте', 'Спуститесь в канализацию', 'Выберитесь из канализации', 'Обзорная карта', 'Закрыть' })

add('tr', { 'ZİNCİRLEME KAZA', 'ŞEHİR MERKEZİ', 'ORDU BARİKATI', 'KÖPRÜ', 'ORDU KAMPI', 'ÜS KAPISI', 'SIĞINAK KARTI', 'SIĞINAK GİRİŞİ', 'YAŞAM ALANI KARTI', '-1. KATA MERDİVEN', 'MAKİNE DAİRESİ KARTI', '-2. KATA MERDİVEN', 'LABORATUVAR KARTI', '-3. KATA MERDİVEN', 'PANZEHİR', 'TAHLİYE KARTI', 'YÜK ASANSÖRÜ', 'GÜVENLİK NOKTASI', 'LAĞIM GİRİŞİ', 'ARITMA TESİSİ', 'LAĞIM ÇIKIŞI', 'STEVE', 'Merdivenleri kullan', 'Yük asansörüne bin', 'Lağıma in', 'Lağımdan çık', 'Genel harita', 'Kapat' })

add('cns', { '连环车祸', '市中心', '军方路障', '大桥', '军营', '基地大门', '地堡门禁卡', '地堡入口', '生活区门禁卡', '通往地下一层的楼梯', '机房门禁卡', '通往地下二层的楼梯', '实验室门禁卡', '通往地下三层的楼梯', '解药', '撤离门禁卡', '货运电梯', '安保室', '下水道入口', '污水处理站', '下水道出口', '史蒂夫', '走楼梯', '乘货运电梯', '进入下水道', '爬出下水道', '全局地图', '关闭' })

add('cn', { '連環車禍', '市中心', '軍方路障', '大橋', '軍營', '基地大門', '地堡門禁卡', '地堡入口', '生活區門禁卡', '通往地下一層的樓梯', '機房門禁卡', '通往地下二層的樓梯', '實驗室門禁卡', '通往地下三層的樓梯', '解藥', '撤離門禁卡', '貨運電梯', '保安室', '下水道入口', '污水處理站', '下水道出口', '史蒂夫', '走樓梯', '搭貨運電梯', '進入下水道', '爬出下水道', '全局地圖', '關閉' })

add('jp', { '玉突き事故', '中心街', '軍の検問所', '橋', '軍の野営地', '基地の門', 'バンカーのカードキー', 'バンカー入口', '居住区のカードキー', '地下1階への階段', '機械室のカードキー', '地下2階への階段', '研究室のカードキー', '地下3階への階段', '解毒剤', '避難用カードキー', '貨物エレベーター', '警備室', '下水道の入口', '浄水施設', '下水道の出口', 'スティーブ', '階段を使う', '貨物エレベーターに乗る', '下水道に降りる', '下水道から出る', '全体図', '閉じる' })

add('kr', { '연쇄 추돌 현장', '도심', '군 검문소', '다리', '군 야영지', '기지 정문', '벙커 출입 카드', '벙커 입구', '생활 구역 카드', '지하 1층 계단', '기계실 카드', '지하 2층 계단', '연구실 카드', '지하 3층 계단', '해독제', '대피 카드', '화물 엘리베이터', '보안실', '하수도 입구', '정수 처리장', '하수도 출구', '스티브', '계단 이용', '화물 엘리베이터 이용', '하수도로 내려가기', '하수도에서 나가기', '전체 지도', '닫기' })
