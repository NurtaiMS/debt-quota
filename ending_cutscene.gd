class_name EndingCutscene
extends Node
## Финал игры (хаб). Запускается при входе в хаб, если GameState.ending_pending не пуст:
##   "golem" — после обвала руин торговец вытащил героя; сердце голема гасит весь долг;
##   "paid"  — последний взнос внесён золотом.
## "golem": от первого лица — глаза открываются, над героем голубое небо и облака -> переход в 2D:
## герой лежит на платформе портала (портал вытащил его из руин), поднимается, оглядывается ->
## у лавки торговца. "paid": сразу утро у лавки.
## Дальше: кинорамка -> торговец говорит (обычное окно диалога) -> долг закрыт ->
## герой идёт к пристани, прыгает в лодку и уплывает -> экран «FREE AT LAST»: итоги и титры
## -> кнопка в главное меню. Esc во время «кино» ускоряет сцену (как во вступлении).

signal finished

const BAR_H := 96.0
const SKIP_SPEED := 6.0
const TALK_SPOT := IntroCutscene.TALK_SPOT
const PATH_TO_PIER := [Vector2(1610, 1110), Vector2(1470, 1330), Harbor.PIER_SHORE, Harbor.PIER_LANDING]

var hub: Node
var player: Node2D
var harbor: Harbor
var kind: String = "paid"
## true, пока идёт «кино» (ввод блокируется); во время диалога — false.
var blocking: bool = false

var _layer: CanvasLayer
var _top: ColorRect
var _bottom: ColorRect
var _black: ColorRect
var _skip_label: PixelLabel
var _eyelids: Eyelids
var _ride: bool = false
var _skipping: bool = false


func setup(h: Node, p: Node2D, hb: Harbor, ending_kind: String) -> void:
	hub = h
	player = p
	harbor = hb
	kind = ending_kind


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func handle_input(event: InputEvent) -> bool:
	if not blocking:
		return false
	if event.is_action_pressed("ui_cancel") and not _skipping:
		_skipping = true
		_skip_label.text = "Skipping..."
		Engine.time_scale = SKIP_SPEED
	return true


func play() -> void:
	blocking = true
	_build_overlay()
	GameState.set_morning_light()
	hub.hud.visible = false
	for c in hub.hud.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = false
	player.set_controls_enabled(false)
	player.global_position = TALK_SPOT - (player.get_feet_position() - player.global_position)
	player.cutscene_face(Vector2.RIGHT)
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.reset_smoothing()

	if kind == "golem":
		await _golem_wake()
	else:
		# 1. Из темноты — утро у лавки торговца.
		var t := create_tween()
		t.tween_property(_black, "color:a", 0.0, 1.6)
		await t.finished
	await _wait(0.4)

	# 2. Разговор (обычное окно диалога, кинорамка уезжает).
	blocking = false
	if _skipping:
		Engine.time_scale = 1.0
		_skipping = false
	_bars(false)
	hub._merchant_talk(true)
	hub._say(_lines())
	await hub.dialogue.closed
	player.set_controls_enabled(false)
	GameState.settle_debt_for_ending()

	# 3. К пристани и в лодку.
	blocking = true
	_skip_label.text = "[Esc] skip"
	_bars(true)
	hub._merchant_talk(false)
	await _wait(0.3)
	for p: Vector2 in PATH_TO_PIER:
		await player.cutscene_move(p, 200.0, true).finished
	player.cutscene_face(Vector2.DOWN)
	await _wait(0.3)
	var boat := harbor.boat
	var from := player.global_position
	var seat := Harbor.PLAYER_IN_BOAT
	player.cutscene_face(Vector2.RIGHT, "run_")
	var hop := create_tween()
	hop.tween_method(func(k: float) -> void:
		var to := boat.global_position + boat.bob_offset() + seat
		player.global_position = from.lerp(to, k) + Vector2(0, -sin(k * PI) * 30.0), 0.0, 1.0, 0.45)
	await hop.finished
	boat.bump(1.4)
	_set_rowing(true)
	_ride = true
	await _wait(0.6)

	# 4. Лодка уходит в море, экран гаснет.
	boat.row_to(Harbor.BOAT_START + Vector2(0, 260))
	await _wait(3.4)
	var fade := create_tween()
	fade.tween_property(_black, "color:a", 1.0, 1.6)
	await fade.finished
	_ride = false
	Engine.time_scale = 1.0
	blocking = false
	_skip_label.hide()
	_show_end_screen()


