extends Node
## Autoload "GameState": состояние текущего уровня.
## Трофеи и враги сами регистрируются в _ready(), поэтому итоги считаются автоматически.
## При смене/перезагрузке сцены всё сбрасывается.

signal trophies_changed(collected: int, total: int)
signal enemies_changed(alive: int, total: int)
signal rooms_changed(cleared: int, total: int)
signal room_cleared(room_id: String)
signal all_enemies_defeated
signal resources_changed(resource_id: String, count: int)
signal level_completed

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

var _room_alive: Dictionary = {}        # room_id -> alive enemies
var _tracked_scene: Node = null


func _ready() -> void:
	for id in RESOURCE_DEFS:
		resources[id] = 0
	get_tree().scene_changed.connect(_sync_scene)


## Полный сброс состояния уровня.
func reset_level() -> void:
	trophies_collected = 0
	trophies_total = 0
	enemies_alive = 0
	enemies_total = 0
	is_level_completed = false
	_room_alive.clear()
	resources.clear()
	for id in RESOURCE_DEFS:
		resources[id] = 0
	_tracked_scene = get_tree().current_scene
	trophies_changed.emit(trophies_collected, trophies_total)
	enemies_changed.emit(enemies_alive, enemies_total)
	rooms_changed.emit(0, 0)
	for id in resources:
		resources_changed.emit(id, 0)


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
	if resource_id == "heal":
		return load(HEAL_ICON)
	var def: Dictionary = RESOURCE_DEFS.get(resource_id, {})
	return load(def["icon"]) if def.has("icon") else null


# --- Уровень -----------------------------------------------------------------

func complete_level() -> void:
	if is_level_completed:
		return
	is_level_completed = true
	level_completed.emit()


func _sync_scene() -> void:
	var scene := get_tree().current_scene
	if scene != _tracked_scene:
		reset_level()
