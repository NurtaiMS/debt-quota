extends Node
## Autoload "GameState": состояние текущего уровня + постоянное состояние кампании.
## Трофеи и враги сами регистрируются в _ready(), поэтому итоги считаются автоматически.
## При смене/перезагрузке сцены сбрасываются ТОЛЬКО счётчики уровня (враги, комнаты, трофеи уровня).
## Инвентарь (resources, trophy_coins), золото и долг живут между сценами (хаб <-> лес).

signal trophies_changed(collected: int, total: int)
signal enemies_changed(alive: int, total: int)
signal rooms_changed(cleared: int, total: int)
signal room_cleared(room_id: String)
signal all_enemies_defeated
signal resources_changed(resource_id: String, count: int)
signal level_completed
signal gold_changed(gold: int)
## overdue — срок взноса уже прошёл (была просрочка), installment_due уже со штрафом.
signal debt_changed(debt_total: int, installment_due: int, overdue: bool)
signal trophy_coins_changed(count: int)
signal game_over(reason: String)
signal debt_cleared
## Глобальные часы (тикают во всех сценах): доля суток 0..1, смена фазы, новый день.
signal day_time_changed(fraction: float)
signal phase_changed(phase: int)
signal day_changed(day: int)
signal potions_changed(count: int)
signal upgrades_changed
## Весь лес зачищен — выплачена премия.
signal forest_cleared(bonus: int)
## Доска объявлений / активное задание изменились (взяли, отказались, сдали, новый день).
signal quest_changed
## Порядок предметов в сетке инвентаря изменился (перетаскивание, сортировка).
signal inventory_layout_changed

const HUB_SCENE := "res://hub.tscn"
const FOREST_SCENE := "res://level_1.tscn"
## Арена босса (контракт WANTED: Stone Golem).
const ARENA_SCENE := "res://golem_arena.tscn"
# --- Баланс (см. отчёт в README/чате) ---------------------------------------------
const START_DEBT := 360
const INSTALLMENT := 120
## Взнос нужно внести за столько вылазок (дней). Можно платить заранее.
const DAYS_PER_INSTALLMENT := 3
## Просрочка: штраф к взносу/долгу и +2 дня на оплату. Вторая просрочка — Game Over.
const LATE_FEE := 30
const LATE_EXTENSION := 2
const MAX_STRIKES := 2
const START_GOLD := 0
## Премия за полную зачистку леса (один раз за вылазку).
const CLEAR_BONUS := 15

# --- Сутки ------------------------------------------------------------------------
## Полный цикл суток в секундах реального времени (06:00 -> 06:00 следующего дня).
const CYCLE_LENGTH := 360.0
enum Phase { MORNING, DAY, EVENING, NIGHT }
## Начало фаз в долях цикла: утро 54с (06-09), день 144с (09-17), вечер 72с (17-21), ночь 90с (21-06).
const PHASE_STARTS := [0.0, 0.15, 0.55, 0.75]
const PHASE_HOURS := [6.0, 9.0, 17.0, 21.0, 30.0]   # часы на границах фаз (30 = 06:00 след. дня)
const PHASE_NAMES := ["Morning", "Day", "Evening", "Night"]
const PHASE_COLORS := [Color(1.0, 0.82, 0.55), Color(1.0, 0.95, 0.55), Color(1.0, 0.48, 0.3), Color(0.45, 0.5, 0.95)]
## Свет мира по доле суток (CanvasModulate): рассвет -> день -> закат -> глубокая ночь -> рассвет.
const SKY := [
	[0.00, Color(0.86, 0.70, 0.78)],
	[0.07, Color(1.00, 0.90, 0.80)],
	[0.15, Color(1.00, 1.00, 1.00)],
	[0.50, Color(1.00, 0.97, 0.90)],
	[0.58, Color(1.00, 0.80, 0.58)],
	[0.67, Color(0.96, 0.55, 0.42)],
	[0.75, Color(0.52, 0.38, 0.60)],
	[0.83, Color(0.24, 0.26, 0.48)],
	[0.94, Color(0.22, 0.24, 0.44)],
	[1.00, Color(0.86, 0.70, 0.78)],
]
## Старт игры: раннее утро первого дня.
const START_TIME := 0.02

## Зелья: со старта 2, лечат POTION_HEAL HP, носить не больше POTION_MAX.
const START_POTIONS := 2
const POTION_MAX := 5
const POTION_HEAL := 3
const POTION_PRICE := 20
## Улучшения у торговца: цена каждого следующего уровня.
const UPGRADES := {
	"blade": {"name": "Blade", "short": "+1 DMG", "info": "+1 damage",
		"icon": "res://Assets/Pixel Art Icon Pack - RPG/Weapon & Tool/Iron Sword.png", "costs": [60, 130]},
	"armor": {"name": "Armor", "short": "+2 HP", "info": "+2 max HP",
		"icon": "res://Assets/Pixel Art Icon Pack - RPG/Equipment/Leather Armor.png", "costs": [50, 110]},
}
const BASE_DAMAGE := 1
const BASE_MAX_HP := 6
## Задержка перед возвратом в хаб (чтобы показать панель "LEVEL COMPLETE!" / "DEFEATED").
const RETURN_DELAY_WIN := 4.6   # анимация телепорта (~2.4с) + экран итогов вылазки
const RETURN_DELAY_DEATH := 4.8 # анимация смерти + экран поражения

## Цены скупщика (золото за 1 шт.). "trophy" — монеты-трофеи из вылазки.
## Баланс: доход дня = заказ (EASY ~28 / MEDIUM ~55 / HARD ~100g) + лут (~30-45g)
## + сундук (12-20g) + элитные враги (15-25g каждый) + премия 15g за зачистку.
## Игра короткая: 1-й взнос (120g) к 3-му дню -> на доске WANTED-плакат на голема ->
## награда 100g закрывает почти весь 2-й взнос, а Каменное сердце торговец берёт вместо 3-го.
## Каменное сердце не продаётся — это «ключ» к свободе (см. pay_installment).
const SELL_PRICES := {
	"slime_gel": 2,
	"mushroom": 2,
	"wood": 3,
	"trophy": 8,
}
const TROPHY_DEF := {
	"name": "Dragon Egg",
	"icon": "res://Assets/Pixel Art Icon Pack - RPG/Monster Part/Monster Egg.png",
}

