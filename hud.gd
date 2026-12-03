extends CanvasLayer
## HUD: HP, трофеи, ресурсы, статус зачистки комнат, подсказки, панель конца уровня.
## Вёрстка в "пиксельных" координатах 426x240, масштаб CanvasLayer = 3 (1280x720).
## Шрифт импортирован без сглаживания (antialiasing = None) — текст остаётся чётким.

const STATUS_COLOR_FIGHT := Color(1.0, 0.94, 0.82)
const STATUS_COLOR_READY := Color(0.55, 1.0, 1.0)
const ROOM_NAMES := {
	"R2": "Slime Hall", "R3": "Mushroom Grove", "R4": "Bush Crossing",
	"R5": "Portal Room", "R6": "Side Den",
}

@onready var hp_bar: TextureProgressBar = %HPBar
@onready var hp_label: PixelLabel = %HPLabel
@onready var trophy_label: PixelLabel = %TrophyLabel
@onready var resource_row: HBoxContainer = %ResourceRow
@onready var hint_label: PixelLabel = %HintLabel
@onready var end_panel: Control = %LevelCompletePanel
@onready var end_title: PixelLabel = %TitleLabel
@onready var end_info: PixelLabel = %InfoLabel
@onready var summary_row: HBoxContainer = %SummaryRow
@onready var status_label: PixelLabel = %StatusLabel
@onready var status_icon: TextureRect = %StatusIcon

var _player: Node = null
var _hp_tween: Tween
var _hint_tween: Tween
var _resource_labels: Dictionary = {}   # resource_id -> PixelLabel
var _rooms_cleared: int = 0
var _rooms_total: int = 0


func _ready() -> void:
	end_panel.hide()
	hint_label.hide()
	_build_resource_row()

	GameState.trophies_changed.connect(_on_trophies_changed)
	GameState.level_completed.connect(_on_level_completed)
	GameState.enemies_changed.connect(_on_enemies_changed)
	GameState.rooms_changed.connect(_on_rooms_changed)
	GameState.room_cleared.connect(_on_room_cleared)
	GameState.resources_changed.connect(_on_resources_changed)
	_on_trophies_changed(GameState.trophies_collected, GameState.trophies_total)
	_on_rooms_changed(GameState.get_rooms_cleared(), GameState.get_rooms_total())
	_on_enemies_changed(GameState.enemies_alive, GameState.enemies_total)

	# Игрок и порталы могут оказаться в дереве позже HUD.
	_connect_world.call_deferred()
	_show_hint.call_deferred("Clear every room to open the portal!", 3.0)


func _build_resource_row() -> void:
	for child in resource_row.get_children():
		child.queue_free()
	for id in GameState.RESOURCE_DEFS:
		var icon := TextureRect.new()
		icon.texture = GameState.get_resource_icon(id)
		icon.custom_minimum_size = Vector2(14, 14)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.tooltip_text = GameState.RESOURCE_DEFS[id]["name"]
		resource_row.add_child(icon)
		var label := PixelLabel.new()
		label.text = str(GameState.get_resource(id))
		label.custom_minimum_size = Vector2(12, 0)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		resource_row.add_child(label)
		_resource_labels[id] = label


func _connect_world() -> void:
	_player = get_tree().get_first_node_in_group("player")
	if _player:
		if _player.has_signal("health_changed"):
			_player.health_changed.connect(_on_health_changed)
		if _player.has_signal("died"):
			_player.died.connect(_on_player_died)
		if "hp" in _player and "max_hp" in _player:
			_set_hp(_player.hp, _player.max_hp, false)

	for zone in get_tree().get_nodes_in_group("exit_zone"):
		if zone.has_signal("exit_blocked") and not zone.exit_blocked.is_connected(_on_exit_blocked):
			zone.exit_blocked.connect(_on_exit_blocked)


# --- HP ----------------------------------------------------------------------

func _on_health_changed(hp: int, max_hp: int) -> void:
	_set_hp(hp, max_hp, true)