## Пробуждение после руин: резкий вдох — глаза распахиваются, небо от первого лица (солнце
## и облака) -> взгляд опускается: небо уезжает вверх, под ним — сам хаб ->
## камера отъезжает от героя, он вскакивает на платформе портала, оглядывается -> у лавки.
func _golem_wake() -> void:
	var spr := player.get("animated_sprite") as AnimatedSprite2D
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	var base_zoom := cam.zoom if cam else Vector2.ONE
	# Ясная погода — как на небе от первого лица.
	var weather := hub.get_node_or_null("Weather")
	if weather and weather.has_method("set_weather"):
		weather.call("set_weather", 0, true)
	# Герой лежит на платформе портала (портал выдернул его из руин).
	var portal_feet: Vector2 = hub.portal.global_position + Vector2(0, 2)   # = hub.PORTAL_CENTER
	player.global_position = portal_feet - (player.get_feet_position() - player.global_position)
	hub._portal_hint_cd = 999.0
	spr.play(&"death_down")
	spr.frame = spr.sprite_frames.get_frame_count(&"death_down") - 1
	spr.pause()
	if cam:
		cam.zoom = base_zoom * 3.0
		cam.reset_smoothing()
	# Кадр от первого лица: небо, глаза закрыты, рамки нет.
	_black.color.a = 0.0
	_top.position.y = -BAR_H
	_bottom.position.y = 720.0
	var sky := SkyPOV.new()
	sky.size = Vector2(1280, 720)
	_eyelids.get_parent().add_child(sky)
	_eyelids.get_parent().move_child(sky, _eyelids.get_index())
	var glare := ColorRect.new()
	glare.color = Color(1, 1, 0.95, 0.0)
	glare.size = Vector2(1280, 720)
	glare.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_eyelids.get_parent().add_child(glare)
	_eyelids.get_parent().move_child(glare, _eyelids.get_index())
	_eyelids.open = 0.0
	_eyelids.vignette = 0.6
	await _wait(0.6)

	# 1. Резкий вдох: глаза распахиваются, свет слепит.
	Sfx.play(self, Sfx.heartbeat(), -4.0, 1.15)
	glare.color.a = 0.9
	create_tween().tween_property(glare, "color:a", 0.0, 0.9).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	await _eyelids.blink_to(0.5, 0.16)
	await _wait(0.25)
	await _eyelids.blink_to(0.05, 0.1)
	await _eyelids.blink_to(0.8, 0.3)
	await _eyelids.flutter()
	var lt := create_tween().set_parallel()
	lt.tween_property(_eyelids, "open", 1.0, 0.5).set_trans(Tween.TRANS_SINE)
	lt.tween_property(_eyelids, "vignette", 0.3, 0.8)
	# Небо: плывут облака.
	await _wait(2.6)

	# 2. Взгляд вниз: небо уезжает вверх, под ним — хаб с героем крупным планом.
	var tilt := create_tween().set_parallel()
	tilt.tween_property(sky, "look", 1.0, 0.55).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tilt.tween_property(_eyelids, "vignette", 0.0, 0.55)
	await tilt.finished
	sky.queue_free()
	glare.queue_free()
	var portal: CanvasItem = hub.portal
	portal.modulate = Color(1.8, 2.4, 2.8)
	create_tween().tween_property(portal, "modulate", Color.WHITE, 1.6)

	# 3. Камера отъезжает, герой вскакивает.
	if cam:
		create_tween().tween_property(cam, "zoom", base_zoom, 1.1).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_bars(true)
	spr.speed_scale = 1.6
	spr.play_backwards(&"death_down")
	await _wait(0.65)
	spr.speed_scale = 1.0
	_shake_cam(cam, 3.0)
	player.cutscene_face(Vector2.DOWN)
	await _wait(0.35)
	player.cutscene_face(Vector2.LEFT)
	await _wait(0.3)
	player.cutscene_face(Vector2.RIGHT)
	await _wait(0.45)

	# 4. Склейка — он уже у лавки торговца.
	var f := create_tween()
	f.tween_property(_black, "color:a", 1.0, 0.35)
	await f.finished
	player.global_position = TALK_SPOT - (player.get_feet_position() - player.global_position)
	player.cutscene_face(Vector2.RIGHT)
	if cam:
		cam.zoom = base_zoom
		cam.reset_smoothing()
	await _wait(0.25)
	var f2 := create_tween()
	f2.tween_property(_black, "color:a", 0.0, 0.45)
	await f2.finished


func _shake_cam(cam: Camera2D, px: float) -> void:
	if cam == null:
		return
	var t := create_tween()
	for i in 4:
		t.tween_property(cam, "offset", Vector2(randf_range(-px, px), randf_range(-px, px)), 0.04)
	t.tween_property(cam, "offset", Vector2.ZERO, 0.05)