## Описание подбираемых ресурсов (иконки из Pixel Art Icon Pack - RPG).
const RESOURCE_DEFS := {
	"slime_gel": {
		"name": "Slime Gel",
		"icon": "res://Assets/Pixel Art Icon Pack - RPG/Monster Part/Slime Gel.png",
	},
	"mushroom": {
		"name": "Mushroom",
		"icon": "res://Assets/Pixel Art Icon Pack - RPG/Food/Mushroom.png",
	},
	"wood": {
		"name": "Wood Log",
		"icon": "res://Assets/Pixel Art Icon Pack - RPG/Material/Wood Log.png",
	},
	"stone_heart": {
		"name": "Stone Heart",
		"icon": "res://Sprites/Golem_boss/Sprites/stone_heart_icon.png",
	},
}
const HEAL_ICON := "res://Assets/Pixel Art Icon Pack - RPG/Potion/Red Potion.png"

# --- Доска объявлений (задания) ------------------------------------------------------
## Каждое утро на доске 3 случайных заказа. Сложность каждого листка выпадает отдельно
## (бывает EASY+EASY+EASY или HARD+MEDIUM+HARD), веса зависят от этапа долга (TIER_WEIGHTS).
## Тип заказа на доске не повторяется. Взять можно один в день; цель проверяется при возвращении.
## type: collect (принести item), trophies (яйца), rooms (зачистить комнаты),
##       kills (победить врагов), clear (зачистить весь лес), boss (победить Каменного Голема).
## С последним этапом долга (BOSS_UNLOCK_INSTALLMENTS) один из листков — WANTED-плакат на босса.
##
## Баланс (лес на старте ~24 врага: ~13 слизи, ~15 грибов, ~7 дерева, 3 яйца, 8 комнат;
## +6 врагов за каждый взнос; кустов не больше 5-7 на лес — см. level_1.gd BUSH_*). Лут почти ничего не стоит (~20-30g за день), живём заказами:
## EASY ~28g, MEDIUM ~55g (+зелье 40%), HARD ~100g + зелье, всё +10% за взнос.
## Ожидаемый лучший заказ дня на старте ~70g + лут/сундук ~45g ≈ 115g/день при цели 40g/день
## на долг и ~350g на улучшения. День «одни EASY» (шанс ~12%) — повод подкопить лут.
const BOARD_SIZE := 3
const ICON_DIR := "res://Assets/Pixel Art Icon Pack - RPG/"
enum Tier { EASY, MEDIUM, HARD, BOSS }
const TIER_NAMES := ["EASY", "MEDIUM", "HARD", "BOSS"]
const TIER_COLORS := [Color("5e8f2a"), Color("c26a12"), Color("b02020"), Color("7a1fa0")]
## Награда по тирам: [мин, макс] золота, зелья (MEDIUM — с шансом 50%).
const TIER_GOLD := [Vector2i(24, 32), Vector2i(48, 62), Vector2i(88, 110)]
const TIER_POTIONS := [0, 0, 1]
const MEDIUM_POTION_CHANCE := 0.4
## С каждым взносом: +10% к объёму работы (где это возможно) и +10% к награде.
const TIER_SCALE_PER_LVL := 0.1
## Веса сложности листка [EASY, MEDIUM, HARD] по числу внесённых взносов (дальше — последний).
const TIER_WEIGHTS := [[50, 35, 15], [35, 40, 25], [25, 40, 35]]
## Шаблоны заказов. amount — [мин, макс] по тирам EASY/MEDIUM/HARD (Vector2i.ZERO — не бывает).
## scales — растёт ли объём со сложностью (комнат и яиц в лесу ограниченное число).
const QUEST_TEMPLATES := [
	{"type": "collect", "item": "slime_gel", "icon": "Monster Part/Slime Gel.png", "scales": true,
		"amount": [Vector2i(3, 4), Vector2i(6, 7), Vector2i(9, 11)],
		"titles": ["A Jar of Jelly", "Alchemist's Jelly", "Big Gel Order"],
		"clients": ["Alchemist Wren", "Healer Moss", "Tinker Pell"],
		"desc": "My cauldron is hungry! Bring fresh slime gel from the forest."},
	{"type": "collect", "item": "mushroom", "icon": "Food/Mushroom.png", "scales": true,
		"amount": [Vector2i(3, 4), Vector2i(6, 7), Vector2i(9, 11)],
		"titles": ["Mushroom Basket", "Mushroom Harvest", "Tavern Feast"],
		"clients": ["Cook Bram", "Granny Tulla", "Innkeeper Hob"],
		"desc": "Stew night at the tavern. The angry mushrooms taste best."},
	{"type": "collect", "item": "wood", "icon": "Material/Wood Log.png", "scales": true,
		"amount": [Vector2i(2, 2), Vector2i(3, 4), Vector2i(4, 6)],
		"titles": ["Firewood", "Bridge Timber", "Dock Lumber"],
		"clients": ["Builder Ostin", "Shipwright Nell", "Carpenter Ugo"],
		"desc": "The rails are rotten. Chop the bush monsters for logs."},
	{"type": "trophies", "icon": "Monster Part/Monster Egg.png", "scales": false,
		"amount": [Vector2i(1, 1), Vector2i(2, 2), Vector2i(3, 3)],
		"titles": ["Egg Hunt", "Dragon Egg Hunt", "Every Last Egg"],
		"clients": ["Collector Ivy", "Scholar Fenn"],
		"desc": "Rare eggs hide deep in the forest. Handle them with care."},
	{"type": "rooms", "icon": "Misc/Map.png", "scales": false,
		"amount": [Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 8)],
		"titles": ["Clear a Path", "Scout the Thicket", "Secure the Forest"],
		"clients": ["Captain Rook", "Ranger Sela"],
		"desc": "Clear the forest rooms so our patrols can pass."},
	{"type": "kills", "icon": "Weapon & Tool/Iron Sword.png", "scales": true,
		"amount": [Vector2i(5, 7), Vector2i(10, 12), Vector2i(16, 19)],
		"titles": ["Pest Control", "Monster Slayer", "Thin the Horde"],
		"clients": ["Captain Rook", "Farmer Dunn", "Village Elder"],
		"desc": "Too many beasts near the village. Thin their numbers."},
	{"type": "clear", "icon": "Monster Part/Skull.png", "scales": false,
		"amount": [Vector2i.ZERO, Vector2i.ZERO, Vector2i(1, 1)],
		"titles": ["", "", "Purge the Forest"],
		"clients": ["Village Elder"],
		"desc": "Leave not a single monster alive. A hero's reward awaits."},
]
## Босс: открывается после стольких взносов (последний этап долга) и висит, пока не убит.
const BOSS_UNLOCK_INSTALLMENTS := 1
const BOSS_QUEST := {
	"type": "boss", "tier": Tier.BOSS, "stars": 3, "amount": 1, "gold": 100, "potions": 2,
	"title": "WANTED: Golem", "client": "Village Elder",
	"desc": "The ancient guardian woke in the ruins. Slay it, and your debt is history!",
	"icon": "res://Sprites/Golem_boss/Sprites/stone_heart_icon.png",
}
enum QuestState { NONE, ACCEPTED, IN_RUN }

