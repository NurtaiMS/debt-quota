extends Node2D
## Лес (level_1). Время суток общее (GameState): свет, часы и смена дня работают сами.
##  * Днём уйти можно в любой момент через любой портал.
##  * Вечер — предупреждение. Ночь — порталы запечатаны, в комнате игрока появляется волна
##    Golem_minion (охотятся на игрока). Печать снимается, когда волна убита или наступило утро.
##  * Враги и трофеи расставляются случайно по комнатам сетки 3x3. Комната R1 — спавн (пустая).
##    Тир комнаты задаёт число и состав врагов; с каждым внесённым взносом лес злее.

const SLIME := preload("res://slime.tscn")
const MUSHROOM := preload("res://mushroom.tscn")
const BUSH := preload("res://bush_monster.tscn")
const TROPHY := preload("res://trophy.tscn")
const MINION := preload("res://golem_minion.tscn")
## Ночная волна: 3 миньона + 1 за каждый внесённый взнос; HP 5 + сложность.
const MINION_BASE := 3
const MINION_MIN_DIST := 230.0     # не ближе к игроку при появлении

const TILE := 32
## Внутренние области комнат в тайлах (без стен): колонки x 2..27 / 34..59 / 66..91,
## ряды y 2..19 / 26..43 / 50..67.
const COLS := [Vector2i(2, 27), Vector2i(34, 59), Vector2i(66, 91)]
const ROWS := [Vector2i(2, 19), Vector2i(26, 43), Vector2i(50, 67)]
## room_id -> [колонка, ряд, тир]. R1 (0,0) — спавн игрока, врагов нет.
const ROOMS := {
	"R2": [1, 0, 1], "R6": [0, 1, 1],
	"R3": [2, 0, 2], "R5": [1, 1, 2], "R7": [0, 2, 2],
	"R4": [2, 1, 3], "R8": [1, 2, 3], "R9": [2, 2, 3],
}
## Тир -> [мин, макс] врагов и веса видов (слайм / гриб / куст).
const TIERS := {
	1: {"count": Vector2i(2, 3), "weights": [60, 40, 0]},
	2: {"count": Vector2i(2, 4), "weights": [40, 42, 18]},
	3: {"count": Vector2i(3, 4), "weights": [32, 40, 28]},
}
## Лимит кустов-монстров (самые живучие и «толстые» враги): не больше BUSH_PER_ROOM в комнате
## и BUSH_BASE (+1 за каждый взнос, до BUSH_CAP) на весь лес. Сверх лимита — слайм или гриб.
## Дерева хватает на HARD-заказ: в среднем 4-6 кустов * 1.5 бревна ≈ 6-9 при заказе на 4-6.
## Рост сложности БЕЗ «толстения» врагов: обычные враги всегда с базовым HP, а с каждым
## взносом в лесу появляются элитные (x3 HP, монеты) и дневные миньоны-големы.
const ELITE_MAX := 4
const ELITE_GOLD := Vector2i(15, 25)
const DAY_MINION_MAX := 2
const DAY_MINION_GOLD := 6
## Сундуки: 1 на лес, в Treasure Day +2. Золото внутри растёт со взносами.
const CHEST_GOLD := Vector2i(12, 20)
const CHEST_SCRIPT := preload("res://chest.gd")
const BUSH_PER_ROOM := 2
const BUSH_BASE := 5
const BUSH_CAP := 7
## Сетка комнат (колонка, ряд) — для камеры по комнатам и миникарты. Комната с учётом
## стен: 30x22 тайла, шаг сетки 32x24 тайла (между комнатами коридоры по 2 тайла).
const GRID := {
	"R1": Vector2i(0, 0), "R2": Vector2i(1, 0), "R3": Vector2i(2, 0),
	"R6": Vector2i(0, 1), "R5": Vector2i(1, 1), "R4": Vector2i(2, 1),
	"R7": Vector2i(0, 2), "R8": Vector2i(1, 2), "R9": Vector2i(2, 2),
}
const ROOM_TILES := Vector2i(30, 22)
const GRID_STEP := Vector2i(32, 24)
## Проходы между комнатами (по тайлам уровня).
const DOORS := [
	["R1", "R2"], ["R2", "R3"], ["R1", "R6"], ["R3", "R4"], ["R5", "R4"],
	["R6", "R7"], ["R7", "R8"], ["R8", "R9"], ["R4", "R9"],
]
const PORTAL_ROOMS := ["R1", "R5"]
const TROPHY_COUNT := 3
const MIN_SPACING := 72.0          # между врагами
const PORTAL_CLEARANCE := 140.0    # не ставить у порталов

