extends Node
## Главное меню «SUNSTONE»: живой пиксельный пейзаж (закат над островом), заголовок,
## пункты New Game / Settings / Exit, окно настроек.
## Сетка 640x360 на CanvasLayer со scale 2 (как HUD) — поверх свет суток GameState не действует.
## Фон — слои tools/gen_menu_art.py (Sprites/Menu); облака, блики на воде, звёзды, светлячки,
## птицы и свечение портала двигает этот скрипт.
## Управление: мышь, W/S или стрелки, Enter / E / Space — выбрать, A/D — менять значение, Esc — назад.

const ART := "res://Sprites/Menu/"
const GRID := Vector2(640, 360)
const SUN := Vector2(430, 206)
const HORIZON := 214.0
## Точки фона, которые оживляет меню (как PORTAL_X / LANTERN / BOAT_POS в tools/gen_menu_art.py).
const BOAT_POS := Vector2(350, 328)
const CLOUDS := [  # [текстура, y, скорость px/с, стартовый x]
	["cloud_0.png", 38.0, 4.0, 60.0],
	["cloud_1.png", 112.0, 7.0, 210.0],
	["cloud_2.png", 22.0, 2.5, 470.0],
	["cloud_3.png", 70.0, 5.5, 330.0],
]

enum Mode { INTRO, MAIN, SETTINGS, LEAVING }

var _mode: Mode = Mode.INTRO
var _layer: CanvasLayer
var _root: Control
var _fx: _Fx
var _boat: TextureRect
var _clouds: Array[TextureRect] = []
var _title: Control
var _items: Array[_MenuItem] = []
var _sel: int = 0
var _settings: Control
var _set_items: Array[_MenuItem] = []
var _set_sel: int = 0
var _fade: ColorRect
var _t: float = 0.0


func _ready() -> void:
	GameSettings.load_and_apply()
	GameState.clock_paused = true
	_layer = CanvasLayer.new()
	_layer.layer = 10
	_layer.scale = Vector2(2, 2)
	add_child(_layer)
	_root = Control.new()
	_root.size = GRID
	_root.theme = UIKit.theme()
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_layer.add_child(_root)
	_build_background()
	_build_title()
	_build_menu()
	_build_settings()
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.size = GRID
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)
	_intro()


func _process(delta: float) -> void:
	_t += delta
	GameState.clock_paused = true
	for i in _clouds.size():
		var c := _clouds[i]
		c.position.x += float(CLOUDS[i][2]) * delta
		if c.position.x > GRID.x + 4:
			c.position.x = -c.size.x - 4
	if _title:
		_title.position.y = roundf(sin(_t * 1.6) * 1.5)
	if _boat:
		_boat.position.y = BOAT_POS.y + roundf(sin(_t * 1.8) * 1.0)


# --- Фон -----------------------------------------------------------------------------------

func _tex_layer(file: String) -> TextureRect:
	var r := TextureRect.new()
	r.texture = load(ART + file)
	r.size = r.texture.get_size()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(r)
	return r


func _build_background() -> void:
	_tex_layer("sky.png")
	_fx = _Fx.new()
	_fx.size = GRID
	_root.add_child(_fx)
	_fx.stars = _make_stars()
	for c: Array in CLOUDS:
		var r := _tex_layer(c[0])
		r.position = Vector2(c[3], c[1])
		_clouds.append(r)
	_tex_layer("mountains.png")
	_tex_layer("hills.png")
	_tex_layer("sea.png")
	var shimmer := _Shimmer.new()
	shimmer.size = GRID
	_root.add_child(shimmer)
	_tex_layer("island.png")
	_boat = _tex_layer("boat.png")
	_boat.position = BOAT_POS
	var life := _Life.new()
	life.size = GRID
	_root.add_child(life)
	# Затемнение слева под колонкой меню.
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(UIKit.C_INK, 0.82))
	g.set_color(1, Color(UIKit.C_INK, 0.0))
	g.add_point(0.55, Color(UIKit.C_INK, 0.55))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 64
	gt.height = 4
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	shade.size = Vector2(290, GRID.y)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)
	# Портал поверх затемнения: луч должен бить ярко.
	var portal := _Portal.new()
	portal.size = GRID
	portal.hero_tex = load(ART + "hero_tiny.png")
	portal.hero_glow = load(ART + "hero_tiny_glow.png")
	_root.add_child(portal)


func _make_stars() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var out := []
	for i in 70:
		var y := rng.randf_range(2, 120)
		out.append([Vector2(roundf(rng.randf_range(0, GRID.x)), roundf(y)), rng.randf_range(0, TAU),
			rng.randf_range(1.0, 3.0), rng.randf() < 0.12])
	return out


# --- Заголовок и меню ------------------------------------------------------------------------

