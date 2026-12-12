extends CanvasLayer
## HUD: HP, трофеи, ресурсы, золото, долг, статус зачистки комнат, подсказки, панель конца уровня.
## hub_mode = true (в hub.tscn): баннер показывает долг/взнос вместо статуса зачистки,
## строка трофеев — монеты-трофеи в сумке.
## Вёрстка в "пиксельных" координатах 640x360, масштаб CanvasLayer = 2 (1280x720):
## иконки 32x32 рисуются как 16x16 HUD-пикселей = ровно 1:1 на экране, без дробного масштаба.
## Компактная панель: HP / золото+трофеи+зелья / ресурсы / время+враги (в хабе — долг).
## В лесу большой баннер скрыт: врагов показывает панель, комнаты — миникарта.
## Шрифт импортирован без сглаживания (antialiasing = None) — текст остаётся чётким.

const STATUS_COLOR_FIGHT := Color(1.0, 0.94, 0.82)
const STATUS_COLOR_READY := Color(0.55, 1.0, 1.0)
const DEBT_COLOR_DUE := Color(1.0, 0.55, 0.45)

@export var hub_mode: bool = false

const ROOM_NAMES := {
	"R2": "Slime Hall", "R3": "Mushroom Grove", "R4": "Bush Crossing",
	"R5": "Portal Room", "R6": "Side Den", "R7": "Old Roots",
	"R8": "Deep Thicket", "R9": "Bramble Maze",
}
## Игровые часы дня в лесу: доля 0..1 -> 06:00..21:00.
const DAY_START_HOUR := 6.0
const DAY_END_HOUR := 21.0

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
@onready var gold_label: PixelLabel = %GoldLabel
@onready var debt_label: PixelLabel = %DebtLabel
@onready var timer_panel: Control = %TimerRow
@onready var stats_panel: Control = $Root/StatsPanel
@onready var stats_margin: Control = $Root/StatsPanel/Margin
@onready var timer_label: PixelLabel = %TimerLabel

var _player: Node = null
var _hp_tween: Tween
var _hint_tween: Tween
var _resource_labels: Dictionary = {}   # resource_id -> PixelLabel ("potion" — зелья)
var _rooms_cleared: int = 0
var _rooms_total: int = 0
## Забег уже закончился (таймер/смерть/победа) — панель итогов не перезаписывается.
var _run_over: bool = false
var _enemy_label: PixelLabel = null      # «череп N» в строке времени (только лес)


func _ready() -> void:
	end_panel.hide()
	hint_label.hide()
	_build_resource_row()
	_setup_compact_layout()
	_queue_fit()

	GameState.trophies_changed.connect(_on_trophies_changed)
	GameState.level_completed.connect(_on_level_completed)
	GameState.enemies_changed.connect(_on_enemies_changed)
	GameState.rooms_changed.connect(_on_rooms_changed)
	GameState.room_cleared.connect(_on_room_cleared)
	GameState.resources_changed.connect(_on_resources_changed)
	GameState.gold_changed.connect(_on_gold_changed)
	GameState.debt_changed.connect(_on_debt_changed.unbind(3))
	GameState.trophy_coins_changed.connect(_on_trophy_coins_changed)
	GameState.potions_changed.connect(func(c: int) -> void: _on_resources_changed("potion", c))
	GameState.forest_cleared.connect(_on_forest_cleared)
	GameState.day_changed.connect(_on_debt_changed.unbind(1))
	timer_panel.hide()
	_on_gold_changed(GameState.gold)
	_on_debt_changed()
	if hub_mode:
		_on_trophy_coins_changed(GameState.trophy_coins)
	else:
		_on_trophies_changed(GameState.trophies_collected, GameState.trophies_total)
		_on_rooms_changed(GameState.get_rooms_cleared(), GameState.get_rooms_total())
		_on_enemies_changed(GameState.enemies_alive, GameState.enemies_total)

	# Игрок и порталы могут оказаться в дереве позже HUD.
	_connect_world.call_deferred()
	if not hub_mode:
		_show_hint.call_deferred("Day %d. Leave by a portal before night - at night they get sealed!" % GameState.day, 4.0)


