-- DEAD SIGNAL — textes des barricades (scripts/barricade.lua) pour les autres langues du jeu.
-- L'anglais et le français sont dans en.lua et fr.lua.
local function add(language, prompt, planks)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation and translation.defaultTexts and translation.defaultTexts[language]) then return end
	translation.addBulk(language, { ds_barricade_prompt = prompt, ds_barricade_planks = planks })
end

add('ger', 'Verbarrikadieren %d/%d (Bretter: %d)', 'Bretter +%d — %d auf Vorrat')
add('spa', 'Tapiar %d/%d (tablas: %d)', 'Tablas +%d — %d en reserva')
add('ptbr', 'Barricar %d/%d (tábuas: %d)', 'Tábuas +%d — %d em estoque')
add('pl', 'Zabarykaduj %d/%d (deski: %d)', 'Deski +%d — %d w zapasie')
add('ru', 'Забаррикадировать %d/%d (досок: %d)', 'Доски +%d — в запасе %d')
add('tr', 'Barikat kur %d/%d (tahta: %d)', 'Tahta +%d — stokta %d')
add('cns', '钉上木板 %d/%d（木板：%d）', '木板 +%d — 库存 %d')
add('cn', '釘上木板 %d/%d（木板：%d）', '木板 +%d — 庫存 %d')
add('jp', '板を打ち付ける %d/%d（板：%d）', '板 +%d — 所持 %d')
add('kr', '바리케이드 설치 %d/%d (판자: %d)', '판자 +%d — 보유 %d')
