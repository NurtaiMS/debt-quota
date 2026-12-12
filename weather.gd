extends Node2D
## Погода хаба: солнце (тёплый свет + лучи), облака и их тени, дождь (rain.gd, в мире),
## плюс управление плотностью теней объектов (shadows.gd).
## Ставится в сцену ПОСЛЕ World: тени облаков рисуются поверх объектов мира, но под HUD.
## Цикл: солнце -> облачно -> дождь -> облачно -> солнце..., переходы плавные.
## F8 — переключить погоду вручную (для проверки).

enum Weather { SUNNY, CLOUDY, RAIN }

const PRESETS := {
	Weather.SUNNY: {"tint": Color(1.0, 0.97, 0.9), "coverage": 0.5, "cloud_alpha": 0.22,
		"tops": 0.3, "sun": 0.12, "shadow": 1.0, "rain": 0.0},
	Weather.CLOUDY: {"tint": Color(0.86, 0.88, 0.94), "coverage": 0.36, "cloud_alpha": 0.28,
		"tops": 0.26, "sun": 0.0, "shadow": 0.45, "rain": 0.0},
	Weather.RAIN: {"tint": Color(0.68, 0.73, 0.86), "coverage": 0.22, "cloud_alpha": 0.3,
		"tops": 0.1, "sun": 0.0, "shadow": 0.2, "rain": 1.0},
}
const CYCLE := [Weather.SUNNY, Weather.CLOUDY, Weather.RAIN, Weather.CLOUDY]
const NAMES := {Weather.SUNNY: "Sunny", Weather.CLOUDY: "Cloudy", Weather.RAIN: "Rain"}

@export var shadows_path: NodePath = ^"../Shadows"
@export var start_weather: Weather = Weather.SUNNY
@export var auto_cycle: bool = true
@export var sunny_time: float = 70.0
@export var cloudy_time: float = 25.0
@export var rain_time: float = 45.0
@export var transition_time: float = 6.0
## Область мира, которую накрывают тени облаков (с запасом за краями карты).
@export var world_rect: Rect2 = Rect2(-320, -320, 3200, 2500)

# Текущие (анимируемые) значения.
## Оттенок погоды — множитель к общему свету суток (CanvasModulate живёт в GameState,
## второй CanvasModulate в том же холсте Godot проигнорировал бы).
var tint: Color = Color.WHITE:
	set(v):
		tint = v
		GameState.weather_tint = v
var coverage: float = 0.5:
	set(v):
		coverage = v
		if _cloud_mat:
			_cloud_mat.set_shader_parameter("coverage", v)
var cloud_alpha: float = 0.2:
	set(v):
		cloud_alpha = v
		if _cloud_mat:
			_cloud_mat.set_shader_parameter("strength", v)
## Видимость самих облаков (верхушки над тенями).
var tops: float = 0.3:
	set(v):
		tops = v
		if _cloud_mat:
			_cloud_mat.set_shader_parameter("tops_alpha", v)
var sun: float = 0.12:
	set(v):
		sun = v
		_apply_daylight()
var shadow: float = 1.0:
	set(v):
		shadow = v
		_apply_daylight()
var rain: float = 0.0:
	set(v):
		rain = v
		_apply_rain()

var current: Weather = Weather.SUNNY
var _cycle_index: int = 0
var _time_left: float = 0.0
var _tween: Tween

var _cloud_mat: ShaderMaterial
var _sun_mat: ShaderMaterial
var _sun_rect: ColorRect
var _rain: Node2D
var _shadows: Node


func _ready() -> void:
	_shadows = get_node_or_null(shadows_path)
	_build_cloud_shadows()
	_build_rain()
	_build_overlay()
	_cycle_index = maxi(0, CYCLE.find(start_weather))
	set_weather(start_weather, true)


func _exit_tree() -> void:
	GameState.weather_tint = Color.WHITE   # в лесу погоды нет


## Солнечные лучи и тени объектов гаснут к ночи (по общему свету суток).
func _apply_daylight() -> void:
	var day := 1.0 - GameState.darkness()
	if _sun_mat:
		_sun_mat.set_shader_parameter("intensity", sun * day)
	if _sun_rect:
		_sun_rect.visible = sun * day > 0.005
	if _shadows:
		_shadows.set("strength", shadow * lerpf(0.25, 1.0, day))


func _process(delta: float) -> void:
	_apply_daylight()
	if not auto_cycle:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_cycle_index = (_cycle_index + 1) % CYCLE.size()
		set_weather(CYCLE[_cycle_index])


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.keycode == KEY_F8:
		_cycle_index = (_cycle_index + 1) % CYCLE.size()
		set_weather(CYCLE[_cycle_index])
		print("Weather: ", NAMES[current])


## Сменить погоду (instant — без перехода).
func set_weather(w: Weather, instant: bool = false) -> void:
	current = w
	_time_left = {Weather.SUNNY: sunny_time, Weather.CLOUDY: cloudy_time, Weather.RAIN: rain_time}[w]
	var p: Dictionary = PRESETS[w]
	if _tween:
		_tween.kill()
	if instant:
		for key in p:
			set(key, p[key])
		return
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for key in p:
		_tween.tween_property(self, key, p[key], transition_time)


# --- Построение ---------------------------------------------------------------

func _build_cloud_shadows() -> void:
	_cloud_mat = ShaderMaterial.new()
	_cloud_mat.shader = preload("res://cloud_shadows.gdshader")

	var rect := ColorRect.new()
	rect.name = "CloudShadows"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.position = world_rect.position
	rect.size = world_rect.size
	rect.material = _cloud_mat
	add_child(rect)


func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "WeatherOverlay"
	layer.layer = 5   # над миром, под HUD (10) и окнами хаба
	add_child(layer)

	_sun_mat = ShaderMaterial.new()
	_sun_mat.shader = preload("res://sun_rays.gdshader")
	_sun_rect = ColorRect.new()
	_sun_rect.name = "SunRays"
	_sun_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sun_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sun_rect.material = _sun_mat
	layer.add_child(_sun_rect)


## Дождь живёт в мире (поверх объектов и теней облаков), а не на экранном слое —
## иначе капли и всплески «едут» вместе с камерой.
func _build_rain() -> void:
	_rain = preload("res://rain.gd").new()
	_rain.name = "Rain"
	add_child(_rain)


func _apply_rain() -> void:
	if _rain:
		_rain.set("intensity", clampf(rain, 0.0, 1.0))
