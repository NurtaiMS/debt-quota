class_name RunEndScreen
extends CanvasLayer
## Экран конца вылазки (вместо старой панели-прямоугольника посреди экрана).
##   RunEndScreen.defeat(host, player, duration, lost)  — смерть: мир медленно темнеет, но вокруг
##     героя остаётся «пятно света», чтобы анимация смерти была видна; заголовок сверху,
##     потерянный лут снизу, полоса «возвращение в деревню» и плавное затемнение перед сменой сцены.
##   RunEndScreen.victory(host, duration, gained) — выход через портал: итог вылазки поверх
##     затемнения телепорта.
## Свёрстан в сетке 640x360 (scale 2), текст — PixelLabel в кратных 16 размерах (чёткий),
## никаких масштабных tween'ов на тексте — только прозрачность и сдвиг на целые пиксели.

const W := 640.0
const H := 360.0
const SHADE := Color(0.05, 0.01, 0.03)

var _defeat: bool = true
var _player: Node2D
var _duration: float = 4.0
var _items: Dictionary = {}
var _root: Control
var _shade: Shade
var _bar: ProgressLine


static func defeat(host: Node, player: Node2D, duration: float, lost: Dictionary) -> RunEndScreen:
	var s := RunEndScreen.new()
	s._defeat = true
	s._player = player
	s._duration = duration
	s._items = lost
	s.layer = 50                 # над HUD, под затемнением телепорта
	host.add_child(s)
	return s


static func victory(host: Node, duration: float, gained: Dictionary) -> RunEndScreen:
	var s := RunEndScreen.new()
	s._defeat = false
	s._duration = duration
	s._items = gained
	s.layer = 110                # поверх чёрного экрана телепорта (слой 100)
	host.add_child(s)
	return s


func _ready() -> void:
	scale = Vector2(2, 2)
	_root = Control.new()
	_root.size = Vector2(W, H)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_root.theme = UIKit.theme()
	add_child(_root)

	_shade = Shade.new()
	_shade.size = _root.size
	_shade.player = _player
	_shade.spotlight = _defeat
	_root.add_child(_shade)
	_play()


func _accent() -> Color:
	return UIKit.C_RED if _defeat else UIKit.C_GOLD