@onready var walls: TileMapLayer = $Level1/WallsLayer
@onready var ground: TileMapLayer = $Level1/GroundLayer
@onready var enemies_root: Node2D = $Level1/Enemies
@onready var trophies_root: Node2D = $Level1/Trophies

var _taken: Array[Vector2] = []
var _view: RoomView
var _minions_alive: int = 0


func _ready() -> void:
	randomize()
	for portal in get_tree().get_nodes_in_group("portal"):
		_taken.append((portal as Node2D).global_position)
	_spawn_enemies()
	_spawn_trophies()
	_spawn_chests()
	_announce_day_mod.call_deferred()
	_setup_room_view.call_deferred()
	GameState.phase_changed.connect(_on_phase_changed)
	_place_player_on_spawn_portal()
	if GameState.arrived_by_teleport:
		GameState.arrived_by_teleport = false
		var player := $Level1/Player as Node2D
		TeleportFX.arrive.call_deferred(player)


## Герой появляется ногами ровно в центре платформы портала прибытия.
## Портал игнорирует его, пока тот не сойдёт с платформы (иначе сразу «вышел бы» обратно).
func _place_player_on_spawn_portal() -> void:
	var portal := get_node_or_null("Level1/SpawnPortal")
	var player := get_node_or_null("Level1/Player") as Node2D
	if portal == null or player == null or not portal.has_method("get_center"):
		return
	portal.hold_until_player_leaves()
	var feet_offset: Vector2 = player.get_feet_position() - player.global_position 		if player.has_method("get_feet_position") else Vector2.ZERO
	player.global_position = portal.get_center() - feet_offset
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.reset_smoothing()


# --- Камера по комнатам + миникарта ------------------------------------------------

func _setup_room_view() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null:
		return
	var view := RoomView.new()
	_view = view
	view.name = "RoomView"
	$Level1.add_child(view)
	view.setup(self, player)
	var minimap := Minimap.new()
	minimap.name = "Minimap"
	$HUD/Root.add_child(minimap)
	minimap.setup(self, view)


## Прямоугольник комнаты со стенами в глобальных координатах.
func room_rect(room_id: String) -> Rect2:
	var c: Vector2i = GRID[room_id]
	var top_left := Vector2(c * GRID_STEP * TILE)
	return Rect2(ground.to_global(top_left), Vector2(ROOM_TILES * TILE))


## Комната, в которой точка (с запасом в полкоридора — RoomView.ROOM_MARGIN); "" — нигде.
func room_at(global_pos: Vector2) -> String:
	for id: String in GRID:
		if room_rect(id).grow(RoomView.ROOM_MARGIN).has_point(global_pos):
			return id
	return ""


# --- Цикл дня -------------------------------------------------------------------

# --- Вечер и ночь -----------------------------------------------------------------

func _on_phase_changed(phase: int) -> void:
	if GameState.is_run_finishing() or GameState.is_level_completed:
		return
	if phase == GameState.Phase.EVENING:
		_hint("The sun is setting... at night the portals get sealed!", 3.5)
	elif phase == GameState.Phase.NIGHT:
		_start_night()
	elif phase == GameState.Phase.MORNING:
		_set_portals_sealed(false)
		_hint("Dawn! The portals are open again.", 3.0)


func _start_night() -> void:
	_set_portals_sealed(true)
	_spawn_minion_wave()
	_hint("Night! Golem minions are hunting you - portals sealed!", 4.0)