func _process(_delta: float) -> void:
	if _ride:
		var b := harbor.boat
		player.global_position = b.global_position + b.bob_offset() + Harbor.PLAYER_IN_BOAT


func _set_rowing(on: bool) -> void:
	harbor.boat.set_rower(on)
	var sprite := player.get("animated_sprite") as AnimatedSprite2D
	if sprite:
		sprite.visible = not on


func _lines() -> Array:
	if kind == "golem":
		return [
			{"text": "Живой?! Портал полыхнул синим на весь остров — и выплюнул тебя прямо на траву!"},
			{"text": "Говорят, древние руины рухнули. А ты, выходит, был там... Что это у тебя в кулаке?"},
			{"text": "Сердце Каменного Голема. Сорок лет торгую — впервые держу такое в руках."},
			{"text": "На большой земле за него дадут втрое больше, чем ты мне должен."},
			{"text": "Так что слушай: сердце — мне, а твой долг... уплачен. Весь. До последней монеты."},
			{"text": "Ты свободен, путник. Лодка у пристани ждёт. Плыви домой — и больше не занимай у кого попало!"},
		]
	return [
		{"text": "Последняя монета... Всё сходится. Долг уплачен!"},
		{"text": "Признаться, не думал, что ты справишься. Многие так и остались на этом острове."},
		{"text": "Ты свободен, путник. Лодка у пристани ждёт. Плыви домой!"},
	]


# --- Финальный экран -----------------------------------------------------------------------

