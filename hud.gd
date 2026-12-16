extends CanvasLayer
## HUD (сетка 640x360, scale 2 — одинаково в хабе и лесу).
##   Слева сверху  — плашка героя: портрет, полоса HP, золото, зелья [Q]; под ней трекер задания.
##   Справа сверху — колонка: часы суток -> карточка статуса (хаб: взнос и сколько накоплено;
##                   лес: враги и комнаты) -> миникарта (её добавляет level_1).
##   Слева снизу   — лента подобранного лута. Внизу по центру — подсказка-плашка.
##   Красная виньетка по краям при низком HP (в лесу).
## Ресурсы поштучно больше не висят на экране — они в инвентаре (I / Tab).
## hub_mode = true (в hub.tscn): карточка показывает долг, трофеи уровня не считаются.

@export var hub_mode: bool = false
## Подсказка «Day N. Leave by a portal before night» при входе на уровень (на арене — своя катсцена).
@export var show_intro_hint: bool = true

const ROOM_NAMES := {
	"R2": "Slime Hall", "R3": "Mushroom Grove", "R4": "Bush Crossing",
	"R5": "Portal Room", "R6": "Side Den", "R7": "Old Roots",
	"R8": "Deep Thicket", "R9": "Bramble Maze",
}
const MARGIN := 6.0

@onready var root: Control = $Root
@onready var hint_label: PixelLabel = %HintLabel

var inventory: InventoryUI
var _player: Node = null
var _plate: HudWidgets.HeroPlate
var _card: HudWidgets.StatusCard
var _clock: DayClock
var _feed: HudWidgets.LootFeed
var _vignette: HudWidgets.Vignette
var _tracker: QuestTracker
var _hint_bg: Panel
var _hint_tween: Tween
var _counts: Dictionary = {}       # для ленты лута: id -> прошлое количество
var _rooms_cleared: int = 0
var _rooms_total: int = 0
var _run_over: bool = false


func _ready() -> void:
	hint_label.hide()
	_build()

	GameState.trophies_changed.connect(_on_trophies_changed)
	GameState.level_completed.connect(_on_level_completed)
	GameState.enemies_changed.connect(_on_enemies_changed)
	GameState.rooms_changed.connect(_on_rooms_changed)
	GameState.room_cleared.connect(_on_room_cleared)
	GameState.resources_changed.connect(_on_resources_changed)
	GameState.gold_changed.connect(_on_gold_changed)
	GameState.debt_changed.connect(_refresh_card.unbind(3))
	GameState.day_changed.connect(_refresh_card.unbind(1))
	GameState.trophy_coins_changed.connect(_on_trophy_coins_changed)
	GameState.potions_changed.connect(_on_potions_changed)
	GameState.forest_cleared.connect(_on_forest_cleared)

	for id in GameState.RESOURCE_DEFS:
		_counts[id] = GameState.get_resource(id)
	_counts["potion"] = GameState.potions
	_counts["trophy_run"] = GameState.trophies_collected
	_plate.set_gold(GameState.gold)
	_plate.set_potions(GameState.potions)
	if hub_mode:
		_refresh_card()
	else:
		_rooms_cleared = GameState.get_rooms_cleared()
		_rooms_total = GameState.get_rooms_total()
		_on_enemies_changed(GameState.enemies_alive, GameState.enemies_total)

	_connect_world.call_deferred()
	_layout.call_deferred()
	if not hub_mode and show_intro_hint:
		_show_hint.call_deferred("Day %d. Leave by a portal before night - at night they get sealed!" % GameState.day, 4.0)


func _build() -> void:
	_vignette = HudWidgets.Vignette.new()
	_vignette.size = root.size
	root.add_child(_vignette)
	root.move_child(_vignette, 0)

	_plate = HudWidgets.HeroPlate.new()
	_plate.position = Vector2(MARGIN, MARGIN)
	root.add_child(_plate)

	_clock = DayClock.new()
	root.add_child(_clock)
	_clock.place_top_right(MARGIN)

	_card = HudWidgets.StatusCard.new()
	root.add_child(_card)
	_card.position = Vector2(root.size.x - MARGIN - HudWidgets.StatusCard.W, _clock.position.y + _clock.size.y + 3)
	# Карточка той же ширины, что часы (выравниваем по правому краю).
	_clock.position.x = root.size.x - MARGIN - _clock.size.x

	_feed = HudWidgets.LootFeed.new()
	_feed.position = Vector2(MARGIN, 286)
	root.add_child(_feed)

	# Плашка под подсказкой.
	_hint_bg = HudWidgets.frame(root, Rect2(0, 0, 100, 20), 0.9)
	_hint_bg.hide()
	root.move_child(_hint_bg, hint_label.get_index())

	_tracker = QuestTracker.new()
	add_child(_tracker)
	inventory = InventoryUI.new()
	add_child(inventory)


func _layout() -> void:
	if _tracker:
		_tracker.set_top((_plate.position.y + _plate.size.y) * scale.y)


func _connect_world() -> void:
	_player = get_tree().get_first_node_in_group("player")
	if _player:
		if _player.has_signal("health_changed"):
			_player.health_changed.connect(_on_health_changed)
		if _player.has_signal("died"):
			_player.died.connect(_on_player_died)
		if "hp" in _player and "max_hp" in _player:
			_plate.set_hp(_player.hp, _player.max_hp, false)
	for zone in get_tree().get_nodes_in_group("exit_zone"):
		if zone.has_signal("exit_blocked") and not zone.exit_blocked.is_connected(_on_exit_blocked):
			zone.exit_blocked.connect(_on_exit_blocked)
	_layout()