func _build_resource_row() -> void:
	for child in resource_row.get_children():
		child.queue_free()
	# Зелья (Q) — снаряжение, а не лут: живут в строке золота/трофеев.
	_add_counter("potion", GameState.get_resource_icon("potion"), "Health Potion (Q)", GameState.potions,
		gold_label.get_parent() as HBoxContainer)
	for id in GameState.RESOURCE_DEFS:
		var icon := TextureRect.new()
		icon.texture = GameState.get_resource_icon(id)
		icon.custom_minimum_size = Vector2(16, 16)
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


func _add_counter(id: String, tex: Texture2D, tip: String, value: int, row: HBoxContainer = null) -> void:
	if row == null:
		row = resource_row
	var icon := TextureRect.new()
	icon.texture = tex
	icon.custom_minimum_size = Vector2(16, 16)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.tooltip_text = tip
	row.add_child(icon)
	var label := PixelLabel.new()
	label.text = str(value)
	label.custom_minimum_size = Vector2(12, 0)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	_resource_labels[id] = label


## Лес: баннер и строка долга скрыты (место экономим), враги — в строке времени.
## Хаб: строка времени скрыта, баннер показывает срок взноса.
func _setup_compact_layout() -> void:
	# Циферблат суток — во всех сценах (хаб и уровни), правый верхний угол.
	var clock := DayClock.new()
	$Root.add_child(clock)
	clock.place_top_right()
	if hub_mode:
		timer_panel.hide()
		return
	# Строка времени теперь — только «череп N» (время показывает циферблат).
	for child in timer_panel.get_children():
		child.hide()
	timer_panel.show()
	status_label.get_parent().get_parent().hide()   # ObjectiveBanner
	debt_label.hide()
	var skull := TextureRect.new()
	skull.texture = status_icon.texture
	skull.custom_minimum_size = Vector2(16, 16)
	skull.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	skull.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	skull.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	skull.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer_panel.add_child(skull)
	_enemy_label = PixelLabel.new()
	_enemy_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	timer_panel.add_child(_enemy_label)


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
	# Одно деление полоски = 1 HP: max_hp игрока равен числу делений (6).
	hp_bar.max_value = max_hp
	hp_label.text = "%d/%d" % [hp, max_hp]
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
	if hub_mode:
		return
	trophy_label.text = "x%d" % collected
	_queue_fit()


func _on_trophy_coins_changed(count: int) -> void:
	if hub_mode:
		trophy_label.text = "x%d" % count
		_queue_fit()


# --- Золото и долг -----------------------------------------------------------

func _on_gold_changed(gold: int) -> void:
	gold_label.text = "%dg" % gold
	_queue_fit()
	gold_label.pivot_offset = gold_label.size * 0.5
	gold_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(gold_label, "scale", Vector2.ONE, 0.2)


func _on_debt_changed() -> void:
	var due := GameState.current_due()
	var runs_left := GameState.runs_until_deadline()
	var urgent := GameState.overdue or runs_left <= 1
	debt_label.text = "Debt %dg" % GameState.debt_total
	_queue_fit()
	debt_label.modulate = DEBT_COLOR_DUE if urgent and GameState.debt_total > 0 else Color.WHITE
	if not hub_mode:
		return
	status_icon.hide()
	if GameState.debt_total <= 0:
		status_label.text = "Debt paid off!"
		status_label.modulate = STATUS_COLOR_READY
	elif runs_left <= 1:
		status_label.text = "Pay %dg TODAY - due before dawn!" % due
		status_label.modulate = DEBT_COLOR_DUE
	else:
		status_label.text = "Pay %dg within %d days" % [due, runs_left]
		status_label.modulate = DEBT_COLOR_DUE if urgent else STATUS_COLOR_FIGHT


