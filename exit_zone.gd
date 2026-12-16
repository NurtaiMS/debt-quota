extends Area2D
## Портал на базе каменной платформы-телепорта из TX Props.png.
## Пока на уровне есть живые враги — портал запечатан (тусклый, без свечения).
## После зачистки всех комнат активируется:
##   EXIT     — завершает уровень (портал в конце маршрута);
##   TELEPORT — переносит игрока к target_portal (портал на спавне -> к выходу).

signal exit_blocked(message: String)
signal portal_opened

enum Mode { EXIT, TELEPORT }

@export var mode: Mode = Mode.EXIT
## Для TELEPORT: портал назначения.
@export var target_portal: NodePath
## Смещение точки прибытия игрока относительно портала назначения (чтобы не войти в него сразу).
@export var arrival_offset: Vector2 = Vector2(0, 150)
## Требовать победы над всеми врагами (группа "enemy").
@export var require_enemies_cleared: bool = true
## Требовать сбор всех трофеев.
@export var require_all_trophies: bool = false
## Сцена следующего уровня (пусто — остаёмся на панели "Level Complete").
@export_file("*.tscn") var next_scene: String = ""
@export var next_scene_delay: float = 1.5
## Проиграть вспышку прибытия при старте уровня (портал на спавне).
@export var play_arrival_on_start: bool = false
## Своя подсказка, пока портал запечатан (пусто — стандартная про врагов/трофеи).
@export var sealed_message: String = ""

@export var locked_tint: Color = Color(0.55, 0.55, 0.6, 1.0)
@export var glow_color: Color = Color(0.45, 0.95, 1.0, 1.0)

@onready var base_sprite: Sprite2D = $Base
@onready var particles: CPUParticles2D = $Sparks

var _triggered: bool = false
var _is_open: bool = false
var _time: float = 0.0
var _flash: float = 0.0
var _teleport_lock: float = 0.0
## Игрок появился прямо на платформе — не срабатываем, пока он с неё не сойдёт.
var _hold_until_left: bool = false
## Ночная печать (level_1): портал закрыт, пока жива волна миньонов и не наступило утро.
var night_sealed: bool = false:
	set(v):
		night_sealed = v
		if is_node_ready():
			_refresh_state()


func _ready() -> void:
	add_to_group("exit_zone")
	add_to_group("portal")
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	GameState.enemies_changed.connect(_on_requirements_changed.unbind(2))
	GameState.trophies_changed.connect(_on_requirements_changed.unbind(2))
	_apply_visual_state()
	# Враги регистрируются в своих _ready(), поэтому проверяем после них.
	_refresh_state.call_deferred()
	if play_arrival_on_start:
		_flash = 1.0


func is_open() -> bool:
	return _is_open


## Временно игнорировать вход (после телепорта сюда).
func lock_for(seconds: float) -> void:
	_teleport_lock = seconds


## Центр платформы (точка «ног» героя, стоящего ровно на портале).
func get_center() -> Vector2:
	return global_position + Vector2(0, -6)


## Не реагировать на игрока, пока он не сойдёт с платформы (прибытие прямо на портал).
func hold_until_player_leaves() -> void:
	_hold_until_left = true


func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		_hold_until_left = false


func _requirements_met() -> bool:
	if night_sealed:
		return false
	if require_enemies_cleared and not GameState.are_enemies_cleared():
		return false
	if require_all_trophies and not GameState.has_all_trophies():
		return false
	return true


func _on_requirements_changed() -> void:
	_refresh_state()


func _refresh_state() -> void:
	var should_open := _requirements_met()
	if should_open == _is_open:
		return
	_is_open = should_open
	_apply_visual_state()
	if _is_open:
		_flash = 1.0
		portal_opened.emit()
		# Игрок мог уже стоять на платформе в момент открытия.
		for body in get_overlapping_bodies():
			_on_body_entered(body)


func _apply_visual_state() -> void:
	if base_sprite:
		base_sprite.modulate = Color.WHITE if _is_open else locked_tint
	if particles:
		particles.emitting = _is_open


func _on_body_entered(body: Node2D) -> void:
	if _triggered or not body.is_in_group("player") or _teleport_lock > 0.0 or _hold_until_left:
		return

	if not _is_open:
		exit_blocked.emit(_blocked_message())
		return

	match mode:
		Mode.EXIT:
			_triggered = true
			_flash = 1.0
			if body.has_method("set_controls_enabled"):
				body.set_controls_enabled(false)
			# Телепорт домой: GameState сам сменит сцену через RETURN_DELAY_WIN.
			TeleportFX.depart(body, get_center(), Callable(), true)
			GameState.complete_level()
			if next_scene != "":
				await get_tree().create_timer(next_scene_delay).timeout
				get_tree().change_scene_to_file(next_scene)
		Mode.TELEPORT:
			var dest := get_node_or_null(target_portal) as Node2D
			if dest == null:
				return
			_flash = 1.0
			if dest.has_method("lock_for"):
				dest.lock_for(0.5)
			body.global_position = dest.global_position + arrival_offset
			if dest.has_method("_on_arrival"):
				dest._on_arrival()


func _on_arrival() -> void:
	_flash = 1.0


func _blocked_message() -> String:
	if night_sealed:
		return "The night seals the portal! Defeat the golems or survive till dawn."
	if sealed_message != "":
		return sealed_message
	if require_enemies_cleared and not GameState.are_enemies_cleared():
		return "Portal sealed! Clear the rooms: %d enemies left" % GameState.enemies_alive
	if require_all_trophies and not GameState.has_all_trophies():
		return "Collect all trophies! %d / %d" % [GameState.trophies_collected, GameState.trophies_total]
	return "Portal sealed!"


func _process(delta: float) -> void:
	_time += delta
	_flash = maxf(0.0, _flash - delta * 1.5)
	_teleport_lock = maxf(0.0, _teleport_lock - delta)
	queue_redraw()


func _draw() -> void:
	# Свечение над центральной плитой платформы (эллипс в перспективе).
	draw_set_transform(Vector2(0, -6), 0.0, Vector2(1.0, 0.55))
	if _is_open:
		for i in 4:
			var r := 58.0 - i * 13.0 + sin(_time * 3.0 + i * 1.3) * 3.0
			draw_circle(Vector2.ZERO, r, Color(glow_color, 0.12 + i * 0.1))
	else:
		draw_circle(Vector2.ZERO, 40.0, Color(0.15, 0.1, 0.2, 0.35))
	if _flash > 0.0:
		draw_circle(Vector2.ZERO, 70.0 + (1.0 - _flash) * 40.0, Color(1, 1, 1, _flash * 0.6))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
