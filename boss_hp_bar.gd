class_name BossHPBar
extends CanvasLayer
## Полоса HP босса вверху экрана — арт из Sprites/Golem_boss/Sprites/Golem_boss (hp bar).jpeg,
## восстановленный в родном разрешении 105x23 (boss_bar_frame.png: голова голема + рамка с пустым
## нутром). Заливку рисуем кодом по цветам оригинала (FILL_ROWS), поэтому она тянется на любую долю.
## Сверху того, что было в макете:
##  * светлый «след» урона догоняет заливку;  * вспышка и встряска при ударе;
##  * насечка 50% — порог ярости;  * имя босса и счётчик HP;
##  * в ярости заливка краснеет и пульсирует, глаза на голове разгораются, сыплются искры.
## Вёрстка — сетка 640x360 (CanvasLayer.scale = 2), арт x2 => 4 экранных пикселя на пиксель арта.

const UI_SCALE := 2.0
const ART := 2.0                                   # единиц вёрстки на пиксель арта
const FRAME_TEX := preload("res://Sprites/Golem_boss/Sprites/boss_bar_frame.png")
const ART_SIZE := Vector2(105, 23)
const FILL := Rect2(22, 11, 73, 7)                 # нутро полосы в пикселях арта
const EYES := [Vector2i(11, 10), Vector2i(19, 10)] # левый верхний пиксель каждого глаза (3x2 и 2x2)
## Цвета заливки по строкам (сверху вниз) — сняты с макета.
const FILL_ROWS := [Color8(229, 126, 34), Color8(219, 100, 8), Color8(219, 100, 8), Color8(208, 77, 0),
	Color8(208, 77, 0), Color8(208, 77, 0), Color8(200, 56, 0)]
const RAGE_ROWS := [Color8(255, 120, 80), Color8(236, 64, 40), Color8(236, 64, 40), Color8(214, 38, 28),
	Color8(214, 38, 28), Color8(214, 38, 28), Color8(176, 22, 22)]
const C_TRAIL := Color(1.0, 0.9, 0.66)
const C_NOTCH := Color8(20, 6, 5)

var _root: Control
var _canvas: _BarCanvas
var _name: PixelLabel
var _hp_label: PixelLabel
var _rage: PixelLabel
var _shown: bool = false
var _hp: int = 0
var _max_hp: int = 1


