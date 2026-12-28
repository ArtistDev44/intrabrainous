-- DEAD SIGNAL — ce qui se dit pendant les combats, quand les ennemis sont des zombies.
-- Dans toutes les langues du jeu. Groupes et déclencheurs : scripts/zombie_talk.lua.
-- Le nième texte d'un groupe a le même sens dans toutes les langues : même nombre partout.
-- Comme dans le jeu : `spa` est l'espagnol d'Amérique latine, `cn` le chinois traditionnel,
-- `cns` le chinois simplifié.
local function add(language, groups)
	-- Une langue que le jeu ne connaît pas (ou plus) ne doit pas bloquer les autres.
	if not (translation.defaultTexts and translation.defaultTexts[language]) then return end
	local texts = {}
	for group, lines in pairs(groups) do
		for i, line in ipairs(lines) do texts['ds_talk_' .. group .. '_' .. i] = line end
	end
	translation.addBulk(language, texts)
end

add('en', {
	lure = { "Hey, rotface.", "Over here, corpse.", "Fresh meat, right here.", "Come on, this way.", "Hey, dead man.", "Smell that? That's dinner." },
	fight = { "Stay down!", "Go for the head!", "Back in your grave!", "You're already dead, lie down!", "Can't let them bite me!", "One less!", "Rot somewhere else!", "Is that all you've got, corpses?!" },
	horde = { "There's too many of them!", "They're coming from everywhere!", "Don't get surrounded, keep moving!", "The noise is drawing them all!", "I need a way out, now!" },
	big = { "What the hell did that one eat?!", "That big one won't go down easy!", "Keep away from the big one!" },
	hurt = { "Get off me!", "It clawed me!", "Not the teeth, not the teeth!", "Shit, was that a bite?!", "Back off, you rotten thing!" },
	clear = { "That was the last one... I think.", "Quiet again. It won't last.", "They used to be people...", "Reload. Breathe. Move.", "Nobody's getting back up. Good." },
	scared = { "They're eating people!", "He was dead! I saw him die!", "Don't let them touch me!", "Help! They're in here!", "They don't feel any pain!", "Run! They heard us!", "Oh God, he's getting back up!" },
	warn = { "Don't stay here, they're coming!", "Hide, before they smell you!", "Quiet! The noise attracts them!", "Were you bitten? Show me your arms!" },
	doubt = { "Did you hear that growl?", "Something's dragging its feet over there...", "It smells like death here.", "Please, not another one of them..." },
	guard = { "Aim for the head!", "The dead get back up, keep an eye on them!", "Don't let them get close!", "They keep coming!", "Behind you, a biter!", "Fall back, they'll swarm us!" },
	radio = { "...bullets don't stop them, I repeat, aim for the head...", "...he was dead, and he stood up...", "...block the doors, they're in the stairwell...", "...if you've been bitten, stay away from the others...", "...nobody's answering at the hospital...", "...keep quiet, they follow the noise..." },
})

add('fr', {
	lure = { "Hé, face de zombie.", "Par ici, le cadavre.", "De la viande fraîche, juste ici.", "Allez, par là.", "Hé, le mort.", "Tu sens ça ? C'est l'heure du dîner." },
	fight = { "Reste à terre !", "En pleine tête !", "Retourne dans ta tombe !", "T'es déjà mort, couche-toi !", "Pas question de me faire mordre !", "Un de moins !", "Va pourrir ailleurs !", "C'est tout ce que vous avez, les cadavres ?!" },
	horde = { "Ils sont trop nombreux !", "Il en vient de partout !", "Faut bouger, ils vont m'encercler !", "Le bruit les attire tous !", "Il me faut une sortie, vite !" },
	big = { "Il a mangé quoi, celui-là ?!", "Le gros ne tombera pas facilement !", "Faut pas que le gros m'attrape !" },
	hurt = { "Lâche-moi !", "Il m'a griffé !", "Pas les dents, pas les dents !", "Merde, c'était une morsure ?!", "Recule, saleté de pourri !" },
	clear = { "C'était le dernier... je crois.", "Le calme est revenu. Ça ne durera pas.", "Avant, c'étaient des gens...", "Recharger. Respirer. Avancer.", "Aucun ne se relève. Tant mieux." },
	scared = { "Ils bouffent les gens !", "Il était mort ! Je l'ai vu mourir !", "Ne les laissez pas me toucher !", "À l'aide ! Ils sont entrés !", "Ils ne sentent même pas la douleur !", "Courez ! Ils nous ont entendus !", "Mon Dieu, il se relève !" },
	warn = { "Ne restez pas là, ils arrivent !", "Cachez-vous avant qu'ils vous sentent !", "Silence ! Le bruit les attire !", "On vous a mordu ? Montrez vos bras !" },
	doubt = { "Vous avez entendu ce grognement ?", "Quelque chose traîne des pieds, là-bas...", "Ça sent la mort, ici.", "Pitié, pas encore un de ces monstres..." },
	guard = { "Visez la tête !", "Les morts se relèvent, surveillez-les !", "Ne les laissez pas approcher !", "Il en arrive encore !", "Derrière toi, un infecté !", "On recule, ils vont nous submerger !" },
	radio = { "...les balles ne les arrêtent pas, je répète, visez la tête...", "...il était mort, et il s'est relevé...", "...bloquez les portes, ils sont dans l'escalier...", "...si vous êtes mordu, éloignez-vous des autres...", "...l'hôpital ne répond plus...", "...ne faites aucun bruit, ils le suivent..." },
})