## Предметы инвентаря (сетка): лут + зелья. Снаряжение (клинок/броня) — в слотах героя.
const INVENTORY_SLOTS := 24
const INVENTORY_ITEMS := ["potion", "stone_heart", "slime_gel", "mushroom", "wood", "trophy"]

var trophies_collected: int = 0
var trophies_total: int = 0
var enemies_alive: int = 0
var enemies_total: int = 0
var resources: Dictionary = {}          # resource_id -> count
var is_level_completed: bool = false

# --- Кампания / долг (не сбрасываются при смене сцены) ---
var gold: int = START_GOLD
var debt_total: int = START_DEBT        # остаток долга
var installment_due: int = INSTALLMENT  # размер очередного взноса
## Текущий календарный день (с 1) и время суток — общие для всех сцен.
var day: int = 1
var time_of_day: float = START_TIME
var phase: Phase = Phase.MORNING
## Хаб ставит на паузу, пока открыты окна/диалог.
var clock_paused: bool = false
## Погода хаба (weather.gd) — множитель к свету суток.
var weather_tint: Color = Color.WHITE
## День, в который уже брали контракт (один контракт в день).
var last_contract_day: int = 0
## Последний день, к концу которого нужно внести взнос.
var deadline_day: int = DAYS_PER_INSTALLMENT
var strikes: int = 0                    # число просрочек
var overdue: bool = false               # текущий взнос уже просрочен (со штрафом)
var is_game_over: bool = false
var trophy_coins: int = 0               # монеты-трофеи в сумке (продаются скупщику)
var potions: int = START_POTIONS
var upgrade_levels: Dictionary = {"blade": 0, "armor": 0}
var installments_paid: int = 0          # "шаг" кампании: после взноса открывается следующий контракт
## true — хаб должен поставить игрока у портала (вернулись из level_1).
var spawn_at_portal: bool = false
## true — сцена должна проиграть анимацию прибытия телепортом.
var arrived_by_teleport: bool = false
## true — в хабе ещё не показана вступительная катсцена (лодка, торговец объясняет про долг).
var intro_pending: bool = true
## Каменный Голем повержен (контракт сдан) — WANTED-плакат больше не появляется.
var boss_defeated: bool = false
## Голем убит в текущей вылазке (прогресс контракта boss).
var boss_slain_in_run: bool = false
## Хаб уже рассказал игроку о проснувшемся големе.
var boss_announced: bool = false
## Финал игры, который хаб должен проиграть при входе: "" — нет, "golem" — после обвала руин
## (торговец вытащил героя, сердце голема гасит весь долг), "paid" — долг выплачен золотом.
var ending_pending: String = ""
## Отладка (debug_ending.tscn): арена сразу начинает с финала боя, без вступления.
var debug_finale: bool = false
## Зерно доски объявлений: новое в каждой игре, поэтому заказы каждый раз разные.
var board_seed: int = 0

# --- Задания ---
var board_quests: Array = []            # задания на доске сегодня (Dictionary, поле taken)
var board_day: int = 0                  # для какого дня сгенерирована доска
var active_quest: Dictionary = {}
var quest_state: QuestState = QuestState.NONE
var _active_board_index: int = -1
var _contract_day_before_accept: int = 0
## Итог последнего задания (хаб показывает по возвращении): title, done, gold, potions.
var last_quest_result: Dictionary = {}
## Взятое задание сгорело, потому что игрок не дошёл до портала до конца дня.
var quest_expired: bool = false
## Слоты сетки инвентаря: item_id или "" (перетаскивание меняет порядок).
var inventory_order: Array = []

var _in_run: bool = false
var _run_snapshot: Dictionary = {}      # инвентарь на старте вылазки (откат при смерти)
var _returning: bool = false

var _room_alive: Dictionary = {}        # room_id -> alive enemies
var _tracked_scene: Node = null
var _clear_bonus_paid: bool = false
var _daylight: CanvasModulate
## Музыка (Audio/music_loop.wav, tools/gen_music.py) играет только в главном меню.
## В хабе вместо неё — пение птиц (hub.gd), в лесу и на арене — только звуки игры.
const MUSIC_PATH := "res://Audio/music_loop.wav"
const MENU_SCENE := "res://main_menu.tscn"
const MUSIC_DB := -13.0
var _music: AudioStreamPlayer
var _music_tween: Tween


func _ready() -> void:
	board_seed = randi()
	for id in RESOURCE_DEFS:
		resources[id] = 0
	get_tree().scene_changed.connect(_sync_scene)
	all_enemies_defeated.connect(_on_all_enemies_defeated)
	# Один CanvasModulate на весь основной холст: живёт в автозагрузке, поэтому свет суток
	# одинаково работает в хабе, лесу и любой будущей сцене (HUD на CanvasLayer не темнеет).
	_daylight = CanvasModulate.new()
	_daylight.name = "DayLight"
	add_child(_daylight)
	phase = phase_at(time_of_day)
	_apply_light()
	_setup_music()


# --- Музыка ---------------------------------------------------------------------

func _setup_music() -> void:
	if not ResourceLoader.exists(MUSIC_PATH):
		return
	var stream := Sfx.load_loop(MUSIC_PATH)
	if stream == null:
		return
	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.stream = stream
	_music.volume_db = -80.0
	_music.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music)
	_update_music.call_deferred()


## Музыка — только в главном меню.
func _update_music() -> void:
	if _music == null:
		return
	var scene := get_tree().current_scene
	set_music(scene != null and scene.scene_file_path == MENU_SCENE)


