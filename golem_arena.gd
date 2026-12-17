class_name GolemArena
extends Node2D
## Арена Каменного Голема (контракт WANTED: Stone Golem с доски объявлений, конец игры).
## Вся арена строится кодом: пол из TX Tileset Stone Ground, задняя стена с аркой-вратами,
## колонны, 8 жаровен со светом, рунный круг в полу, трещины, обломки, пыль в воздухе.
##
## Катсцена (Esc — перемотать): герой прибывает телепортом -> кинорамка -> гул и пыль с потолка ->
## жаровни вспыхивают парами от входа к вратам -> камера наезжает на голема-статую ->
## у него загораются глаза, руны в полу наливаются светом -> РЫК (ударные волны, тряска,
## камни с потолка, вспышка, титр STONE GOLEM) -> камера возвращается, появляется полоса HP.
##
## Бой: голем бьёт шипами по линии (см. golem_boss.gd), с потолка падают камни (тень-метка
## на полу). Фаза 2 (50% HP): ярость, миньоны из врат, камнепад чаще, а руины начинают
## рушиться — у стен падают валуны и остаются лежать (арена тесней).
## Победа: замедление, вспышка, миньоны рассыпаются, выпадает Каменное сердце -> руины обваливаются
## целиком (выхода нет), удар свода сбивает героя с ног -> от первого лица: веки тяжелеют, на
## героя опускается синий луч портала, всё становится синим, глаза закрываются ->
## GameState.start_ending("golem") -> хаб: голубое небо с облаками, герой у портала (ending_cutscene.gd).

const TILE := 32
const COLS := 36
const ROWS := 22
const WALL_ROWS := 4
## Начало координат героя/врагов — на 40px выше ног (для y-сортировки как у героя).
const SORT_LIFT := 40.0
const VIEW_CENTER := Vector2(COLS * TILE * 0.5, ROWS * TILE * 0.5)
const FLOOR_RECT := Rect2(TILE, WALL_ROWS * TILE, (COLS - 2) * TILE, (ROWS - WALL_ROWS - 1) * TILE)
const CIRCLE_CENTER := Vector2(COLS * TILE * 0.5, 13.0 * TILE)
const PLAYER_SPAWN := Vector2(COLS * TILE * 0.5, (ROWS - 3) * TILE)
const BOSS_SPOT := Vector2(COLS * TILE * 0.5, (WALL_ROWS + 3.5) * TILE)
## Свет арены (множитель к свету суток): сумрачные руины.
const GLOOM := Color(0.46, 0.42, 0.56)
const BAR_H := 48.0

const GOLEM_SCENE := preload("res://golem.tscn")
const MINION_SCENE := preload("res://golem_minion.tscn")
## Разрушение (фаза 2): куски кладки из тайлсета стены — плиты свода и обломки задней стены.
const WALL_TEX := preload("res://TX Tileset Wall.png")
const SLAB_REGIONS := [Rect2(32, 192, 128, 64), Rect2(32, 96, 96, 64), Rect2(32, 288, 64, 64),
	Rect2(128, 288, 64, 64), Rect2(160, 32, 96, 96)]
## Плита свода раз в SLAB_EVERY секунд, всего завалов не больше SLAB_MAX.
const SLAB_EVERY := Vector2(6.5, 9.0)
const SLAB_MAX := 9
const FLOOR_VARIANTS := [Vector2i(0, 5), Vector2i(1, 5), Vector2i(2, 5), Vector2i(0, 7), Vector2i(1, 7), Vector2i(2, 7)]

@onready var entities: Node2D = $Entities
@onready var player: Node2D = $Entities/Player
@onready var hud: CanvasLayer = $HUD

var golem: CharacterBody2D
var boss_bar: BossHPBar
var fx_layer: Node2D
var overhead: Node2D

var _floor_art: _FloorArt
var _braziers: Array = []           # пары жаровен снизу вверх
var _cam: Camera2D
var _eyes: _Eyes
var _ceiling_dust: CPUParticles2D
var _minions: Array = []
var _fight: bool = false
var _finished: bool = false
var _cutscene: bool = false
var _skipping: bool = false
var _rock_timer: float = 0.0
var _slab_timer: float = 0.0
var _rubble_spots: Array[Vector2] = []
var _black: ColorRect
var _gate: Sprite2D
var _eyelids: Eyelids

var _cine: CanvasLayer
var _bar_top: ColorRect
var _bar_bottom: ColorRect
var _skip_label: PixelLabel


func _ready() -> void:
	randomize()
	GameState.weather_tint = GLOOM
	GameState.clock_paused = true
	_build_floor()
	_build_bounds()
	_build_props()
	_build_air()
	_spawn_golem()
	boss_bar = BossHPBar.new()
	add_child(boss_bar)
	_build_cinema()
	_setup_camera()
	_place_player()
	_play_intro.call_deferred()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	GameState.weather_tint = Color.WHITE
	GameState.clock_paused = false


# =======================================================================================
# Постройка арены
# =======================================================================================

func _build_floor() -> void:
	var floor_root := Node2D.new()
	floor_root.name = "Floor"
	add_child(floor_root)
	move_child(floor_root, 0)
	fx_layer = Node2D.new()
	fx_layer.name = "FloorFX"
	add_child(fx_layer)
	move_child(fx_layer, 1)
	overhead = Node2D.new()
	overhead.name = "Overhead"
	overhead.z_index = 40
	add_child(overhead)

	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	var stone := _add_source(ts, "res://TX Tileset Stone Ground.png")
	var wall := _add_source(ts, "res://TX Tileset Wall.png")
	var tiles := TileMapLayer.new()
	tiles.name = "Tiles"
	tiles.tile_set = ts
	floor_root.add_child(tiles)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7071
	for y in range(WALL_ROWS, ROWS - 1):
		for x in range(1, COLS - 1):
			var v: Vector2i = Vector2i(1, 1) if rng.randf() < 0.8 else FLOOR_VARIANTS[rng.randi() % FLOOR_VARIANTS.size()]
			_set_tile(tiles, ts, stone, Vector2i(x, y), v)
	# Задняя стена: карниз, два ряда старой кладки, низ кладки.
	for x in COLS:
		_set_tile(tiles, ts, wall, Vector2i(x, 0), Vector2i(2, 3))
		_set_tile(tiles, ts, wall, Vector2i(x, 1), Vector2i(1 + x % 4, 6))
		_set_tile(tiles, ts, wall, Vector2i(x, 2), Vector2i(1 + x % 4, 7))
		_set_tile(tiles, ts, wall, Vector2i(x, 3), Vector2i(2, 4))

	_floor_art = _FloorArt.new()
	_floor_art.name = "FloorArt"
	floor_root.add_child(_floor_art)
	_floor_art.build(rng)

	# Арка-врата за спиной голема (TX Struct, в 2 раза крупнее тайлов).
	var gate := Sprite2D.new()
	_gate = gate
	gate.texture = load("res://TX Struct.png")
	gate.region_enabled = true
	gate.region_rect = Rect2(13 * TILE, 4 * TILE, 2 * TILE, 2 * TILE)
	gate.scale = Vector2(2, 2)
	gate.position = Vector2(VIEW_CENTER.x, WALL_ROWS * TILE - 2 * TILE + 4)
	floor_root.add_child(gate)


func _add_source(ts: TileSet, path: String) -> int:
	var src := TileSetAtlasSource.new()
	src.texture = load(path)
	src.texture_region_size = Vector2i(TILE, TILE)
	return ts.add_source(src)


func _set_tile(layer: TileMapLayer, ts: TileSet, source: int, cell: Vector2i, atlas: Vector2i) -> void:
	var src := ts.get_source(source) as TileSetAtlasSource
	if not src.has_tile(atlas):
		src.create_tile(atlas)
	layer.set_cell(cell, source, atlas)


## Невидимые стены по краю пола.
func _build_bounds() -> void:
	var body := StaticBody2D.new()
	body.name = "Bounds"
	add_child(body)
	var w := COLS * TILE
	var h := ROWS * TILE
	for r: Rect2 in [Rect2(0, 0, w, WALL_ROWS * TILE + 8), Rect2(0, 0, TILE, h), Rect2(w - TILE, 0, TILE, h),
			Rect2(0, h - TILE, w, TILE)]:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = r.size
		shape.shape = rect
		shape.position = r.get_center()
		body.add_child(shape)


func _build_props() -> void:
	# Жаровни: пары снизу вверх (так они и зажигаются в катсцене), последняя пара — у врат.
	var rows := [17.6, 12.6, 7.6]
	for ry: float in rows:
		var pair: Array = []
		for x: float in [2.3 * TILE, COLS * TILE - 2.3 * TILE]:
			pair.append(_add_brazier(Vector2(x, ry * TILE)))
		_braziers.append(pair)
	var gate_pair: Array = []
	for dx: float in [-118.0, 118.0]:
		gate_pair.append(_add_brazier(Vector2(VIEW_CENTER.x + dx, (WALL_ROWS + 0.9) * TILE)))
	_braziers.append(gate_pair)


func _add_brazier(base: Vector2) -> _Brazier:
	var b := _Brazier.new()
	b.position = base - Vector2(0, SORT_LIFT)
	entities.add_child(b)
	return b


