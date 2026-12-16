class_name InventoryUI
extends CanvasLayer
## Инвентарь (I / Tab, Esc — закрыть). Работает в хабе и в лесу; пока открыт — игра на паузе.
##  * HERO: живой портрет героя, слоты снаряжения (клинок, броня, пояс с зельями), характеристики.
##  * BAG: сетка 6x4 — перетаскивание меняет предметы местами, вкладки ALL/LOOT/GEAR, сортировка,
##    стоимость сумки по ценам скупщика. ПКМ по зелью — выпить.
##  * DETAILS: крупная иконка, редкость, описание, цена, сколько стоит вся стопка.
##  * ACTIVE QUEST: задание с доски и его прогресс в текущей вылазке.
## Вёрстка 640x360, scale = 2 (иконки 32x32 рисуются ровно 2x).

const UI_SCALE := 2.0
const WIN := Rect2(40, 20, 560, 320)
const COLS := 6
const ROWS := 4
const GAP := 4.0
const LOOT := ["stone_heart", "slime_gel", "mushroom", "wood", "trophy"]
const GEAR := ["potion"]
const ITEM_INFO := {
	"potion": {"name": "Health Potion", "rarity": "uncommon", "type": "Consumable",
		"desc": "Restores %d HP. Right click it here or press Q to drink."},
	"slime_gel": {"rarity": "common", "type": "Monster loot",
		"desc": "Sticky goo from forest slimes. Alchemists pay for it."},
	"mushroom": {"rarity": "common", "type": "Ingredient",
		"desc": "An angry mushroom. Still twitching. Great in stew."},
	"wood": {"rarity": "uncommon", "type": "Material",
		"desc": "A sturdy log chopped off a bush monster."},
	"trophy": {"rarity": "rare", "type": "Trophy",
		"desc": "A dragon egg found deep in the forest. Collectors adore it."},
	"stone_heart": {"rarity": "legendary", "type": "Boss trophy",
		"desc": "The still-warm core of the Stone Golem. The merchant takes it instead of a whole installment."},
}
const EQUIP := {
	"blade": {"icon": "res://Assets/Pixel Art Icon Pack - RPG/Weapon & Tool/Iron Sword.png",
		"name": "Iron Blade", "type": "Weapon", "desc": "Your trusty sword. Each upgrade adds +1 damage."},
	"armor": {"icon": "res://Assets/Pixel Art Icon Pack - RPG/Equipment/Leather Armor.png",
		"name": "Leather Armor", "type": "Armor", "desc": "Light armor. Each upgrade adds +2 max HP."},
	"belt": {"icon": "res://Assets/Pixel Art Icon Pack - RPG/Equipment/Belt.png",
		"name": "Potion Belt", "type": "Accessory", "desc": "Holds up to %d potions. Q drinks one."},
}
const LEVEL_RARITY := ["common", "uncommon", "rare", "epic"]

var _root: Control
var _dim: ColorRect
var _win: Panel
var _slots: Array[InventorySlot] = []
var _equip: Dictionary = {}          # blade/armor/belt -> InventorySlot
var _filter: String = "all"
var _tab_buttons: Dictionary = {}
var _selected: InventorySlot
var _hovered: InventorySlot
var _gold_label: PixelLabel
var _stat_labels: Dictionary = {}
var _value_label: PixelLabel
var _capacity_label: PixelLabel
var _portrait: TextureRect
var _portrait_t: float = 0.0
var _details: Dictionary = {}
var _quest: Dictionary = {}
var _is_open: bool = false


func _ready() -> void:
	layer = 30
	scale = Vector2(UI_SCALE, UI_SCALE)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_input_action()
	_root = Control.new()
	_root.theme = UIKit.theme()
	_root.size = Vector2(640, 360)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_root)
	_build()
	_root.hide()
	for sig: Signal in [GameState.resources_changed, GameState.gold_changed, GameState.potions_changed,
			GameState.trophy_coins_changed, GameState.upgrades_changed, GameState.inventory_layout_changed,
			GameState.quest_changed, GameState.debt_changed]:
		sig.connect(func(_a = null, _b = null, _c = null) -> void:
			if _is_open:
				refresh())