func _play() -> void:
	var accent := _accent()
	var title := UIKit.label("DEFEATED" if _defeat else "BACK HOME", 64, accent, HORIZONTAL_ALIGNMENT_CENTER)
	var sub := UIKit.label("Your strength fades..." if _defeat else "You made it through the portal.",
		32, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	var orn := Ornament.new()
	orn.color = accent
	var card := _build_card()
	var footer := UIKit.label("Dragged back to the village" if _defeat else "Arriving at the village",
		16, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_bar = ProgressLine.new()
	_bar.color = accent

	_place(title, Rect2(0, 40, W, 34))
	_place(orn, Rect2(W * 0.5 - 90, 80, 180, 7))
	_place(sub, Rect2(0, 90, W, 16))
	_place(footer, Rect2(0, 312, W, 10))
	_place(_bar, Rect2(W * 0.5 - 70, 326, 140, 3))
	for n: CanvasItem in [title, orn, sub, card, footer, _bar]:
		n.modulate.a = 0.0

	# Смерть: сначала даём досмотреть анимацию героя, мир темнеет постепенно.
	var t0 := 0.95 if _defeat else 0.15
	var t := create_tween().set_parallel()
	t.tween_property(_shade, "amount", 1.0, 1.4 if _defeat else 0.35) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_reveal(t, title, t0, 0.45, -8)
	t.tween_property(orn, "modulate:a", 1.0, 0.3).set_delay(t0 + 0.2)
	t.tween_property(orn, "grow", 1.0, 0.5).set_delay(t0 + 0.2) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_reveal(t, sub, t0 + 0.45, 0.4, -4)
	_reveal(t, card, t0 + 0.8, 0.35, 6)
	var bar_start := t0 + 1.0
	_reveal(t, footer, bar_start, 0.3, 0)
	t.tween_property(_bar, "modulate:a", 1.0, 0.3).set_delay(bar_start)
	var fade_at := maxf(bar_start + 0.6, _duration - 0.5)
	t.tween_property(_bar, "value", 1.0, fade_at - bar_start).set_delay(bar_start)
	# Иконки лута «выпрыгивают» по очереди.
	var i := 0
	for icon: Control in card.get_meta("icons", []):
		var y := icon.position.y
		icon.position.y = y - 5
		t.tween_property(icon, "position:y", y, 0.3).set_delay(t0 + 0.95 + i * 0.08) \
			.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		i += 1

	# Перед сменой сцены — в чёрный (хаб проявляется из чёрного).
	var black := ColorRect.new()
	black.color = Color(0, 0, 0, 0)
	black.size = _root.size
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(black)
	t.tween_property(black, "color:a", 1.0, 0.45).set_delay(fade_at)


func _reveal(t: Tween, node: Control, delay: float, time: float, dy: float) -> void:
	var y := node.position.y
	node.position.y = y + dy
	t.tween_property(node, "modulate:a", 1.0, time).set_delay(delay)
	if dy != 0:
		t.tween_property(node, "position:y", y, time).set_delay(delay) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position.round()
	node.size = rect.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(node)


## Плашка «что потеряно / что принесено»: заголовок и ряд иконок с количеством.
func _build_card() -> Control:
	const ICON := 16.0
	const GAP := 12.0
	var entries: Array = []
	var row_w := 0.0
	for id: String in _items:
		var n: int = _items[id]
		if n <= 0:
			continue
		var txt := ("-%d" if _defeat else "+%d") % n
		var tw := HudWidgets.text_width(txt, 32) + 4.0
		entries.append([id, txt, tw])
		row_w += ICON + 2.0 + tw
	row_w += GAP * maxf(0, entries.size() - 1)

	var header := "LOST IN THE FOREST" if _defeat else "BROUGHT HOME"
	var empty_txt := "Nothing was lost - lucky you." if _defeat else "Empty-handed this time."
	var inner_w := maxf(row_w, HudWidgets.text_width(header, 16) + 20.0)
	if entries.is_empty():
		inner_w = maxf(inner_w, HudWidgets.text_width(empty_txt, 32))
	var w := roundf(inner_w + 28.0)
	var h := 46.0
	var card := Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(card, Rect2((W - w) * 0.5, 248, w, h))
	HudWidgets.frame(card, Rect2(0, 0, w, h), 0.94)

	# Заголовок с тонкими линиями по бокам.
	var head := UIKit.label(header, 16, _accent(), HORIZONTAL_ALIGNMENT_CENTER)
	head.position = Vector2(0, 6)
	head.size = Vector2(w, 10)
	card.add_child(head)
	var hw := HudWidgets.text_width(header, 16)
	for side in [-1, 1]:
		var line := ColorRect.new()
		line.color = Color(_accent(), 0.45)
		line.size = Vector2(maxf(4.0, (w - hw) * 0.5 - 14.0), 1)
		line.position = Vector2(roundf(w * 0.5 + side * (hw * 0.5 + 5.0)) - (line.size.x if side < 0 else 0.0), 11)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(line)

	var icons: Array = []
	if entries.is_empty():
		var l := UIKit.label(empty_txt, 32, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		l.position = Vector2(0, 22)
		l.size = Vector2(w, 16)
		card.add_child(l)
	else:
		var x := roundf((w - row_w) * 0.5)
		var color := UIKit.C_RED if _defeat else UIKit.C_GREEN
		for e: Array in entries:
			var ic := UIKit.icon(GameState.get_item_icon(e[0]), ICON)
			ic.position = Vector2(x, 22)
			if _defeat:
				ic.modulate = Color(0.75, 0.7, 0.75)
			card.add_child(ic)
			icons.append(ic)
			var l := UIKit.label(e[1], 32, color)
			l.position = Vector2(x + ICON + 2.0, 22)
			l.size = Vector2(e[2], 16)
			card.add_child(l)
			x += ICON + 2.0 + float(e[2]) + GAP
	card.set_meta("icons", icons)
	return card


# =====================================================================================
## Затемнение мира. При смерти — с «пятном света» вокруг героя (следит за ним).
class Shade extends Control:
	var player: Node2D
	var spotlight: bool = true
	var amount: float = 0.0:
		set(v):
			amount = v
			queue_redraw()
	var _tex: GradientTexture2D

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var g := Gradient.new()
		g.set_color(0, Color(SHADE, 0.0))
		g.set_color(1, Color(SHADE, 1.0))
		g.add_point(0.45, Color(SHADE, 0.08))
		_tex = GradientTexture2D.new()
		_tex.gradient = g
		_tex.fill = GradientTexture2D.FILL_RADIAL
		_tex.fill_from = Vector2(0.5, 0.5)
		_tex.fill_to = Vector2(1.0, 0.5)
		_tex.width = 128
		_tex.height = 128

	func _process(_delta: float) -> void:
		if spotlight:
			queue_redraw()

	func _draw() -> void:
		var a := amount * (0.86 if spotlight else 0.92)
		if a <= 0.0:
			return
		var full := Rect2(Vector2.ZERO, size)
		if not spotlight or player == null or not is_instance_valid(player):
			draw_rect(full, Color(SHADE, a))
			return
		# Позиция героя на экране (в единицах вёрстки 640x360).
		var p := player.get_global_transform_with_canvas().origin + Vector2(0, 14)
		p /= get_global_transform_with_canvas().get_scale()
		# Круг света сжимается от всего экрана до ~85 px вокруг героя.
		var r := lerpf(520.0, 85.0, amount)
		var spot := Rect2(p - Vector2(r, r * 0.8), Vector2(r * 2.0, r * 1.6))
		var c := Color(1, 1, 1, a)
		draw_texture_rect(_tex, spot, false, c)
		var fill := Color(SHADE, a)
		draw_rect(Rect2(0, 0, size.x, maxf(0.0, spot.position.y)), fill)
		draw_rect(Rect2(0, spot.end.y, size.x, maxf(0.0, size.y - spot.end.y)), fill)
		draw_rect(Rect2(0, spot.position.y, maxf(0.0, spot.position.x), spot.size.y), fill)
		draw_rect(Rect2(spot.end.x, spot.position.y, maxf(0.0, size.x - spot.end.x), spot.size.y), fill)
		# Лёгкий красный оттенок снизу экрана.
		draw_rect(Rect2(0, size.y - 60, size.x, 60), Color(0.5, 0.0, 0.05, 0.12 * amount))


## Декоративная линия под заголовком: от центра в стороны, ромб посередине.
class Ornament extends Control:
	var color: Color = Color.WHITE
	var grow: float = 0.0:
		set(v):
			grow = v
			queue_redraw()

	func _draw() -> void:
		var cx := roundf(size.x * 0.5)
		var cy := 3.0
		var half := roundf((size.x * 0.5 - 6.0) * grow)
		if half > 0.0:
			draw_rect(Rect2(cx - 6 - half, cy, half, 1), Color(color, 0.8))
			draw_rect(Rect2(cx + 6, cy, half, 1), Color(color, 0.8))
			draw_rect(Rect2(cx - 6 - half, cy - 1, 2, 3), color)
			draw_rect(Rect2(cx + 4 + half, cy - 1, 2, 3), color)
		# Пиксельный ромб.
		for i in 4:
			draw_rect(Rect2(cx - i, cy - 3 + i, 1 + i * 2, 1), color)
			draw_rect(Rect2(cx - i, cy + 3 - i, 1 + i * 2, 1), color)


## Тонкая полоса прогресса до смены сцены.
class ProgressLine extends Control:
	var color: Color = Color.WHITE
	var value: float = 0.0:
		set(v):
			value = v
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(UIKit.C_INK, 0.85))
		draw_rect(Rect2(Vector2(1, 1), Vector2(size.x - 2, size.y - 2)), Color(UIKit.C_PANEL_2, 0.9))
		var w := roundf((size.x - 2) * clampf(value, 0.0, 1.0))
		if w > 0:
			draw_rect(Rect2(1, 1, w, size.y - 2), color)
