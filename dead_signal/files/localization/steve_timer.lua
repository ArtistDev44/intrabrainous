-- DEAD SIGNAL — le temps de Steve sur ANTIDOTE (scripts/steve_timer.lua), dans toutes les
-- langues du jeu. « Titre — précision » s'affiche sur deux lignes, le titre en majuscules :
-- déjà mises ici là où hud_overlay.upper ne connaît pas les lettres (polonais, russe, turc).
local function add(language, texts)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	translation.addBulk(language, texts)
end

add('en', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'Get the antidote to Steve — 20 minutes left',
	ds_steve_10 = 'Steve is getting worse — 10 minutes left',
	ds_steve_5 = 'Steve is delirious — 5 minutes left',
	ds_steve_2 = 'Steve is fading — 2 minutes left',
	ds_steve_1 = 'Steve is turning — 1 minute left',
	ds_steve_lost = 'STEVE DID NOT MAKE IT: MISSION FAILED',
})

add('fr', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'Rapporte l\'antidote à Steve — Il reste 20 minutes',
	ds_steve_10 = 'L\'état de Steve empire — Il reste 10 minutes',
	ds_steve_5 = 'Steve délire — Il reste 5 minutes',
	ds_steve_2 = 'Steve ne tient presque plus — Il reste 2 minutes',
	ds_steve_1 = 'Steve se transforme — Il reste 1 minute',
	ds_steve_lost = 'STEVE N\'A PAS TENU : MISSION ÉCHOUÉE',
})

add('ger', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'Bring Steve das Gegenmittel — Noch 20 Minuten',
	ds_steve_10 = 'Steve geht es schlechter — Noch 10 Minuten',
	ds_steve_5 = 'Steve fantasiert — Noch 5 Minuten',
	ds_steve_2 = 'Steve hält kaum noch durch — Noch 2 Minuten',
	ds_steve_1 = 'Steve verwandelt sich — Noch 1 Minute',
	ds_steve_lost = 'STEVE HAT ES NICHT GESCHAFFT: MISSION GESCHEITERT',
})

add('spa', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'Lleva el antídoto a Steve — Quedan 20 minutos',
	ds_steve_10 = 'Steve está peor — Quedan 10 minutos',
	ds_steve_5 = 'Steve delira — Quedan 5 minutos',
	ds_steve_2 = 'Steve ya casi no aguanta — Quedan 2 minutos',
	ds_steve_1 = 'Steve se está transformando — Queda 1 minuto',
	ds_steve_lost = 'STEVE NO AGUANTÓ: MISIÓN FALLIDA',
})

add('ptbr', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'Leve o antídoto para o Steve — Restam 20 minutos',
	ds_steve_10 = 'Steve está piorando — Restam 10 minutos',
	ds_steve_5 = 'Steve está delirando — Restam 5 minutos',
	ds_steve_2 = 'Steve quase não aguenta mais — Restam 2 minutos',
	ds_steve_1 = 'Steve está se transformando — Resta 1 minuto',
	ds_steve_lost = 'STEVE NÃO RESISTIU: MISSÃO FRACASSADA',
})

add('pl', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'ZANIEŚ STEVE\'OWI ANTIDOTUM — Zostało 20 minut',
	ds_steve_10 = 'ZE STEVE\'EM CORAZ GORZEJ — Zostało 10 minut',
	ds_steve_5 = 'STEVE MAJACZY — Zostało 5 minut',
	ds_steve_2 = 'STEVE LEDWO SIĘ TRZYMA — Zostały 2 minuty',
	ds_steve_1 = 'STEVE SIĘ PRZEMIENIA — Została 1 minuta',
	ds_steve_lost = 'STEVE NIE WYTRZYMAŁ: MISJA NIEUDANA',
})

add('ru', {
	ds_steve_label = 'СТИВ',
	ds_steve_20 = 'ОТНЕСИ АНТИДОТ СТИВУ — Осталось 20 минут',
	ds_steve_10 = 'СТИВУ ХУЖЕ — Осталось 10 минут',
	ds_steve_5 = 'СТИВ БРЕДИТ — Осталось 5 минут',
	ds_steve_2 = 'СТИВ ЕЛЕ ДЕРЖИТСЯ — Осталось 2 минуты',
	ds_steve_1 = 'СТИВ ПРЕВРАЩАЕТСЯ — Осталась 1 минута',
	ds_steve_lost = 'СТИВ НЕ ДОЖДАЛСЯ: МИССИЯ ПРОВАЛЕНА',
})

add('tr', {
	ds_steve_label = 'Steve',
	ds_steve_20 = 'PANZEHİRİ STEVE\'E GÖTÜR — 20 dakika kaldı',
	ds_steve_10 = 'STEVE KÖTÜLEŞİYOR — 10 dakika kaldı',
	ds_steve_5 = 'STEVE SAYIKLIYOR — 5 dakika kaldı',
	ds_steve_2 = 'STEVE ZOR DAYANIYOR — 2 dakika kaldı',
	ds_steve_1 = 'STEVE DÖNÜŞÜYOR — 1 dakika kaldı',
	ds_steve_lost = 'STEVE DAYANAMADI: GÖREV BAŞARISIZ',
})

add('cns', {
	ds_steve_label = '史蒂夫',
	ds_steve_20 = '把解药带给史蒂夫 — 还剩20分钟',
	ds_steve_10 = '史蒂夫的情况恶化了 — 还剩10分钟',
	ds_steve_5 = '史蒂夫神志不清 — 还剩5分钟',
	ds_steve_2 = '史蒂夫快撑不住了 — 还剩2分钟',
	ds_steve_1 = '史蒂夫正在尸变 — 还剩1分钟',
	ds_steve_lost = '史蒂夫没能撑住：任务失败',
})

add('cn', {
	ds_steve_label = '史蒂夫',
	ds_steve_20 = '把解藥帶給史蒂夫 — 還剩20分鐘',
	ds_steve_10 = '史蒂夫的情況惡化了 — 還剩10分鐘',
	ds_steve_5 = '史蒂夫神志不清 — 還剩5分鐘',
	ds_steve_2 = '史蒂夫快撐不住了 — 還剩2分鐘',
	ds_steve_1 = '史蒂夫正在屍變 — 還剩1分鐘',
	ds_steve_lost = '史蒂夫沒能撐住：任務失敗',
})

add('jp', {
	ds_steve_label = 'スティーブ',
	ds_steve_20 = 'スティーブに解毒剤を届けろ — 残り20分',
	ds_steve_10 = 'スティーブの容体が悪化 — 残り10分',
	ds_steve_5 = 'スティーブの意識が混濁 — 残り5分',
	ds_steve_2 = 'スティーブはもう限界 — 残り2分',
	ds_steve_1 = 'スティーブが変異していく — 残り1分',
	ds_steve_lost = 'スティーブは助からなかった：ミッション失敗',
})

add('kr', {
	ds_steve_label = '스티브',
	ds_steve_20 = '스티브에게 해독제를 가져가라 — 20분 남음',
	ds_steve_10 = '스티브의 상태가 나빠지고 있다 — 10분 남음',
	ds_steve_5 = '스티브가 헛소리를 한다 — 5분 남음',
	ds_steve_2 = '스티브가 겨우 버티고 있다 — 2분 남음',
	ds_steve_1 = '스티브가 변하고 있다 — 1분 남음',
	ds_steve_lost = '스티브는 버티지 못했다: 임무 실패',
})