## Действие "inventory" (I / Tab) добавляется в карту ввода, если его нет в project.godot.
func _ensure_input_action() -> void:
	if InputMap.has_action(&"inventory"):
		return
	InputMap.add_action(&"inventory")
	for key in [KEY_I, KEY_TAB]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(&"inventory", ev)


# --- Вёрстка ------------------------------------------------------------------------------

func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.04, 0.02, 0.07, 0.6)
	_dim.size = _root.size
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	_win = Panel.new()
	_win.position = WIN.position
	_win.size = WIN.size
	var style := UIKit.box(UIKit.C_PANEL, UIKit.C_INK, 2)
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_offset = Vector2(0, 4)
	style.shadow_size = 1
	_win.add_theme_stylebox_override(&"panel", style)
	_root.add_child(_win)
	var inner := UIKit.panel(Color(0, 0, 0, 0), UIKit.C_BORDER, 2)
	inner.position = Vector2(2, 2)
	inner.size = WIN.size - Vector2(4, 4)
	_win.add_child(inner)

	_build_header()
	_build_hero()
	_build_bag()
	_build_details()
	_build_quest()


func _section(title: String, rect: Rect2) -> Panel:
	var p := UIKit.panel(UIKit.C_PANEL_2, UIKit.C_INK, 2)
	p.position = rect.position
	p.size = rect.size
	_win.add_child(p)
	if title != "":
		var bar := ColorRect.new()
		bar.color = Color(UIKit.C_INK, 0.55)
		bar.position = Vector2(2, 2)
		bar.size = Vector2(rect.size.x - 4, 12)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(bar)
		var l := UIKit.label(title, UIKit.TEXT_SMALL, UIKit.C_TAN)
		l.position = Vector2(6, 3)
		l.size = Vector2(rect.size.x - 12, 10)
		p.add_child(l)
	return p


func _build_header() -> void:
	var banner := TextureRect.new()
	banner.texture = load("res://Assets/UI/Game UI Pixel Art/1 Frames/Back3.png")
	banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner.stretch_mode = TextureRect.STRETCH_SCALE
	banner.position = Vector2(4, 4)
	banner.size = Vector2(WIN.size.x - 8, 26)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_win.add_child(banner)
	var bag := UIKit.icon(load("res://Assets/Pixel Art Icon Pack - RPG/Equipment/Bag.png"), 16)
	bag.position = Vector2(12, 9)
	_win.add_child(bag)
	var title := UIKit.label("INVENTORY", 32, UIKit.C_GOLD)
	title.position = Vector2(32, 5)
	title.size = Vector2(160, 22)
	_win.add_child(title)
	var coin := UIKit.icon(load("res://Assets/Pixel Art Icon Pack - RPG/Misc/Golden Coin.png"), 16)
	coin.position = Vector2(372, 9)
	_win.add_child(coin)
	_gold_label = UIKit.label("0g", 32, UIKit.C_GOLD)
	_gold_label.position = Vector2(392, 5)
	_gold_label.size = Vector2(80, 22)
	_win.add_child(_gold_label)
	var hint := UIKit.label("[I] close", UIKit.TEXT_SMALL, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	hint.position = Vector2(440, 11)
	hint.size = Vector2(80, 10)
	_win.add_child(hint)
	var close := UIKit.button("X", 22, 20)
	close.position = Vector2(WIN.size.x - 30, 7)
	close.pressed.connect(close_inventory)
	_win.add_child(close)


func _build_hero() -> void:
	var p := _section("HERO", Rect2(8, 34, 160, 278))
	var frame := UIKit.panel(UIKit.C_INK, UIKit.C_BORDER, 2)
	frame.position = Vector2(30, 18)
	frame.size = Vector2(100, 84)
	p.add_child(frame)
	var glow := ColorRect.new()
	glow.color = Color(UIKit.C_SLATE, 0.35)
	glow.position = Vector2(2, 50)
	glow.size = Vector2(96, 32)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(glow)
	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.position = Vector2(2, 2)
	_portrait.size = Vector2(96, 80)
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_portrait)

	var xs := [14.0, 62.0, 110.0]
	var ids := ["blade", "armor", "belt"]
	for i in 3:
		var slot := InventorySlot.new()
		slot.kind = "equip"
		slot.item_id = ids[i]
		slot.position = Vector2(xs[i], 108)
		slot.placeholder = load(EQUIP[ids[i]]["icon"])
		slot.hovered.connect(_on_slot_hovered)
		slot.unhovered.connect(_on_slot_unhovered)
		slot.clicked.connect(_on_slot_clicked)
		p.add_child(slot)
		_equip[ids[i]] = slot

	var rows := [
		["hp", "Misc/Heart.png", "Health"], ["dmg", "Weapon & Tool/Iron Sword.png", "Damage"],
		["debt", "Misc/Scroll.png", "Debt"], ["due", "Misc/Silver Coin.png", "Due"],
		["day", "Misc/Candle.png", "Day"], ["eggs", "Monster Part/Monster Egg.png", "Eggs"],
	]
	for i in rows.size():
		var y := 152.0 + i * 20.0
		var line := ColorRect.new()
		line.color = Color(UIKit.C_INK, 0.35 if i % 2 == 0 else 0.15)
		line.position = Vector2(6, y - 2)
		line.size = Vector2(148, 18)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(line)
		var ic := UIKit.icon(load(GameState.ICON_DIR + rows[i][1]), 16)
		ic.position = Vector2(8, y - 1)
		p.add_child(ic)
		var name_l := UIKit.label(rows[i][2], UIKit.TEXT_SMALL, UIKit.C_MUTED)
		name_l.position = Vector2(28, y + 2)
		name_l.size = Vector2(60, 10)
		p.add_child(name_l)
		var val := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		val.position = Vector2(70, y + 2)
		val.size = Vector2(80, 10)
		p.add_child(val)
		_stat_labels[rows[i][0]] = val