add('ger', {
	lure = { "Hey, Gammelfresse.", "Hier drüben, du Leiche.", "Frisches Fleisch, genau hier.", "Na los, hier lang.", "Hey, toter Mann.", "Riechst du das? Es gibt Abendessen." },
	fight = { "Bleib liegen!", "In den Kopf!", "Zurück in dein Grab!", "Du bist schon tot, leg dich hin!", "Bloß nicht beißen lassen!", "Einer weniger!", "Verrotte woanders!", "Ist das alles, ihr Leichen?!" },
	horde = { "Das sind zu viele!", "Die kommen von allen Seiten!", "Nicht umzingeln lassen, in Bewegung bleiben!", "Der Lärm lockt sie alle an!", "Ich muss hier raus, sofort!" },
	big = { "Was hat der denn gefressen?!", "Der Große geht nicht so leicht zu Boden!", "Weg von dem Großen!" },
	hurt = { "Lass mich los!", "Der hat mich gekratzt!", "Nicht die Zähne, nicht die Zähne!", "Scheiße, war das ein Biss?!", "Weg da, du verrottetes Ding!" },
	clear = { "Das war der Letzte ... glaube ich.", "Wieder still. Nicht für lange.", "Das waren mal Menschen ...", "Nachladen. Atmen. Weiter.", "Keiner steht wieder auf. Gut." },
	scared = { "Die fressen Menschen!", "Er war tot! Ich hab ihn sterben sehen!", "Lasst sie nicht an mich ran!", "Hilfe! Sie sind hier drin!", "Die spüren überhaupt keinen Schmerz!", "Lauft! Sie haben uns gehört!", "Oh Gott, er steht wieder auf!" },
	warn = { "Bleib nicht hier, sie kommen!", "Versteck dich, bevor sie dich riechen!", "Leise! Der Lärm lockt sie an!", "Wurdest du gebissen? Zeig mir deine Arme!" },
	doubt = { "Hast du das Knurren gehört?", "Da drüben schlurft etwas ...", "Hier riecht es nach Tod.", "Bitte nicht noch einer von denen ..." },
	guard = { "Zielt auf den Kopf!", "Die Toten stehen wieder auf, passt auf!", "Lasst sie nicht ran!", "Es kommen immer mehr!", "Hinter dir, ein Beißer!", "Zurück, die überrennen uns!" },
	radio = { "... Kugeln stoppen sie nicht, ich wiederhole, auf den Kopf zielen ...", "... er war tot, und dann stand er auf ...", "... blockiert die Türen, sie sind im Treppenhaus ...", "... wer gebissen wurde, hält sich von den anderen fern ...", "... im Krankenhaus meldet sich niemand ...", "... seid leise, sie folgen dem Lärm ..." },
})