func set_music(on: bool, fade: float = 1.2) -> void:
	if _music == null:
		return
	if on and not _music.playing:
		_music.play()
	if _music_tween:
		_music_tween.kill()
	_music_tween = create_tween()
	_music_tween.tween_property(_music, "volume_db", MUSIC_DB if on else -80.0, fade)
	if not on:
		_music_tween.tween_callback(_music.stop)


# --- Часы и свет ----------------------------------------------------------------

func _process(delta: float) -> void:
	if not clock_paused and not is_game_over:
		advance_clock(delta / CYCLE_LENGTH)
	_apply_light()


## Сдвинуть часы вперёд на долю суток (обычный ход времени и медитация).
## Переход через 06:00 запускает новый день со всеми последствиями (просрочки и т.п.).
func advance_clock(fraction: float) -> void:
	if is_game_over or fraction <= 0.0:
		return
	time_of_day += fraction
	while time_of_day >= 1.0 and not is_game_over:
		time_of_day -= 1.0
		_start_new_day()
	var p := phase_at(time_of_day)
	if p != phase:
		phase = p
		phase_changed.emit(phase)
	day_time_changed.emit(time_of_day)
	_apply_light()


## Доля суток, на которой часы показывают hour (обратная к clock_hours).
func time_for_hour(hour: float) -> float:
	var h := fposmod(hour, 24.0)
	if h < PHASE_HOURS[0]:
		h += 24.0
	for i in PHASE_STARTS.size():
		if h < PHASE_HOURS[i + 1]:
			var t1: float = PHASE_STARTS[i + 1] if i + 1 < PHASE_STARTS.size() else 1.0
			return lerpf(PHASE_STARTS[i], t1, (h - PHASE_HOURS[i]) / (PHASE_HOURS[i + 1] - PHASE_HOURS[i]))
	return 0.0


## Сколько долей суток пройдёт до ближайшего наступления hour (всегда > 0, максимум сутки).
func fraction_until_hour(hour: float) -> float:
	var d := fposmod(time_for_hour(hour) - time_of_day, 1.0)
	return d if d > 0.002 else d + 1.0


## Медитация доступна, когда игра идёт (в хабе; окна и диалог проверяет сам хаб).
func can_meditate() -> bool:
	return not is_game_over


func phase_at(t: float) -> Phase:
	for i in range(PHASE_STARTS.size() - 1, -1, -1):
		if t >= PHASE_STARTS[i]:
			return i as Phase
	return Phase.MORNING


func phase_name() -> String:
	return PHASE_NAMES[phase]


func is_night() -> bool:
	return phase == Phase.NIGHT


## Часы на циферблате: фазы растянуты по-разному (ночь короче в реальном времени).
func clock_hours(t: float = time_of_day) -> float:
	var i := int(phase_at(t))
	var t0: float = PHASE_STARTS[i]
	var t1: float = PHASE_STARTS[i + 1] if i + 1 < PHASE_STARTS.size() else 1.0
	var h := lerpf(PHASE_HOURS[i], PHASE_HOURS[i + 1], (t - t0) / (t1 - t0))
	return fmod(h, 24.0)


func clock_text() -> String:
	var minutes := floori(clock_hours() * 60.0)
	minutes -= minutes % 10
	return "%02d:%02d" % [minutes / 60, minutes % 60]


func sky_color(t: float = time_of_day) -> Color:
	for i in range(1, SKY.size()):
		if t <= SKY[i][0]:
			var a: Array = SKY[i - 1]
			var b: Array = SKY[i]
			var k := smoothstep(0.0, 1.0, (t - a[0]) / (b[0] - a[0]))
			return (a[1] as Color).lerp(b[1], k)
	return SKY[-1][1]


## 0 — светлый день, 1 — глубокая ночь (для факела игрока, солнца и т.п.).
func darkness() -> float:
	var c := sky_color()
	return clampf((1.0 - (c.r + c.g + c.b) / 3.0) / 0.7, 0.0, 1.0)


func _apply_light() -> void:
	if _daylight:
		var c := sky_color()
		_daylight.color = Color(c.r * weather_tint.r, c.g * weather_tint.g, c.b * weather_tint.b)


## Наступил новый день (часы перевалили за 06:00 или игрок отдохнул). Если срок взноса
## прошёл — просрочка: штраф + 2 дня отсрочки; вторая просрочка — Game Over.
func _start_new_day() -> void:
	day += 1
	if quest_state == QuestState.ACCEPTED:
		# Задание взяли, но в портал так и не вошли — контракт сгорел.
		quest_expired = true
		active_quest = {}
		quest_state = QuestState.NONE
		_active_board_index = -1
	day_changed.emit(day)
	quest_changed.emit()
	if debt_total > 0 and day > deadline_day:
		strikes += 1
		if strikes >= MAX_STRIKES:
			is_game_over = true
			game_over.emit("Missed the installment twice.")
			return
		overdue = true
		debt_total += LATE_FEE
		installment_due += LATE_FEE
		deadline_day = day + LATE_EXTENSION - 1
		debt_changed.emit(debt_total, current_due(), overdue)


## Полный сброс состояния уровня.
func reset_level() -> void:
	trophies_collected = 0
	trophies_total = 0
	enemies_alive = 0
	enemies_total = 0
	is_level_completed = false
	_room_alive.clear()
	_returning = false
	_clear_bonus_paid = false
	# Инвентарь НЕ очищаем — лут переносится между хабом и лесом.
	for id in RESOURCE_DEFS:
		if not resources.has(id):
			resources[id] = 0
	_tracked_scene = get_tree().current_scene
	_hook_player.call_deferred()
	trophies_changed.emit(trophies_collected, trophies_total)
	enemies_changed.emit(enemies_alive, enemies_total)
	rooms_changed.emit(0, 0)
	for id in resources:
		resources_changed.emit(id, resources[id])


# --- Трофеи -----------------------------------------------------------------

func register_trophy() -> void:
	_sync_scene()
	trophies_total += 1
	trophies_changed.emit(trophies_collected, trophies_total)


func add_trophy() -> void:
	if is_level_completed:
		return
	trophies_collected = mini(trophies_collected + 1, trophies_total)
	trophies_changed.emit(trophies_collected, trophies_total)


func has_all_trophies() -> bool:
	return trophies_collected >= trophies_total


# --- Враги и комнаты ----------------------------------------------------------

func register_enemy(room_id: String = "") -> void:
	_sync_scene()
	enemies_alive += 1
	enemies_total += 1
	if room_id != "":
		_room_alive[room_id] = _room_alive.get(room_id, 0) + 1
	enemies_changed.emit(enemies_alive, enemies_total)
	rooms_changed.emit(get_rooms_cleared(), get_rooms_total())