## Блик, пробегающий по золотым буквам логотипа (пиксельная полоса наискосок).
const SHINE_SHADER := """
shader_type canvas_item;
uniform float pos = -1.0;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 px = floor(UV / TEXTURE_PIXEL_SIZE);
	vec2 sz = 1.0 / TEXTURE_PIXEL_SIZE;
	float d = px.x / sz.x + px.y / sz.y * 0.35 - pos;
	float band = step(abs(d), 0.035);
	if (c.r > 0.6 && c.g > 0.45) {
		c.rgb = mix(c.rgb, vec3(1.0, 1.0, 0.92), band * 0.75);
	}
	COLOR = c;
}
"""
const TITLE_SCALE := 2.0   # логотип 105x22 -> 210x44 (левее луча портала)


func _build_title() -> void:
	_title = Control.new()
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_title)
	var x := 30.0
	var logo := TextureRect.new()
	logo.texture = load(ART + "title.png")
	logo.size = logo.texture.get_size()
	logo.scale = Vector2(TITLE_SCALE, TITLE_SCALE)
	logo.position = Vector2(x, 26)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHINE_SHADER
	mat.shader = sh
	logo.material = mat
	_title.add_child(logo)
	# Блик раз в несколько секунд.
	var t := create_tween().set_loops()
	t.tween_interval(2.5)
	t.tween_method(func(v: float) -> void: mat.set_shader_parameter(&"pos", v), -0.4, 1.6, 0.9)
	var bottom := logo.position.y + logo.size.y * TITLE_SCALE
	var line := ColorRect.new()
	line.color = Color(UIKit.C_BORDER, 0.9)
	line.position = Vector2(x + 2, bottom + 6)
	line.size = Vector2(logo.size.x * TITLE_SCALE - 4.0, 1)
	_title.add_child(line)
	var tag := UIKit.label("Every coin counts.", UIKit.TEXT_SMALL, UIKit.C_PARCHMENT)
	tag.position = Vector2(x + 2, bottom + 11)
	tag.size = Vector2(200, 12)
	_title.add_child(tag)
	_build_demo_badge(x + logo.size.x * TITLE_SCALE - 2.0, bottom + 10)


## «DEMO» под логотипом справа, в стиле названия: пиксельный градиент от золота к фиолету
## (как закат на фоне), тёмная обводка и тень, по бокам — ромбики.
const DEMO_BANDS := [   # [строка-начало в пикселях шрифта, цвет] — сверху вниз
	[-3, Color("fff1b8")], [2, Color("ffd569")], [3, Color("f59a6a")], [4, Color("e070b0")], [5, Color("a860d8")],
]


const DEMO_PX := 30          # 3x пиксель шрифта: мельче названия, но градиент читается


func _build_demo_badge(right: float, top: float) -> void:
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.add_child(box)
	# Тень и обводка — тёмные копии под цветными полосами.
	var shadow := _demo_label(Color("1a0d22"), 6)
	shadow.modulate.a = 0.85
	box.add_child(shadow)
	var outline := _demo_label(UIKit.C_INK, 6)
	box.add_child(outline)
	var w := outline.get_minimum_size().x
	var h := outline.get_minimum_size().y
	for l: PixelLabel in [shadow, outline]:
		l.size = Vector2(w, h)
	shadow.position = Vector2(0, 3)
	# Верх заглавных: базовая линия PixelLabel = центр + 0.3 em, высота заглавных 0.7 em (14 px).
	var fs := PixelLabel.px(DEMO_PX)
	var cap_top := roundf(h * 0.5 + fs * PixelLabel.VISUAL_HALF_HEIGHT_EM - fs * PixelLabel.CAP_EM)
	var unit := fs / 10.0                     # один пиксель шрифта на экране
	for i in DEMO_BANDS.size():
		var y0: float = cap_top + float(DEMO_BANDS[i][0]) * unit
		var y1: float = cap_top + float(DEMO_BANDS[i + 1][0]) * unit if i + 1 < DEMO_BANDS.size() else h + 4.0
		var clip := Control.new()
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.position = Vector2(0, y0)
		clip.size = Vector2(w, y1 - y0)
		box.add_child(clip)
		var band := _demo_label(DEMO_BANDS[i][1], 0)
		band.size = Vector2(w, h)
		band.position = Vector2(0, -y0)
		clip.add_child(band)
	# Ромбики по бокам.
	for side in [-1.0, 1.0]:
		var d := ColorRect.new()
		d.color = UIKit.C_GOLD
		d.size = Vector2(6, 6)
		d.pivot_offset = Vector2(3, 3)
		d.rotation = PI / 4
		d.position = Vector2((w * 0.5 + side * (w * 0.5 + 8.0)) - 3.0, cap_top + fs * 0.35 - 3.0)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(d)
		var tw := create_tween().set_loops()
		tw.tween_property(d, "color", Color("c890ff"), 1.1).set_trans(Tween.TRANS_SINE)
		tw.tween_property(d, "color", UIKit.C_GOLD, 1.1).set_trans(Tween.TRANS_SINE)
	box.size = Vector2(w, h)
	box.position = Vector2(roundf(right - w - 12.0), roundf(top - 1.0))
	# Мягкое свечение, чтобы взгляд цеплялся.
	var t := create_tween().set_loops()
	t.tween_property(box, "modulate", Color(1.15, 1.12, 1.15), 1.1).set_trans(Tween.TRANS_SINE)
	t.tween_property(box, "modulate", Color.WHITE, 1.1).set_trans(Tween.TRANS_SINE)