add('spa', {
	lure = { "Oye, cara podrida.", "Por acá, cadáver.", "Carne fresca, justo aquí.", "Vamos, por aquí.", "Oye, muerto.", "¿Hueles eso? Es la cena." },
	fight = { "¡Quédate en el suelo!", "¡A la cabeza!", "¡Vuelve a tu tumba!", "¡Ya estás muerto, acuéstate!", "¡Que no me muerdan!", "¡Uno menos!", "¡Púdrete en otra parte!", "¡¿Eso es todo, cadáveres?!" },
	horde = { "¡Son demasiados!", "¡Vienen de todas partes!", "¡Que no me rodeen, hay que moverse!", "¡El ruido los atrae a todos!", "¡Necesito una salida, ya!" },
	big = { "¡¿Qué se comió ese?!", "¡El grandote no va a caer fácil!", "¡Lejos del grandote!" },
	hurt = { "¡Suéltame!", "¡Me arañó!", "¡Los dientes no, los dientes no!", "Mierda, ¡¿eso fue una mordida?!", "¡Atrás, podrido!" },
	clear = { "Ese era el último... creo.", "Otra vez silencio. No va a durar.", "Antes eran personas...", "Recargar. Respirar. Seguir.", "Ninguno se levanta. Mejor." },
	scared = { "¡Se están comiendo a la gente!", "¡Estaba muerto! ¡Yo lo vi morir!", "¡Que no me toquen!", "¡Auxilio! ¡Están adentro!", "¡No sienten dolor!", "¡Corran! ¡Nos oyeron!", "¡Dios mío, se está levantando!" },
	warn = { "¡No te quedes aquí, ya vienen!", "¡Escóndete antes de que te huelan!", "¡Silencio! ¡El ruido los atrae!", "¿Te mordieron? ¡Muéstrame los brazos!" },
	doubt = { "¿Oíste ese gruñido?", "Algo arrastra los pies por allá...", "Aquí huele a muerto.", "Por favor, otro de esos no..." },
	guard = { "¡Apunten a la cabeza!", "¡Los muertos se levantan, vigílenlos!", "¡Que no se acerquen!", "¡Siguen llegando!", "¡Detrás de ti, un infectado!", "¡Atrás, nos van a rodear!" },
	radio = { "...las balas no los detienen, repito, apunten a la cabeza...", "...estaba muerto, y se levantó...", "...bloqueen las puertas, están en la escalera...", "...si los mordieron, aléjense de los demás...", "...en el hospital no contesta nadie...", "...no hagan ruido, se guían por él..." },
})

add('ptbr', {
	lure = { "Ei, cara podre.", "Por aqui, cadáver.", "Carne fresca, bem aqui.", "Vem, por aqui.", "Ei, defunto.", "Sentiu o cheiro? É o jantar." },
	fight = { "Fica no chão!", "Na cabeça!", "Volta pra cova!", "Você já morreu, deita!", "Não posso ser mordido!", "Um a menos!", "Vai apodrecer em outro lugar!", "É só isso, seus cadáveres?!" },
	horde = { "É zumbi demais!", "Tão vindo de todo lado!", "Não posso deixar me cercarem!", "O barulho tá atraindo todos eles!", "Preciso de uma saída, agora!" },
	big = { "O que esse aí comeu?!", "O grandão não vai cair fácil!", "Longe do grandão!" },
	hurt = { "Me larga!", "Ele me arranhou!", "Os dentes não, os dentes não!", "Merda, isso foi uma mordida?!", "Pra trás, seu podre!" },
	clear = { "Esse era o último... eu acho.", "Silêncio de novo. Não vai durar.", "Eles já foram gente...", "Recarregar. Respirar. Seguir.", "Ninguém tá levantando. Ótimo." },
	scared = { "Eles tão comendo as pessoas!", "Ele tava morto! Eu vi ele morrer!", "Não deixa eles me tocarem!", "Socorro! Eles entraram!", "Eles não sentem dor!", "Corre! Eles ouviram a gente!", "Meu Deus, ele tá levantando!" },
	warn = { "Não fica aqui, eles tão vindo!", "Se esconde antes que eles sintam seu cheiro!", "Silêncio! O barulho atrai eles!", "Te morderam? Me mostra os braços!" },
	doubt = { "Ouviu esse rosnado?", "Tem alguma coisa arrastando os pés ali...", "Isso aqui tá cheirando a morte.", "Por favor, mais um deles não..." },
	guard = { "Mira na cabeça!", "Os mortos se levantam, fica de olho!", "Não deixa chegar perto!", "Não param de vir!", "Atrás de você, um infectado!", "Recua, eles vão cercar a gente!" },
	radio = { "...balas não param eles, repito, mirem na cabeça...", "...ele estava morto, e se levantou...", "...bloqueiem as portas, eles estão na escada...", "...se você foi mordido, fique longe dos outros...", "...ninguém responde no hospital...", "...façam silêncio, eles seguem o barulho..." },
})

