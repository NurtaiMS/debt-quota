class_name TeleportFX
extends Node2D
## Анимация телепорта персонажа.
##   TeleportFX.depart(player, center, on_done) — герой встаёт в центр портала, вокруг
##     раскручивается круг рун, частицы стягиваются к нему, герой светлеет и приподнимается,
##     бьёт столб света, спрайт вытягивается в нить и исчезает во вспышке, экран гаснет.
##   TeleportFX.arrive(player) — обратное: экран проявляется, луч опускается с неба,
##     герой материализуется из нити с «пружинкой», по земле расходится ударная волна.
## Узел рисует эффекты поверх мира (z_index), звук синтезируется на лету.

const RUNE_COUNT := 10
const BEAM_HEIGHT := 520.0
const GLOW := Color(0.55, 0.95, 1.0)
const CORE := Color(0.92, 1.0, 1.0)
const GOLD := Color(1.0, 0.84, 0.42)

var charge: float = 0.0        # 0..1 — круг рун и стягивание частиц
var beam: float = 0.0          # 0..1 — ширина столба света
var beam_reach: float = 1.0    # 0..1 — доля высоты столба (для «опускания» при прибытии)
var shock: float = 0.0         # 0..1 — ударная волна (растёт и гаснет)
var _time: float = 0.0
var _feet_offset: Vector2 = Vector2.ZERO
var _inward: CPUParticles2D
var _burst: CPUParticles2D


# --- Публичное API -------------------------------------------------------------------

static func depart(player: Node2D, center: Vector2, on_done: Callable = Callable(), fade_out: bool = true) -> TeleportFX:
	var fx := TeleportFX.new()
	player.get_parent().add_child(fx)
	fx._run_depart(player, center, on_done, fade_out)
	return fx


static func arrive(player: Node2D, from_black: bool = true) -> TeleportFX:
	var fx := TeleportFX.new()
	player.get_parent().add_child(fx)
	fx._run_arrive(player, from_black)
	return fx


# --- Узел ------------------------------------------------------------------------------

func _ready() -> void:
	z_index = 20
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_inward = _make_particles(48, 0.9)
	_inward.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE_SURFACE
	_inward.emission_sphere_radius = 64.0
	_inward.radial_accel_min = -140.0
	_inward.radial_accel_max = -90.0
	_inward.tangential_accel_min = 60.0
	_inward.tangential_accel_max = 90.0
	_inward.gravity = Vector2(0, -60)
	_burst = _make_particles(60, 0.8)
	_burst.one_shot = true
	_burst.explosiveness = 1.0
	_burst.spread = 180.0
	_burst.initial_velocity_min = 120.0
	_burst.initial_velocity_max = 260.0
	_burst.damping_min = 180.0
	_burst.damping_max = 260.0
	_burst.gravity = Vector2(0, -30)


