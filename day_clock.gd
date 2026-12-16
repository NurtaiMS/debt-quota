class_name DayClock
extends Control
## Пиксельный циферблат суток для HUD (правый верхний угол; HUD — сетка 640x360, scale 2).
## Колесо из 16 сегментов, раскрашенных по фазам (утро / день / вечер / ночь): прошедшая
## часть суток притушена, текущий сегмент подсвечен; светлая стрелка показывает время,
## в центре — номер дня шрифтом 3x5. Рядом PixelLabel: «DAY N» и «фаза + часы».
## Картинка циферблата рисуется попиксельно в Image (34x34) и выводится 1:1 по сетке HUD —
## никакого сглаживания. Перерисовка — только когда стрелка сдвигается на «шаг» или
## меняется день/фаза.

const N := 34                       # размер циферблата в HUD-пикселях
const SEGMENTS := 16
const HAND_STEPS := 128             # шагов стрелки за сутки (~3.75 c на шаг)
const PAD := 4.0
## Ширина колонки текста справа от циферблата («Evening 21:00» шрифтом 20px — 67 ед.).
const TEXT_W := 70.0
const FRAME := preload("res://Assets/UI/Game UI Pixel Art/1 Frames/Frame1.png")

const C_OUTLINE := Color8(40, 22, 30)
const C_FACE := Color8(28, 23, 42)
const C_HAND := Color8(255, 244, 214)
const C_DIGIT := Color8(255, 236, 200)
const C_DIGIT_SHADOW := Color8(12, 8, 18)

## Цифры 3x5 (по строкам, 1 — пиксель).
const DIGITS := [
	["111", "101", "101", "101", "111"], ["010", "110", "010", "010", "111"],
	["111", "001", "111", "100", "111"], ["111", "001", "111", "001", "111"],
	["101", "101", "111", "001", "001"], ["111", "100", "111", "001", "111"],
	["111", "100", "111", "101", "111"], ["111", "001", "010", "010", "010"],
	["111", "101", "111", "101", "111"], ["111", "101", "111", "001", "111"],
]

var _dial: TextureRect
var _tex: ImageTexture
var _day_label: PixelLabel
var _info_label: PixelLabel
var _last_key: int = -1


func _ready() -> void:
	name = "DayClock"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	size = Vector2(PAD + N + 4 + TEXT_W + PAD, N + PAD * 2)
	# Рамка в общем стиле HUD (HudWidgets / UIKit).
	HudWidgets.frame(self, Rect2(Vector2.ZERO, size))

	_dial = TextureRect.new()
	_dial.position = Vector2(PAD, PAD)
	_dial.size = Vector2(N, N)
	_dial.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_dial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dial)

	_day_label = PixelLabel.new()
	_day_label.font_size_px = 32
	_day_label.modulate = UIKit.C_GOLD
	_day_label.position = Vector2(PAD + N + 4, PAD + 1)
	_day_label.size = Vector2(TEXT_W, 18)
	add_child(_day_label)
	_info_label = PixelLabel.new()
	_info_label.font_size_px = 16
	_info_label.position = Vector2(PAD + N + 4, PAD + 22)
	_info_label.size = Vector2(TEXT_W, 11)
	add_child(_info_label)

	GameState.day_time_changed.connect(_refresh.unbind(1))
	GameState.day_changed.connect(_on_day_changed.unbind(1))
	GameState.phase_changed.connect(_on_phase_changed.unbind(1))
	_refresh()


## Ставит виджет в правый верхний угол родителя (Root HUD).
func place_top_right(margin: float = 4.0) -> void:
	var w := (get_parent() as Control).size.x if get_parent() is Control else 640.0
	position = Vector2(w - margin - size.x, margin)