func _build_bag() -> void:
	var p := _section("", Rect2(174, 34, 248, 210))
	var tabs := [["all", "ALL"], ["loot", "LOOT"], ["gear", "GEAR"]]
	for i in tabs.size():
		var b := UIKit.button(tabs[i][1], 50, 18)
		b.position = Vector2(6 + i * 54, 5)
		b.pressed.connect(_set_filter.bind(tabs[i][0]))
		p.add_child(b)
		_tab_buttons[tabs[i][0]] = b
	var sort := UIKit.button("Sort", 54, 18)
	sort.position = Vector2(188, 5)
	sort.pressed.connect(func() -> void:
		GameState.sort_inventory()
		for s in _slots:
			if s.has_item():
				s.pop())
	p.add_child(sort)

	var grid_origin := Vector2(6, 28)
	for i in COLS * ROWS:
		var slot := InventorySlot.new()
		slot.index = i
		slot.position = grid_origin + Vector2(i % COLS, i / COLS) * (InventorySlot.SIZE + GAP)
		slot.hovered.connect(_on_slot_hovered)
		slot.unhovered.connect(_on_slot_unhovered)
		slot.clicked.connect(_on_slot_clicked)
		slot.used.connect(_on_slot_used)
		slot.swap_requested.connect(_on_swap)
		p.add_child(slot)
		_slots.append(slot)

	var sep := ColorRect.new()
	sep.color = Color(UIKit.C_INK, 0.6)
	sep.position = Vector2(6, 188)
	sep.size = Vector2(236, 1)
	p.add_child(sep)
	var coin := UIKit.icon(load("res://Assets/Pixel Art Icon Pack - RPG/Misc/Golden Coin.png"), 16)
	coin.position = Vector2(6, 191)
	p.add_child(coin)
	_value_label = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_GOLD)
	_value_label.position = Vector2(26, 194)
	_value_label.size = Vector2(120, 10)
	p.add_child(_value_label)
	_capacity_label = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_capacity_label.position = Vector2(140, 194)
	_capacity_label.size = Vector2(100, 10)
	p.add_child(_capacity_label)