func _make_particles(amount: int, life: float) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = amount
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(CORE, 1.0))
	ramp.set_color(1, Color(GLOW, 0.0))
	ramp.add_point(0.5, Color(GLOW, 0.9))
	p.color_ramp = ramp
	add_child(p)
	return p


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	# Всё рисуется относительно «ног» героя (позиция узла = точка на земле).
	if charge > 0.0:
		_draw_rune_circle()
	if shock > 0.0:
		var r := 20.0 + shock * 110.0
		var a := (1.0 - shock) * 0.9
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(CORE, a), 6.0 * (1.0 - shock) + 1.0)
		draw_arc(Vector2.ZERO, r * 0.75, 0.0, TAU, 40, Color(GLOW, a * 0.6), 3.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if beam > 0.0:
		_draw_beam()


func _draw_rune_circle() -> void:
	var r := 18.0 + 40.0 * ease(charge, 0.4)
	var a := clampf(charge * 1.4, 0.0, 1.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
	# Мягкое свечение пола.
	for i in 3:
		draw_circle(Vector2.ZERO, r * (1.15 - i * 0.25), Color(GLOW, 0.10 * a + i * 0.05 * a))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(CORE, a), 3.0)
	draw_arc(Vector2.ZERO, r - 9.0, 0.0, TAU, 40, Color(GLOW, a * 0.7), 2.0)
	# Руны — пиксельные «буквы», крутятся по кругу всё быстрее.
	var spin := _time * (1.0 + charge * 5.0)
	for i in RUNE_COUNT:
		var ang := spin + TAU * i / RUNE_COUNT
		var p := Vector2.from_angle(ang) * (r - 4.5)
		var c := Color(GOLD if i % 2 == 0 else CORE, a)
		draw_rect(Rect2(p + Vector2(-2, -4), Vector2(2, 8)), c)
		draw_rect(Rect2(p + Vector2(-2, -4), Vector2(5, 2)), c)
		if i % 3 == 0:
			draw_rect(Rect2(p + Vector2(1, 0), Vector2(2, 4)), c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_beam() -> void:
	var w := 44.0 * beam
	var h := BEAM_HEIGHT * beam_reach
	var top := -BEAM_HEIGHT
	var bottom := top + h
	var flicker := 1.0 + sin(_time * 40.0) * 0.08
	# Внешнее свечение -> ядро.
	var layers := [[1.6, Color(GLOW, 0.18)], [1.0, Color(GLOW, 0.45)], [0.55, Color(CORE, 0.85)], [0.22, Color(1, 1, 1, 1)]]
	for layer: Array in layers:
		var lw: float = w * float(layer[0]) * flicker
		draw_rect(Rect2(-lw * 0.5, top, lw, h), layer[1])
	# Светящееся «пятно» в основании столба.
	if beam_reach >= 1.0:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
		draw_circle(Vector2.ZERO, w * 1.1, Color(CORE, 0.5 * beam))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# Пиксельные искры вдоль столба.
	for i in 10:
		var yy := fposmod(-_time * 380.0 - i * 53.0, h)
		var xx := sin(i * 12.9 + _time * 6.0) * w * 0.7
		draw_rect(Rect2(xx - 1, bottom - yy, 3, 3), Color(1, 1, 1, 0.9 * beam))


# --- Отправление ----------------------------------------------------------------------

func _run_depart(player: Node2D, center: Vector2, on_done: Callable, fade_out: bool) -> void:
	var sprite := player.get("animated_sprite") as AnimatedSprite2D
	if player.has_method("set_controls_enabled"):
		player.set_controls_enabled(false)
	_feet_offset = _feet(player) - player.global_position
	global_position = _feet(player)
	var base_scale := sprite.scale if sprite else Vector2.ONE
	var base_pos := sprite.position if sprite else Vector2.ZERO
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	var base_zoom := cam.zoom if cam else Vector2.ONE

	# 1) Шаг в центр платформы.
	var target := center - _feet_offset
	var dist := player.global_position.distance_to(target)
	if dist > 2.0 and sprite:
		var dir := (target - player.global_position).normalized()
		var facing := "right" if dir.x > 0 else "left"
		if absf(dir.y) > absf(dir.x):
			facing = "down" if dir.y > 0 else "up"
		_play(sprite, "walk_" + facing)
	var t := create_tween()
	t.tween_property(player, "global_position", target, clampf(dist / 160.0, 0.15, 0.5)) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.parallel().tween_property(self, "global_position", center, clampf(dist / 160.0, 0.15, 0.5))
	await t.finished
	if sprite:
		_play(sprite, "idle_down")
	_sound(true)

	# 2) Зарядка: круг рун, частицы стягиваются, герой светлеет и парит.
	_inward.emitting = true
	t = create_tween().set_parallel()
	t.tween_property(self, "charge", 1.0, 0.95).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if sprite:
		t.tween_property(sprite, "modulate", Color(1.6, 2.0, 2.2), 0.95)
		t.tween_property(sprite, "position", base_pos + Vector2(0, -7), 0.95) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if cam:
		t.tween_property(cam, "zoom", base_zoom * 1.18, 1.3).set_trans(Tween.TRANS_SINE)
	_shake(cam, 2.0, 0.95)
	await t.finished

	# 3) Столб света: герой вытягивается в светящуюся нить.
	t = create_tween().set_parallel()
	t.tween_property(self, "beam", 1.0, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	if sprite:
		t.tween_property(sprite, "scale", Vector2(base_scale.x * 0.12, base_scale.y * 1.9), 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		t.tween_property(sprite, "modulate", Color(3, 3, 3), 0.25)
	_shake(cam, 5.0, 0.3)
	await t.finished

	# 4) Вспышка: герой исчезает, искры разлетаются, столб гаснет.
	if sprite:
		sprite.visible = false
	_inward.emitting = false
	_burst.restart()
	_burst.emitting = true
	shock = 0.001
	var flash := _screen_rect(Color(1, 1, 1, 0.85))
	t = create_tween().set_parallel()
	t.tween_property(flash, "color:a", 0.0, 0.45)
	t.tween_property(self, "shock", 1.0, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "beam", 0.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(self, "charge", 0.0, 0.4)
	await t.finished

	# 5) Затемнение и переход.
	if fade_out:
		var fade := _screen_rect(Color(0, 0, 0, 0))
		var ft := create_tween()
		ft.tween_property(fade, "color:a", 1.0, 0.35)
		await ft.finished
	if on_done.is_valid():
		on_done.call()


# --- Прибытие ---------------------------------------------------------------------------

func _run_arrive(player: Node2D, from_black: bool) -> void:
	var sprite := player.get("animated_sprite") as AnimatedSprite2D
	if player.has_method("set_controls_enabled"):
		player.set_controls_enabled(false)
	global_position = _feet(player)
	var base_scale := sprite.scale if sprite else Vector2.ONE
	if sprite:
		sprite.visible = false
	if from_black:
		var fade := _screen_rect(Color(0, 0, 0, 1))
		var ft := create_tween()
		ft.tween_interval(0.1)
		ft.tween_property(fade, "color:a", 0.0, 0.45)
		ft.tween_callback(fade.get_parent().queue_free)
	await get_tree().create_timer(0.25).timeout
	_sound(false)

	# 1) Столб опускается с неба.
	beam_reach = 0.0
	var t := create_tween().set_parallel()
	t.tween_property(self, "beam", 1.0, 0.2)
	t.tween_property(self, "beam_reach", 1.0, 0.28).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	t.tween_property(self, "charge", 0.8, 0.3)
	await t.finished

	# 2) Материализация из нити, ударная волна по земле.
	if sprite:
		sprite.scale = Vector2(base_scale.x * 0.12, base_scale.y * 1.9)
		sprite.modulate = Color(3, 3, 3)
		sprite.visible = true
		_play(sprite, "idle_down")
	_burst.restart()
	_burst.emitting = true
	shock = 0.001
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	_shake(cam, 5.0, 0.25)
	t = create_tween().set_parallel()
	if sprite:
		t.tween_property(sprite, "scale", base_scale, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		t.tween_property(sprite, "modulate", Color.WHITE, 0.6)
	t.tween_property(self, "shock", 1.0, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "beam", 0.0, 0.4).set_delay(0.1)
	t.tween_property(self, "charge", 0.0, 0.6)
	await t.finished
	if player.has_method("set_controls_enabled") and not GameState.is_game_over:
		player.set_controls_enabled(true)
	await get_tree().create_timer(0.6).timeout
	queue_free()


# --- Вспомогательное ------------------------------------------------------------------

func _feet(player: Node2D) -> Vector2:
	return player.get_feet_position() if player.has_method("get_feet_position") else player.global_position


func _play(sprite: AnimatedSprite2D, anim: String) -> void:
	if sprite.sprite_frames and sprite.sprite_frames.has_animation(anim):
		sprite.play(anim)


func _shake(cam: Camera2D, strength: float, duration: float) -> void:
	if cam == null:
		return
	var t := create_tween()
	var steps := maxi(2, int(duration / 0.04))
	for i in steps:
		var k := 1.0 - float(i) / steps
		t.tween_property(cam, "offset", Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength * k, duration / steps)
	t.tween_property(cam, "offset", Vector2.ZERO, 0.04)


## Полноэкранный цветной прямоугольник на отдельном слое (вспышка, затемнение).
func _screen_rect(color: Color) -> ColorRect:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var rect := ColorRect.new()
	rect.color = color
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rect)
	return rect


## Синтезированный звук: восходящий (отправление) или нисходящий (прибытие) «вжух» с мерцанием.
func _sound(rising: bool) -> void:
	var rate := 22050
	var length := 1.5 if rising else 0.8
	var n := int(rate * length)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var phase2 := 0.0
	for i in n:
		var k := float(i) / n
		var f := lerpf(180.0, 900.0, k * k) if rising else lerpf(1100.0, 160.0, sqrt(k))
		phase += TAU * f / rate
		phase2 += TAU * f * 1.505 / rate
		var env := (sin(k * PI) if rising else (1.0 - k)) * minf(1.0, k * 30.0)
		var shimmer := 0.6 + 0.4 * sin(k * TAU * (18.0 if rising else 10.0))
		var s := (sin(phase) * 0.55 + sin(phase2) * 0.25 + randf_range(-1, 1) * 0.12) * env * shimmer * 0.45
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	var player := AudioStreamPlayer.new()
	player.stream = wav
	player.volume_db = -8.0
	add_child(player)
	player.play()
