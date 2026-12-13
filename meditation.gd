class_name Meditation
extends CanvasLayer
## Медитация героя (в духе Ведьмака 3): [N] — открыть циферблат на 24 часа, выбрать час пробуждения
## (мышь над циферблатом, колесо, A/D или стрелки), E / Enter / клик — медитировать, Esc — отмена.
## Во время медитации время мира быстро проматывается (свет суток, часы HUD), вокруг героя —
## аура и искры, камера чуть приближается. Esc во время медитации — прервать на текущем часе.
## Переход через 06:00 — полноценный новый день (GameState.advance_clock).
## Герой опускается на колени и закрывает глаза, дышит; когда наступает выбранный час (или Esc),
## открывает глаза и встаёт — только после этого возвращается управление (сигнал finished).
## Кадры: Sprites/Adventurer/STYLED/MEDITATE/meditate_down.png (tools/gen_meditation_art.py).
## Вёрстка 640x360, scale = 2. Ввод передаёт хаб через handle_input().

signal started
signal finished(hours: float, new_day: bool)
signal cancelled

const UI_SCALE := 2.0
## Циферблат слева от центра — герой (в центре экрана) с аурой остаётся на виду.
const CENTER := Vector2(124, 162)
const RADIUS := 70.0
## Реальная длительность медитации: секунд на игровой час (с ограничениями).
const SEC_PER_HOUR := 0.2
const MIN_DURATION := 1.6
const MAX_DURATION := 4.2

## Анимации медитации: [имя, кадры листа, длительности кадров (x 1/ANIM_FPS с), зациклена].
## Кадры: 0 стоит, 1 опускается, 2 на коленях (глаза открыты), 3 прикрыты, 4 закрыты, 5 вдох.
const SHEET := preload("res://Sprites/Adventurer/STYLED/MEDITATE/meditate_down.png")
const SHEET_FRAMES := 6
const ANIM_FPS := 10.0
const ANIMS := [
	[&"meditate_in", [0, 1, 2, 3, 4], [1.5, 1.5, 3.5, 2.0, 1.0], false],
	[&"meditate_loop", [4, 5], [9.0, 9.0], true],
	[&"meditate_out", [3, 2, 1, 0], [1.2, 5.0, 1.2, 1.5], false],
]
## Пауза перед тем, как время пошло: герой успевает сесть и закрыть глаза.
const SETTLE_TIME := 0.6

enum State { CLOSED, PICKING, MEDITATING, WAKING }

var player: Node2D

var _state: State = State.CLOSED
var _target_hour: int = 6
var _root: Control
var _veil: ColorRect
var _dial: _Dial
var _title: PixelLabel
var _time_label: PixelLabel
var _span_label: PixelLabel
var _day_label: PixelLabel
var _hint: PixelLabel
var _buttons: HBoxContainer
var _tween: Tween
var _aura: _Aura
var _sparks: _Sparks
var _light: PointLight2D
var _start_day: int = 0
var _hours_total: float = 0.0
var _fraction_total: float = 0.0
var _fraction_done: float = 0.0
var _cam_zoom: Vector2 = Vector2.ONE


func _ready() -> void:
	layer = 22
	scale = Vector2(UI_SCALE, UI_SCALE)
	_ensure_input_action()
	_root = Control.new()
	_root.theme = UIKit.theme()
	_root.size = Vector2(640, 360)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_root)
	_build()
	_root.hide()


## Действие "meditate" (N) добавляется в карту ввода, если его нет в project.godot.
func _ensure_input_action() -> void:
	if InputMap.has_action(&"meditate"):
		return
	InputMap.add_action(&"meditate")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_N
	InputMap.action_add_event(&"meditate", ev)


func setup(p: Node2D) -> void:
	player = p


func is_active() -> bool:
	return _state != State.CLOSED


func is_meditating() -> bool:
	return _state == State.MEDITATING


# --- Вёрстка ------------------------------------------------------------------------------