func _show_end_screen() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 60
	layer.scale = Vector2(2, 2)
	add_child(layer)
	var root := Control.new()
	root.theme = UIKit.theme()
	root.size = Vector2(640, 360)
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.02, 0.05)
	bg.size = root.size
	root.add_child(bg)

	var title := UIKit.label("FREE AT LAST", 64, UIKit.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	title.position = Vector2(0, 34)
	title.size = Vector2(640, 34)
	var sub_text := "The Stone Golem fell. The debt is paid." if kind == "golem" else "Every last coin repaid."
	var sub := UIKit.label(sub_text, 32, UIKit.C_PARCHMENT, HORIZONTAL_ALIGNMENT_CENTER)
	sub.position = Vector2(0, 74)
	sub.size = Vector2(640, 18)
	var line := ColorRect.new()
	line.color = Color(UIKit.C_GOLD, 0.6)
	line.position = Vector2(320, 98)
	line.size = Vector2(0, 2)

	var stats := [
		["Days on the island", str(GameState.day)],
		["Debt repaid", "%dg" % GameState.START_DEBT],
		["Late payments", str(GameState.strikes)],
		["Stone Golem", "Slain" if GameState.boss_defeated else "Still sleeping"],
		["Blade / Armor", "Lv%d / Lv%d" % [GameState.upgrade_levels.get("blade", 0), GameState.upgrade_levels.get("armor", 0)]],
	]
	var rows: Array[Control] = []
	for i in stats.size():
		var row := Control.new()
		row.position = Vector2(170, 112 + i * 18)
		row.size = Vector2(300, 16)
		var l := UIKit.label(stats[i][0], 20, UIKit.C_MUTED)
		l.size = Vector2(180, 14)
		row.add_child(l)
		var v := UIKit.label(stats[i][1], 20, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		v.size = Vector2(300, 14)
		row.add_child(v)
		rows.append(row)

	var credits := UIKit.label("SUNSTONE  -  made with love and Claude\nFont: Fusion Pixel by TakWolf (OFL)  -  art credits in CREDITS.md\nThanks for playing!",
		20, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	credits.position = Vector2(0, 222)
	credits.size = Vector2(640, 40)

	var button := UIKit.button("Main Menu", 120, 24)
	button.position = Vector2(260, 300)
	button.pressed.connect(_to_menu)

	var nodes: Array = [title, sub, line]
	nodes.append_array(rows)
	nodes.append_array([credits, button])
	for n: Control in nodes:
		n.modulate.a = 0.0
		root.add_child(n)
	var t := create_tween()
	t.tween_interval(0.6)
	t.tween_property(title, "modulate:a", 1.0, 1.2)
	t.parallel().tween_property(title, "position:y", 30.0, 1.2).set_trans(Tween.TRANS_SINE)
	t.tween_property(sub, "modulate:a", 1.0, 0.8)
	t.parallel().tween_property(line, "modulate:a", 1.0, 0.1)
	t.parallel().tween_property(line, "size:x", 300.0, 0.8)
	t.parallel().tween_property(line, "position:x", 170.0, 0.8)
	for r in rows:
		t.tween_property(r, "modulate:a", 1.0, 0.35)
	t.tween_interval(0.4)
	t.tween_property(credits, "modulate:a", 1.0, 1.0)
	t.tween_property(button, "modulate:a", 1.0, 0.5)
	Sfx.play(self, Sfx.whoosh(), -10.0, 0.6)


func _to_menu() -> void:
	GameState.ending_pending = ""
	GameState.is_game_over = true      # часы стоят до новой игры
	finished.emit()
	get_tree().change_scene_to_file("res://main_menu.tscn")


# --- Кинорамка ---------------------------------------------------------------------------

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
	_eyelids = Eyelids.new()
	_eyelids.open = 1.0
	_eyelids.size = root.size
	root.add_child(_eyelids)
	_top = ColorRect.new()
	_top.color = Color.BLACK
	_top.size = Vector2(1280, BAR_H)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_top)
	_bottom = ColorRect.new()
	_bottom.color = Color.BLACK
	_bottom.size = Vector2(1280, BAR_H)
	_bottom.position = Vector2(0, 720 - BAR_H)
	_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_bottom)
	_skip_label = UIKit.label("[Esc] skip", 20, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_skip_label.position = Vector2(1280 - 220, 36)
	_skip_label.size = Vector2(196, 24)
	root.add_child(_skip_label)


func _bars(on: bool) -> void:
	var t := create_tween().set_parallel()
	t.tween_property(_top, "position:y", 0.0 if on else -BAR_H, 0.5).set_trans(Tween.TRANS_SINE)
	t.tween_property(_bottom, "position:y", 720.0 - BAR_H if on else 720.0, 0.5).set_trans(Tween.TRANS_SINE)
	t.tween_property(_skip_label, "modulate:a", 1.0 if on else 0.0, 0.2)


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, false).timeout


# =========================================================================================
## Вид от первого лица: герой лежит на платформе портала и смотрит в небо — только солнце и облака.
## Арт — tools/gen_ending_art.py (Sprites/Ending, сетка 320x180, здесь x4): небо с солнцем,
## дальние и ближние облака (параллакс, дрейф, лёгкое покачивание — «дыхание»).
## look 0..1 — взгляд вниз: слои уезжают вверх с разной скоростью, а под ними прозрачно —
## виден сам хаб (переход в обычный 2D-вид).
class SkyPOV extends Control:
	const DIR := "res://Sprites/Ending/"
	const K := 4.0
	var look: float = 0.0
	var _t: float = 0.0
	var _sky: Texture2D
	var _clouds: Array = []      # [tex, pos (пиксели арта), скорость, слой 0 — дальний / 1 — ближний]

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sky = load(DIR + "sky_pov.png")
		var far_pos := [Vector2(20, 40), Vector2(150, 78), Vector2(232, 104)]
		for i in 3:
			_clouds.append([load(DIR + "cloud_far_%d.png" % i), far_pos[i], randf_range(2.5, 4.0), 0])
		var near_pos := [Vector2(160, 26), Vector2(110, 112), Vector2(6, 66), Vector2(214, 84)]
		for i in 4:
			_clouds.append([load(DIR + "cloud_%d.png" % i), near_pos[i], randf_range(6.0, 9.0), 1])

	func _process(delta: float) -> void:
		_t += delta
		for c: Array in _clouds:
			var p: Vector2 = c[1]
			p.x += float(c[2]) * delta
			var tex: Texture2D = c[0]
			if p.x > 330.0:
				p.x = -float(tex.get_width()) - 10.0
			c[1] = p
		queue_redraw()

	func _art(tex: Texture2D, pos: Vector2, shift: float) -> void:
		var p := (pos * K + Vector2(0, shift)).snapped(Vector2(K, K))
		draw_texture_rect(tex, Rect2(p, tex.get_size() * K), false)

	func _draw() -> void:
		var dip := -look * size.y * 1.15
		var sway := Vector2(sin(_t * 0.6) * 1.2, sin(_t * 0.85) * 0.8)
		_art(_sky, sway * 0.3, dip * 0.85)
		# Блик солнца пульсирует.
		var sun := (Vector2(262, 30) + sway * 0.3) * K + Vector2(0, dip * 0.85)
		var pulse := 0.5 + 0.5 * sin(_t * 1.7)
		for i in 3:
			draw_circle(sun, 90.0 + i * 70.0 + pulse * 10.0, Color(1, 0.98, 0.85, 0.07 - i * 0.02))
		for c: Array in _clouds:
			var layer: int = c[3]
			_art(c[0], c[1] + sway * (0.4 if layer == 0 else 0.6), dip * (0.9 if layer == 0 else 1.0))