func _demo_label(color: Color, outline: int) -> PixelLabel:
	var l := UIKit.label("DEMO", DEMO_PX, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.outline_px = outline
	return l


func _build_menu() -> void:
	var names := ["New Game", "Settings", "Exit"]
	for i in names.size():
		var it := _MenuItem.new()
		it.text = names[i]
		it.position = Vector2(30, 182 + i * 30)
		it.hovered.connect(_on_hover.bind(i))
		it.activated.connect(_activate.bind(i))
		_root.add_child(it)
		_items.append(it)
	var hint := UIKit.label("W/S: select    Enter: confirm", UIKit.TEXT_SMALL, UIKit.C_MUTED)
	hint.position = Vector2(34, GRID.y - 22)
	hint.size = Vector2(260, 12)
	_root.add_child(hint)
	_select(0)


func _select(i: int) -> void:
	_sel = posmod(i, _items.size())
	for k in _items.size():
		_items[k].selected = k == _sel


func _on_hover(i: int) -> void:
	if _mode == Mode.MAIN and i != _sel:
		_select(i)


func _activate(i: int) -> void:
	if _mode != Mode.MAIN:
		return
	_select(i)
	_items[i].flash()
	# Звук — через автозагрузку: при New Game / Exit сцена меню сразу уходит.
	Sfx.play(GameState, Sfx.click(), -4.0, 1.0)
	match i:
		0: _leave(func() -> void: GameState.new_game())
		1: _open_settings()
		2: _leave(func() -> void: get_tree().quit())


# --- Настройки ---------------------------------------------------------------------------------

func _build_settings() -> void:
	_settings = Control.new()
	_settings.size = GRID
	_settings.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_settings)
	var dim := ColorRect.new()
	dim.color = Color(UIKit.C_INK, 0.55)
	dim.size = GRID
	_settings.add_child(dim)
	var box := Rect2(GRID.x * 0.5 - 140, 92, 280, 176)
	HudWidgets.frame(_settings, box, 0.96)
	var title := UIKit.label("SETTINGS", 32, UIKit.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	title.position = box.position + Vector2(0, 10)
	title.size = Vector2(box.size.x, 16)
	_settings.add_child(title)
	var sep := ColorRect.new()
	sep.color = Color(UIKit.C_BORDER, 0.8)
	sep.position = box.position + Vector2(20, 32)
	sep.size = Vector2(box.size.x - 40, 1)
	_settings.add_child(sep)
	var rows := ["Fullscreen", "VSync", "Volume", "Back"]
	for i in rows.size():
		var it := _MenuItem.new()
		it.text = rows[i]
		it.width = box.size.x - 40
		it.compact = true
		it.position = box.position + Vector2(20, 42 + i * 30)
		it.hovered.connect(func() -> void:
			if _mode == Mode.SETTINGS:
				_select_setting(i))
		it.activated.connect(func() -> void:
			if _mode == Mode.SETTINGS:
				_select_setting(i)
				_change_setting(i, 1, true))
		_settings.add_child(it)
		_set_items.append(it)
	_settings.hide()
	_refresh_settings()


func _open_settings() -> void:
	_mode = Mode.SETTINGS
	_settings.show()
	_settings.modulate.a = 0.0
	create_tween().tween_property(_settings, "modulate:a", 1.0, 0.15)
	_select_setting(0)


func _close_settings() -> void:
	Sfx.play(GameState, Sfx.click(), -6.0, 0.8)
	GameSettings.save()
	_mode = Mode.MAIN
	var t := create_tween()
	t.tween_property(_settings, "modulate:a", 0.0, 0.12)
	t.tween_callback(_settings.hide)


func _select_setting(i: int) -> void:
	_set_sel = posmod(i, _set_items.size())
	for k in _set_items.size():
		_set_items[k].selected = k == _set_sel


## dir: -1 / +1 (A/D); click — переключить / прибавить по кругу.
func _change_setting(i: int, dir: int, click: bool = false) -> void:
	Sfx.play(GameState, Sfx.click(), -6.0, 1.15)
	match i:
		0: GameSettings.fullscreen = not GameSettings.fullscreen
		1: GameSettings.vsync = not GameSettings.vsync
		2:
			var v := GameSettings.volume + dir * 10
			if click and v > 100:
				v = 0
			GameSettings.volume = clampi(v, 0, 100)
		3:
			if dir > 0 or click:
				_close_settings()
			return
	GameSettings.apply()
	_set_items[i].flash()
	_refresh_settings()


func _refresh_settings() -> void:
	_set_items[0].value = "ON" if GameSettings.fullscreen else "OFF"
	_set_items[1].value = "ON" if GameSettings.vsync else "OFF"
	_set_items[2].value = "%d%%" % GameSettings.volume
	_set_items[2].bar = GameSettings.volume / 100.0


# --- Ввод ---------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.is_pressed() or event.is_echo() and _mode != Mode.SETTINGS:
		return
	var up := event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"move_up")
	var down := event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"move_down")
	var left := event.is_action_pressed(&"ui_left") or event.is_action_pressed(&"move_left")
	var right := event.is_action_pressed(&"ui_right") or event.is_action_pressed(&"move_right")
	var ok := event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"interact")
	var back := event.is_action_pressed(&"ui_cancel")
	match _mode:
		Mode.MAIN:
			if up:
				_select(_sel - 1)
			elif down:
				_select(_sel + 1)
			elif ok:
				_activate(_sel)
			elif back:
				_select(2)
		Mode.SETTINGS:
			if up:
				_select_setting(_set_sel - 1)
			elif down:
				_select_setting(_set_sel + 1)
			elif left:
				_change_setting(_set_sel, -1)
			elif right:
				_change_setting(_set_sel, 1)
			elif ok:
				_change_setting(_set_sel, 1, true)
			elif back:
				_close_settings()
		_:
			return
	get_viewport().set_input_as_handled()