func _build() -> void:
	_veil = ColorRect.new()
	_veil.color = Color(0.03, 0.02, 0.08, 0.0)
	_veil.size = _root.size
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_veil)

	_dial = _Dial.new()
	_dial.owner_ui = self
	_dial.position = CENTER - Vector2(RADIUS + 14, RADIUS + 14)
	_dial.size = Vector2(RADIUS + 14, RADIUS + 14) * 2.0
	_dial.pivot_offset = _dial.size * 0.5
	_root.add_child(_dial)

	# Подписи часов 0 / 6 / 12 / 18 вокруг циферблата.
	for h in [0, 6, 12, 18]:
		var a := _angle(h)
		var p := CENTER + Vector2(cos(a), sin(a)) * (RADIUS + 9)
		var l := UIKit.label("%02d" % h, UIKit.TEXT_SMALL, UIKit.C_PARCHMENT, HORIZONTAL_ALIGNMENT_CENTER)
		l.position = p - Vector2(12, 6)
		l.size = Vector2(24, 12)
		_root.add_child(l)
		_dial.hour_labels.append(l)

	_title = UIKit.label("MEDITATION", 32, UIKit.C_BLUE, HORIZONTAL_ALIGNMENT_CENTER)
	_title.position = CENTER + Vector2(-120, -106)
	_title.size = Vector2(240, 20)
	_root.add_child(_title)

	_time_label = UIKit.label("06:00", 32, UIKit.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_time_label.position = CENTER + Vector2(-40, -14)
	_time_label.size = Vector2(80, 18)
	_root.add_child(_time_label)
	_span_label = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_PARCHMENT, HORIZONTAL_ALIGNMENT_CENTER)
	_span_label.position = CENTER + Vector2(-40, 4)
	_span_label.size = Vector2(80, 11)
	_root.add_child(_span_label)
	_day_label = UIKit.label("", UIKit.TEXT_SMALL, UIKit.C_ORANGE, HORIZONTAL_ALIGNMENT_CENTER)
	_day_label.position = CENTER + Vector2(-40, 15)
	_day_label.size = Vector2(80, 11)
	_root.add_child(_day_label)

	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override(&"separation", 8)
	_buttons.position = Vector2(CENTER.x - 99, CENTER.y + RADIUS + 20)
	_root.add_child(_buttons)
	var go := UIKit.button("Meditate", 110, 22)
	go.pressed.connect(_begin)
	_buttons.add_child(go)
	var cancel := UIKit.button("Cancel", 80, 22)
	cancel.pressed.connect(close)
	_buttons.add_child(cancel)

	_hint = UIKit.label("A/D - hour    E - meditate    Esc - cancel", UIKit.TEXT_SMALL,
		UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_hint.position = Vector2(CENTER.x - 120, CENTER.y + RADIUS + 46)
	_hint.size = Vector2(240, 12)
	_root.add_child(_hint)


## Угол на циферблате: 00:00 сверху, по часовой стрелке.
static func _angle(hour: float) -> float:
	return hour / 24.0 * TAU - PI * 0.5


# --- Открытие / выбор ---------------------------------------------------------------------

func open() -> void:
	if _state != State.CLOSED or not GameState.can_meditate():
		return
	_state = State.PICKING
	# По умолчанию — до утра; если уже утро — на 3 часа вперёд.
	var now := GameState.clock_hours()
	_target_hour = 6 if GameState.phase != GameState.Phase.MORNING else int(floor(now)) + 3
	_target_hour = posmod(_target_hour, 24)
	_root.show()
	_buttons.show()
	_hint.show()
	_title.text = "MEDITATION"
	_root.modulate = Color(1, 1, 1, 0)
	_dial.scale = Vector2(0.6, 0.6)
	_dial.rotation = -0.6
	var t := create_tween().set_parallel()
	t.tween_property(_root, "modulate:a", 1.0, 0.18)
	t.tween_property(_veil, "color:a", 0.45, 0.25)
	t.tween_property(_dial, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(_dial, "rotation", 0.0, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_refresh()


func close() -> void:
	if _state != State.PICKING:
		return
	_state = State.CLOSED
	var t := create_tween().set_parallel()
	t.tween_property(_root, "modulate:a", 0.0, 0.15)
	t.tween_property(_dial, "scale", Vector2(0.7, 0.7), 0.15)
	t.chain().tween_callback(_root.hide)
	cancelled.emit()


func set_target_hour(h: int) -> void:
	if _state != State.PICKING:
		return
	h = posmod(h, 24)
	if h == _target_hour:
		return
	_target_hour = h
	_dial.tick_pulse = 1.0
	_refresh()


func _hours_ahead() -> float:
	var d := fposmod(float(_target_hour) - GameState.clock_hours(), 24.0)
	return d if d > 0.05 else d + 24.0


## Перейдёт ли медитация через 06:00 (новый день).
func _crosses_morning() -> bool:
	return GameState.time_of_day + GameState.fraction_until_hour(_target_hour) >= 1.0


func _refresh() -> void:
	_time_label.text = "%02d:00" % _target_hour
	var h := _hours_ahead()
	var minutes := roundi(h * 6.0) * 10   # с точностью до 10 минут
	_span_label.text = "+%dh %02dm" % [minutes / 60, minutes % 60]
	_day_label.text = "Day %d" % (GameState.day + 1) if _crosses_morning() else ""
	_dial.queue_redraw()


## Ввод от хаба. Возвращает true, если событие съедено.
func handle_input(event: InputEvent) -> bool:
	match _state:
		State.PICKING:
			if event.is_action_pressed("ui_cancel") or event.is_action_pressed("meditate"):
				close()
				return true
			if event.is_action_pressed("move_left") or event.is_action_pressed("ui_left") \
					or event.is_action_pressed("move_down") or event.is_action_pressed("ui_down"):
				set_target_hour(_target_hour - 1)
				return true
			if event.is_action_pressed("move_right") or event.is_action_pressed("ui_right") \
					or event.is_action_pressed("move_up") or event.is_action_pressed("ui_up"):
				set_target_hour(_target_hour + 1)
				return true
			if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
				_begin()
				return true
			return event is InputEventKey   # остальные клавиши (атака, рывок) не уходят в мир
		State.MEDITATING:
			if event.is_action_pressed("ui_cancel") or event.is_action_pressed("meditate"):
				_interrupt()
			return true
		State.WAKING:
			return true
	return false


# --- Медитация ----------------------------------------------------------------------------

func _begin() -> void:
	if _state != State.PICKING:
		return
	_state = State.MEDITATING
	_start_day = GameState.day
	_hours_total = _hours_ahead()
	_fraction_total = GameState.fraction_until_hour(_target_hour)
	_fraction_done = 0.0
	_dial.from_hours = GameState.clock_hours()
	_dial.sweep = 0.0
	_buttons.hide()
	_hint.hide()
	_title.text = "MEDITATING..."
	_spawn_fx()
	started.emit()

	var dur := clampf(_hours_total * SEC_PER_HOUR, MIN_DURATION, MAX_DURATION)
	_tween = create_tween()
	_tween.tween_property(_veil, "color:a", 0.2, 0.35)
	_tween.tween_interval(maxf(0.0, SETTLE_TIME - 0.35))
	_tween.tween_method(_step, 0.0, 1.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(_finish)


## p — доля пройденного пути (0..1) — переводим в шаг часов мира.
func _step(p: float) -> void:
	var want := _fraction_total * p
	GameState.advance_clock(want - _fraction_done)
	_fraction_done = want
	_dial.sweep = p
	_dial.queue_redraw()
	var now := GameState.clock_hours()
	_time_label.text = "%02d:%02d" % [int(now), int(fmod(now, 1.0) * 60.0) / 10 * 10]
	_span_label.text = "-%dh" % ceili(_hours_total * (1.0 - p))
	if _aura:
		_aura.intensity = sin(p * PI) * 0.6 + 0.4
	if GameState.is_game_over and _tween:
		_tween.kill()
		_finish()


func _interrupt() -> void:
	if _state != State.MEDITATING:
		return
	if _tween:
		_tween.kill()
	_hours_total *= _fraction_done / maxf(_fraction_total, 0.0001)
	_finish()


func _finish() -> void:
	if _state != State.MEDITATING:
		return
	_state = State.WAKING
	_tween = null
	_clear_fx()
	_title.text = "RESTED"
	_time_label.text = GameState.clock_text()
	_span_label.text = ""
	# Короткая вспышка «пробуждения».
	var flash := ColorRect.new()
	flash.color = Color(0.75, 0.85, 1.0, 0.55)
	flash.size = _root.size
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(flash)
	var t := create_tween().set_parallel()
	t.tween_property(flash, "color:a", 0.0, 0.45)
	t.tween_property(_veil, "color:a", 0.0, 0.45)
	t.tween_property(_root, "modulate:a", 0.0, 0.45).set_delay(0.25)
	t.chain().tween_callback(func() -> void:
		flash.queue_free()
		_root.hide())
	# Герой открывает глаза и встаёт; управление вернёт хаб по сигналу finished.
	await _play_wake()
	_state = State.CLOSED
	finished.emit(_hours_total, GameState.day != _start_day)


# --- Анимация героя -----------------------------------------------------------------------

func _sprite() -> AnimatedSprite2D:
	if player == null:
		return null
	return player.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D


## Добавляет анимации медитации в SpriteFrames героя (один раз).
func _ensure_anims(sprite: AnimatedSprite2D) -> bool:
	var frames := sprite.sprite_frames
	if frames == null:
		return false
	var fw := SHEET.get_width() / SHEET_FRAMES
	var fh := SHEET.get_height()
	for a: Array in ANIMS:
		if frames.has_animation(a[0]):
			continue
		frames.add_animation(a[0])
		frames.set_animation_speed(a[0], ANIM_FPS)
		frames.set_animation_loop(a[0], a[3])
		var ids: Array = a[1]
		var durs: Array = a[2]
		for i in ids.size():
			var tex := AtlasTexture.new()
			tex.atlas = SHEET
			tex.region = Rect2(fw * int(ids[i]), 0, fw, fh)
			frames.add_frame(a[0], tex, durs[i])
	return true


## Садится на колени и закрывает глаза, затем дышит (цикл).
func _play_kneel() -> void:
	var sprite := _sprite()
	if sprite == null or not _ensure_anims(sprite):
		return
	if player.has_method("cutscene_face"):
		player.cutscene_face(Vector2.DOWN)
	sprite.speed_scale = 1.0
	sprite.play(&"meditate_in")
	await sprite.animation_finished
	if _state == State.MEDITATING and sprite.animation == &"meditate_in":
		sprite.play(&"meditate_loop")


## Открывает глаза и встаёт.
func _play_wake() -> void:
	var sprite := _sprite()
	if sprite == null or not _ensure_anims(sprite):
		return
	sprite.play(&"meditate_out")
	await sprite.animation_finished
	if sprite.sprite_frames.has_animation(&"idle_down"):
		sprite.play(&"idle_down")


# --- Эффекты вокруг героя -----------------------------------------------------------------

func _spawn_fx() -> void:
	if player == null:
		return
	var sprite := _sprite()
	if sprite:
		_play_kneel()
		create_tween().tween_property(sprite, "modulate", Color(0.85, 0.95, 1.35), 0.4)
	_aura = _Aura.new()
	_aura.position = Vector2(0, 52)
	_aura.show_behind_parent = true
	player.add_child(_aura)
	_sparks = _Sparks.new()
	_sparks.position = Vector2(0, 52)
	player.add_child(_sparks)
	_light = PointLight2D.new()
	var grad := Gradient.new()
	grad.set_color(0, Color.WHITE)
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	_light.texture = tex
	_light.texture_scale = 2.5
	_light.color = Color(0.55, 0.7, 1.0)
	_light.energy = 0.0
	_light.position = Vector2(0, 20)
	player.add_child(_light)
	create_tween().tween_property(_light, "energy", 1.1, 0.6)
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		_cam_zoom = cam.zoom
		create_tween().tween_property(cam, "zoom", _cam_zoom * 1.12, 0.9) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _clear_fx() -> void:
	if player == null:
		return
	var sprite := _sprite()
	if sprite:
		create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.4)
	for node: Node in [_aura, _sparks, _light]:
		if is_instance_valid(node):
			var ci := node as CanvasItem
			var t := create_tween()
			if ci is PointLight2D:
				t.tween_property(ci, "energy", 0.0, 0.4)
			else:
				t.tween_property(ci, "modulate:a", 0.0, 0.4)
			t.tween_callback(node.queue_free)
	_aura = null
	_sparks = null
	_light = null
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		create_tween().tween_property(cam, "zoom", _cam_zoom, 0.5) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# --- Циферблат ----------------------------------------------------------------------------

class _Dial extends Control:
	var owner_ui: Meditation
	var hour_labels: Array[PixelLabel] = []
	var from_hours: float = 0.0
	var sweep: float = 0.0
	var tick_pulse: float = 0.0
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(delta: float) -> void:
		_t += delta
		tick_pulse = maxf(0.0, tick_pulse - delta * 5.0)
		if visible and is_visible_in_tree():
			queue_redraw()

	func _c() -> Vector2:
		return size * 0.5

	func _gui_input(event: InputEvent) -> void:
		if owner_ui._state != Meditation.State.PICKING:
			return
		var mm := event as InputEventMouseMotion
		if mm:
			var v := mm.position - _c()
			if v.length() > 12.0:
				owner_ui.set_target_hour(_hour_at(v))
			return
		var mb := event as InputEventMouseButton
		if mb and mb.pressed:
			match mb.button_index:
				MOUSE_BUTTON_LEFT:
					var v := mb.position - _c()
					if v.length() > 12.0:
						owner_ui.set_target_hour(_hour_at(v))
					owner_ui._begin()
				MOUSE_BUTTON_WHEEL_UP:
					owner_ui.set_target_hour(owner_ui._target_hour + 1)
				MOUSE_BUTTON_WHEEL_DOWN:
					owner_ui.set_target_hour(owner_ui._target_hour - 1)
			accept_event()

	func _hour_at(v: Vector2) -> int:
		var a := fposmod(v.angle() + PI * 0.5, TAU)
		return posmod(roundi(a / TAU * 24.0), 24)

	func _pt(hour: float, r: float) -> Vector2:
		var a := Meditation._angle(hour)
		return _c() + Vector2(cos(a), sin(a)) * r

	func _draw() -> void:
		var c := _c()
		var R := Meditation.RADIUS
		var now := GameState.clock_hours()
		var target := float(owner_ui._target_hour)
		var meditating := owner_ui._state == Meditation.State.MEDITATING
		var start := from_hours if meditating else now
		var span := fposmod(target - start, 24.0)
		if span < 0.05:
			span += 24.0

		# Корпус.
		draw_circle(c + Vector2(0, 3), R + 6, Color(0, 0, 0, 0.45))
		draw_circle(c, R + 6, UIKit.C_INK)
		draw_circle(c, R + 4, UIKit.C_BORDER)
		draw_circle(c, R + 2, UIKit.C_INK)
		draw_circle(c, R, UIKit.C_PANEL)

		# Кольцо суток: цвет неба по часам (ночь тёмная, день светлый).
		for h in 48:
			var hh := h * 0.5
			var sky := GameState.sky_color(GameState.time_for_hour(hh + 0.25))
			var col := sky.darkened(0.55)
			var a0 := Meditation._angle(hh)
			var a1 := Meditation._angle(hh + 0.5)
			draw_arc(c, R - 7, a0, a1, 4, col, 10.0, false)

		# Выбранный промежуток — подсвечен; при медитации заполняется по мере хода времени.
		var lit := span * (sweep if meditating else 1.0)
		var steps := int(ceil(span * 2.0))
		for i in steps:
			var hh := start + i * 0.5
			var seg := minf(0.5, start + span - hh)
			var a0 := Meditation._angle(hh)
			var a1 := Meditation._angle(hh + seg)
			var sky := GameState.sky_color(GameState.time_for_hour(hh + 0.25))
			var on := i * 0.5 < lit
			var col := sky if on else Color(sky, 0.35)
			if not meditating:
				col = sky.lerp(Color.WHITE, 0.15 + 0.1 * sin(_t * 4.0 - i * 0.4))
			draw_arc(c, R - 7, a0, a1, 4, col, 10.0, false)

		# Деления: 24 часа, крупные каждые 6.
		for h in 24:
			var major := h % 6 == 0
			var col := UIKit.C_PARCHMENT if major else Color(UIKit.C_PARCHMENT, 0.45)
			draw_line(_pt(h, R - 13), _pt(h, R - (19 if major else 16)), col, 2.0 if major else 1.0)

		# Внутренний диск с солнцем/луной текущего момента.
		draw_circle(c, R - 22, UIKit.C_PANEL_2)
		draw_arc(c, R - 22, 0, TAU, 48, UIKit.C_INK, 2.0, false)

		# Стрелки — только по кольцу (центр занят временем): светлая — сейчас, золотая — пробуждение.
		var hand_now := now if not meditating else GameState.clock_hours()
		_hand(hand_now, R - 20, R - 3, Color(UIKit.C_PARCHMENT, 0.9), 2.0)
		if not meditating or sweep < 1.0:
			var tip_r := R + 1.0 + tick_pulse * 4.0
			_hand(target, R - 20, tip_r, UIKit.C_GOLD, 3.0)
			var tip := _pt(target, tip_r)
			draw_rect(Rect2(tip - Vector2(3, 3), Vector2(6, 6)), UIKit.C_INK)
			draw_rect(Rect2(tip - Vector2(2, 2), Vector2(4, 4)), UIKit.C_GOLD)

		# Во время медитации — бегущие руны по внешнему кольцу.
		if meditating:
			for i in 6:
				var hh := fposmod(hand_now + _t * 6.0 + i * 4.0, 24.0)
				var p := _pt(hh, R + 1)
				draw_rect(Rect2(p - Vector2(1, 1), Vector2(2, 2)), Color(UIKit.C_BLUE, 0.9))

	func _hand(hour: float, r0: float, r1: float, col: Color, w: float) -> void:
		var a := Meditation._angle(hour)
		var dir := Vector2(cos(a), sin(a))
		var base := _c() + dir * r0
		var tip := _c() + dir * r1
		draw_line(base + Vector2(0, 1), tip + Vector2(0, 1), Color(UIKit.C_INK, 0.8), w + 2.0)
		draw_line(base, tip, col, w)


# --- Аура под героем (кольца на земле) ----------------------------------------------------

class _Aura extends Node2D:
	var intensity: float = 0.4
	var _t: float = 0.0

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var base := Color(0.45, 0.65, 1.0)
		# Три расходящихся эллипса.
		for i in 3:
			var k := fmod(_t * 0.7 + i / 3.0, 1.0)
			var r := lerpf(14.0, 54.0, k)
			var a := (1.0 - k) * 0.7 * intensity
			_ellipse(r, r * 0.35, Color(base, a), 2.0)
		# Постоянный круг-печать.
		var pulse := 0.5 + 0.5 * sin(_t * 3.0)
		_ellipse(30.0, 10.5, Color(base.lightened(0.3), 0.35 + 0.3 * pulse * intensity), 2.0)
		for i in 8:
			var a := _t * 0.8 + i * TAU / 8.0
			var p := Vector2(cos(a) * 30.0, sin(a) * 10.5)
			draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3, 3)), Color(0.85, 0.92, 1.0, 0.8 * intensity))

	func _ellipse(rx: float, ry: float, col: Color, w: float) -> void:
		var pts := PackedVector2Array()
		for i in 33:
			var a := i * TAU / 32.0
			pts.append(Vector2(cos(a) * rx, sin(a) * ry))
		draw_polyline(pts, col, w, false)


