class_name QuestBoardUI
extends CanvasLayer
## Окно доски объявлений: на пробковой подложке приколоты листки-задания (пергамент, кнопка,
## звёзды сложности, заказчик, цель, награда). Клик — выбрать листок, двойной клик или кнопка —
## взять задание. Взятый листок получает штамп ACCEPTED, портал в хабе загорается.
## Окно показывает/прячет hub.gd (через panel), сюда приходят только нажатия.
## Вёрстка 640x360, scale = 2.

signal accept_requested(index: int)
signal abandon_requested
signal meditate_requested
signal close_requested

const UI_SCALE := 2.0
const WIN := Rect2(40, 22, 560, 316)
const NOTE_SIZE := Vector2(162, 176)
const WOOD := Color("7a4a2c")
const WOOD_DARK := Color("4a2a1c")
const CORK := Color("6b4128")
const CORK_DOT := Color("5a3420")
const STAMP_RED := Color(0.78, 0.16, 0.16)

var panel: Control
var _notes: Array = []          # QuestNote
var _selected: int = -1
var _header_info: PixelLabel
var _header_day: PixelLabel
var _status: PixelLabel
var _info_lines: Array[PixelLabel] = []
var _main_button: PixelButton
var _main_action: String = ""


func _ready() -> void:
	layer = 21
	scale = Vector2(UI_SCALE, UI_SCALE)
	var root := Control.new()
	root.theme = UIKit.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size = Vector2(640, 360)
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(root)
	_build(root)
	panel.hide()
	GameState.quest_changed.connect(refresh)