# --- Переходы -------------------------------------------------------------------------------------

func _intro() -> void:
	_title.modulate.a = 0.0
	for it in _items:
		it.modulate.a = 0.0
	var t := create_tween()
	t.tween_property(_fade, "color:a", 0.0, 1.2).set_trans(Tween.TRANS_SINE)
	t.parallel().tween_property(_title, "modulate:a", 1.0, 0.8).set_delay(0.5)
	for i in _items.size():
		var it := _items[i]
		var x := it.position.x
		it.position.x = x - 24
		t.parallel().tween_property(it, "modulate:a", 1.0, 0.3).set_delay(0.9 + i * 0.1)
		t.parallel().tween_property(it, "position:x", x, 0.35).set_delay(0.9 + i * 0.1) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_callback(func() -> void: _mode = Mode.MAIN)


func _leave(then: Callable) -> void:
	_mode = Mode.LEAVING
	var t := create_tween()
	t.tween_interval(0.15)
	t.tween_property(_fade, "color:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	t.tween_callback(then)


# =====================================================================================
## Пункт меню: в покое — пергаментный текст; выбранный — золотой, сдвинут вправо,
## под ним тёмная лента со скошенным концом и золотой ромб-маркер (как лента в HUD).
class _MenuItem extends Control:
	signal hovered
	signal activated
	var text: String = ""
	var value: String = "":
		set(v):
			value = v
			if _value:
				_value.text = v
	var bar: float = -1.0           # >= 0 — полоска значения (громкость)
	var width: float = 190.0
	var compact: bool = false
	var selected: bool = false:
		set(v):
			if v != selected:
				selected = v
				_sel_t = 0.0
	var _label: PixelLabel
	var _value: PixelLabel
	var _k: float = 0.0             # 0..1 — анимация выделения
	var _sel_t: float = 0.0
	var _flash: float = 0.0

	func _ready() -> void:
		size = Vector2(width, 24 if not compact else 22)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var px := 32
		_label = UIKit.label(text, px, UIKit.C_PARCHMENT)
		_label.position = Vector2(14, (size.y - 16) * 0.5)
		_label.size = Vector2(width - 20, 16)
		add_child(_label)
		_value = UIKit.label(value, px, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
		_value.position = Vector2(width - 90, (size.y - 16) * 0.5)
		_value.size = Vector2(80, 16)
		add_child(_value)
		mouse_entered.connect(func() -> void: hovered.emit())

	func _gui_input(event: InputEvent) -> void:
		var mb := event as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			activated.emit()
			accept_event()

	func flash() -> void:
		_flash = 1.0

	func _process(delta: float) -> void:
		_sel_t += delta
		_k = move_toward(_k, 1.0 if selected else 0.0, delta * 7.0)
		_flash = maxf(0.0, _flash - delta * 3.0)
		var e := ease(_k, -2.0)
		_label.position.x = 14 + roundf(e * (4.0 if compact else 8.0))
		_label.modulate = UIKit.C_PARCHMENT.lerp(UIKit.C_GOLD, e).lerp(Color.WHITE, _flash)
		_value.modulate = UIKit.C_TEXT.lerp(UIKit.C_GOLD, e * 0.6)
		queue_redraw()

	func _draw() -> void:
		var e := ease(_k, -2.0)
		if e > 0.01:
			var w := roundf(lerpf(30.0, width - 8.0, e))
			var h := size.y
			var pts := PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w + 8, h * 0.5),
				Vector2(w, h), Vector2(0, h)])
			draw_colored_polygon(pts, Color(UIKit.C_INK, 0.72 * e))
			draw_rect(Rect2(0, 0, w, 1), Color(UIKit.C_BORDER, e))
			draw_rect(Rect2(0, h - 1, w, 1), Color(UIKit.C_INK, e))
			draw_rect(Rect2(0, 0, 2, h), Color(UIKit.C_GOLD, e))
			# Ромб-маркер, «дышит».
			var cy := floorf(h * 0.5)
			var r := 3.0 + roundf(0.5 + 0.5 * sin(_sel_t * 5.0))
			var c := Color(UIKit.C_GOLD, e)
			draw_colored_polygon(PackedVector2Array([Vector2(6, cy - r), Vector2(6 + r, cy), Vector2(6, cy + r),
				Vector2(6 - r, cy)]), c)
		if bar >= 0.0:
			var bw := 60.0
			var bx := width - 90 - bw - 6
			var by := floorf(size.y * 0.5) - 3
			draw_rect(Rect2(bx - 1, by - 1, bw + 2, 8), UIKit.C_INK)
			draw_rect(Rect2(bx, by, bw, 6), UIKit.C_PANEL_2.darkened(0.3))
			var fw := roundf(bw * clampf(bar, 0.0, 1.0))
			if fw > 0:
				draw_rect(Rect2(bx, by, fw, 6), UIKit.C_GOLD)
				draw_rect(Rect2(bx, by, fw, 2), UIKit.C_GOLD.lightened(0.4))
				draw_rect(Rect2(bx, by + 5, fw, 1), UIKit.C_ORANGE)