func _set_hp(hp: int, max_hp: int, animate: bool) -> void:
	hp_bar.max_value = max_hp
	hp_label.text = str(hp)
	if _hp_tween:
		_hp_tween.kill()
	if animate:
		var lost := float(hp) < hp_bar.value
		_hp_tween = create_tween()
		_hp_tween.tween_property(hp_bar, "value", float(hp), 0.2)
		hp_bar.modulate = Color(1.0, 0.5, 0.5) if lost else Color(0.6, 1.0, 0.6)
		_hp_tween.parallel().tween_property(hp_bar, "modulate", Color.WHITE, 0.3)
	else:
		hp_bar.value = hp


# --- Трофеи, ресурсы ---------------------------------------------------------

func _on_trophies_changed(collected: int, total: int) -> void:
	trophy_label.text = "%d / %d" % [collected, total]


func _on_resources_changed(resource_id: String, count: int) -> void:
	var label: PixelLabel = _resource_labels.get(resource_id)
	if label == null:
		return
	label.text = str(count)
	label.pivot_offset = label.size * 0.5
	var tween := create_tween()
	label.scale = Vector2(1.4, 1.4)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2)


# --- Зачистка ----------------------------------------------------------------

func _on_enemies_changed(alive: int, _total: int) -> void:
	if alive > 0:
		status_label.text = "Enemies left: %d  Rooms %d/%d" % [alive, _rooms_cleared, _rooms_total]
		status_label.modulate = STATUS_COLOR_FIGHT
		status_icon.show()
	else:
		status_label.text = "Portal ready!"
		status_label.modulate = STATUS_COLOR_READY
		status_icon.hide()


func _on_rooms_changed(cleared: int, total: int) -> void:
	_rooms_cleared = cleared
	_rooms_total = total
	_on_enemies_changed(GameState.enemies_alive, GameState.enemies_total)


func _on_room_cleared(room_id: String) -> void:
	if GameState.are_enemies_cleared():
		_show_hint("All rooms cleared! The portal is open!", 3.0)
	else:
		var room_name: String = ROOM_NAMES.get(room_id, room_id)
		_show_hint("%s cleared!  (%d/%d)" % [room_name, GameState.get_rooms_cleared(), GameState.get_rooms_total()])


func _on_exit_blocked(message: String) -> void:
	_show_hint(message)


# --- Конец уровня ------------------------------------------------------------

func _on_level_completed() -> void:
	_show_end_panel("LEVEL COMPLETE!")


func _on_player_died() -> void:
	if GameState.is_level_completed:
		return
	_show_end_panel("DEFEATED")


func _show_end_panel(title: String) -> void:
	end_title.text = title
	end_info.text = "Trophies: %d / %d" % [GameState.trophies_collected, GameState.trophies_total]
	for child in summary_row.get_children():
		child.queue_free()
	for id in GameState.RESOURCE_DEFS:
		var icon := TextureRect.new()
		icon.texture = GameState.get_resource_icon(id)
		icon.custom_minimum_size = Vector2(14, 14)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		summary_row.add_child(icon)
		var label := PixelLabel.new()
		label.text = "x%d" % GameState.get_resource(id)
		summary_row.add_child(label)

	end_panel.pivot_offset = end_panel.size * 0.5
	end_panel.scale = Vector2(0.6, 0.6)
	end_panel.modulate.a = 0.0
	end_panel.show()
	var tween := create_tween().set_parallel()
	tween.tween_property(end_panel, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(end_panel, "modulate:a", 1.0, 0.2)


func _show_hint(text: String, duration: float = 1.5) -> void:
	hint_label.text = text
	hint_label.modulate.a = 1.0
	hint_label.show()
	if _hint_tween:
		_hint_tween.kill()
	_hint_tween = create_tween()
	_hint_tween.tween_interval(duration)
	_hint_tween.tween_property(hint_label, "modulate:a", 0.0, 0.5)
	_hint_tween.tween_callback(hint_label.hide)