func _set_portals_sealed(sealed: bool) -> void:
	for portal in get_tree().get_nodes_in_group("portal"):
		portal.set("night_sealed", sealed)


## Волна появляется в комнате игрока (камера показывает только её), не вплотную к нему.
func _spawn_minion_wave() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null:
		return
	var room: String = _view.current_room if _view else room_at(player.global_position)
	if room == "":
		room = "R1"
	var cell: Vector2i = GRID[room]
	var diff := GameState.difficulty()
	for i in MINION_BASE + diff:
		var pos := Vector2.INF
		for attempt in 8:
			var p := _random_spot(cell.x, cell.y)
			if p != Vector2.INF and p.distance_to(player.global_position) >= MINION_MIN_DIST:
				pos = p
				break
		if pos == Vector2.INF:
			pos = player.global_position + Vector2.from_angle(randf() * TAU) * MINION_MIN_DIST
		var minion: Node2D = MINION.instantiate()
		minion.set("max_hp", int(minion.get("max_hp")) + diff)
		minion.position = enemies_root.to_local(pos)
		minion.modulate.a = 0.0
		enemies_root.add_child(minion)
		create_tween().tween_property(minion, "modulate:a", 1.0, 0.6)
		minion.connect("died", _on_minion_died.unbind(1))
		_minions_alive += 1
	if _minions_alive == 0:
		_set_portals_sealed(false)


func _on_minion_died() -> void:
	_minions_alive = maxi(0, _minions_alive - 1)
	if _minions_alive == 0 and GameState.is_night():
		_set_portals_sealed(false)
		_hint("The golems have fallen. The portals are open!", 3.0)


func _hint(text: String, duration: float) -> void:
	var hud := get_node_or_null("HUD")
	if hud and hud.has_method("show_hint"):
		hud.show_hint(text, duration)


func _player_alive() -> bool:
	var player := get_tree().get_first_node_in_group("player")
	return player == null or not player.has_method("is_alive") or player.is_alive()


# --- Случайный спавн ---------------------------------------------------------------

func _spawn_enemies() -> void:
	var diff := GameState.difficulty()
	var mod := GameState.day_modifier()
	var bush_left := mini(BUSH_BASE + diff, BUSH_CAP)
	var candidates: Array = []          # враги дальних комнат — кандидаты в элиту
	for room_id: String in ROOMS:
		var info: Array = ROOMS[room_id]
		var tier: Dictionary = TIERS[info[2]]
		var count_range: Vector2i = tier["count"]
		var count := randi_range(count_range.x, count_range.y)
		if info[2] >= 3:
			count += diff                     # дальние комнаты гуще после каждого взноса
		if mod == "swarm":
			count += 1
		var room_bushes := 0
		for i in count:
			var pos := _random_spot(info[0], info[1])
			if pos == Vector2.INF:
				continue
			var weights: Array = (tier["weights"] as Array).duplicate()
			if mod == "swarm":
				weights[0] = int(weights[0]) * 3   # Slime Swarm: слизни повсюду
			if bush_left <= 0 or room_bushes >= BUSH_PER_ROOM:
				weights[2] = 0
			var scene := _pick_enemy(weights)
			if scene == BUSH:
				bush_left -= 1
				room_bushes += 1
			var enemy: Node2D = scene.instantiate()
			enemy.set("room_id", room_id)
			enemy.position = enemies_root.to_local(pos)
			enemies_root.add_child(enemy)
			if info[2] >= 2:
				candidates.append(enemy)

	# Элита: по одной за каждый взнос (+2 в Elite Hunt), не больше ELITE_MAX.
	var elites := mini(diff + (2 if mod == "hunt" else 0), ELITE_MAX)
	candidates.shuffle()
	for i in mini(elites, candidates.size()):
		candidates[i].call("make_elite", randi_range(ELITE_GOLD.x, ELITE_GOLD.y))

	# Дневные миньоны-големы (после 1-го взноса): живут в дальних комнатах, не охотятся
	# через весь лес, как ночные, а нападают, когда герой зайдёт к ним.
	var far: Array = []
	for room_id: String in ROOMS:
		if ROOMS[room_id][2] >= 3:
			far.append(room_id)
	far.shuffle()
	for i in mini(mini(diff, DAY_MINION_MAX), far.size()):
		var info: Array = ROOMS[far[i]]
		var pos := _random_spot(info[0], info[1])
		if pos == Vector2.INF:
			continue
		var m: Node2D = MINION.instantiate()
		m.set("hunt_player", false)
		m.set("room_id", far[i])
		m.set("gold_drop", DAY_MINION_GOLD)
		m.remove_from_group("night_minion")
		m.position = enemies_root.to_local(pos)
		enemies_root.add_child(m)


