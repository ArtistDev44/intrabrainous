-- DEAD SIGNAL — textes de la horde des égouts (scripts/sewer_finale.lua : compteur, déjà en
-- majuscules ; scripts/sewer_reload.lua : messages), dans toutes les langues du jeu.
local KEYS = { 'ds_sewer_kills', 'ds_sewer_last_wave', 'ds_sewer_silence', 'ds_sewer_reload', 'ds_sewer_last_belt' }
local function add(language, t)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation and translation.defaultTexts and translation.defaultTexts[language]) then return end
	local bulk = {}
	for i, key in ipairs(KEYS) do bulk[key] = t[i] end
	translation.addBulk(language, bulk)
end

add('en', { 'KILLED', 'LAST WAVE', 'NOTHING MOVES', 'They pull back: Sean reloads', 'Out of ammo: Sean pulls out a spare belt' })
add('fr', { 'ABATTUS', 'DERNIÈRE VAGUE', 'PLUS RIEN NE BOUGE', 'Ils reculent : Sean recharge', 'Plus de munitions : Sean sort une bande de secours' })
add('ger', { 'ERLEDIGT', 'LETZTE WELLE', 'NICHTS REGT SICH MEHR', 'Sie weichen zurück: Sean lädt nach', 'Keine Munition: Sean holt einen Reservegurt' })
add('spa', { 'ABATIDOS', 'ÚLTIMA OLEADA', 'YA NADA SE MUEVE', 'Retroceden: Sean recarga', 'Sin munición: Sean saca una cinta de reserva' })
add('ptbr', { 'ABATIDOS', 'ÚLTIMA ONDA', 'NADA MAIS SE MOVE', 'Eles recuam: Sean recarrega', 'Sem munição: Sean puxa uma fita reserva' })
add('pl', { 'ZABITYCH', 'OSTATNIA FALA', 'NIC SIĘ JUŻ NIE RUSZA', 'Cofają się: Sean przeładowuje', 'Brak amunicji: Sean wyciąga zapasową taśmę' })
add('ru', { 'УБИТО', 'ПОСЛЕДНЯЯ ВОЛНА', 'БОЛЬШЕ НИЧТО НЕ ДВИЖЕТСЯ', 'Они отступают: Шон перезаряжается', 'Патроны кончились: Шон достаёт запасную ленту' })
add('tr', { 'ÖLDÜRÜLDÜ', 'SON DALGA', 'ARTIK HİÇBİR ŞEY KIPIRDAMIYOR', 'Geri çekiliyorlar: Sean şarjör değiştiriyor', 'Mermi bitti: Sean yedek şeridi çıkarıyor' })
add('cns', { '已击杀', '最后一波', '再无动静', '它们退开了：肖恩换弹', '弹药耗尽：肖恩取出备用弹链' })
add('cn', { '已擊殺', '最後一波', '再無動靜', '它們退開了：肖恩換彈', '彈藥耗盡：肖恩取出備用彈鏈' })
add('jp', { '撃破', '最後の波', 'もう何も動かない', '奴らが引いた：ショーンはリロードする', '弾切れ：ショーンは予備のベルトを取り出す' })
add('kr', { '처치', '마지막 공세', '이제 아무것도 움직이지 않는다', '놈들이 물러난다: 숀이 재장전한다', '탄약 소진: 숀이 예비 탄띠를 꺼낸다' })
