-- DEAD SIGNAL — légendes de la caméra de secours du centre de sécurité (scripts/armory_siege.lua),
-- dans toutes les langues du jeu.
local function add(language, camera, door)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	translation.addBulk(language, { ds_siege_camera = camera, ds_siege_door = door })
end

add('en', 'Backup camera, yard: they are all heading for the armory', 'They are at the door. It holds.')
add('fr', 'Caméra de secours, cour : ils viennent tous vers l\'armurerie', 'Ils sont à la porte. Elle tient.')
add('ger', 'Notfallkamera, Hof: Alle kommen auf die Waffenkammer zu', 'Sie sind an der Tür. Sie hält.')
add('spa', 'Cámara de emergencia, patio: todos vienen hacia la armería', 'Están en la puerta. Aguanta.')
add('ptbr', 'Câmera de emergência, pátio: todos vêm para o arsenal', 'Eles estão na porta. Ela aguenta.')
add('pl', 'Kamera awaryjna, dziedziniec: wszyscy idą do zbrojowni', 'Są przy drzwiach. Drzwi trzymają.')
add('ru', 'Аварийная камера, двор: все идут к оружейной', 'Они у двери. Дверь держится.')
add('tr', 'Acil durum kamerası, avlu: hepsi cephaneliğe geliyor', 'Kapıdalar. Kapı dayanıyor.')
add('cns', '应急摄像头（院子）：它们全都朝军械库来了', '它们到门口了。门还撑得住。')
add('cn', '應急攝影機（院子）：牠們全都朝軍械庫來了', '牠們到門口了。門還撐得住。')
add('jp', '非常用カメラ（中庭）：奴らは全員、武器庫に向かっている', '奴らがドアの前にいる。ドアは持ちこたえている。')
add('kr', '비상 카메라, 마당: 놈들이 전부 무기고로 몰려온다', '놈들이 문 앞에 있어. 문은 버티고 있어.')