## Пыль в воздухе (всегда) и осыпь с потолка (для тряски).
func _build_air() -> void:
	var motes := CPUParticles2D.new()
	motes.amount = 40
	motes.lifetime = 7.0
	motes.preprocess = 7.0
	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	motes.emission_rect_extents = FLOOR_RECT.size * 0.5
	motes.position = FLOOR_RECT.get_center()
	motes.direction = Vector2(0.3, -1)
	motes.spread = 60.0
	motes.gravity = Vector2.ZERO
	motes.initial_velocity_min = 4.0
	motes.initial_velocity_max = 12.0
	motes.scale_amount_min = 2.0
	motes.scale_amount_max = 3.0
	motes.color_ramp = _ramp([Color(1, 0.9, 0.7, 0), Color(1, 0.9, 0.7, 0.35), Color(1, 0.9, 0.7, 0)])
	overhead.add_child(motes)

	_ceiling_dust = CPUParticles2D.new()
	_ceiling_dust.emitting = false
	_ceiling_dust.one_shot = true
	_ceiling_dust.explosiveness = 0.6
	_ceiling_dust.amount = 90
	_ceiling_dust.lifetime = 1.6
	_ceiling_dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_ceiling_dust.emission_rect_extents = Vector2(FLOOR_RECT.size.x * 0.5, 60)
	_ceiling_dust.position = Vector2(VIEW_CENTER.x, FLOOR_RECT.position.y + 40)
	_ceiling_dust.direction = Vector2.DOWN
	_ceiling_dust.spread = 10.0
	_ceiling_dust.gravity = Vector2(0, 420)
	_ceiling_dust.initial_velocity_min = 20.0
	_ceiling_dust.initial_velocity_max = 80.0
	_ceiling_dust.scale_amount_min = 2.0
	_ceiling_dust.scale_amount_max = 5.0
	_ceiling_dust.color_ramp = _ramp([Color(0.62, 0.58, 0.55, 0.9), Color(0.5, 0.46, 0.44, 0.7), Color(0.4, 0.38, 0.36, 0)])
	overhead.add_child(_ceiling_dust)

	# Тьма за пределами арены (как туман у комнат леса).
	var void_ := _Void.new()
	void_.arena = Rect2(0, 0, COLS * TILE, ROWS * TILE)
	add_child(void_)


static func _ramp(colors: Array) -> Gradient:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in colors.size():
		offsets.append(float(i) / maxf(1.0, colors.size() - 1))
		cols.append(colors[i])
	g.offsets = offsets
	g.colors = cols
	return g


## Пламя жаровни: жёлтое -> оранжевое -> красное -> прозрачное (в ярости — багровое).
static func fire_ramp(rage: bool) -> Gradient:
	if rage:
		return _ramp([Color(1, 0.75, 0.5, 1), Color(1, 0.3, 0.12, 0.95), Color(0.6, 0.05, 0.08, 0.7), Color(0.2, 0, 0, 0)])
	return _ramp([Color(1, 0.95, 0.6, 1), Color(1, 0.62, 0.2, 0.95), Color(0.85, 0.25, 0.08, 0.7), Color(0.3, 0.05, 0, 0)])


static func light_texture() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	return t


func _spawn_golem() -> void:
	golem = GOLEM_SCENE.instantiate()
	golem.set("fx_layer", fx_layer)
	# HP — от урона героя: бой длится ~20 точных ударов при любой прокачке клинка.
	golem.set("max_hp", 16 * GameState.player_damage() + 8 + 4 * maxi(0, GameState.difficulty() - 2))
	golem.position = BOSS_SPOT - Vector2(0, SORT_LIFT)
	entities.add_child(golem)
	# Спит грудой камней в рунном круге.
	golem.call("sleep_as_rubble")
	var spr: AnimatedSprite2D = golem.get("animated_sprite")
	spr.modulate = Color(0.62, 0.6, 0.68)
	_eyes = _Eyes.new()
	golem.add_child(_eyes)
	golem.connect("health_changed", _on_golem_hp)
	golem.connect("phase_started", _on_golem_phase)
	golem.connect("slammed", _on_golem_slam)
	golem.connect("died", _on_golem_died.unbind(1))


func _setup_camera() -> void:
	_cam = player.get_node_or_null("Camera2D") as Camera2D
	if _cam == null:
		return
	_cam.top_level = true
	_cam.position_smoothing_enabled = false
	_cam.global_position = VIEW_CENTER
	_cam.reset_smoothing()


func _place_player() -> void:
	var feet_offset: Vector2 = player.call("get_feet_position") - player.global_position
	player.global_position = PLAYER_SPAWN - feet_offset


func _player_feet() -> Vector2:
	return player.call("get_feet_position")


func _player_alive() -> bool:
	return is_instance_valid(player) and player.call("is_alive")


# =======================================================================================
# Катсцена
# =======================================================================================