add('pl', {
	lure = { "Hej, zgniłku.", "Tutaj, trupie.", "Świeże mięsko, o tutaj.", "No chodź, tędy.", "Hej, nieboszczyku.", "Czujesz? Kolacja podana." },
	fight = { "Leż!", "W głowę!", "Wracaj do grobu!", "Już nie żyjesz, to leż!", "Tylko nie dać się ugryźć!", "O jednego mniej!", "Gnij gdzie indziej!", "Tylko na tyle was stać, trupy?!" },
	horde = { "Jest ich za dużo!", "Lezą ze wszystkich stron!", "Nie mogę dać się otoczyć!", "Hałas ściąga ich wszystkich!", "Muszę się stąd wydostać, już!" },
	big = { "Co ten zeżarł?!", "Ten wielki łatwo nie padnie!", "Z dala od tego wielkiego!" },
	hurt = { "Puszczaj!", "Podrapał mnie!", "Tylko nie zęby, tylko nie zęby!", "Cholera, ugryzł mnie?!", "Precz, zgniłku!" },
	clear = { "To był ostatni... chyba.", "Znowu cicho. Nie na długo.", "Kiedyś to byli ludzie...", "Przeładować. Odetchnąć. Dalej.", "Żaden nie wstaje. Dobrze." },
	scared = { "Oni pożerają ludzi!", "On nie żył! Umarł na moich oczach!", "Nie dajcie im mnie dotknąć!", "Pomocy! Są w środku!", "Oni nie czują bólu!", "Uciekajcie! Usłyszeli nas!", "O Boże, on wstaje!" },
	warn = { "Nie zostawaj tu, oni idą!", "Schowaj się, zanim cię wyczują!", "Cicho! Hałas ich przyciąga!", "Ugryźli cię? Pokaż ręce!" },
	doubt = { "Słyszysz to warczenie?", "Coś tam powłóczy nogami...", "Cuchnie tu śmiercią.", "Błagam, tylko nie kolejny..." },
	guard = { "Celujcie w głowę!", "Trupy wstają, miejcie je na oku!", "Nie dajcie im podejść!", "Ciągle nadchodzą!", "Za tobą, zarażony!", "Wycofać się, zaleją nas!" },
	radio = { "...kule ich nie zatrzymują, powtarzam, celujcie w głowę...", "...był martwy, a potem wstał...", "...zablokujcie drzwi, są na klatce schodowej...", "...kto został ugryziony, niech trzyma się z dala od innych...", "...szpital nie odpowiada...", "...zachowajcie ciszę, idą za hałasem..." },
})

add('ru', {
	lure = { "Эй, гнилая рожа.", "Иди сюда, труп.", "Свежее мясо, налетай.", "Давай, сюда.", "Эй, мертвяк.", "Чуешь запах? Ужин подан." },
	fight = { "Лежать!", "В голову!", "Обратно в могилу!", "Ты уже сдох, лежи!", "Только бы не укусили!", "Одним меньше!", "Иди гнить в другое место!", "Это всё, что вы можете, трупы?!" },
	horde = { "Их слишком много!", "Они лезут отовсюду!", "Нельзя стоять, окружат!", "Они все сбегаются на шум!", "Надо выбираться, срочно!" },
	big = { "Чем этого кормили?!", "Этот здоровяк так просто не ляжет!", "Подальше от здоровяка!" },
	hurt = { "Отцепись!", "Он меня поцарапал!", "Только не зубами, только не зубами!", "Чёрт, он меня укусил?!", "Отвали, гниль!" },
	clear = { "Кажется, это был последний...", "Снова тихо. Ненадолго.", "Когда-то они были людьми...", "Перезарядиться. Выдохнуть. Вперёд.", "Никто не встаёт. Хорошо." },
	scared = { "Они жрут людей!", "Он был мёртв! Он умер у меня на глазах!", "Не подпускайте их ко мне!", "Помогите! Они уже здесь!", "Они не чувствуют боли!", "Бегите! Они нас услышали!", "Боже, он встаёт!" },
	warn = { "Уходи отсюда, они идут!", "Прячься, пока они тебя не учуяли!", "Тише! Они идут на шум!", "Тебя укусили? Покажи руки!" },
	doubt = { "Слышишь рычание?", "Там кто-то волочит ноги...", "Здесь пахнет смертью.", "Только бы не ещё один из этих..." },
	guard = { "Цельтесь в голову!", "Мертвецы встают, следите за ними!", "Не подпускайте их!", "Они всё идут и идут!", "Сзади, заражённый!", "Отходим, они нас сомнут!" },
	radio = { "...пули их не останавливают, повторяю, цельтесь в голову...", "...он был мёртв, а потом встал...", "...баррикадируйте двери, они на лестнице...", "...если вас укусили, держитесь подальше от других...", "...больница не отвечает...", "...соблюдайте тишину, они идут на шум..." },
})