func enemy_defeated(room_id: String = "") -> void:
	if enemies_alive <= 0:
		return
	enemies_alive -= 1
	if room_id != "" and _room_alive.has(room_id):
		_room_alive[room_id] = maxi(0, _room_alive[room_id] - 1)
		if _room_alive[room_id] == 0:
			room_cleared.emit(room_id)
	enemies_changed.emit(enemies_alive, enemies_total)
	rooms_changed.emit(get_rooms_cleared(), get_rooms_total())
	if enemies_alive == 0:
		all_enemies_defeated.emit()


func are_enemies_cleared() -> bool:
	return enemies_alive <= 0


func get_rooms_total() -> int:
	return _room_alive.size()


func get_rooms_cleared() -> int:
	var n := 0
	for id in _room_alive:
		if _room_alive[id] == 0:
			n += 1
	return n


func is_room_cleared(room_id: String) -> bool:
	return _room_alive.get(room_id, 0) == 0


# --- Ресурсы -----------------------------------------------------------------

func add_resource(resource_id: String, amount: int = 1) -> void:
	resources[resource_id] = resources.get(resource_id, 0) + amount
	resources_changed.emit(resource_id, resources[resource_id])


func get_resource(resource_id: String) -> int:
	return resources.get(resource_id, 0)


func get_resource_icon(resource_id: String) -> Texture2D:
	if resource_id == "heal" or resource_id == "potion":
		return load(HEAL_ICON)
	if resource_id == "gold":
		return load(ICON_DIR + "Misc/Golden Coin.png")
	var def: Dictionary = RESOURCE_DEFS.get(resource_id, {})
	return load(def["icon"]) if def.has("icon") else null


# --- Уровень -----------------------------------------------------------------

func is_run_finishing() -> bool:
	return _returning


func complete_level() -> void:
	if is_level_completed:
		return
	is_level_completed = true
	level_completed.emit()
	_finish_run(RunEnd.PORTAL)


# --- Вылазка и долг -------------------------------------------------------------

func is_in_hub() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == HUB_SCENE


## Взнос, который нужно внести сейчас (последний может быть меньше INSTALLMENT).
func current_due() -> int:
	return mini(installment_due, debt_total)


## Задание выдают только утром и одно в день.
func can_start_run() -> bool:
	return not is_game_over and debt_total > 0 and phase == Phase.MORNING and last_contract_day != day \
		and quest_state == QuestState.NONE


## Почему задание сейчас недоступно ("" — доступно).
func contract_block_reason() -> String:
	if is_game_over or debt_total <= 0:
		return "No contracts left."
	if quest_state == QuestState.ACCEPTED:
		return "Quest taken! Walk into the portal to enter the forest."
	if last_contract_day == day:
		return "You already took today's quest. Meditate [N] until morning."
	if phase != Phase.MORNING:
		return "Quests are posted only in the morning (06:00-09:00)."
	return ""


## Сколько дней (включая сегодняшний) осталось, чтобы внести взнос.
func runs_until_deadline() -> int:
	return deadline_day - day + 1


# --- Доска объявлений --------------------------------------------------------------

## Задания на сегодня (генерируются один раз в день, детерминированно от номера дня).
func get_board_quests() -> Array:
	if board_day != day:
		_generate_board()
	return board_quests


func _generate_board() -> void:
	board_day = day
	board_quests.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("board_%d_%d" % [day, board_seed])
	var diff := difficulty()
	var used_types: Array = []
	var weights: Array = TIER_WEIGHTS[mini(diff, TIER_WEIGHTS.size() - 1)]
	var boss_slot := rng.randi_range(0, BOARD_SIZE - 1) if is_boss_available() else -1
	for slot in BOARD_SIZE:
		var q: Dictionary
		if slot == boss_slot:
			q = BOSS_QUEST.duplicate()
			q["gold"] = int(q["gold"]) + 10 * maxi(0, diff - BOSS_UNLOCK_INSTALLMENTS)
			if day_modifier() == "bounty":
				q["gold"] = roundi(int(q["gold"]) * 1.25 / 5.0) * 5
		else:
			q = _roll_quest(rng, _roll_tier(rng, weights), diff, used_types)
		q["id"] = "d%d_s%d" % [day, slot]
		q["taken"] = false
		board_quests.append(q)


## Случайная сложность листка по весам [EASY, MEDIUM, HARD].
func _roll_tier(rng: RandomNumberGenerator, weights: Array) -> int:
	var total := 0
	for w: int in weights:
		total += w
	var r := rng.randi_range(1, total)
	for i in weights.size():
		r -= int(weights[i])
		if r <= 0:
			return i
	return Tier.EASY


## Случайный заказ тира tier из шаблонов (тип не повторяется на доске; яйца/комнаты/
## «зачистка» — разные типы, а три разных collect — разные предметы).
func _roll_quest(rng: RandomNumberGenerator, tier: int, diff: int, used_types: Array) -> Dictionary:
	var options: Array = []
	for t: Dictionary in QUEST_TEMPLATES:
		var key := String(t["type"]) + String(t.get("item", ""))
		var am: Vector2i = t["amount"][tier]
		if am != Vector2i.ZERO and not used_types.has(key):
			options.append(t)
	var tpl: Dictionary = options[rng.randi_range(0, options.size() - 1)]
	used_types.append(String(tpl["type"]) + String(tpl.get("item", "")))
	var range_: Vector2i = tpl["amount"][tier]
	var amount := rng.randi_range(range_.x, range_.y)
	var k := 1.0 + TIER_SCALE_PER_LVL * diff
	if tpl["scales"]:
		amount = roundi(amount * k)
	var gold_range: Vector2i = TIER_GOLD[tier]
	# Награда округлена до 5g — на листке выглядит как настоящая цена.
	if day_modifier() == "bounty":
		k *= 1.25
	var gold := roundi(rng.randi_range(gold_range.x, gold_range.y) * k / 5.0) * 5
	var potions: int = TIER_POTIONS[tier]
	if tier == Tier.MEDIUM and rng.randf() < MEDIUM_POTION_CHANCE:
		potions = 1
	var clients: Array = tpl["clients"]
	var q := {
		"type": tpl["type"], "tier": tier, "stars": tier + 1, "amount": amount,
		"gold": gold, "potions": potions, "icon": tpl["icon"],
		"title": tpl["titles"][tier], "client": clients[rng.randi_range(0, clients.size() - 1)],
		"desc": tpl["desc"],
	}
	if tpl.has("item"):
		q["item"] = tpl["item"]
	return q