func _build_cinema() -> void:
	_cine = CanvasLayer.new()
	_cine.layer = 60
	_cine.scale = Vector2(2, 2)
	add_child(_cine)
	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 0)
	_black.size = Vector2(640, 360)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cine.add_child(_black)
	_bar_top = ColorRect.new()
	_bar_top.color = Color.BLACK
	_bar_top.size = Vector2(640, BAR_H)
	_bar_top.position.y = -BAR_H
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cine.add_child(_bar_top)
	_bar_bottom = ColorRect.new()
	_bar_bottom.color = Color.BLACK
	_bar_bottom.size = Vector2(640, BAR_H)
	_bar_bottom.position.y = 360
	_bar_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cine.add_child(_bar_bottom)
	# Веки (финал от первого лица) — отдельный слой на весь экран (1280x720).
	var pov := CanvasLayer.new()
	pov.layer = 59
	add_child(pov)
	_eyelids = Eyelids.new()
	_eyelids.open = 1.0
	_eyelids.size = Vector2(1280, 720)
	pov.add_child(_eyelids)
	_skip_label = UIKit.label("[Esc] skip", 16, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	_skip_label.position = Vector2(500, 14)
	_skip_label.size = Vector2(130, 12)
	_bar_bottom.add_child(_skip_label)


func _letterbox(on: bool, time: float = 0.5) -> void:
	var t := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_property(_bar_top, "position:y", 0.0 if on else -BAR_H, time)
	t.tween_property(_bar_bottom, "position:y", 360.0 - BAR_H if on else 360.0, time)


func _set_hud_visible(v: bool) -> void:
	hud.visible = v
	for c in hud.find_children("*", "CanvasLayer", true, false):
		(c as CanvasLayer).visible = v


func _unhandled_input(event: InputEvent) -> void:
	if _cutscene and not _skipping and event.is_action_pressed("ui_cancel"):
		_skipping = true
		_skip_label.hide()
		Engine.time_scale = 6.0
		get_viewport().set_input_as_handled()


func _wait(t: float) -> Signal:
	return get_tree().create_timer(t).timeout


func _play_intro() -> void:
	if GameState.debug_finale:
		GameState.debug_finale = false
		await _debug_finale()
		return
	_cutscene = true
	_set_hud_visible(false)
	player.call("set_controls_enabled", false)
	_letterbox(true)
	if GameState.arrived_by_teleport:
		GameState.arrived_by_teleport = false
		TeleportFX.arrive(player)
		await _wait(1.6)
		player.call("set_controls_enabled", false)   # прибытие само включает управление
	else:
		await _wait(0.6)
	_caption("THE ANCIENT RUINS", "Something stirs beneath the stone...", UIKit.C_PARCHMENT, 2.6)

	# Герой делает пару шагов к центру.
	var tw: Tween = player.call("cutscene_move", player.global_position + Vector2(0, -80), 95.0, false)
	await tw.finished
	player.call("cutscene_face", Vector2.UP, "idle_")

	# Гул: пол дрожит, с потолка сыплется пыль.
	Sfx.play(self, Sfx.rumble(), -4.0)
	_shake(4.0, 1.1)
	_dust(40)
	await _wait(1.1)

	# Жаровни вспыхивают парами — к вратам.
	for pair: Array in _braziers:
		for b: _Brazier in pair:
			b.ignite()
		Sfx.play(self, Sfx.whoosh(), -8.0, randf_range(0.9, 1.1))
		await _wait(0.42)
	await _wait(0.3)

	# Наезд камеры на голема.
	var head := BOSS_SPOT + Vector2(0, -90)
	var cam_t := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	cam_t.tween_property(_cam, "global_position", head, 1.4)
	cam_t.tween_property(_cam, "zoom", Vector2(1.8, 1.8), 1.4)
	await cam_t.finished

	# Руны под грудой камней наливаются светом — и камни собираются в голема.
	Sfx.play(self, Sfx.rumble(), -2.0, 0.8)
	create_tween().tween_property(_floor_art, "glow", 0.55, 1.0)
	_shake(3.0, 1.0)
	await _wait(1.0)
	var rise_len: float = golem.call("rise")
	create_tween().tween_property(golem.get("animated_sprite"), "modulate", Color.WHITE, rise_len)
	_shake(5.0, rise_len)
	_dust(50)
	for i in 3:
		Sfx.play(self, Sfx.boom(), -6.0, 0.6 + 0.15 * i)
		await _wait(rise_len / 3.0)
	await _wait(0.25)

	# Глаза загораются.
	_eyes.open()
	Sfx.play(self, Sfx.boom(), -6.0, 0.5)
	await _wait(1.0)

	# РЫК: присед, корпус назад, пасть открыта, в груди разгорается каменное сердце.
	_eyes.close(0.2)
	golem.call("roar")
	await _wait(0.6)
	_roar_fx()
	_caption("STONE GOLEM", "Guardian of the Ruins", UIKit.C_TAN, 3.0, true)
	await _wait(1.9)

	# Камера возвращается, начинается бой.
	cam_t = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	cam_t.tween_property(_cam, "global_position", VIEW_CENTER, 0.9)
	cam_t.tween_property(_cam, "zoom", Vector2.ONE, 0.9)
	_letterbox(false, 0.7)
	await cam_t.finished
	_cutscene = false
	Engine.time_scale = 1.0
	_set_hud_visible(true)
	boss_bar.set_hp(int(golem.get("hp")), int(golem.get("max_hp")))
	boss_bar.show_bar()
	_start_fight()


## Отладка: без вступления — голем уже стоит, через секунду теряет половину HP (рык, катаклизм,
## разрушение арены), ещё через 8 секунд погибает -> обвал -> синий луч портала -> финал в хабе.
## Герой на это время неуязвим.
func _debug_finale() -> void:
	for pair: Array in _braziers:
		for b: _Brazier in pair:
			b.ignite()
	_floor_art.glow = 0.35
	golem.set("_roaring", false)
	(golem.get("animated_sprite") as AnimatedSprite2D).modulate = Color.WHITE
	player.set("_invuln_timer", 9999.0)
	boss_bar.set_hp(int(golem.get("hp")), int(golem.get("max_hp")))
	boss_bar.show_bar()
	_start_fight()
	await _wait(1.5)
	golem.call("take_damage", ceili(int(golem.get("max_hp")) * 0.5) + 1, Vector2.ZERO)
	await _wait(9.0)
	# Во время рыка голем неуязвим — бьём, пока не упадёт.
	while is_instance_valid(golem) and int(golem.get("hp")) > 0:
		golem.call("take_damage", 9999, Vector2.ZERO)
		await _wait(0.5)


## Сам рык: звук, ударные волны, тряска, вспышка, камни и пыль с потолка, жаровни вспыхивают.
func _roar_fx() -> void:
	var chest: Vector2 = golem.global_position + Vector2(0, -50)
	Sfx.play(self, Sfx.roar(), 0.0)
	_flash(Color(1, 0.85, 0.7, 0.55), 0.35)
	_shake(13.0, 1.6)
	_dust(90)
	for i in 3:
		var wave := _Shockwave.new()
		wave.position = chest
		overhead.add_child(wave)
		wave.play(0.18 * i, Color(1.0, 0.75, 0.45) if i == 0 else Color(1, 1, 1))
	for pair: Array in _braziers:
		for b: _Brazier in pair:
			b.flare(1.0)
	var t := create_tween()
	t.tween_property(_floor_art, "glow", 1.0, 0.3)
	t.tween_property(_floor_art, "glow", 0.35, 2.0)
	# Пара декоративных камней с потолка (не ранят).
	for i in 5:
		var p := Vector2(randf_range(FLOOR_RECT.position.x + 60, FLOOR_RECT.end.x - 60),
			randf_range(FLOOR_RECT.position.y + 120, FLOOR_RECT.end.y - 40))
		_drop_rock(p, 0.5 + i * 0.22, false)


## Титр по центру нижней части экрана. big — крупное имя босса с красной чертой.
func _caption(title: String, sub: String, color: Color, time: float, big: bool = false) -> void:
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size = Vector2(640, 80)
	box.position = Vector2(0, 228 if big else 250)
	box.modulate.a = 0.0
	_cine.add_child(box)
	var l := UIKit.label(title, 64 if big else 32, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.size = Vector2(640, 34 if big else 18)
	box.add_child(l)
	var line := ColorRect.new()
	line.color = Color(0.8, 0.15, 0.1) if big else Color(color, 0.6)
	line.size = Vector2(0, 2)
	line.position = Vector2(320, (36 if big else 20))
	box.add_child(line)
	var s := UIKit.label(sub, 20, UIKit.C_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	s.position.y = 42 if big else 24
	s.size = Vector2(640, 12)
	box.add_child(s)
	var w := 220.0 if big else 140.0
	var t := create_tween()
	t.tween_property(box, "modulate:a", 1.0, 0.3)
	t.parallel().tween_property(box, "position:y", box.position.y - 6.0, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(line, "size:x", w, 0.5)
	t.parallel().tween_property(line, "position:x", 320.0 - w * 0.5, 0.5)
	t.tween_interval(time)
	t.tween_property(box, "modulate:a", 0.0, 0.5)
	t.tween_callback(box.queue_free)


func _flash(c: Color, time: float) -> void:
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size = Vector2(640, 360)
	_cine.add_child(r)
	_cine.move_child(r, 0)
	var t := create_tween()
	t.tween_property(r, "color:a", 0.0, time)
	t.tween_callback(r.queue_free)


func _shake(strength: float, duration: float) -> void:
	if _cam == null:
		return
	var t := create_tween()
	var steps := maxi(2, int(duration / 0.04))
	for i in steps:
		var k := 1.0 - float(i) / steps
		t.tween_property(_cam, "offset", Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength * k, duration / steps)
	t.tween_property(_cam, "offset", Vector2.ZERO, 0.04)


func _dust(amount: int) -> void:
	_ceiling_dust.amount = amount
	_ceiling_dust.restart()
	_ceiling_dust.emitting = true


# =======================================================================================
# Бой
# =======================================================================================

func _start_fight() -> void:
	golem.call("wake")
	player.call("set_controls_enabled", true)
	GameState.clock_paused = false
	_fight = true
	_rock_timer = 4.5
	hud.call("show_hint", "Stay off the red line - its stone spikes run along the ground!", 4.0)


func _physics_process(delta: float) -> void:
	if not _fight or _finished or not _player_alive():
		return
	var enraged := int(golem.get("phase")) >= 2
	_rock_timer -= delta
	if _rock_timer <= 0.0:
		_rock_timer = randf_range(2.6, 3.4) if enraged else randf_range(5.5, 7.0)
		_rock_volley(3 if enraged else 1)
	# Фаза 2: руины продолжают рушиться — с потолка падают плиты свода и остаются завалами.
	if enraged and _rubble_spots.size() < SLAB_MAX:
		_slab_timer -= delta
		if _slab_timer <= 0.0:
			_slab_timer = randf_range(SLAB_EVERY.x, SLAB_EVERY.y)
			_drop_slab_random(true)


## Камнепад: первый камень — туда, куда бежит герой, остальные — рядом, но не вплотную.
func _rock_volley(count: int) -> void:
	var feet := _player_feet()
	var lead: Vector2 = (player as CharacterBody2D).velocity * 0.45
	var spots: Array[Vector2] = [_clamp_floor(feet + lead)]
	for i in count - 1:
		var p := Vector2.INF
		for attempt in 10:
			var c := _clamp_floor(feet + Vector2.from_angle(randf() * TAU) * randf_range(90, 260))
			var ok := true
			for s: Vector2 in spots:
				if s.distance_to(c) < 80.0:
					ok = false
			if ok:
				p = c
				break
		if p != Vector2.INF:
			spots.append(p)
	for i in spots.size():
		_drop_rock(spots[i], 1.05 + i * 0.18, true)


func _clamp_floor(p: Vector2) -> Vector2:
	var r := FLOOR_RECT.grow(-36)
	return Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y + 30, r.end.y))


func _drop_rock(at: Vector2, warn: float, damaging: bool) -> void:
	var rock := _FallingRock.new()
	rock.position = at
	rock.warn = warn
	rock.damaging = damaging and not _finished
	rock.player = player
	rock.landed.connect(_on_rock_landed)
	overhead.add_child(rock)


func _on_rock_landed(_at: Vector2) -> void:
	_shake(3.5, 0.18)
	Sfx.play(self, Sfx.boom(), -12.0, randf_range(1.2, 1.5))


## Плита свода в свободном месте: подальше от героя, голема и других завалов.
func _drop_slab_random(damaging: bool) -> void:
	var feet := _player_feet() if _player_alive() else VIEW_CENTER
	var gpos: Vector2 = golem.global_position if is_instance_valid(golem) else BOSS_SPOT
	var r := FLOOR_RECT.grow(-70)
	for attempt in 24:
		var p := Vector2(randf_range(r.position.x, r.end.x), randf_range(r.position.y + 70, r.end.y))
		if p.distance_to(feet) < 210.0 or p.distance_to(gpos) < 170.0:
			continue
		var ok := true
		for o: Vector2 in _rubble_spots:
			if o.distance_to(p) < 150.0:
				ok = false
		if ok:
			_drop_slab(p + Vector2(0, -760), p, 1.5, damaging, randf_range(1.7, 2.3))
			return


## Кусок кладки летит из start в target (с неба или из стены), вращаясь; тень-метка на полу.
func _drop_slab(start: Vector2, target: Vector2, warn: float, damaging: bool, k: float,
		straight: bool = false) -> void:
	_rubble_spots.append(target)
	var slab := _Slab.new()
	slab.straight = straight
	if straight:
		slab.region = SLAB_REGIONS[0]
	slab.position = target
	slab.start = start
	slab.warn = warn
	slab.damaging = damaging and not _finished
	slab.player = player
	if not straight:
		slab.region = SLAB_REGIONS[randi() % SLAB_REGIONS.size()]
	slab.k = k
	slab.landed.connect(_on_slab_landed)
	# Отвесная плита ложится за спину героя — летит на слое под персонажами, без скачка слоёв.
	(fx_layer if straight else overhead).add_child(slab)


func _on_slab_landed(at: Vector2, region: Rect2, k: float, rot: float) -> void:
	_shake(11.0, 0.45)
	Sfx.play(self, Sfx.boom(), 0.0, randf_range(0.5, 0.65))
	_dust_cloud(at, 1.0)
	_debris_burst(at)
	var wave := _Shockwave.new()
	wave.position = at
	fx_layer.add_child(wave)
	wave.play(0.0, Color(0.8, 0.72, 0.62), 170.0)
	var rub := _SlabRubble.new()
	rub.position = at - Vector2(0, SORT_LIFT)
	rub.region = region
	rub.k = k
	rub.rot = rot
	entities.add_child(rub)


## Клубы пыли: мягкие круги (текстура света), расползаются и тают.
func _dust_cloud(at: Vector2, size_k: float) -> void:
	var p := CPUParticles2D.new()
	p.texture = light_texture()
	p.one_shot = true
	p.explosiveness = 0.85
	p.amount = 18
	p.lifetime = 2.2
	p.position = at
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 30.0 * size_k
	p.direction = Vector2.UP
	p.spread = 180.0
	p.gravity = Vector2(0, -12)
	p.initial_velocity_min = 40.0 * size_k
	p.initial_velocity_max = 120.0 * size_k
	p.damping_min = 60.0
	p.damping_max = 90.0
	p.scale_amount_min = 0.25 * size_k
	p.scale_amount_max = 0.55 * size_k
	p.color_ramp = _ramp([Color(0.62, 0.56, 0.5, 0.0), Color(0.6, 0.55, 0.5, 0.55), Color(0.5, 0.46, 0.43, 0.0)])
	overhead.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Осколки кладки разлетаются от удара.
func _debris_burst(at: Vector2) -> void:
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 26
	p.lifetime = 0.9
	p.position = at
	p.direction = Vector2.UP
	p.spread = 80.0
	p.gravity = Vector2(0, 900)
	p.initial_velocity_min = 180.0
	p.initial_velocity_max = 380.0
	p.scale_amount_min = 4.0
	p.scale_amount_max = 9.0
	p.angular_velocity_min = -300.0
	p.angular_velocity_max = 300.0
	p.color_ramp = _ramp([Color(0.55, 0.5, 0.52), Color(0.42, 0.38, 0.4), Color(0.3, 0.27, 0.3, 0.0)])
	overhead.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Катаклизм при переходе голема в фазу 2: задняя стена проламывается, рушится арка врат,
## с потолка падают огромные плиты, пол раскалывается раскалёнными трещинами, жаровни падают.
func _cataclysm() -> void:
	hud.call("show_hint", "The ruins are collapsing!", 3.5)
	Sfx.play(self, Sfx.rumble(), 2.0, 0.55)
	_flash(Color(1, 0.35, 0.2, 0.45), 0.7)
	_shake(15.0, 2.6)
	_dust(140)
	# Пролом задней стены в четырёх местах: кладка вываливается на арену.
	var xs := [5.0, 10.5, 25.5, 31.0]
	xs.shuffle()
	for x: float in xs:
		var px := x * TILE
		_floor_art.add_breach(px)
		_dust_cloud(Vector2(px, (WALL_ROWS - 1) * TILE), 1.4)
		var target := Vector2(px + randf_range(-40, 40), (WALL_ROWS + 1.4) * TILE + randf_range(0, 70))
		_drop_slab(Vector2(px, 1.5 * TILE), target, 0.55, true, randf_range(1.3, 1.7))
		Sfx.play(self, Sfx.boom(), -2.0, 0.45)
		await _wait(0.4)
	# Арка врат за спиной голема рушится.
	_collapse_gate()
	await _wait(0.5)
	# Пол раскалывается.
	create_tween().tween_property(_floor_art, "fissure", 1.0, 1.4).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	Sfx.play(self, Sfx.roar(), -4.0, 0.45)
	_shake(9.0, 1.0)
	# Две огромные плиты свода.
	for i in 2:
		_drop_slab_random(true)
		await _wait(0.6)
	# Две жаровни опрокидываются и гаснут.
	var lamps: Array = []
	for pair: Array in _braziers:
		lamps.append_array(pair)
	lamps.shuffle()
	for i in 2:
		(lamps[i] as _Brazier).topple()


func _collapse_gate() -> void:
	if _gate == null or not _gate.visible:
		return
	_floor_art.gate_broken = true
	var t := create_tween().set_parallel()
	t.tween_property(_gate, "rotation", 0.35, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(_gate, "position:y", _gate.position.y + 60.0, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(_gate.hide)
	_dust_cloud(_gate.position + Vector2(0, 40), 1.8)
	for dx: float in [-70.0, 70.0]:
		_drop_slab(_gate.position + Vector2(dx * 0.5, 0), _gate.position + Vector2(dx, 130), 0.5, false, 1.4)


func _on_golem_hp(hp: int, max_hp: int) -> void:
	boss_bar.set_hp(hp, max_hp)


func _on_golem_slam(at: Vector2) -> void:
	_shake(8.0, 0.3)
	Sfx.play(self, Sfx.boom(), -4.0)
	var puff := _Shockwave.new()
	puff.position = at
	fx_layer.add_child(puff)
	puff.play(0.0, Color(0.85, 0.78, 0.7), 140.0)
	if int(golem.get("phase")) >= 2:
		_dust(30)


func _on_golem_phase(phase: int) -> void:
	if phase != 2:
		return
	boss_bar.set_enraged(true)
	hud.call("show_hint", "The Golem is ENRAGED! Rocks fall from the ceiling!", 3.5)
	Sfx.play(self, Sfx.roar(), 0.0, 1.15)
	_flash(Color(1, 0.3, 0.2, 0.35), 0.5)
	_shake(10.0, 1.2)
	_dust(70)
	var t := create_tween().set_parallel()
	t.tween_property(_floor_art, "rage", 1.0, 1.0)
	t.tween_property(_floor_art, "glow", 0.9, 1.0)
	for pair: Array in _braziers:
		for b: _Brazier in pair:
			b.enrage()
	_rock_timer = 3.5
	_slab_timer = 7.0
	_cataclysm()
	await _wait(1.2)
	if _finished:
		return
	_summon_minions(2 + (1 if GameState.difficulty() >= 3 else 0))


func _summon_minions(count: int) -> void:
	for i in count:
		var spot := Vector2(VIEW_CENTER.x + (i - (count - 1) * 0.5) * 140.0, (WALL_ROWS + 1.6) * TILE)
		var m: Node2D = MINION_SCENE.instantiate()
		m.set("max_hp", int(m.get("max_hp")) + GameState.difficulty())
		m.position = spot - Vector2(0, 69)
		m.modulate = Color(1, 1, 1, 0)
		entities.add_child(m)
		create_tween().tween_property(m, "modulate", Color(1.1, 0.85, 0.75), 0.6)
		_minions.append(m)
		var portal_fx := _Shockwave.new()
		portal_fx.position = spot
		fx_layer.add_child(portal_fx)
		portal_fx.play(0.0, Color(1.0, 0.5, 0.25), 90.0)
	Sfx.play(self, Sfx.rumble(), -8.0, 1.3)


func _on_golem_died() -> void:
	_finished = true
	_fight = false
	GameState.on_boss_slain()
	GameState.clock_paused = true      # пока рушатся руины, новый день (и просрочка) не наступит
	# Всё, что уже летит с потолка, больше не ранит: герой не должен погибнуть в обвале после победы.
	for layer: Node in [overhead, fx_layer]:
		for n in layer.get_children():
			if n is _FallingRock:
				(n as _FallingRock).damaging = false
			elif n is _Slab:
				(n as _Slab).damaging = false
	# Миньоны рассыпаются вместе с хозяином.
	for m in _minions:
		if is_instance_valid(m) and m.has_method("take_damage"):
			m.call("take_damage", 999, golem.global_position)
	# Замедление времени, вспышка, финальный грохот.
	Engine.time_scale = 0.3
	Sfx.play(self, Sfx.roar(), -2.0, 0.75)
	_flash(Color(1, 1, 1, 0.8), 0.25)
	_shake(14.0, 0.9)
	await get_tree().create_timer(1.1, true, false, true).timeout
	Engine.time_scale = 1.0
	_dust(80)
	var wave := _Shockwave.new()
	wave.position = golem.global_position if is_instance_valid(golem) else BOSS_SPOT
	overhead.add_child(wave)
	wave.play(0.0, Color(1.0, 0.8, 0.5))
	for pair: Array in _braziers:
		for b: _Brazier in pair:
			b.calm()
	var t := create_tween().set_parallel()
	t.tween_property(_floor_art, "glow", 0.0, 2.5)
	t.tween_property(_floor_art, "rage", 0.0, 2.5)
	boss_bar.hide_bar(1.2)
	_caption("GOLEM SLAIN", "Grab the Stone Heart!", UIKit.C_GOLD, 2.6, true)
	await _wait(3.4)
	await _collapse()
	await _portal_rescue()


## Руины рушатся целиком: тряска, валуны и камни отовсюду, жаровни гаснут, выхода нет.
func _collapse() -> void:
	hud.call("show_hint", "The ruins are collapsing! There is no way out...", 5.0)
	_flash(Color(1, 0.4, 0.2, 0.3), 0.6)
	Sfx.play(self, Sfx.rumble(), 0.0, 0.7)
	_shake(7.0, 6.0)
	create_tween().tween_property(_floor_art, "rage", 1.0, 2.0)
	create_tween().tween_property(_floor_art, "glow", 1.0, 2.0)
	var lamps: Array = []
	for pair: Array in _braziers:
		lamps.append_array(pair)
	lamps.shuffle()
	for i in 16:
		_dust(40)
		var p := Vector2(randf_range(FLOOR_RECT.position.x + 40, FLOOR_RECT.end.x - 40),
			randf_range(FLOOR_RECT.position.y + 60, FLOOR_RECT.end.y - 30))
		_drop_rock(p, 0.6, false)
		if i % 3 == 0:
			_drop_slab_random(false)
		if i < lamps.size():
			(lamps[i] as _Brazier).extinguish()
		if i % 3 == 0:
			Sfx.play(self, Sfx.rumble(), -6.0, randf_range(0.6, 0.9))
		await _wait(0.33)
	_collect_heart()
	# Плита свода рушится ровно на героя (за его спиной, отвесно, без вращения) — удар сбивает с ног.
	player.call("set_controls_enabled", false)
	var feet := _player_feet()
	_drop_slab(feet + Vector2(0, -8 - 760), feet + Vector2(0, -8), 0.9, false, 2.4, true)
	await _wait(0.85)
	Sfx.play(self, Sfx.boom(), 0.0, 0.45)
	_flash(Color(1, 1, 1, 0.7), 0.4)
	var spr: AnimatedSprite2D = player.get("animated_sprite")
	spr.play(&"death_down")
	spr.modulate = Color(0.85, 0.8, 0.85)
	Engine.time_scale = 1.0
	await _wait(1.2)


## Сердце голема — к герою в сумку, даже если он не успел подобрать его в обвале.
func _collect_heart() -> void:
	for p in get_tree().get_nodes_in_group("pickup"):
		if p.get("resource_id") == "stone_heart" and not p.get("_collected"):
			p.set("_collected", true)
			p.queue_free()
			GameState.add_resource("stone_heart", 1)
	if not GameState.has_stone_heart():
		GameState.add_resource("stone_heart", 1)


## От первого лица, быстро: герой оглушён (сердцебиение, края темнеют, веки тяжелеют) ->
## луч портала обрушивается сверху со вспышкой и ударной волной -> рунный круг, герой рассыпается
## синими искрами, всё заливает синим -> глаза закрываются. Дальше хаб (ending_cutscene.gd).
func _portal_rescue() -> void:
	_cutscene = true
	_skipping = false
	_set_hud_visible(false)
	boss_bar.hide()
	_skip_label.show()
	var feet := _player_feet()
	var spr: AnimatedSprite2D = player.get("animated_sprite")

	# 1. Оглушение: камера рывком к герою, удары сердца, виньетка пульсирует, веки тяжелеют.
	var cam_t := create_tween().set_parallel().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	cam_t.tween_property(_cam, "global_position", feet + Vector2(0, -26), 0.5)
	cam_t.tween_property(_cam, "zoom", Vector2(2.6, 2.6), 0.5)
	for i in 2:
		Sfx.play(self, Sfx.heartbeat(), -2.0, 1.0 - i * 0.08)
		var pulse := create_tween()
		pulse.tween_property(_eyelids, "vignette", 1.0, 0.08)
		pulse.tween_property(_eyelids, "vignette", 0.55, 0.45)
		_shake(2.0, 0.12)
		await _eyelids.blink_to(0.55 - i * 0.2, 0.45)
		await _wait(0.2)
	await _eyelids.flutter()

	# 2. Луч портала обрушивается сверху.
	var beam := _PortalBeam.new()
	beam.position = feet
	overhead.add_child(beam)
	var light := PointLight2D.new()
	light.texture = light_texture()
	light.color = Color(0.45, 0.8, 1.0)
	light.energy = 0.0
	light.texture_scale = 2.0
	light.global_position = feet + Vector2(0, -30)
	add_child(light)
	var blue := ColorRect.new()
	blue.color = Color(0.4, 0.75, 1.0, 0.0)
	blue.size = Vector2(1280, 720)
	blue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_eyelids.get_parent().add_child(blue)
	_eyelids.get_parent().move_child(blue, 0)       # синева — под веками, видна сквозь щель
	Sfx.play(self, Sfx.whoosh(), 0.0, 0.5)
	var slam := create_tween().set_parallel()
	slam.tween_method(beam.set_power, 0.0, 1.0, 0.35).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	slam.tween_property(light, "energy", 4.0, 0.35)
	await slam.finished
	Sfx.play(self, Sfx.boom(), 0.0, 0.8)
	_flash(Color(0.8, 0.95, 1.0, 0.85), 0.35)
	_shake(10.0, 0.5)
	beam.burst()
	var wave := _Shockwave.new()
	wave.position = feet
	fx_layer.add_child(wave)
	wave.play(0.0, Color(0.55, 0.95, 1.0), 320.0)
	_eyelids.open = 0.6
	_eyelids.vignette = 0.4

	# 3. Герой рассыпается синим светом, синева заливает взгляд, глаза закрываются.
	Sfx.play(self, Sfx.rumble(), -8.0, 1.9)
	var t := create_tween().set_parallel()
	t.tween_property(light, "texture_scale", 8.0, 1.2)
	t.tween_property(spr, "modulate", Color(1.8, 2.6, 3.4, 1.0), 0.5)
	t.tween_property(spr, "scale", Vector2(spr.scale.x * 0.3, spr.scale.y * 1.6), 0.8).set_delay(0.4)
	t.tween_property(spr, "modulate:a", 0.0, 0.5).set_delay(0.7)
	t.tween_property(blue, "color:a", 0.95, 0.9).set_delay(0.2)
	await _wait(0.7)
	await _eyelids.flutter()
	await _eyelids.blink_to(0.0, 0.35)
	await _wait(0.9)
	Engine.time_scale = 1.0
	GameState.start_ending("golem")
	get_tree().change_scene_to_file(GameState.HUB_SCENE)


# =======================================================================================
# Вспомогательные узлы
# =======================================================================================

## Рисунок пола поверх плитки: тень от стены, края-обрывы, рунный круг, трещины, обломки.
class _FloorArt extends Node2D:
	## 0..1 — насколько светятся руны и трещины (растёт в катсцене).
	var glow: float = 0.0:
		set(v):
			glow = v
			queue_redraw()
	## 0..1 — ярость (фаза 2): свечение краснеет и пульсирует.
	var rage: float = 0.0
	## После обвала: пол завален грудами камней и пылью.
	var collapsed: bool = false
	## 0..1 — раскол пола (фаза 2): толстые раскалённые трещины через всю арену.
	var fissure: float = 0.0:
		set(v):
			fissure = v
			queue_redraw()
	## Арка врат обрушилась — в проёме груда кладки.
	var gate_broken: bool = false
	var _breaches: Array = []    # [x, seed] — проломы в задней стене
	var _fissures: Array = []    # PackedVector2Array
	var _piles: Array = []       # [center, radius, seed]
	var _cracks: Array = []      # PackedVector2Array
	var _rubble: Array = []      # [pos, size, shade]
	var _t: float = 0.0

	func build(rng: RandomNumberGenerator) -> void:
		var arena := Rect2(0, 0, 36 * 32, 22 * 32)
		var center := Vector2(arena.size.x * 0.5, 13.0 * 32)
		# Трещины расходятся от рунного круга.
		for i in 14:
			var ang := TAU * i / 14.0 + rng.randf_range(-0.2, 0.2)
			var p := center + Vector2.from_angle(ang) * Vector2(205, 102)
			var line := PackedVector2Array([p])
			for k in rng.randi_range(3, 6):
				ang += rng.randf_range(-0.5, 0.5)
				p += Vector2.from_angle(ang) * Vector2(rng.randf_range(18, 34), rng.randf_range(10, 20))
				line.append(p)
			_cracks.append(line)
		# Расколы пола: от стен через центр (видны в фазе 2).
		for i in 4:
			var p0 := Vector2(rng.randf_range(120, arena.size.x - 120), 4.6 * 32)
			if i >= 2:
				p0 = Vector2(32 + (arena.size.x - 64) * (i - 2), rng.randf_range(8 * 32, 17 * 32))
			var pts := PackedVector2Array([p0])
			var dir := (center - p0).normalized()
			var q := p0
			for k in 9:
				dir = dir.rotated(rng.randf_range(-0.45, 0.45))
				q += dir * rng.randf_range(34, 52)
				pts.append(q)
			_fissures.append(pts)
		# Груды завала (рисуются только после обвала).
		for i in 26:
			_piles.append([Vector2(rng.randf_range(60, arena.size.x - 60), rng.randf_range(4.5 * 32, arena.size.y - 50)),
				rng.randf_range(30, 75), rng.randi()])
		# Обломки вдоль стен.
		for i in 60:
			var pos := Vector2(rng.randf_range(44, arena.size.x - 44), rng.randf_range(4.3 * 32, arena.size.y - 44))
			if pos.distance_to(center) < 240.0 and rng.randf() < 0.8:
				continue
			_rubble.append([pos, rng.randi_range(3, 8), rng.randf_range(0.0, 1.0)])

	func _process(delta: float) -> void:
		_t += delta
		if glow > 0.0 or fissure > 0.0:
			queue_redraw()

	## Пролом в задней стене (катаклизм фазы 2).
	func add_breach(x: float) -> void:
		_breaches.append([x, randi()])
		queue_redraw()

	func _draw() -> void:
		var w := 36 * 32.0
		var h := 22 * 32.0
		# Тень у подножия задней стены.
		for i in 6:
			draw_rect(Rect2(32, 4 * 32 + i * 6, w - 64, 6), Color(0, 0, 0, 0.32 - i * 0.05))
		# Боковые обрывы и нижний край.
		var cliff := Color("1c1620")
		var lip := Color("5b5560")
		draw_rect(Rect2(0, 4 * 32, 32, h - 4 * 32), cliff)
		draw_rect(Rect2(w - 32, 4 * 32, 32, h - 4 * 32), cliff)
		draw_rect(Rect2(0, h - 32, w, 32), cliff)
		draw_rect(Rect2(30, 4 * 32, 3, h - 5 * 32 + 2), lip)
		draw_rect(Rect2(w - 33, 4 * 32, 3, h - 5 * 32 + 2), lip)
		draw_rect(Rect2(30, h - 33, w - 60, 3), lip)
		# Тьма в проёме врат.
		draw_rect(Rect2(w * 0.5 - 34, 4 * 32 - 74, 68, 74), Color(0.04, 0.03, 0.06))

		var center := Vector2(w * 0.5, 13.0 * 32)
		var pulse := 0.5 + 0.5 * sin(_t * (2.0 + rage * 5.0))
		var hot := Color(1.0, 0.58, 0.18).lerp(Color(1.0, 0.18, 0.08), rage)
		var a := glow * (0.75 + 0.25 * pulse)
		# Трещины: тёмный разлом, при пробуждении в нём светится жар.
		for line: PackedVector2Array in _cracks:
			draw_polyline(line, Color(0.08, 0.06, 0.08, 0.85), 3.0)
			if a > 0.01:
				draw_polyline(line, Color(hot, a * 0.8), 1.5)
		# Рунный круг (эллипс в перспективе).
		draw_set_transform(center, 0.0, Vector2(1.0, 0.5))
		if a > 0.01:
			for i in 3:
				draw_circle(Vector2.ZERO, 215.0 - i * 40.0, Color(hot, a * 0.06))
		var groove := Color(0.1, 0.08, 0.1, 0.8)
		for r: float in [210.0, 190.0, 96.0]:
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 96, groove, 4.0)
			if a > 0.01:
				draw_arc(Vector2.ZERO, r, 0.0, TAU, 96, Color(hot, a), 2.0)
		# Руны между кольцами + спицы к центру.
		var spin := _t * 0.15 * glow
		for i in 16:
			var ang := spin + TAU * i / 16.0
			var p := Vector2.from_angle(ang) * 200.0
			var c := Color(hot, a) if a > 0.01 else groove
			var tang := Vector2.from_angle(ang + PI * 0.5)
			draw_line(p - tang * 6.0, p + tang * 6.0, c, 3.0)
			if i % 2 == 0:
				draw_line(p, p + Vector2.from_angle(ang) * 6.0, c, 3.0)
			if i % 4 == 0:
				draw_line(Vector2.from_angle(ang) * 100.0, Vector2.from_angle(ang) * 182.0, groove, 3.0)
				if a > 0.01:
					draw_line(Vector2.from_angle(ang) * 100.0, Vector2.from_angle(ang) * 182.0, Color(hot, a * 0.7), 1.5)
		# Ядро круга — «каменное сердце» в полу.
		draw_circle(Vector2.ZERO, 30.0, Color(0.12, 0.09, 0.1, 0.8))
		if a > 0.01:
			draw_circle(Vector2.ZERO, 22.0, Color(hot, a * 0.9))
			draw_circle(Vector2.ZERO, 12.0, Color(1, 0.95, 0.7, a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if fissure > 0.0:
			_draw_fissures(hot, pulse)
		_draw_breaches()
		if collapsed:
			_draw_collapse()
		# Обломки.
		for r: Array in _rubble:
			var p: Vector2 = r[0]
			var s: int = r[1]
			var shade := Color(0.33, 0.31, 0.35).lerp(Color(0.5, 0.48, 0.5), r[2])
			draw_rect(Rect2(p + Vector2(1, 2), Vector2(s, s * 0.7)), Color(0, 0, 0, 0.35))
			draw_rect(Rect2(p, Vector2(s, s * 0.7)), shade)
			draw_rect(Rect2(p, Vector2(s, 1)), shade.lightened(0.25))


	func _draw_fissures(hot: Color, pulse: float) -> void:
		for pts: PackedVector2Array in _fissures:
			var n := maxi(2, int(pts.size() * clampf(fissure, 0.0, 1.0)))
			var part := pts.slice(0, n)
			draw_polyline(part, Color(hot, 0.25 + 0.15 * pulse), 22.0 * fissure)
			draw_polyline(part, Color(0.05, 0.03, 0.04), 11.0 * fissure)
			draw_polyline(part, Color(hot.lightened(0.3), 0.6 + 0.3 * pulse), 3.0 * fissure)

	func _draw_breaches() -> void:
		var hole := Color(0.04, 0.03, 0.06)
		for b: Array in _breaches:
			var x: float = b[0]
			var rng := RandomNumberGenerator.new()
			rng.seed = b[1]
			var pts := PackedVector2Array()
			var w := rng.randf_range(46, 64)
			for i in 9:
				var a := PI + PI * i / 8.0
				pts.append(Vector2(x, 4 * 32) + Vector2(cos(a) * w * rng.randf_range(0.8, 1.15),
					sin(a) * rng.randf_range(70, 110)))
			draw_colored_polygon(pts, hole)
			pts.append(pts[0])
			draw_polyline(pts, Color(0.28, 0.25, 0.28), 4.0)
			# Груда кладки под проломом.
			for k in 7:
				var o := Vector2(x + rng.randf_range(-w, w), 4 * 32 + rng.randf_range(-6, 14))
				var sz := rng.randf_range(10, 20)
				draw_rect(Rect2(o, Vector2(sz, sz * 0.6)), Color(0.42, 0.39, 0.42))
				draw_rect(Rect2(o, Vector2(sz, 2)), Color(0.55, 0.52, 0.55))
		if gate_broken:
			var gx := 36 * 32 * 0.5
			draw_rect(Rect2(gx - 70, 4 * 32 - 130, 140, 130), hole)

	func _draw_collapse() -> void:
		# Пыль на всём полу и груды камней, обрушившихся со свода.
		draw_rect(Rect2(32, 4 * 32, 36 * 32 - 64, 22 * 32 - 5 * 32), Color(0.25, 0.22, 0.22, 0.35))
		for p: Array in _piles:
			var c: Vector2 = p[0]
			var r: float = p[1]
			var rng := RandomNumberGenerator.new()
			rng.seed = p[2]
			draw_set_transform(c + Vector2(0, r * 0.25), 0.0, Vector2(1.0, 0.45))
			draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.35))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			for k in int(r / 6.0):
				var o := Vector2(rng.randf_range(-r, r), rng.randf_range(-r * 0.4, r * 0.25))
				var s := rng.randf_range(6, 16)
				var shade := Color(0.3, 0.28, 0.32).lerp(Color(0.5, 0.48, 0.52), rng.randf())
				draw_rect(Rect2(c + o + Vector2(1, 2), Vector2(s, s * 0.7)), Color(0, 0, 0, 0.4))
				draw_rect(Rect2(c + o, Vector2(s, s * 0.7)), shade)
				draw_rect(Rect2(c + o, Vector2(s, 2)), shade.lightened(0.2))


## Жаровня: каменная тумба с чашей, огонь (частицы) и тёплый свет.
class _Brazier extends StaticBody2D:
	var lit: bool = false
	var _fire: CPUParticles2D
	var _sparks: CPUParticles2D
	var _light: PointLight2D
	var _base_energy: float = 0.0
	var _flare: float = 0.0
	var _rage: bool = false
	var _t: float = 0.0

	func _ready() -> void:
		var shape := CollisionShape2D.new()
		var circle := CircleShape2D.new()
		circle.radius = 13.0
		shape.shape = circle
		shape.position = Vector2(0, 34)
		add_child(shape)
		_fire = CPUParticles2D.new()
		_fire.position = Vector2(0, -6)
		_fire.emitting = false
		_fire.amount = 30
		_fire.lifetime = 0.6
		_fire.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		_fire.emission_rect_extents = Vector2(9, 2)
		_fire.direction = Vector2.UP
		_fire.spread = 18.0
		_fire.gravity = Vector2(0, -90)
		_fire.initial_velocity_min = 20.0
		_fire.initial_velocity_max = 45.0
		_fire.scale_amount_min = 3.0
		_fire.scale_amount_max = 6.0
		_fire.color_ramp = GolemArena.fire_ramp(false)
		add_child(_fire)
		_sparks = CPUParticles2D.new()
		_sparks.position = Vector2(0, -10)
		_sparks.emitting = false
		_sparks.amount = 6
		_sparks.lifetime = 1.4
		_sparks.direction = Vector2.UP
		_sparks.spread = 35.0
		_sparks.gravity = Vector2(0, -30)
		_sparks.initial_velocity_min = 25.0
		_sparks.initial_velocity_max = 60.0
		_sparks.scale_amount_min = 2.0
		_sparks.scale_amount_max = 2.0
		_sparks.color = Color(1.0, 0.8, 0.4)
		add_child(_sparks)
		_light = PointLight2D.new()
		_light.texture = GolemArena.light_texture()
		_light.texture_scale = 1.5
		_light.color = Color(1.0, 0.62, 0.3)
		_light.energy = 0.0
		_light.position = Vector2(0, -10)
		add_child(_light)

	func ignite() -> void:
		lit = true
		_fire.emitting = true
		_sparks.emitting = true
		_base_energy = 1.0
		flare(0.8)

	func flare(k: float) -> void:
		_flare = maxf(_flare, k)

	func enrage() -> void:
		_rage = true
		_fire.color_ramp = GolemArena.fire_ramp(true)
		_light.color = Color(1.0, 0.35, 0.2)
		flare(1.0)

	## Опрокинуться (катаклизм): тумба валится набок, огонь гаснет.
	func topple() -> void:
		extinguish()
		var side := -1.0 if randf() < 0.5 else 1.0
		var t := create_tween()
		t.tween_property(self, "rotation", side * PI * 0.5, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_property(self, "position:y", position.y + 18.0, 0.12)

	func extinguish() -> void:
		if not lit:
			return
		lit = false
		_fire.emitting = false
		_sparks.emitting = false
		var t := create_tween()
		t.tween_property(_light, "energy", 0.0, 0.5)

	func calm() -> void:
		_rage = false
		_fire.color_ramp = GolemArena.fire_ramp(false)
		_light.color = Color(1.0, 0.62, 0.3)
		flare(1.0)

	func _process(delta: float) -> void:
		_t += delta
		_flare = maxf(0.0, _flare - delta * 1.2)
		if lit:
			var flicker := sin(_t * 11.0) * 0.06 + sin(_t * 23.0 + 1.3) * 0.05
			_light.energy = _base_energy + flicker + _flare * 1.2
			_light.texture_scale = 1.5 + _flare * 0.8
			_fire.scale_amount_max = 6.0 + _flare * 6.0
		queue_redraw()

	func _draw() -> void:
		# Origin на 40px выше «ног» (y-сортировка), основание тумбы — на y = 40.
		var ink := Color("1d1418")
		var stone := Color("6f6872")
		var stone_dk := Color("4a444e")
		draw_rect(Rect2(-14, 38, 30, 5), Color(0, 0, 0, 0.35))       # тень
		draw_rect(Rect2(-11, 6, 22, 34), ink)
		draw_rect(Rect2(-10, 7, 20, 32), stone)
		draw_rect(Rect2(-10, 7, 4, 32), stone.lightened(0.15))
		draw_rect(Rect2(4, 7, 6, 32), stone_dk)
		draw_rect(Rect2(-13, 32, 26, 8), ink)
		draw_rect(Rect2(-12, 33, 24, 6), stone_dk)
		# Чаша.
		draw_rect(Rect2(-17, -4, 34, 11), ink)
		draw_rect(Rect2(-16, -3, 32, 9), Color("3a3036"))
		draw_rect(Rect2(-16, -3, 32, 2), Color("5e5058"))
		if lit:
			var hot := Color(1.0, 0.45, 0.15) if not _rage else Color(1.0, 0.2, 0.1)
			var k := 0.7 + 0.3 * sin(_t * 9.0)
			draw_rect(Rect2(-13, -2, 26, 3), Color(hot, k))
			draw_rect(Rect2(-8, -2, 16, 2), Color(1.0, 0.9, 0.5, k))


## Глаза голема: два горящих пикселя + оранжевый свет (только пока голем смотрит в камеру).
class _Eyes extends Node2D:
	var _a: float = 0.0
	var _light: PointLight2D

	func _ready() -> void:
		_light = PointLight2D.new()
		_light.texture = GolemArena.light_texture()
		_light.texture_scale = 0.35
		_light.color = Color(1.0, 0.6, 0.2)
		_light.energy = 0.0
		_light.position = Vector2(-12, -40)
		add_child(_light)

	func open() -> void:
		var t := create_tween()
		t.tween_method(_set_a, 0.0, 1.6, 0.25)
		t.tween_method(_set_a, 1.6, 1.0, 0.4)

	func close(time: float) -> void:
		create_tween().tween_method(_set_a, _a, 0.0, time)

	func _set_a(v: float) -> void:
		_a = v
		_light.energy = v * 1.4
		queue_redraw()

	func _draw() -> void:
		if _a <= 0.0:
			return
		# Координаты — в пикселях кадра голема (узел внутри масштаба 3).
		var c := Color(1.0, 0.75, 0.25, clampf(_a, 0.0, 1.0))
		for p: Vector2 in [Vector2(-15.5, -40.2), Vector2(-10.0, -40.2)]:
			draw_rect(Rect2(p, Vector2(2, 1)), c)
			draw_rect(Rect2(p + Vector2(-1, -0.6), Vector2(4, 2.2)), Color(1.0, 0.5, 0.1, 0.35 * clampf(_a, 0.0, 1.0)))


## Ударная волна: расходящиеся эллипсы по полу.
class _Shockwave extends Node2D:
	var _k: float = 0.0
	var _color: Color = Color.WHITE
	var _radius: float = 520.0

	func play(delay: float, color: Color, radius: float = 520.0) -> void:
		_color = color
		_radius = radius
		var t := create_tween()
		t.tween_interval(delay)
		t.tween_method(_set_k, 0.0, 1.0, 0.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		t.tween_callback(queue_free)

	func _set_k(v: float) -> void:
		_k = v
		queue_redraw()

	func _draw() -> void:
		if _k <= 0.0:
			return
		var r := 16.0 + _k * _radius
		var a := 1.0 - _k
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 64, Color(_color, a * 0.9), 8.0 * a + 1.0)
		draw_arc(Vector2.ZERO, r * 0.8, 0.0, TAU, 56, Color(_color, a * 0.4), 3.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Камень с потолка: красная метка-тень растёт, камень падает, удар ранит героя рядом.
class _FallingRock extends Node2D:
	signal landed(at: Vector2)

	const FALL := 0.32
	const DROP_HEIGHT := 520.0
	var warn: float = 1.1
	var damaging: bool = true
	var big: bool = false
	var radius: float = 40.0
	var player: Node2D
	var _t: float = 0.0
	var _landed: bool = false
	var _shape := PackedVector2Array()
	var _debris: Array = []

	func _ready() -> void:
		var k := 2.4 if big else 1.0
		radius = 62.0 if big else 40.0
		for i in 9:
			var ang := TAU * i / 9.0
			_shape.append(Vector2.from_angle(ang) * Vector2(randf_range(15, 20), randf_range(12, 16)) * k)

	func _process(delta: float) -> void:
		_t += delta
		if not _landed and _t >= warn:
			_land()
		if _landed and (big or _t > warn + 1.4):
			queue_free()
		queue_redraw()

	func _land() -> void:
		_landed = true
		for i in 7:
			_debris.append([Vector2.from_angle(randf() * TAU) * randf_range(6, 30), randi_range(3, 6)])
		if damaging and is_instance_valid(player) and player.call("is_alive"):
			var feet: Vector2 = player.call("get_feet_position")
			if feet.distance_to(global_position) < radius:
				player.call("take_damage", 2 if big else 1, global_position)
		landed.emit(global_position)

	func _draw() -> void:
		if not _landed:
			var k := clampf(_t / warn, 0.0, 1.0)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
			var col := Color(1.0, 0.2, 0.1) if damaging else Color(0, 0, 0)
			draw_circle(Vector2.ZERO, radius * (0.35 + 0.65 * k), Color(0, 0, 0, 0.25 + 0.3 * k))
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 32, Color(col, 0.3 + 0.5 * k), 2.0)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			var fall_k := (_t - (warn - FALL)) / FALL
			if fall_k > 0.0:
				_draw_rock(Vector2(0, -DROP_HEIGHT * (1.0 - fall_k * fall_k) - 10.0), 1.0)
		else:
			var a := clampf(1.0 - (_t - warn) / 1.4, 0.0, 1.0)
			_draw_rock(Vector2(0, -6), a)
			for d: Array in _debris:
				var p: Vector2 = d[0] * (1.0 + (_t - warn) * 1.5)
				var s: int = d[1]
				draw_rect(Rect2(p, Vector2(s, s * 0.7)), Color(0.45, 0.42, 0.46, a))

	func _draw_rock(off: Vector2, a: float) -> void:
		var pts := PackedVector2Array()
		for p in _shape:
			pts.append(p + off)
		draw_colored_polygon(pts, Color(0.42, 0.39, 0.44, a))
		var top := PackedVector2Array()
		for p in _shape:
			top.append(p * 0.6 + off + Vector2(-2, -3))
		draw_colored_polygon(top, Color(0.6, 0.57, 0.6, a))
		pts.append(pts[0])
		draw_polyline(pts, Color(0.12, 0.09, 0.12, a), 2.0)


## Тьма вокруг арены.
class _Void extends Node2D:
	var arena: Rect2

	func _ready() -> void:
		z_index = 90

	func _draw() -> void:
		var big := 4000.0
		var c := Color(0.02, 0.02, 0.04)
		draw_rect(Rect2(arena.position.x - big, arena.position.y - big, arena.size.x + big * 2, big), c)
		draw_rect(Rect2(arena.position.x - big, arena.end.y, arena.size.x + big * 2, big), c)
		draw_rect(Rect2(arena.position.x - big, arena.position.y, big, arena.size.y), c)
		draw_rect(Rect2(arena.end.x, arena.position.y, big, arena.size.y), c)


## Кусок кладки (из TX Tileset Wall): летит из start в точку на полу, вращаясь; на полу — тень
## и красное кольцо-предупреждение. Падение ранит героя под ним (2 HP). После удара арена
## кладёт на это место _SlabRubble (завал с коллизией).
class _Slab extends Node2D:
	signal landed(at: Vector2, region: Rect2, k: float, rot: float)

	var start: Vector2
	var warn: float = 1.5
	var damaging: bool = true
	var player: Node2D
	var region: Rect2
	var k: float = 2.0
	## true — падает отвесно, без вращения (финальная плита на героя).
	var straight: bool = false
	var _t: float = 0.0
	var _sprite: Sprite2D
	var _spin: float = 0.0
	var _done: bool = false

	func _ready() -> void:
		_sprite = Sprite2D.new()
		_sprite.texture = GolemArena.WALL_TEX
		_sprite.region_enabled = true
		_sprite.region_rect = region
		_sprite.scale = Vector2(k, k)
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_sprite.visible = false
		add_child(_sprite)
		_spin = 0.0 if straight else randf_range(-2.2, 2.2)

	func _radius() -> float:
		return maxf(region.size.x, region.size.y) * k * 0.42

	func _process(delta: float) -> void:
		if _done:
			return
		_t += delta
		var fall := 0.55
		var f := clampf((_t - (warn - fall)) / fall, 0.0, 1.0)
		if f > 0.0:
			_sprite.visible = true
			# Конечная точка падения = позиция спрайта в завале (_SlabRubble), чтобы не было скачка.
			var rest := Vector2(0, -region.size.y * k * 0.35)
			_sprite.position = (start - global_position).lerp(rest, f * f).round()
			_sprite.rotation = _spin * (1.0 - f) + _spin * 0.12
		if _t >= warn:
			_done = true
			if damaging and is_instance_valid(player) and player.call("is_alive"):
				var feet: Vector2 = player.call("get_feet_position")
				if feet.distance_to(global_position) < _radius():
					player.call("take_damage", 2, global_position)
			landed.emit(global_position, region, k, _spin * 0.12)
			queue_free()
		queue_redraw()

	func _draw() -> void:
		var kk := clampf(_t / warn, 0.0, 1.0)
		var r := _radius()
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.5))
		draw_circle(Vector2.ZERO, r * (0.3 + 0.7 * kk), Color(0, 0, 0, 0.2 + 0.4 * kk))
		if damaging:
			draw_arc(Vector2.ZERO, r, 0.0, TAU, 40, Color(1.0, 0.2, 0.1, 0.3 + 0.6 * kk), 3.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Завал: упавший кусок кладки лежит, наклонившись; загораживает путь (y-сортировка как у героя).
class _SlabRubble extends StaticBody2D:
	var region: Rect2
	var k: float = 2.0
	var rot: float = 0.0

	func _ready() -> void:
		var w := region.size.x * k
		var h := region.size.y * k
		var spr := Sprite2D.new()
		spr.texture = GolemArena.WALL_TEX
		spr.region_enabled = true
		spr.region_rect = region
		spr.scale = Vector2(k, k)
		spr.rotation = rot
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		# Низ куска — на «ногах» (origin на SORT_LIFT выше).
		spr.position = Vector2(0, GolemArena.SORT_LIFT - h * 0.35)
		add_child(spr)
		var col := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(w * 0.85, 30)
		col.shape = rect
		col.position = Vector2(0, GolemArena.SORT_LIFT - 6)
		add_child(col)
		# Осколки вокруг.
		scale = Vector2(1.12, 0.86)
		create_tween().tween_property(self, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)

	func _draw() -> void:
		var w := region.size.x * k
		draw_set_transform(Vector2(0, GolemArena.SORT_LIFT + 4), 0.0, Vector2(1.0, 0.3))
		draw_circle(Vector2.ZERO, w * 0.55, Color(0, 0, 0, 0.4))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(region.position.x * 13 + region.position.y * 7 + w)
		for i in 9:
			var o := Vector2(rng.randf_range(-w * 0.6, w * 0.6), GolemArena.SORT_LIFT + rng.randf_range(-8, 10))
			var sz := rng.randf_range(6, 14)
			draw_rect(Rect2(o, Vector2(sz, sz * 0.7)), Color(0.4, 0.37, 0.4))
			draw_rect(Rect2(o, Vector2(sz, 2)), Color(0.56, 0.53, 0.56))


## Синий луч портала (как у телепорта, но огромный): столб света с неба, рунный круг на земле,
## искры поднимаются вверх. power 0..1 — сила (растёт в катсцене).
class _PortalBeam extends Node2D:
	const GLOW := Color(0.55, 0.95, 1.0)
	const CORE := Color(0.92, 1.0, 1.0)
	var _power: float = 0.0
	var _t: float = 0.0
	var _sparks: CPUParticles2D

	func _ready() -> void:
		_sparks = CPUParticles2D.new()
		_sparks.amount = 60
		_sparks.lifetime = 1.4
		_sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		_sparks.emission_rect_extents = Vector2(46, 8)
		_sparks.direction = Vector2.UP
		_sparks.spread = 8.0
		_sparks.gravity = Vector2(0, -160)
		_sparks.initial_velocity_min = 40.0
		_sparks.initial_velocity_max = 110.0
		_sparks.scale_amount_min = 2.0
		_sparks.scale_amount_max = 4.0
		_sparks.color = Color(0.7, 0.95, 1.0, 0.9)
		_sparks.emitting = false
		add_child(_sparks)

	func set_power(v: float) -> void:
		_power = v
		_sparks.emitting = v > 0.15

	## Вспышка в момент удара луча: веер искр вверх и в стороны.
	func burst() -> void:
		var b := CPUParticles2D.new()
		b.one_shot = true
		b.explosiveness = 1.0
		b.amount = 70
		b.lifetime = 1.0
		b.direction = Vector2.UP
		b.spread = 75.0
		b.gravity = Vector2(0, -60)
		b.initial_velocity_min = 160.0
		b.initial_velocity_max = 420.0
		b.damping_min = 120.0
		b.damping_max = 200.0
		b.scale_amount_min = 3.0
		b.scale_amount_max = 6.0
		b.color = Color(0.75, 0.97, 1.0)
		add_child(b)
		b.emitting = true

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		if _power <= 0.0:
			return
		var p := _power
		# Рунный круг на земле.
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.45))
		var r := 30.0 + 60.0 * ease(p, 0.5)
		draw_circle(Vector2.ZERO, r * 1.2, Color(GLOW, 0.18 * p))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 56, Color(CORE, p), 4.0)
		draw_arc(Vector2.ZERO, r - 12.0, 0.0, TAU, 48, Color(GLOW, 0.7 * p), 2.0)
		for i in 12:
			var a := _t * (1.0 + p * 4.0) + TAU * i / 12.0
			var q := Vector2.from_angle(a) * (r - 6.0)
			draw_rect(Rect2(q + Vector2(-2, -4), Vector2(4, 8)), Color(CORE if i % 2 == 0 else GLOW, p))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# Столб света с неба: опускается и расширяется.
		var reach := 900.0 * clampf(p * 1.6, 0.0, 1.0)
		var w := 14.0 + 70.0 * p
		for i in 4:
			var ww := w * (1.0 - i * 0.22)
			var a := (0.12 + i * 0.16) * p
			draw_rect(Rect2(-ww * 0.5, -reach, ww, reach), Color(CORE if i == 3 else GLOW, a))
		# Пульсирующее ядро у земли.
		var pulse := 0.5 + 0.5 * sin(_t * 9.0)
		draw_circle(Vector2(0, -20), 18.0 * p + 6.0 * pulse * p, Color(CORE, 0.5 * p))