func _build(root: Control) -> void:
	panel = Panel.new()
	panel.position = WIN.position
	panel.size = WIN.size
	var frame := UIKit.box(WOOD, WOOD_DARK, 3)
	frame.shadow_color = Color(0, 0, 0, 0.45)
	frame.shadow_offset = Vector2(0, 4)
	frame.shadow_size = 1
	panel.add_theme_stylebox_override(&"panel", frame)
	root.add_child(panel)

	# Шапка-доска с заголовком.
	var header := UIKit.panel(WOOD_DARK, UIKit.C_INK, 2)
	header.position = Vector2(150, -10)
	header.size = Vector2(260, 30)
	panel.add_child(header)
	var title := UIKit.label("NOTICE BOARD", 32, UIKit.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	title.position = Vector2(0, 2)
	title.size = Vector2(260, 26)
	header.add_child(title)
	_header_info = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_PARCHMENT)
	_header_info.position = Vector2(12, 6)
	_header_info.size = Vector2(130, 12)
	panel.add_child(_header_info)
	_header_day = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_PARCHMENT, HORIZONTAL_ALIGNMENT_RIGHT)
	_header_day.position = Vector2(418, 6)
	_header_day.size = Vector2(130, 12)
	panel.add_child(_header_day)

	# Пробка.
	var cork := _Cork.new()
	cork.position = Vector2(10, 24)
	cork.size = Vector2(540, 200)
	panel.add_child(cork)

	for i in GameState.BOARD_SIZE:
		var note := QuestNote.new()
		note.index = i
		note.base_pos = Vector2(14 + i * 176, 12 + [4, 0, 8][i % 3])
		note.position = note.base_pos
		note.size = NOTE_SIZE
		note.pin_color = [UIKit.C_RED, UIKit.C_BLUE, UIKit.C_GREEN][i % 3]
		note.clicked.connect(_on_note_clicked)
		note.double_clicked.connect(_on_note_double_clicked)
		cork.add_child(note)
		_notes.append(note)

	# Низ: сводка по долгу + кнопки.
	var bottom := UIKit.panel(UIKit.C_PANEL, WOOD_DARK, 2)
	bottom.position = Vector2(10, 230)
	bottom.size = Vector2(540, 76)
	panel.add_child(bottom)
	for i in 3:
		var l := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_TEXT)
		l.position = Vector2(10, 5 + i * 13)
		l.size = Vector2(286, 12)
		bottom.add_child(l)
		_info_lines.append(l)
	_status = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_BLUE)
	_status.position = Vector2(10, 58)
	_status.size = Vector2(520, 12)
	bottom.add_child(_status)
	_main_button = UIKit.button("Take quest", 150, 24)
	_main_button.position = Vector2(300, 26)
	_main_button.pressed.connect(_on_main_pressed)
	bottom.add_child(_main_button)
	var close := UIKit.button("Close", 70, 24)
	close.position = Vector2(458, 26)
	close.pressed.connect(func() -> void: close_requested.emit())
	bottom.add_child(close)
	var hint := UIKit.label("Double click a note to take it", UIKit.TEXT_SMALL, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	hint.position = Vector2(300, 6)
	hint.size = Vector2(228, 12)
	bottom.add_child(hint)


## Обновить содержимое (вызывает hub при открытии и при изменении состояния).
func refresh() -> void:
	if panel == null:
		return
	var quests := GameState.get_board_quests()
	var available := GameState.can_start_run()
	# Особенность дня — в левом углу шапки (цветом самой особенности).
	var mod := GameState.day_mod_info()
	_header_info.text = "Today: %s" % mod["name"]
	_header_info.modulate = mod["color"]
	_header_day.text = "Day %d  %s  %s" % [GameState.day, GameState.phase_name(), GameState.clock_text()]
	if _selected >= 0 and (_selected >= quests.size() or (quests[_selected]["taken"] and not _is_active(_selected))):
		_selected = -1
	if _selected < 0:
		for i in quests.size():
			if _is_active(i) or (available and not quests[i]["taken"]):
				_selected = i
				break
	for i in _notes.size():
		var note: QuestNote = _notes[i]
		note.visible = i < quests.size()
		if not note.visible:
			continue
		var q: Dictionary = quests[i]
		var stamp := ""
		if _is_active(i):
			stamp = "ACCEPTED"
		elif q["taken"]:
			stamp = "TAKEN"
		note.set_quest(q, stamp, available or _is_active(i))
		note.selected = i == _selected
		note._update_lift()

	var due := GameState.current_due()
	_info_lines[0].text = "Debt left: %dg    Due: %dg by day %d" % [GameState.debt_total, due, GameState.deadline_day]
	_info_lines[1].text = "Gold: %dg    Loot value: %dg" % [GameState.gold, GameState.get_loot_value()]
	_info_lines[2].text = "Potions: %d/%d    Blade Lv%d  Armor Lv%d" % [GameState.potions, GameState.POTION_MAX,
		GameState.upgrade_levels.get("blade", 0), GameState.upgrade_levels.get("armor", 0)]

	var blocked := GameState.contract_block_reason()
	if GameState.quest_state == GameState.QuestState.ACCEPTED:
		_main_action = "abandon"
		_main_button.label_text = "Abandon quest"
		_main_button.disabled = false
		_status.text = "Quest taken! Walk into the glowing portal (west)."
		_status.modulate = UIKit.C_GREEN
	elif available:
		_main_action = "accept"
		_main_button.label_text = "Take quest"
		_main_button.disabled = _selected < 0 or quests[_selected]["taken"]
		if GameState.runs_until_deadline() <= 1:
			_status.text = "Last day to pay %dg!" % due
			_status.modulate = UIKit.C_RED
		elif GameState.potions == 0:
			_status.text = "No potions! The merchant sells them."
			_status.modulate = UIKit.C_ORANGE
		else:
			if GameState.board_has_boss():
				_status.text = "WANTED: the Stone Golem awaits in the ancient ruins!"
				_status.modulate = UIKit.C_RED
			else:
				_status.text = "%s: %s" % [mod["name"], mod["desc"]]
				_status.modulate = mod["color"]
	else:
		_main_action = "meditate"
		_main_button.label_text = "Meditate [N]"
		_main_button.disabled = not GameState.can_meditate()
		_status.text = blocked
		_status.modulate = UIKit.C_GREEN if GameState.debt_total <= 0 else UIKit.C_ORANGE


func _is_active(i: int) -> bool:
	return GameState.quest_state == GameState.QuestState.ACCEPTED and GameState.board_quests.size() > i \
		and GameState.board_quests[i]["taken"] and GameState.active_quest.get("id", "") == GameState.board_quests[i]["id"]


func _on_note_clicked(i: int) -> void:
	_selected = i
	refresh()


func _on_note_double_clicked(i: int) -> void:
	_selected = i
	if GameState.can_start_run():
		_accept(i)


func _on_main_pressed() -> void:
	match _main_action:
		"accept":
			_accept(_selected)
		"abandon":
			abandon_requested.emit()
		"meditate":
			meditate_requested.emit()


func _accept(i: int) -> void:
	if i < 0 or i >= _notes.size():
		return
	accept_requested.emit(i)
	if GameState.quest_state == GameState.QuestState.ACCEPTED:
		(_notes[i] as QuestNote).play_stamp()


# --- Пробковая подложка ----------------------------------------------------------------

class _Cork extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("4a2a1c"))
		draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), QuestBoardUI.CORK)
		# Детерминированная «крошка» пробки.
		var rng := RandomNumberGenerator.new()
		rng.seed = 1337
		for i in 520:
			var p := Vector2(rng.randi_range(3, int(size.x) - 5), rng.randi_range(3, int(size.y) - 5))
			draw_rect(Rect2(p, Vector2(1 + rng.randi() % 2, 1)), QuestBoardUI.CORK_DOT if i % 3 else Color("7d4e30"))