# --- Особенность дня ------------------------------------------------------------------
## Каждый день в лесу что-то своё (видно на доске объявлений и при входе в лес).
## 1-й день всегда спокойный. Выбор детерминирован от дня и зерна игры.
const DAY_MODS := {
	"calm": {"name": "Calm Day", "desc": "A quiet day in the forest.", "color": Color("a9c548"), "weight": 25},
	"golden": {"name": "Golden Hour", "desc": "Monsters drop double loot!", "color": Color("ffd569"), "weight": 15},
	"hunt": {"name": "Elite Hunt", "desc": "Two extra elite monsters roam the forest.", "color": Color("e1a171"), "weight": 15},
	"treasure": {"name": "Treasure Day", "desc": "Two extra chests are hidden in the forest.", "color": Color("5d96d0"), "weight": 15},
	"bounty": {"name": "Bounty Day", "desc": "All quests pay 25% more.", "color": Color("eaa5ff"), "weight": 15},
	"swarm": {"name": "Slime Swarm", "desc": "The forest is crawling with slimes.", "color": Color("8fd85a"), "weight": 15},
}


func day_modifier() -> String:
	if day <= 1:
		return "calm"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("mod_%d_%d" % [day, board_seed])
	var total := 0
	for id: String in DAY_MODS:
		total += int(DAY_MODS[id]["weight"])
	var r := rng.randi_range(1, total)
	for id: String in DAY_MODS:
		r -= int(DAY_MODS[id]["weight"])
		if r <= 0:
			return id
	return "calm"


func day_mod_info() -> Dictionary:
	return DAY_MODS[day_modifier()]


## Множитель выпадения лута с врагов (Golden Hour — x2, только в лесу: сердце голема одно).
func loot_multiplier() -> int:
	var scene := get_tree().current_scene
	var in_forest := scene != null and scene.scene_file_path == FOREST_SCENE
	return 2 if in_forest and day_modifier() == "golden" else 1


## Последний этап долга: на доске висит WANTED-плакат на Каменного Голема.
func is_boss_available() -> bool:
	return not boss_defeated and debt_total > 0 and installments_paid >= BOSS_UNLOCK_INSTALLMENTS


## На сегодняшней доске висит WANTED-плакат.
func board_has_boss() -> bool:
	for q: Dictionary in get_board_quests():
		if q.get("type", "") == "boss":
			return true
	return false


func is_boss_quest(q: Dictionary = {}) -> bool:
	return (active_quest if q.is_empty() else q).get("type", "") == "boss"


## Арена: Каменный Голем повержен в этой вылазке.
func on_boss_slain() -> void:
	boss_slain_in_run = true
	quest_changed.emit()


## Конец игры: вылазка завершается без обычного возврата через портал (обвал руин или
## последний взнос), хаб при входе проиграет финальную катсцену (ending_cutscene.gd).
func start_ending(kind: String) -> void:
	# Если долг уже провален (вторая просрочка), финала нет — хаб покажет Game Over.
	ending_pending = "" if is_game_over else kind
	if kind == "golem" and not is_game_over:
		boss_defeated = true
	active_quest = {}
	quest_state = QuestState.NONE
	_active_board_index = -1
	_in_run = false
	_returning = false
	_run_snapshot.clear()
	spawn_at_portal = false
	arrived_by_teleport = false
	Engine.time_scale = 1.0
	quest_changed.emit()


## Финал: долг закрыт целиком (сердце голема или последний взнос). Без сигнала debt_cleared —
## хаб уже показывает финальную катсцену, а не панель победы.
func settle_debt_for_ending() -> void:
	if ending_pending == "golem" and has_stone_heart():
		resources["stone_heart"] = get_resource("stone_heart") - 1
		resources_changed.emit("stone_heart", resources["stone_heart"])
	debt_total = 0
	installment_due = 0
	overdue = false
	debt_changed.emit(debt_total, current_due(), overdue)


## Утро для финальной сцены (красивый свет), без смены дня и проверок долга.
func set_morning_light() -> void:
	time_of_day = time_for_hour(8.0)
	phase = phase_at(time_of_day)
	_apply_light()


func quest_icon(q: Dictionary) -> Texture2D:
	var path := String(q.get("icon", "Misc/Scroll.png"))
	return load(path if path.begins_with("res://") else ICON_DIR + path)


## «Collect 5 Slime Gel», «Clear 4 rooms»...
func quest_goal_text(q: Dictionary) -> String:
	var n: int = q.get("amount", 0)
	match q.get("type", ""):
		"collect":
			return "Gather %s x%d" % [get_item_name(q["item"]), n]
		"trophies":
			return "Find %d Dragon Egg%s" % [n, "" if n == 1 else "s"]
		"rooms":
			return "Clear %d forest rooms" % n
		"kills":
			return "Defeat %d monsters" % n
		"clear":
			return "Clear the whole forest"
		"boss":
			return "Slay the Stone Golem"
	return ""


func quest_reward_text(q: Dictionary) -> String:
	var s := "%dg" % int(q.get("gold", 0))
	if int(q.get("potions", 0)) > 0:
		s += " + %d potion" % int(q["potions"])
	return s


func has_active_quest() -> bool:
	return quest_state != QuestState.NONE


## Взять задание с доски (только утром, одно в день). Портал после этого «оживает».
func accept_quest(index: int) -> bool:
	var quests := get_board_quests()
	if not can_start_run() or index < 0 or index >= quests.size() or quests[index]["taken"]:
		return false
	_contract_day_before_accept = last_contract_day
	last_contract_day = day
	quests[index]["taken"] = true
	_active_board_index = index
	active_quest = (quests[index] as Dictionary).duplicate()
	quest_state = QuestState.ACCEPTED
	quest_expired = false
	quest_changed.emit()
	return true


## Отказаться от взятого задания (пока не вошли в портал) — можно взять другое.
func abandon_quest() -> bool:
	if quest_state != QuestState.ACCEPTED:
		return false
	if _active_board_index >= 0 and _active_board_index < board_quests.size():
		board_quests[_active_board_index]["taken"] = false
	last_contract_day = _contract_day_before_accept
	active_quest = {}
	quest_state = QuestState.NONE
	_active_board_index = -1
	quest_changed.emit()
	return true