# =====================================================================================
## Звёзды на небе (мерцают; редкие яркие — крестиком).
class _Fx extends Control:
	var stars: Array = []   # [pos, phase, speed, big]
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		for s: Array in stars:
			var p: Vector2 = s[0]
			var a := 0.35 + 0.65 * (0.5 + 0.5 * sin(_t * float(s[2]) + float(s[1])))
			a *= clampf(1.0 - p.y / 130.0, 0.0, 1.0) * 1.3
			var c := Color(1.0, 0.92, 0.85, clampf(a, 0.0, 1.0))
			draw_rect(Rect2(p, Vector2.ONE), c)
			if s[3] and a > 0.7:
				var d := Color(c, c.a * 0.5)
				draw_rect(Rect2(p + Vector2(-1, 0), Vector2.ONE), d)
				draw_rect(Rect2(p + Vector2(1, 0), Vector2.ONE), d)
				draw_rect(Rect2(p + Vector2(0, -1), Vector2.ONE), d)
				draw_rect(Rect2(p + Vector2(0, 1), Vector2.ONE), d)


## Блики на воде в солнечной дорожке: короткие штрихи вспыхивают и гаснут, плывут вбок.
class _Shimmer extends Control:
	var _glints: Array = []   # [pos, life, max, len]
	var _rng := RandomNumberGenerator.new()
	var _spawn: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_spawn -= delta
		while _spawn <= 0.0:
			_spawn += 0.03
			var t := pow(_rng.randf(), 1.4)
			var y := roundf(lerpf(HORIZON_Y + 2, 358.0, t))
			var spread := 8.0 + t * 70.0
			var x := roundf(SUN_X + _rng.randfn(0.0, spread * 0.45))
			var life := _rng.randf_range(0.4, 1.1)
			_glints.append([Vector2(x, y), life, life, roundf(2 + _rng.randf() * (3 + t * 9))])
		for g: Array in _glints:
			g[1] -= delta
			g[0] += Vector2(delta * 6.0, 0)
		_glints = _glints.filter(func(g: Array) -> bool: return g[1] > 0.0)
		queue_redraw()

	const HORIZON_Y := 214.0
	const SUN_X := 430.0

	func _draw() -> void:
		for g: Array in _glints:
			var k: float = g[1] / g[2]
			var a := sin(k * PI)
			var near := clampf(((g[0] as Vector2).y - HORIZON_Y) / 140.0, 0.0, 1.0)
			var c := Color(1.0, 0.9, 0.62).lerp(Color(0.95, 0.55, 0.5), near)
			c.a = a * 0.9
			draw_rect(Rect2((g[0] as Vector2).round(), Vector2(g[3], 1)), c)


