class_name IntroCutscene
extends Node
## Вступительная катсцена (первый запуск / новая игра):
##   кинорамка (чёрные полосы сверху и снизу) -> из-за края карты выплывает лодка с героем ->
##   лодка причаливает, герой спрыгивает на пристань и идёт к берегу -> торговец окликает его
##   (камера показывает торговца, над ним реплика-пузырь) -> герой подходит -> полосы уезжают,
##   торговец в обычном окне диалога объясняет про долг и как здесь выживать.
## Esc — пропустить: сцена доигрывается в ускоренном режиме под чёрным экраном, затем диалог.

signal finished

const BAR_H := 96.0
const SKIP_SPEED := 14.0
## Точка у торговца, где герой останавливается для разговора.
const TALK_SPOT := Vector2(1738, 938)
const WALK_PATH := [Vector2(1470, 1330), Vector2(1610, 1110), TALK_SPOT]
const MERCHANT_BUBBLE := Vector2(0, -128)

var hub: Node            # hub.gd
var player: Node2D
var harbor: Harbor
## true, пока идёт «кино» (ввод блокируется); во время диалога — false.
var blocking: bool = false

var _layer: CanvasLayer
var _top: ColorRect
var _bottom: ColorRect
var _black: ColorRect
var _caption: Control
var _skip_label: PixelLabel
var _cam: Camera2D
var _player_cam: Camera2D
var _ride: bool = false
var _seat: Vector2 = Vector2.ZERO   # где герой в лодке (сидит / встал)
var _skipping: bool = false
var _bubbles: Array[Node2D] = []


func setup(h: Node, p: Node2D, hb: Harbor) -> void:
	hub = h
	player = p
	harbor = hb


func _exit_tree() -> void:
	Engine.time_scale = 1.0


# --- Ввод -------------------------------------------------------------------------------

## Ввод от хаба во время «кино». Возвращает true — событие съедено.
func handle_input(event: InputEvent) -> bool:
	if not blocking:
		return false
	if event.is_action_pressed("ui_cancel") and not _skipping:
		_skip()
	return true


func _skip() -> void:
	_skipping = true
	_black.color.a = 1.0
	_skip_label.text = "Skipping..."
	Engine.time_scale = SKIP_SPEED


# --- Сцена ------------------------------------------------------------------------------

