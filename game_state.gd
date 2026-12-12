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

const HUB_SCENE := "res://hub.tscn"
const FOREST_SCENE := "res://level_1.tscn"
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
const CLEAR_BONUS := 25

# --- Сутки ------------------------------------------------------------------------
## Полный цикл суток в секундах реального времени (06:00 -> 06:00 следующего дня).
const CYCLE_LENGTH := 480.0
enum Phase { MORNING, DAY, EVENING, NIGHT }
## Начало фаз в долях цикла: утро 72с (06-09), день 192с (09-17), вечер 96с (17-21), ночь 120с (21-06).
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
const RETURN_DELAY_WIN := 2.0
const RETURN_DELAY_DEATH := 2.5

## Цены скупщика (золото за 1 шт.). "trophy" — монеты-трофеи из вылазки.
## Баланс: ~24 врага за день (слайм/гриб 1-2 шт. по 3g, куст 1-2 дерева по 5g) + 3 трофея по 12g
## + премия 25g за зачистку ≈ 160-190g за идеальный день; реально 70-110g. Взнос 120g раз в 3 дня
## (40g/день), остальное — на зелья (20g) и улучшения (клинок 60/130, броня 50/110).
const SELL_PRICES := {
	"slime_gel": 3,
	"mushroom": 3,
	"wood": 5,
	"trophy": 12,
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
}
const HEAL_ICON := "res://Assets/Pixel Art Icon Pack - RPG/Potion/Red Potion.png"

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

var _in_run: bool = false
var _run_snapshot: Dictionary = {}      # инвентарь на старте вылазки (откат при смерти)
var _returning: bool = false

var _room_alive: Dictionary = {}        # room_id -> alive enemies
var _tracked_scene: Node = null
var _clear_bonus_paid: bool = false
var _daylight: CanvasModulate


func _ready() -> void:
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


# --- Часы и свет ----------------------------------------------------------------

func _process(delta: float) -> void:
	if not clock_paused and not is_game_over:
		time_of_day += delta / CYCLE_LENGTH
		if time_of_day >= 1.0:
			time_of_day -= 1.0
			_start_new_day()
		var p := phase_at(time_of_day)
		if p != phase:
			phase = p
			phase_changed.emit(phase)
		day_time_changed.emit(time_of_day)
	_apply_light()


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
	day_changed.emit(day)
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


## Доска: «Отдохнуть до утра» — перемотка к 06:00 следующего дня.
func can_sleep() -> bool:
	return not is_game_over and (phase != Phase.MORNING or last_contract_day == day)


func sleep_until_morning() -> void:
	if not can_sleep():
		return
	time_of_day = START_TIME
	_start_new_day()
	phase = Phase.MORNING
	phase_changed.emit(phase)
	day_time_changed.emit(time_of_day)
	_apply_light()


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


## Контракт выдают только утром и один раз в день.
func can_start_run() -> bool:
	return not is_game_over and debt_total > 0 and phase == Phase.MORNING and last_contract_day != day


## Почему контракт сейчас недоступен ("" — доступен).
func contract_block_reason() -> String:
	if is_game_over or debt_total <= 0:
		return "No contracts left."
	if last_contract_day == day:
		return "You already took today's contract. Rest until morning."
	if phase != Phase.MORNING:
		return "Contracts are given only in the morning (06:00-09:00)."
	return ""


## Сколько дней (включая сегодняшний) осталось, чтобы внести взнос.
func runs_until_deadline() -> int:
	return deadline_day - day + 1


## Кнопка "Accept & Enter Forest" (только утром).
func start_run() -> bool:
	if not can_start_run():
		return false
	last_contract_day = day
	_in_run = true
	_run_snapshot = resources.duplicate()
	_run_snapshot["trophy"] = trophy_coins
	get_tree().change_scene_to_file(FOREST_SCENE)
	return true


enum RunEnd { PORTAL, DEATH }
## Итог последней вылазки — хаб показывает его по возвращении.
var last_run_end: RunEnd = RunEnd.PORTAL
var last_run_lost: int = 0              # сколько предметов потеряно


func _finish_run(outcome: RunEnd) -> void:
	if _returning or is_in_hub():
		return
	_returning = true
	last_run_end = outcome
	last_run_lost = 0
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
func can_pay_installment() -> bool:
	return not is_game_over and gold >= current_due() and current_due() > 0


func pay_installment() -> bool:
	if not can_pay_installment():
		return false
	var due := current_due()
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