# --- Герой --------------------------------------------------------------------------

func _on_health_changed(hp: int, max_hp: int) -> void:
	_plate.set_hp(hp, max_hp, true)
	_vignette.active = not hub_mode and hp > 0 and hp <= maxi(2, max_hp / 3)
	_layout()


func _on_gold_changed(gold: int) -> void:
	_plate.set_gold(gold)
	_refresh_card()
	_layout()


func _on_potions_changed(count: int) -> void:
	var before: int = _counts.get("potion", count)
	_counts["potion"] = count
	_plate.set_potions(count)
	if count > before:
		_feed.push("potion", count - before, GameState.get_resource_icon("potion"), "Potion", count, UIKit.C_GREEN)
	_layout()


# --- Лут ------------------------------------------------------------------------------

func _on_resources_changed(resource_id: String, count: int) -> void:
	var before: int = _counts.get(resource_id, count)
	_counts[resource_id] = count
	if count > before and not hub_mode:
		var rarity: String = InventoryUI.ITEM_INFO.get(resource_id, {}).get("rarity", "common")
		_feed.push(resource_id, count - before, GameState.get_resource_icon(resource_id),
			GameState.get_item_name(resource_id), count, UIKit.RARITY[rarity]["color"])


func _on_trophies_changed(collected: int, _total: int) -> void:
	if hub_mode:
		return
	var before: int = _counts.get("trophy_run", collected)
	_counts["trophy_run"] = collected
	if collected > before:
		_feed.push("trophy", collected - before, GameState.get_item_icon("trophy"), "Dragon Egg",
			GameState.trophy_coins + collected, UIKit.C_BLUE)


func _on_trophy_coins_changed(_count: int) -> void:
	pass   # яйца видны в инвентаре


# --- Карточка статуса -----------------------------------------------------------------

func _refresh_card() -> void:
	if hub_mode:
		_card.show_debt()


func _on_enemies_changed(alive: int, _total: int) -> void:
	if hub_mode:
		return
	_card.show_forest(alive, _rooms_cleared, _rooms_total)


func _on_rooms_changed(cleared: int, total: int) -> void:
	_rooms_cleared = cleared
	_rooms_total = total
	_on_enemies_changed(GameState.enemies_alive, GameState.enemies_total)


func _on_room_cleared(room_id: String) -> void:
	if hub_mode:
		return
	_card.pulse()
	if not GameState.are_enemies_cleared():
		var room_name: String = ROOM_NAMES.get(room_id, room_id)
		_show_hint("%s cleared!  (%d/%d)" % [room_name, GameState.get_rooms_cleared(), GameState.get_rooms_total()])


func _on_forest_cleared(bonus: int) -> void:
	if hub_mode:
		return
	_card.pulse()
	_show_hint("Forest cleared! Contract bonus +%dg" % bonus, 3.0)


func _on_exit_blocked(message: String) -> void:
	_show_hint(message)


# --- Конец уровня ------------------------------------------------------------------------

func _on_level_completed() -> void:
	if _run_over:
		return
	_run_over = true
	_vignette.active = false
	# Итог показываем, когда телепорт уже погасил экран (~2.4с).
	const FX_TIME := 2.3
	await get_tree().create_timer(FX_TIME).timeout
	RunEndScreen.victory(self, GameState.RETURN_DELAY_WIN - FX_TIME, GameState.last_run_items)


func _on_player_died() -> void:
	if GameState.is_level_completed or hub_mode or _run_over:
		return
	_run_over = true
	_vignette.active = false
	hint_label.hide()
	_hint_bg.hide()
	# Отложенно: GameState к этому моменту уже посчитает потерянный лут.
	_show_defeat.call_deferred()


func _show_defeat() -> void:
	RunEndScreen.defeat(self, _player as Node2D, GameState.RETURN_DELAY_DEATH, GameState.last_run_items)


# --- Подсказки ---------------------------------------------------------------------------

## Публичная подсказка (используется хабом и лесом).
func show_hint(text: String, duration: float = 1.5) -> void:
	_show_hint(text, duration)


func _show_hint(text: String, duration: float = 1.5) -> void:
	hint_label.text = text
	var w := HudWidgets.text_width(text, 32) + 24.0
	_hint_bg.size = Vector2(w, 22)
	(_hint_bg.get_child(0) as Control).size = _hint_bg.size - Vector2(4, 4)
	(_hint_bg.get_child(1) as Control).size.x = w - 6
	_hint_bg.position = Vector2((root.size.x - w) * 0.5, hint_label.position.y - 3)
	for n: CanvasItem in [hint_label, _hint_bg]:
		n.modulate.a = 1.0
		n.show()
	_hint_bg.pivot_offset = _hint_bg.size * 0.5
	_hint_bg.scale = Vector2(1.06, 1.06)
	if _hint_tween:
		_hint_tween.kill()
	_hint_tween = create_tween()
	_hint_tween.tween_property(_hint_bg, "scale", Vector2.ONE, 0.12)
	_hint_tween.tween_interval(duration)
	_hint_tween.tween_property(hint_label, "modulate:a", 0.0, 0.5)
	_hint_tween.parallel().tween_property(_hint_bg, "modulate:a", 0.0, 0.5)
	_hint_tween.tween_callback(hint_label.hide)
	_hint_tween.tween_callback(_hint_bg.hide)