func play() -> void:
	blocking = true
	_build_overlay()
	hub.hud.visible = false
	if hub.hud.inventory:
		hub.hud.inventory.set_process_unhandled_input(false)
	player.set_controls_enabled(false)
	_player_cam = player.get_node_or_null("Camera2D") as Camera2D
	if _player_cam:
		# Полосы кинорамки закрывают по BAR_H сверху и снизу: раздвигаем лимиты камеры, чтобы
		# видимая часть кадра доходила до края карты (пустота за картой прячется под полосами).
		_player_cam.limit_bottom += int(BAR_H)
		_player_cam.limit_top -= int(BAR_H)
	_setup_camera()

	# 1. Герой на вёслах выплывает из-за нижнего края карты (сидит спиной к камере и гребёт).
	var boat := harbor.boat
	boat.position = Harbor.BOAT_START
	_ride = true
	_seat = Harbor.PLAYER_IN_BOAT
	player.cutscene_face(Vector2.UP)
	_set_rowing_pose(true)
	_place_in_boat()
	_follow_player_cam()

	var t := create_tween()
	t.tween_property(_black, "color:a", 0.0, 1.4)
	_show_caption()
	boat.row_to(Harbor.BOAT_MOORED)
	await boat.arrived
	boat.bump(0.5)
	await _wait(0.5)
	_hide_caption()

	# 2. Герой встаёт, оборачивается и спрыгивает на пристань.
	_set_rowing_pose(false)
	var stand := create_tween()
	stand.tween_property(self, "_seat", Harbor.PLAYER_IN_BOAT + Vector2(0, -15), 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await stand.finished
	boat.bump(0.4)
	player.cutscene_face(Vector2.LEFT)
	await _wait(0.35)
	_ride = false
	var from := player.global_position
	player.cutscene_face(Vector2.LEFT, "run_")
	var hop := create_tween()
	hop.tween_method(func(k: float) -> void:
		player.global_position = from.lerp(Harbor.PIER_LANDING, k) + Vector2(0, -sin(k * PI) * 28.0), 0.0, 1.0, 0.42)
	await hop.finished
	boat.bump(-1.4)
	player.cutscene_face(Vector2.LEFT)
	_shake(4.0)
	await _wait(0.35)
	player.cutscene_face(Vector2.UP)
	await _wait(0.3)

	# 3. Вверх по пристани к берегу.
	await player.cutscene_move(Harbor.PIER_SHORE, 140.0).finished

	# 4. Торговец окликает героя — камера показывает его.
	var merchant: Node2D = hub.merchant
	var call := _bubble(merchant, "Эй, ты! Да-да, ты, с лодки!", MERCHANT_BUBBLE)
	var alert := _bubble(player, "!", Vector2(0, -70), true)
	player.cutscene_face(Vector2(1, -1))
	await _wait(0.5)
	_cam.global_position = _player_cam.get_screen_center_position()
	_cam.make_current()
	var pan := create_tween()
	pan.tween_property(_cam, "global_position", merchant.global_position + Vector2(-60, 40), 1.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await pan.finished
	hub._merchant_talk(true)
	await _wait(1.0)
	_pop_bubble(call)
	call = _bubble(merchant, "Иди-ка сюда. Разговор есть.", MERCHANT_BUBBLE)
	await _wait(1.8)
	_pop_bubble(alert)
	var back := create_tween()
	back.tween_property(_cam, "global_position", _clamped_center(player.global_position), 1.0) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await back.finished
	if _player_cam:
		_player_cam.make_current()

	# 5. Герой идёт к торговцу.
	for p: Vector2 in WALK_PATH:
		await player.cutscene_move(p, 170.0, true).finished
	player.cutscene_face(Vector2.RIGHT)
	_pop_bubble(call)
	await _wait(0.2)

	# 6. Полосы уезжают — обычный диалог.
	blocking = false
	if _skipping:
		Engine.time_scale = 1.0
		create_tween().tween_property(_black, "color:a", 0.0, 0.4)
	var out := create_tween().set_parallel()
	out.tween_property(_top, "position:y", -BAR_H, 0.5).set_trans(Tween.TRANS_SINE)
	out.tween_property(_bottom, "position:y", 720.0, 0.5).set_trans(Tween.TRANS_SINE)
	out.tween_property(_skip_label, "modulate:a", 0.0, 0.2)
	await out.finished
	if _player_cam:
		_player_cam.limit_bottom -= int(BAR_H)
		_player_cam.limit_top += int(BAR_H)
	hub._merchant_talk(true)
	hub._say(_tutorial_lines())
	await hub.dialogue.closed
	_finish()


func _finish() -> void:
	_set_rowing_pose(false)
	Engine.time_scale = 1.0
	GameState.intro_pending = false
	hub.hud.visible = true
	if hub.hud.inventory:
		hub.hud.inventory.set_process_unhandled_input(true)
	if _layer:
		_layer.queue_free()
	if _cam:
		_cam.queue_free()
	finished.emit()


func _tutorial_lines() -> Array:
	var due: int = GameState.current_due()
	return [
		{"text": "Ну наконец-то! Лодка с большой земли, а в ней — ещё один должник."},
		{"text": "Не делай такое лицо. Вот бумага: ты задолжал %d золотых. Крупная сумма, путник!" % GameState.debt_total},
		{"text": "Кредиторы ждать не любят. Платить будешь частями: %dg каждые %d дня. Взносы — мне, я тут за них."
			% [due, GameState.DAYS_PER_INSTALLMENT]},
		{"text": "Опоздаешь — штраф %dg. Опоздаешь дважды — разговор будет совсем другим." % GameState.LATE_FEE},
		{"text": "Где взять золото? Видишь доску объявлений? Каждое утро, с 06:00 до 09:00, там вешают задания."},
		{"text": "Берёшь одно задание в день и шагаешь в каменный портал на западе. Он ведёт в лес, полный монстров."},
		{"text": "Меч — левая кнопка мыши, рывок — пробел, зелье — Q. Без зелий в лес не суйся: у меня они есть."},
		{"text": "Всё, что выпадет из монстров, неси мне — куплю. На выручку улучшишь меч и броню."},
		{"text": "Ночью в лесу опасно. Ждёшь утра — помедитируй (N), время пролетит незаметно. Сумка — на I."},
		{"text": "Ну, чего стоишь? Утро уже началось — беги к доске!"},
	]


# --- Герой в лодке ----------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _ride:
		_place_in_boat()


## Пока герой гребёт, его рисует лодка (спина + руки на вёслах), свой спрайт прячем.
func _set_rowing_pose(on: bool) -> void:
	harbor.boat.set_rower(on)
	var sprite := player.get("animated_sprite") as AnimatedSprite2D
	if sprite:
		sprite.visible = not on


func _place_in_boat() -> void:
	var b := harbor.boat
	player.global_position = b.global_position + b.bob_offset() + _seat


# --- Камера -----------------------------------------------------------------------------

func _setup_camera() -> void:
	_cam = Camera2D.new()
	if _player_cam:
		_cam.limit_left = _player_cam.limit_left
		_cam.limit_top = _player_cam.limit_top
		_cam.limit_right = _player_cam.limit_right
		_cam.limit_bottom = _player_cam.limit_bottom
		_cam.zoom = _player_cam.zoom
	hub.add_child(_cam)


## Пока герой в лодке, камера игрока стоит у нижнего края карты (лимиты) — лодка въезжает в кадр.
func _follow_player_cam() -> void:
	if _player_cam:
		_player_cam.reset_smoothing()


func _clamped_center(p: Vector2) -> Vector2:
	var half := get_viewport().get_visible_rect().size * 0.5 / _cam.zoom
	return Vector2(clampf(p.x, _cam.limit_left + half.x, _cam.limit_right - half.x),
		clampf(p.y, _cam.limit_top + half.y, _cam.limit_bottom - half.y))


func _shake(px: float) -> void:
	var cam := _player_cam if _player_cam and _player_cam.is_current() else _cam
	if cam == null:
		return
	var t := create_tween()
	for i in 4:
		t.tween_property(cam, "offset", Vector2(randf_range(-px, px), randf_range(-px, px)), 0.04)
	t.tween_property(cam, "offset", Vector2.ZERO, 0.05)


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout


# --- Кинорамка и подписи ----------------------------------------------------------------

func _build_overlay() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 40
	add_child(_layer)
	var root := Control.new()
	root.theme = UIKit.theme()
	root.size = Vector2(1280, 720)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)

	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 1)
	_black.size = root.size
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_black)

	_top = ColorRect.new()
	_top.color = Color.BLACK
	_top.size = Vector2(1280, BAR_H)
	_top.position = Vector2(0, 0)
	root.add_child(_top)
	_bottom = ColorRect.new()
	_bottom.color = Color.BLACK
	_bottom.size = Vector2(1280, BAR_H)
	_bottom.position = Vector2(0, 720 - BAR_H)
	root.add_child(_bottom)

	_skip_label = UIKit.label("[Esc] skip", 20, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_skip_label.position = Vector2(1280 - 220, 36)
	_skip_label.size = Vector2(196, 24)
	root.add_child(_skip_label)

	_caption = Control.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.position = Vector2(0, 720 - BAR_H)
	_caption.size = Vector2(1280, BAR_H)
	_caption.modulate.a = 0.0
	root.add_child(_caption)
	var day := UIKit.label("DAY %d" % GameState.day, 48, UIKit.C_GOLD)
	day.position = Vector2(40, 22)
	day.size = Vector2(300, 52)
	_caption.add_child(day)
	var sub := UIKit.label("The island  -  %s, %s" % [GameState.phase_name(), GameState.clock_text()], 26,
		UIKit.C_PARCHMENT)
	sub.position = Vector2(240, 30)
	sub.size = Vector2(600, 36)
	_caption.add_child(sub)


func _show_caption() -> void:
	create_tween().tween_property(_caption, "modulate:a", 1.0, 0.8).set_delay(0.8)


func _hide_caption() -> void:
	create_tween().tween_property(_caption, "modulate:a", 0.0, 0.5)


# --- Реплики-пузыри над головой ---------------------------------------------------------

func _bubble(target: Node2D, text: String, offset: Vector2, alert: bool = false) -> Node2D:
	var b := _Bubble.new()
	b.target = target
	b.offset = offset
	b.full_text = text
	b.alert = alert
	hub.get_node("World").add_child(b)
	_bubbles.append(b)
	return b


func _pop_bubble(b: Node2D) -> void:
	if not is_instance_valid(b):
		return
	var t := create_tween()
	t.tween_property(b, "scale", Vector2(0.2, 0.2), 0.12)
	t.tween_callback(b.queue_free)


class _Bubble extends Node2D:
	const FONT_SIZE := 30   # чёткий размер Fusion Pixel (кратно 10, см. PixelLabel.px)
	var target: Node2D
	var offset: Vector2
	var full_text: String = ""
	var alert: bool = false
	var _shown: float = 0.0
	var _t: float = 0.0

	func _ready() -> void:
		z_index = 20
		scale = Vector2(0.2, 0.2)
		create_tween().tween_property(self, "scale", Vector2.ONE, 0.18) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func _process(delta: float) -> void:
		_t += delta
		_shown = minf(_shown + delta * 32.0, full_text.length())
		if is_instance_valid(target):
			global_position = (target.global_position + offset).round()
		queue_redraw()

	func _draw() -> void:
		var f := UIKit.font()
		var text := full_text.substr(0, int(_shown))
		var w := f.get_string_size(full_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		if alert:
			# Восклицательный знак над героем — подпрыгивает.
			var y := -absf(sin(_t * 6.0)) * 6.0
			draw_rect(Rect2(-7, y - 30, 14, 30), UIKit.C_INK)
			draw_rect(Rect2(-4, y - 27, 8, 16), UIKit.C_GOLD)
			draw_rect(Rect2(-4, y - 8, 8, 6), UIKit.C_GOLD)
			return
		var box := Rect2(-w * 0.5 - 12, -44, w + 24, 36)
		draw_rect(box.grow(2), UIKit.C_INK)
		draw_rect(box, UIKit.C_PARCHMENT)
		draw_rect(Rect2(box.position + Vector2(0, box.size.y - 4), Vector2(box.size.x, 4)), Color("c9b994"))
		# Хвостик вниз.
		draw_colored_polygon(PackedVector2Array([Vector2(-8, -10), Vector2(8, -10), Vector2(0, 2)]), UIKit.C_INK)
		draw_colored_polygon(PackedVector2Array([Vector2(-5, -10), Vector2(5, -10), Vector2(0, -3)]), UIKit.C_PARCHMENT)
		draw_string(f, Vector2(-w * 0.5, -18).round(), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, UIKit.C_INK)
