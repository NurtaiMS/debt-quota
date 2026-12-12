extends Node2D
## Дождь в МИРОВЫХ координатах (не прилипает к камере).
## Каждая капля знает точку на земле, куда упадёт, и высоту над ней. Пока падает —
## рисуется выше точки падения (со сносом по ветру); долетев — оставляет на земле
## брызги и расходящийся круг, которые остаются на месте, когда игрок идёт дальше.
## Капли спавнятся вокруг текущего видимого прямоугольника камеры.

@export var max_drops: int = 460
@export var fall_height_min: float = 220.0
@export var fall_height_max: float = 460.0
@export var fall_speed_min: float = 950.0
@export var fall_speed_max: float = 1200.0
## Снос капли по X на каждый пиксель падения (ветер).
@export var slant: float = 0.22
@export var streak_len: float = 15.0
@export var pixel_px: float = 3.0
@export var ripple_chance: float = 0.35
@export var ripple_time: float = 0.55
@export var ripple_radius: float = 12.0
@export var drop_color: Color = Color(0.78, 0.86, 1.0, 0.55)
@export var drop_color_far: Color = Color(0.7, 0.78, 0.95, 0.3)
@export var splash_color: Color = Color(0.86, 0.93, 1.0, 0.75)

## 0..1 — сила дождя (ставит weather.gd). Число активных капель и прозрачность.
var intensity: float = 0.0

# Капли (параллельные массивы — быстрее, чем массив словарей).
var _ground: PackedVector2Array = []
var _height: PackedFloat32Array = []
var _speed: PackedFloat32Array = []
var _far: PackedByteArray = []

# Следы на земле: позиция, возраст, тип (0 — круг с брызгами, 1 — только брызги).
var _fx_pos: PackedVector2Array = []
var _fx_age: PackedFloat32Array = []
var _fx_kind: PackedByteArray = []

var _view: Rect2


func _ready() -> void:
	_ground.resize(max_drops)
	_height.resize(max_drops)
	_speed.resize(max_drops)
	_far.resize(max_drops)
	_update_view()
	for i in max_drops:
		_respawn(i, true)


func _update_view() -> void:
	var inv := get_viewport().get_canvas_transform().affine_inverse()
	var vis := get_viewport().get_visible_rect()
	var r := inv * vis
	# В локальные координаты узла (на случай, если узел сдвинут).
	r.position = to_local(r.position)
	_view = r


## Новая капля: точка падения внутри вида (с запасом снизу — капля видна выше точки).
func _respawn(i: int, anywhere: bool) -> void:
	var h := randf_range(fall_height_min, fall_height_max)
	var margin := 40.0
	_ground[i] = Vector2(
		randf_range(_view.position.x - margin - h * slant, _view.end.x + margin),
		randf_range(_view.position.y - margin, _view.end.y + h + margin))
	_height[i] = randf_range(0.0, h) if anywhere else h
	_speed[i] = randf_range(fall_speed_min, fall_speed_max)
	_far[i] = 1 if randf() < 0.4 else 0


func _process(delta: float) -> void:
	_update_view()
	var active := int(max_drops * clampf(intensity, 0.0, 1.0))
	visible = active > 0 or not _fx_pos.is_empty()

	var keep := _view.grow(fall_height_max + 120.0)
	for i in active:
		_height[i] -= _speed[i] * delta
		if _height[i] <= 0.0:
			_land(_ground[i])
			_respawn(i, false)
		elif not keep.has_point(_ground[i]):
			# Игрок ушёл — каплю переносим в новую область вида.
			_respawn(i, true)

	# Старение следов.
	var n := _fx_age.size()
	var j := 0
	while j < n:
		_fx_age[j] += delta
		var life := ripple_time if _fx_kind[j] == 0 else 0.2
		if _fx_age[j] >= life:
			n -= 1
			_fx_pos[j] = _fx_pos[n]
			_fx_age[j] = _fx_age[n]
			_fx_kind[j] = _fx_kind[n]
		else:
			j += 1
	_fx_pos.resize(n)
	_fx_age.resize(n)
	_fx_kind.resize(n)

	queue_redraw()


func _land(p: Vector2) -> void:
	if not _view.grow(16.0).has_point(p):
		return
	if _fx_pos.size() > 700:
		return
	_fx_pos.append(p)
	_fx_age.append(0.0)
	_fx_kind.append(0 if randf() < ripple_chance else 1)


func _snap(v: Vector2) -> Vector2:
	return (v / pixel_px).floor() * pixel_px


func _draw() -> void:
	var a := clampf(intensity, 0.0, 1.0)
	var active := int(max_drops * a)
	var dir := Vector2(slant, 1.0).normalized()

	# --- Капли (две «глубины»: дальние тусклее и короче) ---
	var near_pts := PackedVector2Array()
	var far_pts := PackedVector2Array()
	for i in active:
		var tip := _snap(_ground[i] + Vector2(slant * _height[i], -_height[i]))
		if _far[i] == 1:
			far_pts.append(tip - dir * streak_len * 0.6)
			far_pts.append(tip)
		else:
			near_pts.append(tip - dir * streak_len)
			near_pts.append(tip)
	var fade := Color(1, 1, 1, a)
	if far_pts.size() > 0:
		draw_multiline(far_pts, drop_color_far * fade, pixel_px * 0.67)
	if near_pts.size() > 0:
		draw_multiline(near_pts, drop_color * fade, pixel_px)

	# --- Следы на земле ---
	var px := Vector2(pixel_px, pixel_px)
	for k in _fx_pos.size():
		var p := _fx_pos[k]
		var t := _fx_age[k]
		if t < 0.2:
			# Брызги: 2–3 пикселя, подлетающие вверх и в стороны.
			var s := t / 0.2
			var up := sin(s * PI) * 7.0
			var c := splash_color * Color(1, 1, 1, (1.0 - s) * a)
			var spread := 3.0 + s * 6.0
			draw_rect(Rect2(_snap(p + Vector2(-spread, -up)), px), c)
			draw_rect(Rect2(_snap(p + Vector2(spread, -up * 0.8)), px), c)
			if _fx_kind[k] == 0:
				draw_rect(Rect2(_snap(p + Vector2(0, -up * 1.3)), px), c)
		if _fx_kind[k] == 0:
			# Расходящийся пиксельный эллипс (вид сверху под углом — сплюснут по Y).
			var s2 := t / ripple_time
			var r := 2.0 + s2 * ripple_radius
			var c2 := splash_color * Color(1, 1, 1, (1.0 - s2) * 0.6 * a)
			var seg := 10 if r > 7.0 else 6
			for q in seg:
				var ang := TAU * float(q) / float(seg)
				var o := Vector2(cos(ang) * r, sin(ang) * r * 0.45)
				draw_rect(Rect2(_snap(p + o), px), c2)