# --- Листок с заданием -----------------------------------------------------------------

class QuestNote extends Control:
	signal clicked(index: int)
	signal double_clicked(index: int)

	const PAPER := Color("e6deca")
	const PAPER_SHADE := Color("c9b994")
	const PAPER_EDGE := Color("a88f68")
	const INK := Color("25131a")
	const INK_SOFT := Color("6b4a3a")

	var index: int = 0
	var base_pos: Vector2
	var pin_color: Color = Color.RED
	var selected: bool = false
	var stamp: String = ""
	var stamp_scale: float = 1.0
	var _stars: int = 1
	var _tier: int = 0
	var _hover: bool = false
	var _badge: QuestBoardUI.TierBadge
	var _icon: TextureRect
	var _title: PixelLabel
	var _client: PixelLabel
	var _goal: PixelLabel
	var _desc: PixelLabel
	var _reward: PixelLabel
	var _coin: TextureRect
	var _potion: TextureRect
	var _stamp_layer: Control

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void: _hover = true; _update_lift())
		mouse_exited.connect(func() -> void: _hover = false; _update_lift())
		_icon = UIKit.icon(null, 32)
		_icon.position = Vector2(10, 14)
		add_child(_icon)
		_title = UIKit.ink_label("", UIKit.TEXT_SMALL, INK)
		_title.position = Vector2(48, 14)
		add_child(_title)
		_client = UIKit.ink_label("", UIKit.TEXT_SMALL, INK_SOFT)
		_client.position = Vector2(10, 52)
		add_child(_client)
		_badge = QuestBoardUI.TierBadge.new()
		_badge.position = Vector2(79, 35)
		add_child(_badge)
		_goal = UIKit.ink_label("", UIKit.TEXT_SMALL, Color("8a2a1a"))
		_goal.position = Vector2(10, 69)
		add_child(_goal)
		_desc = UIKit.ink_label("", UIKit.TEXT_SMALL, INK_SOFT)
		_desc.position = Vector2(10, 92)
		add_child(_desc)
		_coin = UIKit.icon(load("res://Assets/Pixel Art Icon Pack - RPG/Misc/Golden Coin.png"), 16)
		_coin.position = Vector2(10, 150)
		add_child(_coin)
		_reward = UIKit.ink_label("", UIKit.TEXT_SMALL, INK)
		_reward.position = Vector2(30, 152)
		add_child(_reward)
		_potion = UIKit.icon(GameState.get_resource_icon("potion"), 16)
		_potion.position = Vector2(136, 150)
		add_child(_potion)
		# Штамп — отдельный верхний слой, поверх текста листка.
		_stamp_layer = Control.new()
		_stamp_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stamp_layer.size = NOTE_SIZE
		_stamp_layer.draw.connect(_draw_stamp)
		add_child(_stamp_layer)

	func set_quest(q: Dictionary, stamp_text: String, usable: bool) -> void:
		_icon.texture = GameState.quest_icon(q)
		_title.text = UIKit.wrap(String(q["title"]), UIKit.TEXT_SMALL, 104)
		_client.text = "from " + String(q.get("client", "someone"))
		_goal.text = UIKit.wrap(GameState.quest_goal_text(q), UIKit.TEXT_SMALL, 142)
		_desc.text = UIKit.wrap(String(q.get("desc", "")), UIKit.TEXT_SMALL, 142)
		var pots := int(q.get("potions", 0))
		_reward.text = "Reward: %dg%s" % [int(q["gold"]), "  +%d" % pots if pots > 1 else ""]
		_potion.visible = pots > 0
		_stars = int(q.get("stars", 1))
		_tier = int(q.get("tier", _stars - 1))
		_badge.set_tier(GameState.TIER_NAMES[_tier], GameState.TIER_COLORS[clampi(_tier, 0, 3)])
		for c in [_title, _client, _goal, _desc, _reward]:
			c.size = Vector2(150, 40)
		# Описание идёт сразу под целью: цель может занять 1–2 строки.
		_desc.position.y = _goal.position.y + 11.0 * (_goal.text.count("
") + 1) + 6.0
		if stamp_text != stamp:
			stamp = stamp_text
		modulate = Color.WHITE if usable or stamp == "ACCEPTED" else Color(0.72, 0.68, 0.66)

	func play_stamp() -> void:
		stamp = "ACCEPTED"
		stamp_scale = 2.6
		var t := create_tween()
		t.tween_property(self, "stamp_scale", 1.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t.parallel().tween_method(func(_v: float) -> void: _stamp_layer.queue_redraw(), 0.0, 1.0, 0.25)
		# Листок «вздрагивает» от удара штампа.
		var shake := create_tween()
		for k in 4:
			shake.tween_property(self, "position", base_pos + Vector2(randf_range(-2, 2), randf_range(-1, 2)), 0.03)
		shake.tween_property(self, "position", base_pos, 0.05)

	func _update_lift() -> void:
		var lift := -4.0 if _hover or selected else 0.0
		create_tween().tween_property(self, "position", base_pos + Vector2(0, lift), 0.08)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		var mb := event as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.double_click:
				double_clicked.emit(index)
			else:
				clicked.emit(index)
			accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		# Тень листка на пробке.
		draw_rect(Rect2(Vector2(3, 4), size), Color(0, 0, 0, 0.35))
		if selected:
			draw_rect(r.grow(2), UIKit.C_GOLD)
		var boss := _tier == GameState.Tier.BOSS
		draw_rect(r, Color("7a1a1a") if boss else PAPER_EDGE)
		draw_rect(r.grow(-1), Color("e9cdb0") if boss else PAPER)
		if boss:
			# WANTED-плакат: двойная красная рамка и «кровавые» уголки.
			draw_rect(r.grow(-4), Color(0.55, 0.1, 0.1, 0.8), false, 1.0)
			for c: Vector2 in [Vector2(4, 4), Vector2(size.x - 9, 4), Vector2(4, size.y - 9)]:
				draw_rect(Rect2(c, Vector2(5, 5)), Color(0.55, 0.1, 0.1, 0.8))
		# Пожелтевший низ и загнутый уголок.
		draw_rect(Rect2(1, size.y - 6, size.x - 2, 5), PAPER_SHADE)
		draw_colored_polygon(PackedVector2Array([Vector2(size.x - 12, size.y), Vector2(size.x, size.y - 12),
			Vector2(size.x, size.y)]), Color("5a3420"))
		draw_colored_polygon(PackedVector2Array([Vector2(size.x - 12, size.y), Vector2(size.x - 12, size.y - 12),
			Vector2(size.x, size.y - 12)]), PAPER_SHADE.darkened(0.1))
		# Разделитель и строка награды.
		draw_rect(Rect2(10, 64, size.x - 20, 1), Color(INK_SOFT, 0.5))
		draw_rect(Rect2(10, 145, size.x - 20, 1), Color(INK_SOFT, 0.5))
		UIKit.draw_stars(self, Vector2(48, 38), _stars, 3,
			Color("b02020") if _tier == GameState.Tier.BOSS else Color("d1851e"), Color(INK_SOFT, 0.25))
		# Кнопка-гвоздик.
		var pin := Vector2(size.x * 0.5, 4)
		draw_rect(Rect2(pin + Vector2(-4, -3), Vector2(8, 7)), INK)
		draw_rect(Rect2(pin + Vector2(-3, -2), Vector2(6, 5)), pin_color)
		draw_rect(Rect2(pin + Vector2(-2, -2), Vector2(2, 2)), Color(1, 1, 1, 0.7))
		if _stamp_layer:
			_stamp_layer.queue_redraw()

	func _draw_stamp() -> void:
		if stamp == "":
			return
		var c := _stamp_layer
		var f := UIKit.font()
		var col := QuestBoardUI.STAMP_RED if stamp == "ACCEPTED" else Color(0.35, 0.3, 0.3)
		col.a = 0.9
		var center := Vector2(size.x * 0.5, size.y * 0.6)
		c.draw_set_transform(center, -0.2, Vector2(stamp_scale, stamp_scale))
		var w := f.get_string_size(stamp, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var box := Rect2(-w * 0.5 - 7, -15, w + 14, 22)
		c.draw_rect(box, Color(PAPER, 0.55))
		c.draw_rect(box, col, false, 2.0)
		c.draw_rect(box.grow(-3), col, false, 1.0)
		c.draw_string(f, Vector2(-w * 0.5, 3), stamp, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, col)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Ярлык сложности на листке (EASY / MEDIUM / HARD / BOSS): пиксельная «бирка» цвета тира.
## Рамка и текст рисуются вместе в экранных пикселях (как PixelLabel), поэтому текст всегда
## ровно по центру плашки, а края совпадают с пиксельной сеткой при любом масштабе окна.
class TierBadge extends Control:
	const FS := 20                     # экранные px (2x сетки Fusion Pixel)
	const PAD := Vector2(8, 5)
	var _text: String = ""
	var _color: Color = Color.WHITE

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func set_tier(text: String, color: Color) -> void:
		_text = text
		_color = color
		queue_redraw()

	func _draw() -> void:
		if _text == "":
			return
		var k := get_global_transform_with_canvas().get_scale().x
		k = k if k > 0.001 else 1.0
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0 / k, 1.0 / k))
		var f := UIKit.font()
		var cap := ceilf(FS * PixelLabel.CAP_EM)
		var tw := ceilf(f.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FS).x)
		var w := tw + PAD.x * 2.0
		var h := cap + PAD.y * 2.0
		var ink := Color("25131a")
		# Тень, контур, заливка, блик сверху и затемнение снизу — как кнопки UI-кита.
		draw_rect(Rect2(2, 2, w, h), Color(0, 0, 0, 0.3))
		draw_rect(Rect2(0, 0, w, h), ink)
		draw_rect(Rect2(2, 2, w - 4, h - 4), _color)
		draw_rect(Rect2(2, 2, w - 4, 2), _color.lightened(0.3))
		draw_rect(Rect2(2, h - 4, w - 4, 2), _color.darkened(0.3))
		var pos := Vector2(PAD.x, PAD.y + cap)
		draw_string_outline(f, pos, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, FS, 4, _color.darkened(0.55))
		draw_string(f, pos, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, FS, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