func _refresh() -> void:
	var t := GameState.time_of_day
	var key := floori(t * HAND_STEPS) + GameState.day * 1000 + int(GameState.phase) * 100000
	_day_label.text = "DAY %d" % GameState.day
	_info_label.text = "%s %s" % [GameState.phase_name(), GameState.clock_text()]
	_info_label.modulate = GameState.PHASE_COLORS[GameState.phase]
	if key == _last_key:
		return
	_last_key = key
	var img := _render(t, GameState.day)
	if _tex == null:
		_tex = ImageTexture.create_from_image(img)
		_dial.texture = _tex
	else:
		_tex.update(img)


func _on_day_changed() -> void:
	_last_key = -1
	_refresh()
	_pop()


func _on_phase_changed() -> void:
	_last_key = -1
	_refresh()
	_pop()


## Короткий «пульс» при смене фазы/дня.
func _pop() -> void:
	pivot_offset = size * 0.5
	scale = Vector2(1.15, 1.15)
	create_tween().tween_property(self, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _render(t: float, day: int) -> Image:
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var c := (N - 1) / 2.0
	var cur_seg := floori(t * SEGMENTS)
	for y in N:
		for x in N:
			var dx := x - c
			var dy := y - c
			var r := sqrt(dx * dx + dy * dy)
			if r > 16.6:
				continue
			if r > 15.6 or (r > 9.6 and r <= 10.6):
				img.set_pixel(x, y, C_OUTLINE)
				continue
			if r <= 9.6:
				img.set_pixel(x, y, C_FACE)
				continue
			# Кольцо сегментов: угол 0 — сверху, по часовой стрелке.
			var a := fposmod(atan2(dx, -dy) / TAU, 1.0)
			var seg := floori(a * SEGMENTS)
			var local := a * SEGMENTS - seg
			var mid := (seg + 0.5) / SEGMENTS
			var col: Color = GameState.PHASE_COLORS[GameState.phase_at(mid)]
			if r > 14.6:
				col = col.lightened(0.18)          # верхняя грань — объём
			elif r <= 11.6:
				col = col.darkened(0.3)
			if seg < cur_seg:
				col = col.darkened(0.45)           # прошедшая часть суток
			elif seg == cur_seg:
				col = col.lightened(0.25)
			if local < 0.14:
				col = col.darkened(0.65)           # шов между сегментами
			img.set_pixel(x, y, col)
	# Стрелка: от края циферблата до внешнего контура, с тёмной окантовкой.
	var th := t * TAU
	var hand: Array[Vector2i] = []
	var rr := 9.0
	while rr <= 16.0:
		var p := Vector2i(roundi(c + sin(th) * rr), roundi(c - cos(th) * rr))
		if not hand.has(p):
			hand.append(p)
		rr += 0.25
	for p in hand:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q := p + d
			if q.x >= 0 and q.y >= 0 and q.x < N and q.y < N and not hand.has(q) \
					and img.get_pixel(q.x, q.y).a > 0.0:
				img.set_pixel(q.x, q.y, C_OUTLINE)
	for p in hand:
		img.set_pixel(p.x, p.y, C_HAND)
	# Номер дня в центре (3x5, x2).
	_draw_number(img, str(day), int(c) + 1, int(c) + 1)
	return img


func _draw_number(img: Image, text: String, cx: int, cy: int) -> void:
	var s := 2 if text.length() <= 2 else 1
	var w := text.length() * 3 * s + (text.length() - 1) * s
	var x0 := cx - w / 2
	var y0 := cy - (5 * s) / 2
	for i in text.length():
		var g: Array = DIGITS[int(text[i])]
		for row in 5:
			for col in 3:
				if g[row][col] != "1":
					continue
				for sy in s:
					for sx in s:
						var px := x0 + i * (3 * s + s) + col * s + sx
						var py := y0 + row * s + sy
						if px + 1 < N and py + 1 < N:
							img.set_pixel(px + 1, py + 1, C_DIGIT_SHADOW)
						img.set_pixel(px, py, C_DIGIT)
