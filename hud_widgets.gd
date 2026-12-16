class_name HudWidgets
extends RefCounted
## Виджеты HUD (сетка 640x360, scale 2), все в стиле UIKit:
##   HeroPlate  — плашка героя слева сверху: портрет в медальоне, полоса HP, золото, зелья [Q].
##   StatusCard — карточка под часами: в хабе — взнос (сколько накоплено из нужного),
##                в лесу — враги и зачищенные комнаты.
##   LootFeed   — лента подобранного лута слева снизу («+3 Slime Gel»), сама гаснет.
##   Vignette   — красные края экрана при низком HP.

const ICON := "res://Assets/Pixel Art Icon Pack - RPG/"


## Двойная рамка панели HUD: тёмный контур + коричневая окантовка внутри, полупрозрачный фон.
static func frame(parent: Control, rect: Rect2, alpha: float = 0.92) -> Panel:
	var outer := UIKit.panel(Color(UIKit.C_PANEL, alpha), UIKit.C_INK, 2)
	outer.position = rect.position
	outer.size = rect.size
	parent.add_child(outer)
	var inner := UIKit.panel(Color(0, 0, 0, 0), Color(UIKit.C_BORDER, 0.9), 1)
	inner.position = Vector2(2, 2)
	inner.size = rect.size - Vector2(4, 4)
	outer.add_child(inner)
	var shine := ColorRect.new()
	shine.color = Color(1, 1, 1, 0.05)
	shine.position = Vector2(3, 3)
	shine.size = Vector2(rect.size.x - 6, 1)
	shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(shine)
	return outer


static func text_width(text: String, size_px: int) -> float:
	return ceilf(UIKit.font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PixelLabel.px(size_px)).x / 2.0)