# --- Искры, поднимающиеся вокруг героя ----------------------------------------------------

class _Sparks extends Node2D:
	var _parts: Array = []   # [pos, vel, life, max_life, color]
	var _spawn: float = 0.0
	var _rng := RandomNumberGenerator.new()

	func _process(delta: float) -> void:
		_spawn -= delta
		while _spawn <= 0.0:
			_spawn += 0.04
			var x := _rng.randf_range(-34.0, 34.0)
			var life := _rng.randf_range(0.8, 1.6)
			var col := Color(0.6, 0.8, 1.0) if _rng.randf() < 0.75 else UIKit.C_GOLD
			_parts.append([Vector2(x, _rng.randf_range(-4.0, 6.0)),
				Vector2(-x * 0.25, _rng.randf_range(-70.0, -40.0)), life, life, col])
		for p in _parts:
			p[0] += p[1] * delta
			p[1] = Vector2(p[1].x * 0.97, p[1].y)
			p[2] -= delta
		_parts = _parts.filter(func(p: Array) -> bool: return p[2] > 0.0)
		queue_redraw()

	func _draw() -> void:
		for p in _parts:
			var k: float = p[2] / p[3]
			var col: Color = p[4]
			col.a = k
			var s := 3.0 if k > 0.5 else 2.0
			draw_rect(Rect2((p[0] as Vector2).round() - Vector2(s, s) * 0.5, Vector2(s, s)), col)