# --- Размер панели статов ----------------------------------------------------

const STATS_MIN_WIDTH := 0.0
var _fit_queued: bool = false


## Рамка панели облегает строки: высота = сумме строк + поля, без пустого низа.
func _queue_fit() -> void:
	if _fit_queued:
		return
	_fit_queued = true
	_fit_stats_panel.call_deferred()


func _fit_stats_panel() -> void:
	_fit_queued = false
	for node in stats_margin.find_children("*", "Control", true, false):
		if node is PixelLabel:
			node.update_minimum_size()
	var need := stats_margin.get_combined_minimum_size()
	stats_panel.size = Vector2(maxf(STATS_MIN_WIDTH, need.x), need.y)


## Публичная подсказка (используется хабом).
func show_hint(text: String, duration: float = 1.5) -> void:
	_show_hint(text, duration)


func _on_resources_changed(resource_id: String, count: int) -> void:
	var label: PixelLabel = _resource_labels.get(resource_id)
	if label == null:
		return
	label.text = str(count)
	_queue_fit()
	label.pivot_offset = label.size * 0.5
	var tween := create_tween()
	label.scale = Vector2(1.4, 1.4)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2)


# --- Зачистка ----------------------------------------------------------------

func _on_enemies_changed(alive: int, _total: int) -> void:
	if hub_mode:
		return
	if _enemy_label:
		_enemy_label.text = str(alive)
		_enemy_label.modulate = STATUS_COLOR_FIGHT if alive > 0 else STATUS_COLOR_READY
		_queue_fit()
	if alive > 0:
		status_label.text = "Enemies left: %d  Rooms %d/%d" % [alive, _rooms_cleared, _rooms_total]
		status_label.modulate = STATUS_COLOR_FIGHT
		status_icon.show()
	else:
		status_label.text = "Forest cleared!"
		status_label.modulate = STATUS_COLOR_READY
		status_icon.hide()


func _on_rooms_changed(cleared: int, total: int) -> void:
	_rooms_cleared = cleared
	_rooms_total = total
	_on_enemies_changed(GameState.enemies_alive, GameState.enemies_total)


func _on_room_cleared(room_id: String) -> void:
	if hub_mode:
		return
	if GameState.are_enemies_cleared():
		pass   # подсказку показывает _on_forest_cleared (с премией)
	else:
		var room_name: String = ROOM_NAMES.get(room_id, room_id)
		_show_hint("%s cleared!  (%d/%d)" % [room_name, GameState.get_rooms_cleared(), GameState.get_rooms_total()])


func _on_forest_cleared(bonus: int) -> void:
	if hub_mode:
		return
	_show_hint("Forest cleared! Contract bonus +%dg" % bonus, 3.0)


func _on_exit_blocked(message: String) -> void:
	_show_hint(message)


# --- Конец уровня ------------------------------------------------------------

func _on_level_completed() -> void:
	if _run_over:
		return
	_run_over = true
	_show_end_panel("BACK HOME")
	_show_hint("Returning to the village with all the loot...", 2.0)


func _on_player_died() -> void:
	if GameState.is_level_completed or hub_mode or _run_over:
		return
	_run_over = true
	_show_end_panel("DEFEATED")
	end_info.text = "Run loot is lost!"
	_show_hint("Dragged back to the village...", 2.5)


# --- Время суток --------------------------------------------------------------

func _show_end_panel(title: String) -> void:
	end_title.text = title
	end_info.text = "Trophies: %d / %d" % [GameState.trophies_collected, GameState.trophies_total]
	for child in summary_row.get_children():
		child.queue_free()
	for id in GameState.RESOURCE_DEFS:
		var icon := TextureRect.new()
		icon.texture = GameState.get_resource_icon(id)
		icon.custom_minimum_size = Vector2(16, 16)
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