add('tr', {
	lure = { "Hey, çürük surat.", "Buraya gel, ceset.", "Taze et burada.", "Hadi, bu tarafa.", "Hey, ölü herif.", "Kokuyu aldın mı? Yemek hazır." },
	fight = { "Yerde kal!", "Kafasından vur!", "Mezarına dön!", "Zaten ölüsün, yat aşağı!", "Isırılmamam lazım!", "Biri daha gitti!", "Git başka yerde çürü!", "Hepsi bu mu, cesetler?!" },
	horde = { "Çok fazlalar!", "Her yerden geliyorlar!", "Durursam etrafımı sararlar!", "Gürültü hepsini buraya çekiyor!", "Hemen buradan çıkmam lazım!" },
	big = { "Bu ne yemiş böyle?!", "Şu iri olan kolay devrilmez!", "Şu iri olandan uzak dur!" },
	hurt = { "Bırak beni!", "Beni tırmaladı!", "Isırma, sakın ısırma!", "Lanet olsun, ısırdı mı beni?!", "Çekil, çürük herif!" },
	clear = { "Bu sonuncuydu... sanırım.", "Yine sessizlik. Uzun sürmez.", "Bunlar bir zamanlar insandı...", "Doldur. Nefes al. İlerle.", "Kimse ayağa kalkmıyor. Güzel." },
	scared = { "İnsanları yiyorlar!", "Ölmüştü! Öldüğünü gördüm!", "Bana dokunmasınlar!", "İmdat! İçerideler!", "Acı hissetmiyorlar!", "Kaçın! Bizi duydular!", "Tanrım, ayağa kalkıyor!" },
	warn = { "Burada durma, geliyorlar!", "Kokunu almadan önce saklan!", "Sessiz ol! Gürültü onları çekiyor!", "Isırıldın mı? Kollarını göster!" },
	doubt = { "Şu hırıltıyı duydun mu?", "Orada biri ayaklarını sürüyor...", "Burası ölüm kokuyor.", "Lütfen, onlardan biri daha olmasın..." },
	guard = { "Kafaya nişan alın!", "Ölüler kalkıyor, gözünüz üstlerinde olsun!", "Yaklaşmalarına izin vermeyin!", "Gelmeye devam ediyorlar!", "Arkanda bir zombi var!", "Geri çekilin, bizi saracaklar!" },
	radio = { "...mermiler onları durdurmuyor, tekrar ediyorum, kafaya nişan alın...", "...ölmüştü, sonra ayağa kalktı...", "...kapıları kapatın, merdivendeler...", "...ısırıldıysanız diğerlerinden uzak durun...", "...hastaneden cevap yok...", "...ses çıkarmayın, gürültüye geliyorlar..." },
})