func _build_details() -> void:
	var p := _section("DETAILS", Rect2(428, 34, 124, 278))
	var frame := InventorySlot.new()
	frame.kind = "equip"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = Vector2(26, 20)
	frame.size = Vector2(72, 72)
	frame.custom_minimum_size = Vector2(72, 72)
	p.add_child(frame)
	var big := UIKit.icon(null, 64)
	big.position = Vector2(30, 24)
	p.add_child(big)
	var name_l := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	name_l.position = Vector2(4, 98)
	name_l.size = Vector2(116, 10)
	p.add_child(name_l)
	var rarity := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	rarity.position = Vector2(4, 110)
	rarity.size = Vector2(116, 10)
	p.add_child(rarity)
	var desc := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_PARCHMENT)
	desc.align_top = true
	desc.position = Vector2(8, 128)
	desc.size = Vector2(110, 60)
	p.add_child(desc)
	var stats := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_TEXT)
	stats.align_top = true
	stats.position = Vector2(8, 200)
	stats.size = Vector2(110, 40)
	p.add_child(stats)
	var action := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_GREEN)
	action.align_top = true
	action.position = Vector2(8, 252)
	action.size = Vector2(110, 20)
	p.add_child(action)
	_details = {"frame": frame, "icon": big, "name": name_l, "rarity": rarity, "desc": desc,
		"stats": stats, "action": action}


func _build_quest() -> void:
	var p := _section("ACTIVE QUEST", Rect2(174, 248, 248, 64))
	var ic := UIKit.icon(null, 32)
	ic.position = Vector2(6, 22)
	p.add_child(ic)
	var title := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_GOLD)
	title.position = Vector2(44, 17)
	title.size = Vector2(196, 11)
	p.add_child(title)
	var goal := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_TEXT)
	goal.position = Vector2(44, 30)
	goal.size = Vector2(196, 11)
	p.add_child(goal)
	var bar := _QuestBar.new()
	bar.position = Vector2(44, 47)
	bar.size = Vector2(150, 10)
	p.add_child(bar)
	var count := UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	count.position = Vector2(196, 45)
	count.size = Vector2(46, 10)
	p.add_child(count)
	_quest = {"icon": ic, "title": title, "goal": goal, "bar": bar, "count": count}


# --- Открытие / закрытие ------------------------------------------------------------------

func is_open() -> bool:
	return _is_open


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"inventory") and not event.is_echo():
		if _is_open:
			close_inventory()
		else:
			open_inventory()
		get_viewport().set_input_as_handled()
	elif _is_open and event.is_action_pressed(&"ui_cancel"):
		close_inventory()
		get_viewport().set_input_as_handled()


func _can_open() -> bool:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or GameState.is_game_over or GameState.is_run_finishing():
		return false
	if player.has_method("is_controls_enabled") and not player.is_controls_enabled():
		return false   # открыто окно/диалог/телепорт
	return not player.has_method("is_alive") or player.is_alive()