## Прогресс активного задания в текущей вылазке (вне вылазки — 0).
func quest_progress() -> int:
	if quest_state != QuestState.IN_RUN or active_quest.is_empty():
		return 0
	match active_quest.get("type", ""):
		"collect":
			var id: String = active_quest["item"]
			return maxi(0, get_resource(id) - int(_run_snapshot.get(id, 0)))
		"trophies":
			return trophies_collected
		"rooms":
			return get_rooms_cleared()
		"kills":
			return maxi(0, enemies_total - enemies_alive)
		"clear":
			return 1 if enemies_total > 0 and enemies_alive == 0 else 0
		"boss":
			return 1 if boss_slain_in_run else 0
	return 0


func is_quest_done() -> bool:
	return not active_quest.is_empty() and quest_progress() >= int(active_quest.get("amount", 1))


## Портал хаба: вход в лес по взятому заданию (вызывается после анимации телепорта).
func start_run() -> bool:
	if quest_state != QuestState.ACCEPTED or is_game_over:
		return false
	quest_state = QuestState.IN_RUN
	_in_run = true
	_run_snapshot = resources.duplicate()
	_run_snapshot["trophy"] = trophy_coins
	boss_slain_in_run = false
	arrived_by_teleport = true
	quest_changed.emit()
	get_tree().change_scene_to_file(ARENA_SCENE if is_boss_quest() else FOREST_SCENE)
	return true


## Итог задания при выходе из леса: награда только при возвращении через портал.
func _resolve_quest(returned_alive: bool) -> void:
	if quest_state != QuestState.IN_RUN or active_quest.is_empty():
		return
	var done := returned_alive and is_quest_done()
	last_quest_result = {
		"title": active_quest["title"], "done": done,
		"gold": int(active_quest["gold"]) if done else 0,
		"potions": int(active_quest.get("potions", 0)) if done else 0,
	}
	if done:
		if is_boss_quest():
			boss_defeated = true
		add_gold(int(active_quest["gold"]))
		var p := int(active_quest.get("potions", 0))
		if p > 0:
			potions = mini(POTION_MAX, potions + p)
			potions_changed.emit(potions)
	active_quest = {}
	quest_state = QuestState.NONE
	_active_board_index = -1
	quest_changed.emit()


# --- Сетка инвентаря ---------------------------------------------------------------

func get_inventory_count(item_id: String) -> int:
	return potions if item_id == "potion" else get_item_count(item_id)


## Слоты сетки: каждый имеющийся предмет занимает слот; закончившиеся — освобождаются.
func get_inventory_layout() -> Array:
	if inventory_order.size() != INVENTORY_SLOTS:
		inventory_order.resize(INVENTORY_SLOTS)
		for i in INVENTORY_SLOTS:
			if inventory_order[i] == null:
				inventory_order[i] = ""
	for i in INVENTORY_SLOTS:
		var id: String = inventory_order[i]
		if id != "" and get_inventory_count(id) <= 0:
			inventory_order[i] = ""
	for id: String in INVENTORY_ITEMS:
		if get_inventory_count(id) > 0 and not inventory_order.has(id):
			var free := inventory_order.find("")
			if free >= 0:
				inventory_order[free] = id
	return inventory_order


func swap_inventory_slots(a: int, b: int) -> void:
	get_inventory_layout()
	if a == b or a < 0 or b < 0 or a >= INVENTORY_SLOTS or b >= INVENTORY_SLOTS:
		return
	var tmp: String = inventory_order[a]
	inventory_order[a] = inventory_order[b]
	inventory_order[b] = tmp
	inventory_layout_changed.emit()


## Сортировка: зелья первыми, затем лут по цене за штуку (дороже — раньше).
func sort_inventory() -> void:
	var items: Array = []
	for id: String in get_inventory_layout():
		if id != "":
			items.append(id)
	items.sort_custom(func(x: String, y: String) -> bool:
		if (x == "potion") != (y == "potion"):
			return x == "potion"
		return get_sell_price(x) * get_inventory_count(x) > get_sell_price(y) * get_inventory_count(y))
	for i in INVENTORY_SLOTS:
		inventory_order[i] = items[i] if i < items.size() else ""
	inventory_layout_changed.emit()


enum RunEnd { PORTAL, DEATH }
## Итог последней вылазки — хаб показывает его по возвращении.
var last_run_end: RunEnd = RunEnd.PORTAL
var last_run_lost: int = 0              # сколько предметов потеряно
## Поштучно: при смерти — что потеряно, при выходе через портал — что принесено (id -> кол-во).
var last_run_items: Dictionary = {}


func _finish_run(outcome: RunEnd) -> void:
	if _returning or is_in_hub():
		return
	_returning = true
	last_run_end = outcome
	last_run_lost = 0
	last_run_items = {}
	for id in RESOURCE_DEFS:
		var gain := maxi(0, get_resource(id) - int(_run_snapshot.get(id, 0)))
		if gain > 0:
			last_run_items[id] = gain
	if trophies_collected > 0:
		last_run_items["trophy"] = trophies_collected
	_resolve_quest(outcome == RunEnd.PORTAL)
	match outcome:
		RunEnd.PORTAL:
			trophy_coins += trophies_collected
		RunEnd.DEATH:
			# Смерть: лут этой вылазки потерян, остаётся то, что было до входа в лес.
			for id in RESOURCE_DEFS:
				last_run_lost += maxi(0, get_resource(id) - int(_run_snapshot.get(id, 0)))
				resources[id] = _run_snapshot.get(id, 0)
			last_run_lost += trophies_collected
	_in_run = false
	_run_snapshot.clear()
	spawn_at_portal = true
	var delay := RETURN_DELAY_WIN if outcome == RunEnd.PORTAL else RETURN_DELAY_DEATH
	await get_tree().create_timer(delay).timeout
	get_tree().change_scene_to_file(HUB_SCENE)


func _hook_player() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_signal("died") and not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)


func _on_player_died() -> void:
	if is_level_completed or is_in_hub():
		return
	_finish_run(RunEnd.DEATH)


func get_sell_price(item_id: String) -> int:
	return SELL_PRICES.get(item_id, 0)


func get_item_count(item_id: String) -> int:
	return trophy_coins if item_id == "trophy" else get_resource(item_id)