func _ready() -> void:
	layer = 12
	scale = Vector2(UI_SCALE, UI_SCALE)
	_root = Control.new()
	_root.theme = UIKit.theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_root.size = Vector2(640, 360)
	add_child(_root)
	_canvas = _BarCanvas.new()
	_canvas.size = ART_SIZE * ART
	_canvas.position = Vector2(_base_x(), -80)
	_root.add_child(_canvas)
	_name = UIKit.label("STONE GOLEM", 20, UIKit.C_TAN)
	_name.position = Vector2(FILL.position.x * ART, -2)
	_name.size = Vector2(110, 12)
	_canvas.add_child(_name)
	_rage = UIKit.label("ENRAGED", 20, Color(1.0, 0.45, 0.3), HORIZONTAL_ALIGNMENT_RIGHT)
	_rage.position = Vector2(_canvas.size.x - 92, -2)
	_rage.size = Vector2(80, 12)
	_rage.hide()
	_canvas.add_child(_rage)
	_hp_label = UIKit.label("", 16, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_hp_label.position = Vector2(FILL.position.x * ART, (FILL.end.y + 3) * ART)
	_hp_label.size = Vector2(FILL.size.x * ART, 11)
	_hp_label.modulate.a = 0.8
	_canvas.add_child(_hp_label)
	visible = false


func _base_x() -> float:
	return roundf((640.0 - ART_SIZE.x * ART) * 0.5)


func show_bar() -> void:
	if _shown:
		return
	_shown = true
	visible = true
	_canvas.ratio = 0.0
	_canvas.trail = 0.0
	var t := create_tween()
	t.tween_property(_canvas, "position:y", 12.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Полоса «наливается» при появлении — классика боссфайтов.
	t.tween_method(_fill_to, 0.0, float(_hp) / maxf(1.0, _max_hp), 0.9)


func _fill_to(v: float) -> void:
	_canvas.ratio = v
	_canvas.trail = v
	_canvas.queue_redraw()


func hide_bar(delay: float = 0.0) -> void:
	if not _shown:
		return
	_shown = false
	var t := create_tween()
	t.tween_interval(delay)
	t.tween_property(_canvas, "position:y", -80.0, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	t.tween_callback(hide)


func set_hp(hp: int, max_hp: int) -> void:
	_hp = hp
	_max_hp = maxi(1, max_hp)
	_hp_label.text = "%d / %d" % [hp, _max_hp]
	if not _shown:
		return       # значения запомнены — полоса нальётся до них в show_bar()
	var r := clampf(float(hp) / _max_hp, 0.0, 1.0)
	if r < _canvas.ratio:
		_canvas.hit = 1.0
		_shake()
	_canvas.ratio = r
	_canvas.queue_redraw()


func set_enraged(on: bool) -> void:
	_canvas.enraged = on
	_rage.visible = on
	_name.modulate = Color(1.0, 0.45, 0.3) if on else UIKit.C_TAN
	if on:
		var t := create_tween().set_loops(4)
		t.tween_property(_rage, "modulate:a", 0.3, 0.12)
		t.tween_property(_rage, "modulate:a", 1.0, 0.12)
	_canvas.queue_redraw()


func _shake() -> void:
	var t := create_tween()
	for i in 3:
		t.tween_property(_canvas, "position:x", _base_x() + randf_range(-2.0, 2.0), 0.03)
	t.tween_property(_canvas, "position:x", _base_x(), 0.03)


class _BarCanvas extends Control:
	var ratio: float = 1.0
	var trail: float = 1.0
	var hit: float = 0.0
	var enraged: bool = false
	var _t: float = 0.0
	var _embers: Array = []     # [x, y, life] в пикселях арта

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_t += delta
		if trail > ratio:
			trail = maxf(ratio, trail - delta * 0.35)
		elif trail < ratio:
			trail = ratio
		hit = maxf(0.0, hit - delta * 4.0)
		if enraged and ratio > 0.0 and randf() < delta * 10.0:
			var f := BossHPBar.FILL
			_embers.append([f.position.x + randf() * f.size.x * ratio, f.position.y, 1.0])
		var alive: Array = []
		for e: Array in _embers:
			e[1] -= delta * 9.0
			e[2] -= delta * 1.4
			if e[2] > 0.0:
				alive.append(e)
		_embers = alive
		queue_redraw()

	func _px(x: float, y: float, w: float, h: float, c: Color) -> void:
		var k := BossHPBar.ART
		draw_rect(Rect2(x * k, y * k, w * k, h * k), c)

	func _draw() -> void:
		var f := BossHPBar.FILL
		draw_texture_rect(BossHPBar.FRAME_TEX, Rect2(Vector2.ZERO, BossHPBar.ART_SIZE * BossHPBar.ART), false)
		# След урона.
		var tw := roundf(f.size.x * trail)
		if tw > 0.0:
			_px(f.position.x, f.position.y, tw, f.size.y, Color(BossHPBar.C_TRAIL, 0.85))
		# Заливка по строкам (градиент с макета), в ярости — красная и пульсирует.
		var fw := roundf(f.size.x * ratio)
		if fw > 0.0:
			var rows: Array = BossHPBar.RAGE_ROWS if enraged else BossHPBar.FILL_ROWS
			var pulse := (0.5 + 0.5 * sin(_t * 8.0)) * 0.18 if enraged else 0.0
			for i in rows.size():
				var c: Color = (rows[i] as Color).lightened(pulse).lerp(Color.WHITE, hit * 0.7)
				_px(f.position.x, f.position.y + i, fw, 1, c)
			# Бегущий блик по заливке.
			var gx := roundf(fmod(_t * 30.0, f.size.x + 20.0) - 10.0)
			if gx > 0.0 and gx < fw - 1:
				_px(f.position.x + gx, f.position.y, 1, f.size.y - 1, Color(1, 1, 1, 0.25))
		# Насечка 50% — порог ярости.
		_px(f.position.x + roundf(f.size.x * 0.5), f.position.y - 1, 1, f.size.y + 2, BossHPBar.C_NOTCH)
		# Искры над заливкой в ярости.
		for e: Array in _embers:
			_px(roundf(e[0]), roundf(e[1]), 1, 1, Color(1.0, 0.7, 0.3, e[2]))
		# Глаза на голове: в ярости разгораются, при ударе вспыхивают.
		var glow := (0.55 + 0.45 * sin(_t * 6.0)) if enraged else 0.0
		glow = maxf(glow, hit)
		if glow > 0.0:
			for i in BossHPBar.EYES.size():
				var eye: Vector2i = BossHPBar.EYES[i]
				var w := 3 if i == 0 else 2
				_px(eye.x - 1, eye.y - 1, w + 2, 4, Color(1.0, 0.45, 0.1, 0.35 * glow))
				_px(eye.x, eye.y, w, 2, Color(1.0, 0.95, 0.6, glow))