add('cns', {
	lure = { "喂，烂脸的。", "来这边，死尸。", "新鲜人肉，就在这儿。", "来啊，这边。", "喂，死人。", "闻到了吗？开饭了。" },
	fight = { "给我躺下！", "打头！", "滚回坟里去！", "你早就死了，躺好！", "千万别被咬到！", "又干掉一个！", "滚一边烂去！", "就这点本事吗，你们这群死尸？！" },
	horde = { "数量太多了！", "到处都是它们！", "不能被包围，得动起来！", "动静把它们全引来了！", "得找条出路，快！" },
	big = { "那家伙是吃什么长大的？！", "那个大块头没那么容易倒！", "离大块头远点！" },
	hurt = { "放开我！", "它抓伤我了！", "别咬我，别咬我！", "该死，刚才是被咬了吗？！", "滚开，烂东西！" },
	clear = { "那是最后一个……大概吧。", "又安静了。撑不了多久。", "它们以前也是人……", "装弹。喘口气。继续走。", "没有再爬起来的。很好。" },
	scared = { "它们在吃人！", "他明明死了！我亲眼看见的！", "别让它们碰我！", "救命！它们进来了！", "它们根本不知道疼！", "快跑！它们听见我们了！", "天哪，他又爬起来了！" },
	warn = { "别待在这儿，它们来了！", "快躲起来，别让它们闻到你！", "安静！声音会引来它们！", "你被咬了吗？让我看看胳膊！" },
	doubt = { "你听到那声低吼了吗？", "那边有东西拖着脚在走……", "这里有股死人味。", "拜托，别再来一个了……" },
	guard = { "瞄准头部！", "尸体会爬起来，盯紧了！", "别让它们靠近！", "它们没完没了！", "你身后，有感染者！", "快撤，我们要被包围了！" },
	radio = { "……子弹拦不住它们，重复，瞄准头部……", "……他已经死了，然后又站了起来……", "……堵住门，它们在楼梯间……", "……如果被咬了，请远离其他人……", "……医院没有人回应……", "……保持安静，它们会循声而来……" },
})

add('cn', {
	lure = { "喂，爛臉的。", "來這邊，死屍。", "新鮮人肉，就在這裡。", "來啊，這邊。", "喂，死人。", "聞到了嗎？開飯了。" },
	fight = { "給我躺下！", "打頭！", "滾回墳裡去！", "你早就死了，躺好！", "千萬別被咬到！", "又幹掉一個！", "滾一邊爛去！", "就這點本事嗎，你們這群死屍？！" },
	horde = { "數量太多了！", "到處都是牠們！", "不能被包圍，得動起來！", "聲音把牠們全引來了！", "得找條出路，快！" },
	big = { "那傢伙是吃什麼長大的？！", "那個大塊頭沒那麼容易倒！", "離大塊頭遠一點！" },
	hurt = { "放開我！", "牠抓傷我了！", "別咬我，別咬我！", "該死，剛才是被咬了嗎？！", "滾開，爛東西！" },
	clear = { "那是最後一個……大概吧。", "又安靜了。撐不了多久。", "牠們以前也是人……", "裝彈。喘口氣。繼續走。", "沒有再爬起來的。很好。" },
	scared = { "牠們在吃人！", "他明明死了！我親眼看到的！", "別讓牠們碰我！", "救命！牠們進來了！", "牠們根本不會痛！", "快跑！牠們聽見我們了！", "天啊，他又爬起來了！" },
	warn = { "別待在這裡，牠們來了！", "快躲起來，別讓牠們聞到你！", "安靜！聲音會引來牠們！", "你被咬了嗎？讓我看你的手臂！" },
	doubt = { "你有聽到那聲低吼嗎？", "那邊有東西拖著腳在走……", "這裡有股死人味。", "拜託，別再來一個了……" },
	guard = { "瞄準頭部！", "屍體會爬起來，盯緊了！", "別讓牠們靠近！", "牠們沒完沒了！", "你後面，有感染者！", "快撤，我們要被包圍了！" },
	radio = { "……子彈擋不住牠們，重複，瞄準頭部……", "……他已經死了，然後又站了起來……", "……堵住門，牠們在樓梯間……", "……如果被咬了，請遠離其他人……", "……醫院沒有人回應……", "……保持安靜，牠們會循聲而來……" },
})