## Остров живёт: фонарь на пирсе, светлячки у сосен, рябь у лодки, стайки птиц в небе.
class _Life extends Control:
	const LANTERN := Vector2(381, 298)
	const BOAT := Vector2(350, 328)
	var _t: float = 0.0
	var _flies: Array = []    # [base, phase, speed]
	var _birds: Array = []    # [pos, speed, phase]
	var _bird_cd: float = 2.0
	var _rng := RandomNumberGenerator.new()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for i in 16:
			_flies.append([Vector2(_rng.randf_range(6, 240), _rng.randf_range(206, 290)),
				_rng.randf_range(0, TAU), _rng.randf_range(0.6, 1.4)])

	func _process(delta: float) -> void:
		_t += delta
		_bird_cd -= delta
		if _bird_cd <= 0.0:
			_bird_cd = _rng.randf_range(6.0, 11.0)
			var y := _rng.randf_range(40, 130)
			var n := _rng.randi_range(2, 4)
			for i in n:
				_birds.append([Vector2(660 + i * 9, y + i * 5 * (1 if i % 2 else -1)),
					_rng.randf_range(22, 28), _rng.randf_range(0, TAU)])
		for b: Array in _birds:
			b[0] += Vector2(-float(b[1]) * delta, sin(_t * 1.5 + float(b[2])) * 2.0 * delta)
		_birds = _birds.filter(func(b: Array) -> bool: return (b[0] as Vector2).x > -20)
		queue_redraw()

	func _draw() -> void:
		# Фонарь на пирсе: тёплый ореол мерцает, дорожка света на воде.
		var fl := 0.85 + 0.1 * sin(_t * 9.0) + 0.05 * sin(_t * 23.0)
		var warm := Color(1.0, 0.78, 0.42)
		for r in [14.0, 9.0, 5.0]:
			draw_circle(LANTERN, r, Color(warm, 0.07 * fl * (15.0 - r) / 5.0))
		draw_rect(Rect2(LANTERN - Vector2(1, 2), Vector2(3, 4)), Color(1.0, 0.92, 0.65, fl))
		for i in 7:
			var y := 340.0 + i * 3
			var w := 3.0 + i * 1.2 + sin(_t * 3.0 + i) * 1.5
			draw_rect(Rect2(roundf(LANTERN.x - w * 0.5 + sin(_t * 2.0 + i * 1.3)), y, roundf(w), 1),
				Color(warm, (0.55 - i * 0.06) * fl))
		# Рябь у лодки.
		var by := BOAT.y + 10
		for i in 2:
			var k := fposmod(_t * 0.5 + i * 0.5, 1.0)
			var w := 52.0 + k * 14.0
			draw_rect(Rect2(roundf(BOAT.x + 25 - w * 0.5), by + roundf(k * 2), roundf(w), 1),
				Color(0.85, 0.6, 0.7, (1.0 - k) * 0.35))
		# Светлячки.
		for f: Array in _flies:
			var ph: float = f[1] + _t * float(f[2])
			var p: Vector2 = f[0] + Vector2(sin(ph) * 8.0, sin(ph * 1.3) * 5.0)
			var a := clampf(0.5 + 0.5 * sin(ph * 2.7), 0.0, 1.0)
			draw_rect(Rect2(p.round(), Vector2.ONE), Color(1.0, 0.9, 0.5, a))
			if a > 0.75:
				draw_rect(Rect2(p.round() - Vector2(1, 0), Vector2(3, 1)), Color(1.0, 0.85, 0.4, (a - 0.75) * 1.2))
		# Птицы: «галочки» с взмахом крыльев.
		for b: Array in _birds:
			var p: Vector2 = (b[0] as Vector2).round()
			var up := sin(_t * 9.0 + float(b[2])) > 0.0
			var c := Color(0.12, 0.08, 0.2, 0.85)
			draw_rect(Rect2(p, Vector2.ONE), c)
			var wy := -1.0 if up else 1.0
			draw_rect(Rect2(p + Vector2(-2, wy), Vector2(2, 1)), c)
			draw_rect(Rect2(p + Vector2(1, wy), Vector2(2, 1)), c)