func get_item_name(item_id: String) -> String:
	if item_id == "trophy":
		return TROPHY_DEF["name"]
	return RESOURCE_DEFS.get(item_id, {}).get("name", item_id)


func get_item_icon(item_id: String) -> Texture2D:
	return load(TROPHY_DEF["icon"]) if item_id == "trophy" else get_resource_icon(item_id)


## Стоимость всего, что лежит в сумке, по ценам скупщика.
func get_loot_value() -> int:
	var total := 0
	for id in SELL_PRICES:
		total += get_item_count(id) * get_sell_price(id)
	return total


## Продать amount штук (-1 — всё). Возвращает полученное золото.
func sell_item(item_id: String, amount: int = -1) -> int:
	var have := get_item_count(item_id)
	var n := have if amount < 0 else mini(amount, have)
	if n <= 0 or is_game_over:
		return 0
	if item_id == "trophy":
		trophy_coins -= n
		trophy_coins_changed.emit(trophy_coins)
	else:
		resources[item_id] = have - n
		resources_changed.emit(item_id, resources[item_id])
	var earned := n * get_sell_price(item_id)
	add_gold(earned)
	return earned


func sell_all() -> int:
	var earned := 0
	for id in SELL_PRICES:
		earned += sell_item(id)
	return earned


func add_gold(amount: int) -> void:
	gold = maxi(0, gold + amount)
	gold_changed.emit(gold)


## Взнос можно внести в любой момент в хабе (заранее — тоже).
## Каменное сердце торговец принимает вместо целого взноса (оно не продаётся).
func can_pay_installment() -> bool:
	return not is_game_over and current_due() > 0 and (gold >= current_due() or has_stone_heart())


func has_stone_heart() -> bool:
	return get_resource("stone_heart") > 0


## true — последний взнос был оплачен Каменным сердцем (для реплики торговца).
var last_paid_with_heart: bool = false


func pay_installment() -> bool:
	if not can_pay_installment():
		return false
	var due := current_due()
	last_paid_with_heart = has_stone_heart()
	if last_paid_with_heart:
		resources["stone_heart"] = get_resource("stone_heart") - 1
		resources_changed.emit("stone_heart", resources["stone_heart"])
	else:
		add_gold(-due)
	debt_total -= due
	installments_paid += 1
	installment_due = INSTALLMENT
	overdue = false
	deadline_day += DAYS_PER_INSTALLMENT
	debt_changed.emit(debt_total, current_due(), overdue)
	if debt_total <= 0:
		debt_cleared.emit()
	return true


## Сколько всего заплачено за долг: сам долг плюс штрафы за каждую просрочку.
func debt_paid_total() -> int:
	return START_DEBT + strikes * LATE_FEE


func get_installments_total() -> int:
	return ceili(float(START_DEBT) / INSTALLMENT)


# --- Зелья и улучшения ------------------------------------------------------------

func use_potion() -> bool:
	if potions <= 0:
		return false
	potions -= 1
	potions_changed.emit(potions)
	return true


func can_buy_potion() -> bool:
	return not is_game_over and potions < POTION_MAX and gold >= POTION_PRICE


func buy_potion() -> bool:
	if not can_buy_potion():
		return false
	add_gold(-POTION_PRICE)
	potions += 1
	potions_changed.emit(potions)
	return true


## Цена следующего уровня улучшения; -1 — уже максимум.
func upgrade_cost(id: String) -> int:
	var costs: Array = UPGRADES[id]["costs"]
	var lvl: int = upgrade_levels.get(id, 0)
	return costs[lvl] if lvl < costs.size() else -1


func can_buy_upgrade(id: String) -> bool:
	var cost := upgrade_cost(id)
	return not is_game_over and cost >= 0 and gold >= cost


func buy_upgrade(id: String) -> bool:
	if not can_buy_upgrade(id):
		return false
	add_gold(-upgrade_cost(id))
	upgrade_levels[id] = upgrade_levels.get(id, 0) + 1
	upgrades_changed.emit()
	_apply_upgrades_to_player()
	return true


func player_damage() -> int:
	return BASE_DAMAGE + int(upgrade_levels.get("blade", 0))


func player_max_hp() -> int:
	return BASE_MAX_HP + 2 * int(upgrade_levels.get("armor", 0))


func _apply_upgrades_to_player() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("apply_upgrades"):
		player.apply_upgrades()


## Сложность растёт с каждым внесённым взносом (0, 1, 2...).
func difficulty() -> int:
	return installments_paid


## Полная зачистка до ночи — премия золотом (золото не теряется при смерти).
func _on_all_enemies_defeated() -> void:
	if is_in_hub() or _returning or enemies_total == 0 or _clear_bonus_paid:
		return
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != FOREST_SCENE:
		return   # премия только за лес (на арене босса своя награда)
	_clear_bonus_paid = true
	add_gold(CLEAR_BONUS)
	forest_cleared.emit(CLEAR_BONUS)


## Новая игра: сброс долга, золота и инвентаря, переход в хаб.
func new_game() -> void:
	installments_paid = 0
	spawn_at_portal = false
	gold = START_GOLD
	debt_total = START_DEBT
	installment_due = INSTALLMENT
	day = 1
	time_of_day = START_TIME
	phase = Phase.MORNING
	last_contract_day = 0
	clock_paused = false
	deadline_day = DAYS_PER_INSTALLMENT
	strikes = 0
	overdue = false
	is_game_over = false
	trophy_coins = 0
	potions = START_POTIONS
	upgrade_levels = {"blade": 0, "armor": 0}
	board_day = 0
	board_quests.clear()
	active_quest = {}
	quest_state = QuestState.NONE
	_active_board_index = -1
	last_quest_result = {}
	quest_expired = false
	arrived_by_teleport = false
	intro_pending = true
	boss_defeated = false
	boss_slain_in_run = false
	boss_announced = false
	ending_pending = ""
	board_seed = randi()
	inventory_order.clear()
	_in_run = false
	_run_snapshot.clear()
	for id in RESOURCE_DEFS:
		resources[id] = 0
	gold_changed.emit(gold)
	debt_changed.emit(debt_total, current_due(), overdue)
	trophy_coins_changed.emit(trophy_coins)
	potions_changed.emit(potions)
	upgrades_changed.emit()
	get_tree().change_scene_to_file(HUB_SCENE)


func _sync_scene() -> void:
	var scene := get_tree().current_scene
	if scene != _tracked_scene:
		reset_level()
		_update_music()