add('jp', {
	lure = { "おい、腐ったツラ。", "こっちだ、死体野郎。", "新鮮な肉はここだぞ。", "ほら、こっちだ。", "おい、死に損ない。", "匂うか？ 晩メシだぞ。" },
	fight = { "起き上がるな！", "頭を狙え！", "墓に戻れ！", "もう死んでるんだ、寝てろ！", "噛まれてたまるか！", "一匹片付いた！", "よそで腐ってろ！", "それで終わりか、死体ども？！" },
	horde = { "数が多すぎる！", "そこら中から来るぞ！", "囲まれたら終わりだ、動け！", "音に釣られて集まってくる！", "早く逃げ道を探さないと！" },
	big = { "あいつ、何を食ったらああなる？！", "あのデカブツ、簡単には倒れないぞ！", "デカブツには近づくな！" },
	hurt = { "放せ！", "引っかかれた！", "噛むな、噛むな！", "くそ、今、噛まれたか？！", "離れろ、腐れ野郎！" },
	clear = { "今のが最後だ……たぶん。", "静かになった。長くは続かない。", "あいつらも、元は人間だったんだ……", "装填。深呼吸。前進。", "誰も起き上がらない。よし。" },
	scared = { "人を食ってる！", "死んだはずだ！ この目で見たんだ！", "あいつらを近づけないで！", "助けて！ 中に入ってきた！", "あいつら、痛みを感じてない！", "逃げろ！ 音を聞かれた！", "うそだろ、起き上がった！" },
	warn = { "ここにいちゃだめだ、奴らが来る！", "匂いで気づかれる前に隠れろ！", "静かに！ 音に寄ってくる！", "噛まれたのか？ 腕を見せろ！" },
	doubt = { "今のうなり声、聞こえたか？", "向こうで何かが足を引きずってる……", "ここは死臭がする。", "頼む、もう来ないでくれ……" },
	guard = { "頭を狙え！", "死体から目を離すな、起き上がるぞ！", "近づけるな！", "まだ来るぞ！", "後ろだ、感染者だ！", "下がれ、囲まれるぞ！" },
	radio = { "……銃弾では止まらない、繰り返す、頭を狙え……", "……死んでいたのに、立ち上がった……", "……ドアを塞げ、奴らは階段にいる……", "……噛まれた者は、他の者から離れろ……", "……病院から応答がない……", "……音を立てるな、奴らは音を追ってくる……" },
})

add('kr', {
	lure = { "어이, 썩은 낯짝.", "이쪽이다, 시체 놈아.", "싱싱한 고기 여기 있다.", "자, 이쪽이야.", "어이, 송장.", "냄새 나지? 저녁 시간이다." },
	fight = { "일어나지 마!", "머리를 노려!", "무덤으로 돌아가!", "이미 죽었잖아, 누워 있어!", "물리면 안 돼!", "하나 처리했다!", "딴 데 가서 썩어!", "그게 다냐, 시체들아?!" },
	horde = { "너무 많아!", "사방에서 몰려온다!", "포위되면 안 돼, 움직여!", "소리 듣고 다 몰려온다!", "빠져나갈 길을 찾아야 해, 당장!" },
	big = { "저놈은 대체 뭘 먹은 거야?!", "저 덩치는 쉽게 안 쓰러지겠어!", "저 덩치한테서 떨어져야 해!" },
	hurt = { "이거 놔!", "날 할퀴었어!", "물지 마, 물지 마!", "젠장, 방금 물린 거야?!", "꺼져, 썩은 놈아!" },
	clear = { "저게 마지막이겠지... 아마.", "다시 조용해졌군. 오래는 안 가겠지.", "저들도 사람이었는데...", "장전. 숨 고르고. 전진.", "다시 일어나는 놈은 없군. 좋아." },
	scared = { "사람을 잡아먹고 있어!", "분명히 죽었어! 내가 봤다고!", "나한테 못 오게 해 줘!", "살려 줘! 놈들이 들어왔어!", "고통을 못 느끼나 봐!", "도망쳐! 우리 소리를 들었어!", "맙소사, 다시 일어나고 있어!" },
	warn = { "여기 있으면 안 돼, 놈들이 와!", "놈들이 냄새 맡기 전에 숨어!", "조용히 해! 소리 듣고 몰려와!", "물렸어? 팔 좀 보자!" },
	doubt = { "방금 으르렁거리는 소리 들었어?", "저기서 뭔가 발을 끌고 있어...", "여기 송장 냄새가 나.", "제발, 또 그놈들은 아니길..." },
	guard = { "머리를 쏴!", "시체가 다시 일어난다, 눈 떼지 마!", "가까이 못 오게 해!", "계속 몰려온다!", "네 뒤에 감염자다!", "물러서, 포위당하겠어!" },
	radio = { "...총알로는 못 막는다, 반복한다, 머리를 쏴라...", "...죽었는데, 다시 일어났다...", "...문을 막아라, 놈들이 계단에 있다...", "...물린 사람은 다른 사람과 떨어져라...", "...병원에서 응답이 없다...", "...소리 내지 마라, 놈들은 소리를 따라온다..." },
})