# =====================================================================================
## Портал как в игре — каменная платформа на земле. По кругу: на платформе стоит герой,
## руны разгораются, частицы стягиваются -> бьёт столб света, герой вытягивается в нить и
## исчезает, по земле ударная волна -> пауза -> луч опускается с неба, герой появляется.
class _Portal extends Control:
	const C := Vector2(244, 261)       # центр верхней поверхности платформы (gen_menu_art.py)
	const RX := 19.0                   # = PLAT_RX, PLAT_RY в генераторе
	const RY := 5.0
	## Руны на блоках платформы (смещения от C).
	const RUNES := [Vector2(-18, 1), Vector2(18, 1), Vector2(0, 6)]   # задний блок закрыт кольцом
	const GLOW := Color(0.55, 0.92, 1.0)
	const CORE := Color(0.92, 1.0, 1.0)
	const CYCLE := 10.0
	# Тайминги цикла (с).
	const T_CHARGE := 3.2
	const T_BEAM := 4.2
	const T_GONE := 4.45
	const T_BEAM_END := 5.6
	const T_DESCEND := 8.0
	const T_ARRIVE := 8.35
	const T_ARRIVE_END := 9.2
	var hero_tex: Texture2D
	var hero_glow: Texture2D     # белый силуэт: герой светлеет перед телепортом
	var _t: float = 0.0
	var _u: float = 0.0
	var _burst: Array = []     # [pos, vel, life]
	var _rng := RandomNumberGenerator.new()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		var prev := _u
		_t += delta
		_u = fmod(_t, CYCLE)
		if prev < T_GONE and _u >= T_GONE or prev < T_ARRIVE and _u >= T_ARRIVE:
			_spawn_burst()
		for b: Array in _burst:
			b[0] += (b[1] as Vector2) * delta
			b[1] = (b[1] as Vector2) * (1.0 - 2.5 * delta) + Vector2(0, -20 * delta)
			b[2] -= delta
		_burst = _burst.filter(func(b: Array) -> bool: return b[2] > 0.0)
		queue_redraw()

	func _spawn_burst() -> void:
		for i in 26:
			var a := _rng.randf_range(PI, TAU) if i % 3 else _rng.randf_range(0, TAU)
			var v := Vector2(cos(a) * _rng.randf_range(40, 90), sin(a) * _rng.randf_range(20, 60))
			_burst.append([C + Vector2(0, -4), v, _rng.randf_range(0.4, 0.9)])

	# --- состояние цикла ---
	func _seg(a: float, b: float) -> float:
		return clampf((_u - a) / (b - a), 0.0, 1.0)

	## Насколько разгорелись руны (IDLE в покое — портал лишь тлеет).
	const IDLE := 0.12
	func _glow() -> float:
		if _u < T_CHARGE:
			return IDLE
		if _u < T_GONE:
			return lerpf(IDLE, 1.0, _seg(T_CHARGE, T_BEAM))
		if _u < T_DESCEND:
			return lerpf(1.0, IDLE, _seg(T_GONE, T_BEAM_END))
		if _u < T_ARRIVE_END:
			return lerpf(0.5, 1.0, _seg(T_DESCEND, T_ARRIVE)) * lerpf(1.0, IDLE, _seg(T_ARRIVE, T_ARRIVE_END))
		return IDLE

	## Ширина луча 0..1 и доля высоты (для опускания с неба).
	func _beam() -> Vector2:
		if _u >= T_BEAM and _u < T_BEAM_END:
			var grow := ease(_seg(T_BEAM, T_GONE), 0.4)
			var fade := 1.0 - ease(_seg(T_GONE + 0.35, T_BEAM_END), 1.6)
			return Vector2(grow * fade, 1.0)
		if _u >= T_DESCEND and _u < T_ARRIVE_END:
			var reach := ease(_seg(T_DESCEND, T_ARRIVE), 2.2)
			var fade := 1.0 - _seg(T_ARRIVE + 0.1, T_ARRIVE_END)
			return Vector2(fade, reach)
		return Vector2.ZERO

	func _shock() -> float:
		if _u >= T_GONE and _u < T_GONE + 0.7:
			return _seg(T_GONE, T_GONE + 0.7)
		if _u >= T_ARRIVE and _u < T_ARRIVE + 0.7:
			return _seg(T_ARRIVE, T_ARRIVE + 0.7)
		return -1.0

	func _draw() -> void:
		var g := _glow()
		var beam := _beam()
		# Отсвет вокруг платформы, когда бьёт луч.
		if beam.x > 0.01:
			for r in [72.0, 46.0, 26.0]:
				draw_circle(C, r, Color(GLOW, 0.035 * beam.x * (80.0 - r) / 28.0))
		# Внутренний диск тлеет; при зарядке разгорается, по кольцу бегут искры.
		_ellipse_fill(C + Vector2(0, 1), Vector2(RX - 7, RY - 1.6), Color(GLOW, 0.05 + 0.5 * g))
		_ellipse_fill(C + Vector2(0, 1), Vector2(RX - 11, RY - 3), Color(CORE, 0.03 + 0.45 * g))
		var sparks := 4 if g < 0.3 else 10
		for i in sparks:
			var a := _t * (0.6 + 3.0 * g) + i * TAU / sparks
			var p := (C + Vector2(cos(a) * (RX - 3), sin(a) * (RY - 0.5))).round()
			draw_rect(Rect2(p, Vector2.ONE), Color(CORE, 0.12 + 0.7 * g))
		for r: Vector2 in RUNES:
			var p := (C + r).round()
			var rp := 0.5 + 0.5 * sin(_t * 1.3 + r.x)
			draw_rect(Rect2(p - Vector2(0, 1), Vector2(1, 2)), Color(GLOW, 0.15 + 0.15 * rp + 0.7 * g))
			if g > 0.6:
				draw_rect(Rect2(p - Vector2(1, 2), Vector2(3, 4)), Color(GLOW, (g - 0.6) * 0.5))
		# Зарядка: частицы стягиваются к центру по спирали.
		if _u >= T_CHARGE and _u < T_GONE:
			var k := _seg(T_CHARGE, T_BEAM)
			for i in 14:
				var f := fposmod(k * 1.6 + i / 14.0, 1.0)
				var a := i * TAU / 14.0 + f * 2.0
				var rad := (1.0 - f)
				var p := (C + Vector2(cos(a) * (RX + 10) * rad, sin(a) * (RY + 6) * rad - f * 10.0)).round()
				draw_rect(Rect2(p, Vector2.ONE), Color(CORE, k * (1.0 - f * 0.5)))
		_draw_hero()
		if beam.x > 0.01:
			_draw_beam(beam.x, beam.y)
		var sk := _shock()
		if sk >= 0.0:
			var rx := 8.0 + sk * 46.0
			_ellipse_line(C + Vector2(0, 2), Vector2(rx, rx * 0.27), Color(CORE, (1.0 - sk) * 0.9))
			_ellipse_line(C + Vector2(0, 2), Vector2(rx * 0.75, rx * 0.2), Color(GLOW, (1.0 - sk) * 0.5))
		for b: Array in _burst:
			var a: float = clampf(b[2] / 0.5, 0.0, 1.0)
			draw_rect(Rect2((b[0] as Vector2).round(), Vector2.ONE), Color(CORE, a))

	func _draw_hero() -> void:
		if hero_tex == null:
			return
		var visible_hero := _u < T_GONE or _u >= T_ARRIVE
		if not visible_hero:
			return
		var s := Vector2.ONE
		var lift := 0.0
		var bright := 0.0
		if _u >= T_CHARGE and _u < T_GONE:
			var k := _seg(T_CHARGE, T_BEAM)
			lift = roundf(ease(k, 0.5) * 2.0)
			bright = k
			if _u >= T_BEAM:
				var st := _seg(T_BEAM, T_GONE)
				s = Vector2(lerpf(1.0, 0.15, st), lerpf(1.0, 2.4, st))
				bright = 1.0 + st
		elif _u >= T_ARRIVE and _u < T_ARRIVE + 0.5:
			var k := _seg(T_ARRIVE, T_ARRIVE + 0.5)
			var e := 1.0 - pow(1.0 - k, 3.0)
			s = Vector2(lerpf(0.15, 1.0, e) + sin(k * PI * 3.0) * 0.15 * (1.0 - k),
				lerpf(2.4, 1.0, e) - sin(k * PI * 3.0) * 0.12 * (1.0 - k))
			bright = 2.0 * (1.0 - k)
		# Герой — силуэт, как всё на переднем плане; перед телепортом его заливает свет портала.
		var feet := C + Vector2(0, 2 - lift)
		var at := Vector2(-hero_tex.get_width() * 0.5, -hero_tex.get_height()).round()
		draw_set_transform(feet, 0.0, s)
		draw_texture(hero_tex, at)
		if bright > 0.0 and hero_glow:
			var gc := GLOW.lerp(CORE, clampf(bright - 1.0, 0.0, 1.0))
			draw_texture(hero_glow, at, Color(gc, clampf(bright * 0.7, 0.0, 1.0)))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	func _draw_beam(w: float, reach: float) -> void:
		var bottom := C.y + 1
		var top := -8.0
		var y1 := lerpf(top, bottom, reach)
		var h := y1 - top
		var flick := 1.0 + sin(_t * 40.0) * 0.08
		for layer: Array in [[36.0, 0.14], [20.0, 0.35], [11.0, 0.75], [5.0, 1.0]]:
			var lw := roundf(float(layer[0]) * w * flick)
			if lw < 1.0:
				continue
			var c := Color(GLOW, float(layer[1])) if layer[0] > 10.0 else Color(CORE, float(layer[1]))
			if layer[0] < 6.0:
				c = Color(1, 1, 1, float(layer[1]) * w)
			draw_rect(Rect2(roundf(C.x - lw * 0.5), top, lw, h), c)
		# Искры бегут вверх по лучу.
		for i in 12:
			var yy := fposmod(-_t * 260.0 - i * 37.0, h)
			var xx := sin(i * 12.9 + _t * 6.0) * 9.0 * w
			draw_rect(Rect2(roundf(C.x + xx), roundf(y1 - yy), 1, 2), Color(1, 1, 1, 0.9 * w))
		# Пятно у основания.
		if reach >= 1.0:
			_ellipse_fill(C + Vector2(0, 1), Vector2(20, 5) * w, Color(CORE, 0.55 * w))

	func _ellipse_fill(c: Vector2, r: Vector2, col: Color) -> void:
		if r.x < 0.5 or r.y < 0.5:
			return
		var pts := PackedVector2Array()
		for i in 24:
			var a := i * TAU / 24.0
			pts.append((c + Vector2(cos(a) * r.x, sin(a) * r.y)).round())
		draw_colored_polygon(pts, col)

	func _ellipse_line(c: Vector2, r: Vector2, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 33:
			var a := i * TAU / 32.0
			pts.append((c + Vector2(cos(a) * r.x, sin(a) * r.y)).round())
		draw_polyline(pts, col, 1.0)