func open_inventory() -> void:
	if _is_open or not _can_open():
		return
	_is_open = true
	get_tree().paused = true
	_selected = null
	_hovered = null
	refresh()
	_root.show()
	_win.pivot_offset = _win.size * 0.5
	_win.scale = Vector2(0.9, 0.9)
	_win.modulate.a = 0.0
	_dim.modulate.a = 0.0
	var t := create_tween().set_parallel()
	t.tween_property(_win, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(_win, "modulate:a", 1.0, 0.1)
	t.tween_property(_dim, "modulate:a", 1.0, 0.15)
	# Ячейки «выпрыгивают» волной.
	for i in _slots.size():
		var s := _slots[i]
		s.pivot_offset = s.size * 0.5
		s.scale = Vector2(0.6, 0.6)
		t.tween_property(s, "scale", Vector2.ONE, 0.18).set_delay(0.02 * (i % COLS + i / COLS)) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func close_inventory() -> void:
	if not _is_open:
		return
	_is_open = false
	var t := create_tween().set_parallel()
	t.tween_property(_win, "scale", Vector2(0.94, 0.94), 0.08)
	t.tween_property(_win, "modulate:a", 0.0, 0.08)
	t.tween_property(_dim, "modulate:a", 0.0, 0.1)
	await t.finished
	if not _is_open:
		_root.hide()
		get_tree().paused = false


func _exit_tree() -> void:
	if _is_open:
		get_tree().paused = false


func _process(delta: float) -> void:
	if not _is_open:
		return
	_portrait_t += delta
	var player := get_tree().get_first_node_in_group("player")
	var sprite := player.get("animated_sprite") as AnimatedSprite2D if player else null
	if sprite and sprite.sprite_frames and sprite.sprite_frames.has_animation(&"idle_down"):
		var frames := sprite.sprite_frames
		var n := frames.get_frame_count(&"idle_down")
		var fps := maxf(frames.get_animation_speed(&"idle_down"), 1.0)
		# Крупный план: центр кадра 96x80 (48x40) в 2x.
		var src := frames.get_frame_texture(&"idle_down", int(_portrait_t * fps) % n)
		var atlas := _portrait.texture as AtlasTexture
		if atlas == null:
			atlas = AtlasTexture.new()
			_portrait.texture = atlas
		var base := src as AtlasTexture
		atlas.atlas = base.atlas if base else src
		var origin := base.region.position if base else Vector2.ZERO
		atlas.region = Rect2(origin + Vector2(24, 18), Vector2(48, 40))
	if GameState.has_active_quest():
		_refresh_quest()


# --- Обновление ------------------------------------------------------------------------------

func refresh() -> void:
	_gold_label.text = "%dg" % GameState.gold
	var layout := GameState.get_inventory_layout()
	var used := 0
	for i in _slots.size():
		var id: String = layout[i] if i < layout.size() else ""
		var slot := _slots[i]
		if id == "":
			slot.set_item("", 0, null, UIKit.C_BORDER)
		else:
			used += 1
			slot.set_item(id, GameState.get_inventory_count(id), _item_icon(id), _rarity_color(id))
		slot.dimmed = id != "" and not _passes_filter(id)
		slot.selected = slot == _selected
		slot.queue_redraw()
	_value_label.text = "Bag value: %dg" % GameState.get_loot_value()
	_capacity_label.text = "Slots %d/%d" % [used, _slots.size()]
	for f: String in _tab_buttons:
		(_tab_buttons[f] as PixelButton).modulate = Color.WHITE if f == _filter else Color(0.6, 0.55, 0.55)

	var blade: int = GameState.upgrade_levels.get("blade", 0)
	var armor: int = GameState.upgrade_levels.get("armor", 0)
	_equip["blade"].set_item("blade", 1, load(EQUIP["blade"]["icon"]), _level_color(blade), "Lv%d" % (blade + 1))
	_equip["armor"].set_item("armor", 1, load(EQUIP["armor"]["icon"]), _level_color(armor), "Lv%d" % (armor + 1))
	_equip["belt"].set_item("belt", 1, GameState.get_resource_icon("potion"), _rarity_color("potion"),
		"%d/%d" % [GameState.potions, GameState.POTION_MAX])
	for id: String in _equip:
		_equip[id].selected = _equip[id] == _selected

	var player := get_tree().get_first_node_in_group("player")
	var hp: int = player.get("hp") if player else GameState.player_max_hp()
	var max_hp: int = player.get("max_hp") if player else GameState.player_max_hp()
	_stat_labels["hp"].text = "%d/%d" % [hp, max_hp]
	_stat_labels["hp"].modulate = UIKit.C_RED if hp <= max_hp / 3 else UIKit.C_TEXT
	_stat_labels["dmg"].text = str(GameState.player_damage())
	_stat_labels["debt"].text = "%dg" % GameState.debt_total
	_stat_labels["due"].text = "%dg d%d" % [GameState.current_due(), GameState.deadline_day]
	_stat_labels["due"].modulate = UIKit.C_RED if GameState.runs_until_deadline() <= 1 else UIKit.C_TEXT
	_stat_labels["day"].text = "%d  %s" % [GameState.day, GameState.clock_text()]
	_stat_labels["eggs"].text = "x%d" % GameState.trophy_coins
	_refresh_details()
	_refresh_quest()


func _refresh_details() -> void:
	var slot := _hovered if _hovered and _hovered.has_item() else _selected
	var d := _details
	if slot == null or not slot.has_item():
		d["icon"].texture = null
		d["frame"].set_item("", 0, null, UIKit.C_BORDER)
		d["name"].text = ""
		d["rarity"].text = ""
		d["desc"].text = UIKit.wrap("Hover or click an item to see its details.\n\nDrag items to rearrange them.", UIKit.TEXT_SMALL, 108)
		d["desc"].modulate = UIKit.C_MUTED
		d["stats"].text = ""
		d["action"].text = ""
		return
	var id := slot.item_id
	d["icon"].texture = slot.icon
	d["frame"].set_item(id, 1, null, slot.rarity_color)
	d["desc"].modulate = UIKit.C_PARCHMENT
	if slot.kind == "equip":
		var lvl := 0 if id == "belt" else int(GameState.upgrade_levels.get(id, 0))
		var info: Dictionary = EQUIP[id]
		d["name"].text = info["name"]
		d["name"].modulate = slot.rarity_color
		d["rarity"].text = "%s - %s" % [info["type"], "Lv%d" % (lvl + 1) if id != "belt" else "Gear"]
		var text := String(info["desc"])
		if id == "belt":
			text = text % GameState.POTION_MAX
		d["desc"].text = UIKit.wrap(text, UIKit.TEXT_SMALL, 108)
		match id:
			"blade":
				var cost := GameState.upgrade_cost("blade")
				d["stats"].text = "Damage: %d\nNext: %s" % [GameState.player_damage(), "%dg" % cost if cost >= 0 else "MAX"]
			"armor":
				var cost := GameState.upgrade_cost("armor")
				d["stats"].text = "Max HP: %d\nNext: %s" % [GameState.player_max_hp(), "%dg" % cost if cost >= 0 else "MAX"]
			"belt":
				d["stats"].text = "Potions: %d/%d\nHeal: +%d HP" % [GameState.potions, GameState.POTION_MAX, GameState.POTION_HEAL]
		d["action"].text = UIKit.wrap("Upgrade at the merchant", UIKit.TEXT_SMALL, 108) if id != "belt" else "Q: drink potion"
		return
	var item: Dictionary = ITEM_INFO.get(id, {})
	var rar: String = item.get("rarity", "common")
	d["name"].text = _item_name(id)
	d["name"].modulate = UIKit.RARITY[rar]["color"]
	d["rarity"].text = "%s %s" % [UIKit.RARITY[rar]["name"], item.get("type", "")]
	var desc := String(item.get("desc", ""))
	if id == "potion":
		desc = desc % GameState.POTION_HEAL
	d["desc"].text = UIKit.wrap(desc, UIKit.TEXT_SMALL, 108)
	var n := GameState.get_inventory_count(id)
	if id == "potion":
		d["stats"].text = "Carried: %d/%d\nShop price: %dg" % [n, GameState.POTION_MAX, GameState.POTION_PRICE]
		d["action"].text = "RMB: drink"
	else:
		var price := GameState.get_sell_price(id)
		d["stats"].text = "In bag: x%d\nSell: %dg each\nWorth: %dg" % [n, price, n * price]
		d["action"].text = UIKit.wrap("Sell it to the merchant", UIKit.TEXT_SMALL, 108)
		d["action"].modulate = UIKit.C_GOLD


func _refresh_quest() -> void:
	var q := GameState.active_quest
	var bar: _QuestBar = _quest["bar"]
	if q.is_empty():
		_quest["icon"].texture = load("res://Assets/Pixel Art Icon Pack - RPG/Misc/Scroll.png")
		_quest["icon"].modulate = Color(1, 1, 1, 0.4)
		_quest["title"].text = "No active quest"
		_quest["title"].modulate = UIKit.C_MUTED
		_quest["goal"].text = "Visit the notice board."
		_quest["count"].text = ""
		bar.visible = false
		return
	_quest["icon"].texture = GameState.quest_icon(q)
	_quest["icon"].modulate = Color.WHITE
	_quest["title"].text = String(q["title"])
	_quest["title"].modulate = UIKit.C_GOLD
	var amount := int(q.get("amount", 1))
	bar.visible = true
	if GameState.quest_state == GameState.QuestState.ACCEPTED:
		_quest["goal"].text = "Enter the portal to begin!"
		_quest["count"].text = "0/%d" % amount
		bar.ratio = 0.0
	else:
		var prog := mini(GameState.quest_progress(), amount)
		var done := prog >= amount
		_quest["goal"].text = "Done! Return via a portal." if done else GameState.quest_goal_text(q)
		_quest["goal"].modulate = UIKit.C_GREEN if done else UIKit.C_TEXT
		_quest["count"].text = "%d/%d" % [prog, amount]
		bar.ratio = float(prog) / amount
	bar.queue_redraw()


# --- Ввод -----------------------------------------------------------------------------

func _set_filter(f: String) -> void:
	_filter = f
	refresh()


func _passes_filter(id: String) -> bool:
	match _filter:
		"loot":
			return id in LOOT
		"gear":
			return id in GEAR
	return true


func _on_slot_hovered(slot: InventorySlot) -> void:
	_hovered = slot
	_refresh_details()


func _on_slot_unhovered(slot: InventorySlot) -> void:
	if _hovered == slot:
		_hovered = null
		_refresh_details()


func _on_slot_clicked(slot: InventorySlot) -> void:
	_selected = slot if slot.has_item() and _selected != slot else null
	refresh()


func _on_slot_used(slot: InventorySlot) -> void:
	if slot.item_id != "potion":
		return
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("heal"):
		return
	if int(player.get("hp")) >= int(player.get("max_hp")):
		_flash(slot, UIKit.C_MUTED)
		return
	if GameState.use_potion():
		player.heal(GameState.POTION_HEAL)
		_flash(slot, UIKit.C_GREEN)
		refresh()


func _on_swap(from_index: int, to_index: int) -> void:
	GameState.swap_inventory_slots(from_index, to_index)
	if to_index >= 0 and to_index < _slots.size():
		_selected = _slots[to_index]
		_slots[to_index].pop()
	refresh()


func _flash(slot: Control, color: Color) -> void:
	slot.modulate = Color(color.r * 1.6, color.g * 1.6, color.b * 1.6)
	create_tween().tween_property(slot, "modulate", Color.WHITE, 0.3)


# --- Данные предметов --------------------------------------------------------------------

func _item_name(id: String) -> String:
	return ITEM_INFO.get(id, {}).get("name", GameState.get_item_name(id))


func _item_icon(id: String) -> Texture2D:
	return GameState.get_resource_icon("potion") if id == "potion" else GameState.get_item_icon(id)


func _rarity_color(id: String) -> Color:
	return UIKit.RARITY[ITEM_INFO.get(id, {}).get("rarity", "common")]["color"]


func _level_color(lvl: int) -> Color:
	return UIKit.RARITY[LEVEL_RARITY[clampi(lvl, 0, LEVEL_RARITY.size() - 1)]]["color"]


# --- Полоска прогресса задания ---------------------------------------------------------------

class _QuestBar extends Control:
	var ratio: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UIKit.C_INK)
		var w := floorf((size.x - 4) * clampf(ratio, 0.0, 1.0))
		var col := UIKit.C_GREEN if ratio >= 1.0 else UIKit.C_ORANGE
		draw_rect(Rect2(2, 2, w, size.y - 4), col)
		draw_rect(Rect2(2, 2, w, 2), col.lightened(0.35))
		# Деления по 10%.
		for i in range(1, 10):
			draw_rect(Rect2(2 + (size.x - 4) * i / 10.0, 2, 1, size.y - 4), Color(UIKit.C_INK, 0.35))