func _spawn_chests() -> void:
	var count := 1 + (2 if GameState.day_modifier() == "treasure" else 0)
	var rooms: Array = []
	for room_id: String in ROOMS:
		if ROOMS[room_id][2] >= 2:
			rooms.append(room_id)
	rooms.shuffle()
	for i in mini(count, rooms.size()):
		var info: Array = ROOMS[rooms[i]]
		var pos := _random_spot(info[0], info[1])
		if pos == Vector2.INF:
			continue
		var chest: Area2D = CHEST_SCRIPT.new()
		chest.set("gold", randi_range(CHEST_GOLD.x, CHEST_GOLD.y) + 3 * GameState.difficulty())
		chest.position = trophies_root.to_local(pos)
		trophies_root.add_child(chest)


## После приветствия HUD — какая сегодня особенность леса.
func _announce_day_mod() -> void:
	await get_tree().create_timer(4.6).timeout
	if not is_inside_tree() or GameState.is_run_finishing():
		return
	var info := GameState.day_mod_info()
	_hint("Today: %s - %s" % [info["name"], info["desc"]], 4.0)


func _pick_enemy(weights: Array) -> PackedScene:
	var scenes: Array[PackedScene] = [SLIME, MUSHROOM, BUSH]
	var total := 0
	for w: int in weights:
		total += w
	var roll := randi_range(1, total)
	for i in weights.size():
		roll -= weights[i]
		if roll <= 0:
			return scenes[i]
	return SLIME


func _spawn_trophies() -> void:
	var candidates: Array = []
	for room_id: String in ROOMS:
		if ROOMS[room_id][2] >= 2:
			candidates.append(room_id)
	candidates.shuffle()
	for i in mini(TROPHY_COUNT, candidates.size()):
		var info: Array = ROOMS[candidates[i]]
		var pos := _random_spot(info[0], info[1])
		if pos == Vector2.INF:
			continue
		var trophy: Node2D = TROPHY.instantiate()
		trophy.position = trophies_root.to_local(pos)
		trophies_root.add_child(trophy)


## Случайная свободная точка в комнате: на земле, без стен/колонн вокруг (3x3),
## не у порталов и не вплотную к другим. Глобальные координаты; Vector2.INF — не нашли.
func _random_spot(col: int, row: int) -> Vector2:
	var xr: Vector2i = COLS[col]
	var yr: Vector2i = ROWS[row]
	for attempt in 40:
		var cell := Vector2i(randi_range(xr.x + 2, xr.y - 2), randi_range(yr.x + 2, yr.y - 2))
		if not _cell_free(cell):
			continue
		var pos := ground.to_global(ground.map_to_local(cell))
		var ok := true
		for other in _taken:
			if pos.distance_to(other) < (PORTAL_CLEARANCE if _is_portal_pos(other) else MIN_SPACING):
				ok = false
				break
		if ok:
			_taken.append(pos)
			return pos
	return Vector2.INF


func _cell_free(cell: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var c := cell + Vector2i(dx, dy)
			if walls.get_cell_source_id(c) != -1 or ground.get_cell_source_id(c) == -1:
				return false
	return true


func _is_portal_pos(p: Vector2) -> bool:
	for portal in get_tree().get_nodes_in_group("portal"):
		if (portal as Node2D).global_position.is_equal_approx(p):
			return true
	return false