# =====================================================================================
## Плашка героя: портрет в медальоне, длинная полоса HP (насечки по единицам здоровья,
## след урона, вспышка лечения), под ней лента с золотом и зельями [Q].
## Рамка полосы и медальон — пиксель-арт tools/gen_hud_art.py (Sprites/UI).
class HeroPlate extends Control:
	const MIN_W := 164.0      # = ширине трекера задания под плашкой (QuestTracker.W)
	const H := 42.0
	const BAR_POS := Vector2(18, 5)     # по центру медальона (26x26)
	const BAR_SIZE := Vector2(132, 16)
	const ROW_Y := 24.0        # строка золота и зелий
	const RIBBON_X := 14.0
	const GOLD_X := 45.0
	var _ribbon: _Ribbon
	var _bar: HpBar
	var _portrait: TextureRect
	var _hp_text: PixelLabel
	var _coin: TextureRect
	var _gold: PixelLabel
	var _potion: TextureRect
	var _potions: PixelLabel
	var _key: Panel
	var _gold_value: int = -1
	var _t: float = 0.0
	var _shake: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ribbon = _Ribbon.new()
		add_child(_ribbon)
		_bar = HpBar.new()
		_bar.position = BAR_POS
		_bar.size = BAR_SIZE
		add_child(_bar)
		_portrait = TextureRect.new()
		_portrait.texture = load("res://Sprites/UI/hud_portrait.png")
		_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_portrait.size = _portrait.texture.get_size()
		_portrait.pivot_offset = _portrait.size * 0.5
		add_child(_portrait)
		_hp_text = UIKit.label("", 16, UIKit.C_TEXT)
		_hp_text.position = BAR_POS + Vector2(BAR_SIZE.x + 3, 3)
		_hp_text.size = Vector2(44, 10)
		add_child(_hp_text)
		_coin = UIKit.icon(load(HudWidgets.ICON + "Misc/Golden Coin.png"), 16)
		_coin.position = Vector2(GOLD_X - 17, ROW_Y)
		add_child(_coin)
		_gold = UIKit.label("0g", 32, UIKit.C_GOLD)
		_gold.position = Vector2(GOLD_X, ROW_Y)
		_gold.size = Vector2(60, 16)
		add_child(_gold)
		_potion = UIKit.icon(GameState.get_resource_icon("potion"), 16)
		add_child(_potion)
		_potions = UIKit.label("0", 32, UIKit.C_TEXT)
		_potions.size = Vector2(20, 16)
		add_child(_potions)
		_key = UIKit.panel(UIKit.C_INK, UIKit.C_MUTED, 1)
		_key.size = Vector2(12, 12)
		add_child(_key)
		var q := UIKit.label("Q", 16, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		q.outline_px = 0
		q.size = Vector2(12, 12)
		_key.add_child(q)
		_layout()

	func _process(delta: float) -> void:
		_t += delta
		# Удар — портрет вздрагивает; при низком HP медальон тревожно пульсирует красным.
		_shake = maxf(0.0, _shake - delta * 4.0)
		_portrait.position = Vector2(roundf(sin(_t * 70.0) * 2.0 * _shake), 0)
		if _bar.is_low() and _shake <= 0.0:
			var k := 0.5 + 0.5 * sin(_t * 6.0)
			_portrait.self_modulate = Color.WHITE.lerp(Color(1.5, 0.7, 0.7), k * 0.6)
		else:
			_portrait.self_modulate = Color.WHITE

	func set_hp(hp: int, max_hp: int, animate: bool) -> void:
		var before := _bar.hp
		_bar.set_hp(hp, max_hp, animate)
		_hp_text.text = "%d/%d" % [hp, max_hp]
		_hp_text.modulate = UIKit.C_RED if _bar.is_low() else UIKit.C_TEXT
		if animate and hp != before:
			_portrait.modulate = Color(2.2, 0.6, 0.6) if hp < before else Color(0.8, 1.8, 0.8)
			create_tween().tween_property(_portrait, "modulate", Color.WHITE, 0.35)
			if hp < before:
				_shake = 1.0
		_layout()

	func set_gold(gold: int) -> void:
		var delta := gold - _gold_value if _gold_value >= 0 else 0
		_gold_value = gold
		_gold.text = "%dg" % gold
		if delta != 0:
			_gold.pivot_offset = Vector2(0, 8)
			_gold.scale = Vector2(1.25, 1.25)
			create_tween().tween_property(_gold, "scale", Vector2.ONE, 0.25)
			_coin.pivot_offset = Vector2(8, 8)
			_coin.scale = Vector2(1.3, 1.3)
			create_tween().tween_property(_coin, "scale", Vector2.ONE, 0.25)
			_float_text(("+%dg" if delta > 0 else "%dg") % delta, UIKit.C_GOLD if delta > 0 else UIKit.C_RED,
				Vector2(_ribbon.end_x + 4, ROW_Y + 2))
		_layout()

	func set_potions(n: int) -> void:
		var changed := _potions.text != str(n)
		_potions.text = str(n)
		_potions.modulate = UIKit.C_RED if n == 0 else UIKit.C_TEXT
		_potion.modulate = Color(1, 1, 1, 0.45) if n == 0 else Color.WHITE
		if changed and is_inside_tree():
			_potion.pivot_offset = Vector2(8, 8)
			_potion.scale = Vector2(1.4, 1.4)
			create_tween().tween_property(_potion, "scale", Vector2.ONE, 0.25)
		_layout()

	func _layout() -> void:
		if _ribbon == null:
			return
		var px := GOLD_X + HudWidgets.text_width(_gold.text, 32) + 8.0
		_potion.position = Vector2(px, ROW_Y)
		_potions.position = Vector2(px + 17, ROW_Y)
		var kx := px + 17 + HudWidgets.text_width(_potions.text, 32) + 4.0
		_key.position = Vector2(kx, ROW_Y + 2)
		_ribbon.end_x = kx + 18.0
		_ribbon.queue_redraw()
		var hp_w := BAR_POS.x + BAR_SIZE.x + 3.0 + HudWidgets.text_width(_hp_text.text, 16)
		size = Vector2(maxf(maxf(hp_w, _ribbon.end_x + 8.0), MIN_W), H)

	## Всплывающая цифра у золота («+25g»).
	func _float_text(text: String, color: Color, pos: Vector2) -> void:
		var l := UIKit.label(text, 16, color)
		l.position = pos + Vector2(0, 4)
		l.size = Vector2(70, 10)
		add_child(l)
		var t := create_tween().set_parallel()
		t.tween_property(l, "position:y", pos.y - 10, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		t.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
		t.chain().tween_callback(l.queue_free)


## Тёмная лента под золотом и зельями со скошенным правым концом.
class _Ribbon extends Control:
	var end_x: float = 120.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var y := HudWidgets.HeroPlate.ROW_Y
		var h := 16.0
		var x0 := HudWidgets.HeroPlate.RIBBON_X
		var pts := PackedVector2Array([Vector2(x0, y), Vector2(end_x, y), Vector2(end_x + 8, y + h * 0.5),
			Vector2(end_x, y + h), Vector2(x0, y + h)])
		draw_colored_polygon(pts, Color(UIKit.C_INK, 0.8))
		draw_rect(Rect2(x0, y, end_x - x0, 1), UIKit.C_BORDER)


## Полоса HP: дно, заливка полосами (блик сверху, тень снизу), насечки по единицам здоровья,
## светлый след потерянного HP, вспышка лечения; рамка (PNG) — поверх.
## Заливка идёт до самого острия: каждая строка обрезана по форме кончика (ROW_ENDS),
## при полном HP «карандаш» закрашен целиком.
class HpBar extends Control:
	## Окно заливки внутри рамки (как FILL_* в tools/gen_hud_art.py).
	const FILL := Rect2(3, 4, 126, 8)
	## Правая граница заливки по строкам окна (fill_row_ends() в генераторе).
	const ROW_ENDS := [126, 127, 128, 129, 129, 128, 127, 126]
	const BANDS := [0.45, 0.15, 0.15, 0.0, 0.0, 0.0, -0.2, -0.4]   # >0 светлее, <0 темнее
	const WELL := Color("180c12")
	var hp: int = 6
	var max_hp: int = 6
	var _fill: float = 6.0       # показанное HP (растёт плавно при лечении)
	var _trail: float = 6.0      # след урона
	var _heal_flash: float = 0.0
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var frame := TextureRect.new()
		frame.texture = load("res://Sprites/UI/hud_hp_frame.png")
		frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.size = frame.texture.get_size()
		add_child(frame)

	func is_low() -> bool:
		return hp > 0 and hp <= maxi(2, max_hp / 3)

	func set_hp(new_hp: int, new_max: int, animate: bool) -> void:
		var lost := new_hp < hp
		var healed := new_hp > hp
		hp = new_hp
		max_hp = maxi(1, new_max)
		if not animate:
			_fill = hp
			_trail = hp
		elif lost:
			_fill = hp
			var t := create_tween()
			t.tween_interval(0.3)
			t.tween_property(self, "_trail", float(hp), 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		elif healed:
			_trail = hp
			create_tween().tween_property(self, "_fill", float(hp), 0.35).set_trans(Tween.TRANS_QUAD) 				.set_ease(Tween.EASE_OUT)
			_heal_flash = 1.0
			create_tween().tween_property(self, "_heal_flash", 0.0, 0.6)
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	## x правого края заливки для значения v (по всей длине, до острия).
	func _x(v: float) -> float:
		return FILL.position.x + roundf(FILL.size.x * clampf(v / max_hp, 0.0, 1.0))

	## Отрезок строки i от x0 до x1, обрезанный по форме острия.
	func _row(i: int, x0: float, x1: float, c: Color) -> void:
		var end := minf(x1, float(ROW_ENDS[i]))
		if end > x0:
			draw_rect(Rect2(x0, FILL.position.y + i, end - x0, 1), c)

	func _draw() -> void:
		var x0 := FILL.position.x
		var rows := ROW_ENDS.size()
		for i in rows:
			_row(i, x0, float(ROW_ENDS[i]), WELL)
		var xf := _x(_fill)
		var xt := _x(_trail)
		# След урона: светлый, тает, догоняя заливку.
		if xt > xf:
			for i in rows:
				_row(i, xf, xt, Color(1.0, 0.93, 0.84))
		if xf > x0:
			var base := UIKit.C_RED
			if is_low():
				base = base.lerp(Color(1.0, 0.6, 0.55), (0.5 + 0.5 * sin(_t * 6.0)) * 0.5)
			if _heal_flash > 0.0:
				base = base.lerp(UIKit.C_GREEN, _heal_flash)
			for i in rows:
				var k: float = BANDS[i]
				_row(i, x0, xf, base.lightened(k) if k >= 0.0 else base.darkened(-k))
			# Блик бежит по полосе.
			var sweep := fposmod(_t * 0.35, 1.6) - 0.3
			var sx := x0 + roundf(FILL.size.x * sweep)
			if sx > x0 and sx < xf - 3:
				for i in [1, 2]:
					_row(i, sx, sx + 3, Color(1, 1, 1, 0.35))
			# Светлая кромка на краю заливки (не на самом острие — там рамка).
			if xf < FILL.end.x:
				for i in rows:
					_row(i, xf - 1, xf, base.lightened(0.5))
		# Насечки по единицам здоровья.
		for n in range(1, max_hp):
			var x := _x(n)
			var on := x < xf
			for i in range(1, rows - 1):
				_row(i, x, x + 1, Color(UIKit.C_INK, 0.85) if on else Color(1, 1, 1, 0.06))


# =====================================================================================
## Карточка под часами. mode: "debt" (хаб) или "forest".
class StatusCard extends Control:
	const W := 116.0          # = ширине часов над карточкой (DayClock)
	const H := 40.0
	var mode: String = "debt"
	var _title: PixelLabel
	var _right: PixelLabel
	var _value: PixelLabel
	var _icon: TextureRect
	var _bar: Bar
	var _urgent: bool = false
	var _t: float = 0.0

	func _ready() -> void:
		name = "StatusCard"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size = Vector2(W, H)
		HudWidgets.frame(self, Rect2(Vector2.ZERO, size))
		_icon = UIKit.icon(null, 16)
		_icon.position = Vector2(4, 2)
		add_child(_icon)
		_title = UIKit.label("", 16, UIKit.C_TAN)
		_title.position = Vector2(22, 5)
		_title.size = Vector2(W - 66, 10)
		add_child(_title)
		_right = UIKit.label("", 16, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		_right.position = Vector2(W - 46, 5)
		_right.size = Vector2(40, 10)
		add_child(_right)
		_bar = Bar.new()
		_bar.position = Vector2(6, 17)
		_bar.size = Vector2(W - 12, 8)
		add_child(_bar)
		_value = UIKit.label("", 16, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		_value.position = Vector2(4, 27)
		_value.size = Vector2(W - 8, 10)
		add_child(_value)

	func _process(delta: float) -> void:
		_t += delta
		_right.modulate.a = (0.55 + 0.45 * absf(sin(_t * 4.0))) if _urgent else 1.0

	func show_debt() -> void:
		mode = "debt"
		_icon.texture = load(HudWidgets.ICON + "Misc/Scroll.png")
		var due := GameState.current_due()
		var left := GameState.runs_until_deadline()
		if GameState.debt_total <= 0:
			_title.text = "DEBT PAID"
			_title.modulate = UIKit.C_GREEN
			_right.text = ""
			_bar.ratio = 1.0
			_bar.color = UIKit.C_GREEN
			_value.text = "You are free!"
			_urgent = false
			return
		_title.text = "DUE %dg" % due
		_title.modulate = UIKit.C_GOLD
		_urgent = left <= 1 or GameState.overdue
		_right.text = "TODAY" if left <= 1 else "%d days" % left
		_right.modulate = UIKit.C_RED if _urgent else UIKit.C_TEXT
		_bar.ratio = clampf(float(GameState.gold) / maxf(1.0, due), 0.0, 1.0)
		_bar.color = UIKit.C_GREEN if GameState.gold >= due else UIKit.C_GOLD
		_value.text = "Ready to pay!" if GameState.gold >= due else "%d / %dg saved" % [GameState.gold, due]
		_value.modulate = UIKit.C_GREEN if GameState.gold >= due else UIKit.C_TEXT
		_bar.queue_redraw()

	func show_forest(alive: int, rooms_cleared: int, rooms_total: int) -> void:
		mode = "forest"
		_icon.texture = load(HudWidgets.ICON + "Monster Part/Skull.png")
		_urgent = false
		if alive <= 0 and rooms_total > 0:
			_title.text = "CLEARED"
			_title.modulate = UIKit.C_GREEN
			_right.text = ""
		else:
			_title.text = "%d foes" % alive
			_title.modulate = UIKit.C_TEXT
			_right.text = "left"
			_right.modulate = UIKit.C_MUTED
		_bar.ratio = float(rooms_cleared) / maxf(1.0, rooms_total)
		_bar.color = UIKit.C_GREEN if rooms_cleared >= rooms_total and rooms_total > 0 else UIKit.C_ORANGE
		_value.text = "Rooms %d / %d" % [rooms_cleared, rooms_total]
		_value.modulate = UIKit.C_TEXT
		_bar.queue_redraw()

	func pulse() -> void:
		pivot_offset = size * 0.5
		scale = Vector2(1.08, 1.08)
		create_tween().tween_property(self, "scale", Vector2.ONE, 0.2)


class Bar extends Control:
	var ratio: float = 0.0
	var color: Color = UIKit.C_GOLD
	var _shown: float = -1.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if _shown < 0.0:
			_shown = ratio
		if absf(_shown - ratio) > 0.002:
			_shown = move_toward(_shown, ratio, delta * 1.5)
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UIKit.C_INK)
		draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), UIKit.C_PANEL_2.darkened(0.3))
		var w := floorf((size.x - 2) * clampf(maxf(_shown, 0.0), 0.0, 1.0))
		if w > 0:
			draw_rect(Rect2(1, 1, w, size.y - 2), color)
			draw_rect(Rect2(1, 1, w, 2), color.lightened(0.35))
			draw_rect(Rect2(1, size.y - 2, w, 1), color.darkened(0.3))
		for i in range(1, 4):
			draw_rect(Rect2(1 + (size.x - 2) * i / 4.0, 1, 1, size.y - 2), Color(UIKit.C_INK, 0.4))


# =====================================================================================
## Лента подобранного лута: строки растут снизу вверх, одинаковые предметы складываются.
class LootFeed extends Control:
	const ROW := Vector2(156, 20)
	const LIFE := 2.6
	const MAX_ROWS := 5
	var _rows: Array = []   # {id, amount, node, label, total, life}

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func push(id: String, amount: int, icon: Texture2D, item_name: String, total: int, color: Color) -> void:
		for r: Dictionary in _rows:
			if r["id"] == id:
				r["amount"] += amount
				r["life"] = LIFE
				r["label"].text = "+%d %s" % [r["amount"], item_name]
				r["total"].text = "x%d" % total
				var n: Control = r["node"]
				n.pivot_offset = ROW * 0.5
				n.scale = Vector2(1.08, 1.08)
				create_tween().tween_property(n, "scale", Vector2.ONE, 0.15)
				return
		var node := HudWidgets.frame(self, Rect2(Vector2(-ROW.x, 0), ROW), 0.85)
		var strip := ColorRect.new()
		strip.color = color
		strip.position = Vector2(2, 2)
		strip.size = Vector2(2, ROW.y - 4)
		node.add_child(strip)
		var ic := UIKit.icon(icon, 16)
		ic.position = Vector2(7, 2)
		node.add_child(ic)
		var l := UIKit.label("+%d %s" % [amount, item_name], 16, color)
		l.position = Vector2(26, 5)
		l.size = Vector2(ROW.x - 66, 10)
		node.add_child(l)
		var tl := UIKit.label("x%d" % total, 16, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		tl.position = Vector2(ROW.x - 40, 5)
		tl.size = Vector2(34, 10)
		node.add_child(tl)
		_rows.push_front({"id": id, "amount": amount, "node": node, "label": l, "total": tl, "life": LIFE})
		create_tween().tween_property(node, "position:x", 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		while _rows.size() > MAX_ROWS:
			(_rows.pop_back()["node"] as Node).queue_free()
		_relayout()

	func _relayout() -> void:
		for i in _rows.size():
			var n: Control = _rows[i]["node"]
			create_tween().tween_property(n, "position:y", -(i + 1) * (ROW.y + 2), 0.12)

	func _process(delta: float) -> void:
		var changed := false
		for i in range(_rows.size() - 1, -1, -1):
			var r: Dictionary = _rows[i]
			r["life"] -= delta
			var n: Control = r["node"]
			n.modulate.a = clampf(r["life"] / 0.4, 0.0, 1.0)
			if r["life"] <= 0.0:
				n.queue_free()
				_rows.remove_at(i)
				changed = true
		if changed:
			_relayout()


# =====================================================================================
## Красные края экрана, пульсируют при низком HP.
class Vignette extends TextureRect:
	var active: bool = false
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var g := Gradient.new()
		g.set_color(0, Color(0.6, 0, 0.05, 0.0))
		g.set_color(1, Color(0.6, 0, 0.05, 0.75))
		g.add_point(0.55, Color(0.6, 0, 0.05, 0.0))
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.05, 0.5)
		tex.width = 128
		tex.height = 72
		texture = tex
		expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		stretch_mode = TextureRect.STRETCH_SCALE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		modulate.a = 0.0

	func _process(delta: float) -> void:
		_t += delta
		var target := (0.55 + 0.45 * sin(_t * 5.0)) if active else 0.0
		modulate.a = move_toward(modulate.a, target, delta * 3.0)
