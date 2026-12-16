extends CharacterBody2D

signal health_changed(hp: int, max_hp: int)
signal died

@export var speed: float = 150.0
@export var damage: int = 1
@export var attack_reach: float = 28.0
@export var attack_origin: Vector2 = Vector2(0.0, 20.0)
@export var attack_hitbox_delay: float = 0.15
## 6 = числу делений полоски HP в HUD (Loading_bar1.png), 1 деление = 1 HP.
@export var max_hp: int = 6
@export var invuln_time: float = 0.6
@export_group("Walk & Dash")
## Ходьба: зажат Shift (действие "walk") или стик геймпада отклонён слабо.
@export var walk_speed_factor: float = 0.5
@export var dash_speed: float = 520.0
@export var dash_cooldown: float = 0.45

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var attack_area: Area2D = $AttackArea

var hp: int
var last_dir: Vector2 = Vector2.DOWN
var _facing: String = "down"
var _is_attacking: bool = false
var _invuln_timer: float = 0.0
var _hurt_knockback: Vector2 = Vector2.ZERO
var _controls_enabled: bool = true
var _attack_combo: int = 1
var _attack_prefix: String = "attack1_"
var _is_dashing: bool = false
var _dash_timer: float = 0.0
var _dash_cd: float = 0.0
var _dash_dir: Vector2 = Vector2.DOWN
var _hurt_timer: float = 0.0     # оглушение: играет hurt_*, движение заблокировано
var _heal_timer: float = 0.0     # heal_* играет, пока игрок стоит
var _walking: bool = false
var _dead: bool = false
var _torch: PointLight2D       # тёплый свет вокруг героя: разгорается к ночи

func _ready() -> void:
	if not is_in_group("player"):
		add_to_group("player")
	apply_upgrades()
	hp = max_hp
	attack_area.monitoring = false
	attack_area.position = attack_origin + last_dir * attack_reach
	# Отложенно, чтобы HUD успел подключиться к сигналу.
	health_changed.emit.call_deferred(hp, max_hp)
	_setup_torch()


func _setup_torch() -> void:
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	_torch = PointLight2D.new()
	_torch.texture = tex
	_torch.texture_scale = 4.0
	_torch.color = Color(1.0, 0.78, 0.5)
	_torch.position = attack_origin       # на уровне пояса
	_torch.energy = 0.0
	add_child(_torch)


func _process(_delta: float) -> void:
	if _torch:
		# Днём свет не нужен, ночью — мягкий круг ~250px вокруг героя.
		_torch.energy = GameState.darkness() * 0.9
		_torch.visible = _torch.energy > 0.02

## Включает/выключает управление и движение игрока (выход с уровня, смерть).
func set_controls_enabled(enabled: bool) -> void:
	_controls_enabled = enabled
	set_physics_process(enabled)
	if not enabled:
		velocity = Vector2.ZERO
		_hurt_knockback = Vector2.ZERO
		_is_dashing = false
		_hurt_timer = 0.0
		_heal_timer = 0.0
		if _dead:
			return   # анимация смерти доигрывает сама
		var idle_anim := "idle_" + _facing
		if animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(idle_anim):
			animated_sprite.play(idle_anim)

func is_controls_enabled() -> bool:
	return _controls_enabled


# --- Катсцены (управление выключено, движение без физики) ---------------------------

## Пройти к точке с анимацией ходьбы/бега. Возвращает твин: await player.cutscene_move(...).finished
func cutscene_move(target: Vector2, speed: float = 150.0, run: bool = false) -> Tween:
	var d := target - global_position
	var tw := create_tween()
	if d.length() < 1.0:
		tw.tween_interval(0.01)
		return tw
	cutscene_face(d, ("run_" if run else "walk_"))
	tw.tween_property(self, "global_position", target, d.length() / speed)
	tw.tween_callback(cutscene_face.bind(d, "idle_"))
	return tw


## Повернуться в сторону dir и проиграть анимацию prefix + сторона (idle_, walk_, run_, dash_...).
func cutscene_face(dir: Vector2, prefix: String = "idle_") -> void:
	if dir.length() > 0.01:
		last_dir = dir.normalized()
		_facing = _get_facing_name(last_dir)
	animated_sprite.flip_h = false
	var anim := prefix + _facing
	if animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(anim):
		animated_sprite.play(anim)

func _physics_process(delta: float) -> void:
	if _invuln_timer > 0.0:
		_invuln_timer -= delta

	_dash_cd = maxf(0.0, _dash_cd - delta)
	_hurt_timer = maxf(0.0, _hurt_timer - delta)
	_heal_timer = maxf(0.0, _heal_timer - delta)
	_hurt_knockback = _hurt_knockback.move_toward(Vector2.ZERO, 600.0 * delta)

	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var can_act := not _is_attacking and not _is_dashing and _hurt_timer <= 0.0
	if input_dir != Vector2.ZERO and not _is_dashing:
		last_dir = input_dir.normalized()
		_facing = _get_facing_name(last_dir)
		_heal_timer = 0.0   # движение прерывает анимацию лечения

	if can_act and _dash_cd <= 0.0 and Input.is_action_just_pressed("dash"):
		_start_dash(input_dir)
	elif can_act and Input.is_action_just_pressed("attack"):
		_heal_timer = 0.0
		_perform_attack()
	elif can_act and Input.is_action_just_pressed("use_potion"):
		_try_drink_potion()

	_walking = input_dir != Vector2.ZERO and (Input.is_action_pressed("walk") or input_dir.length() < 0.6)
	if _is_dashing:
		_dash_timer -= delta
		velocity = _dash_dir * dash_speed
		if _dash_timer <= 0.0:
			_is_dashing = false
			_dash_cd = dash_cooldown
	elif _is_attacking or _hurt_timer > 0.0:
		velocity = _hurt_knockback
	else:
		var move_speed := speed * (walk_speed_factor if _walking else 1.0)
		velocity = input_dir.normalized() * move_speed if _walking else input_dir * move_speed
		velocity += _hurt_knockback

	_update_animation(input_dir)
	move_and_slide()

func _get_facing_name(dir: Vector2) -> String:
	if abs(dir.x) > abs(dir.y):
		return "right" if dir.x > 0.0 else "left"
	else:
		return "down" if dir.y > 0.0 else "up"

## Урон и запас HP берутся из улучшений торговца (GameState).
func apply_upgrades() -> void:
	damage = GameState.player_damage()
	var new_max := GameState.player_max_hp()
	if hp > 0:
		hp = mini(hp + maxi(0, new_max - max_hp), new_max)   # купленная броня сразу добавляет HP
	max_hp = new_max
	if is_node_ready():
		health_changed.emit(hp, max_hp)


## Q — выпить зелье из снаряжения (лечит GameState.POTION_HEAL).
func _try_drink_potion() -> void:
	if hp <= 0 or hp >= max_hp:
		return
	if GameState.use_potion():
		heal(GameState.POTION_HEAL)


## Рывок: длится ровно анимацию dash_*, всё это время игрок неуязвим.
func _start_dash(input_dir: Vector2) -> void:
	_dash_dir = input_dir.normalized() if input_dir != Vector2.ZERO else last_dir
	_is_dashing = true
	_heal_timer = 0.0
	_hurt_knockback = Vector2.ZERO
	_dash_timer = _anim_length("dash_" + _facing, 0.35)
	_invuln_timer = maxf(_invuln_timer, _dash_timer)


func _anim_length(anim: String, fallback: float) -> float:
	var frames := animated_sprite.sprite_frames
	if frames == null or not frames.has_animation(anim):
		return fallback
	return frames.get_frame_count(anim) / maxf(frames.get_animation_speed(anim), 0.01)


func _perform_attack() -> void:
	_is_attacking = true
	_attack_combo = 1 - _attack_combo
	_attack_prefix = "attack1_" if _attack_combo == 0 else "attack2_"
	attack_area.position = attack_origin + last_dir * attack_reach
	Sfx.play(self, Sfx.swing(), -8.0, randf_range(0.9, 1.15))
	_update_animation(Vector2.ZERO)

	var anim_len := _current_anim_length()
	var delay := minf(attack_hitbox_delay, anim_len)
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	if not is_inside_tree() or not _controls_enabled:
		_is_attacking = false
		return

	_apply_attack_hits()

	# Даём анимации атаки доиграть до конца, а не обрываем её.
	var rest := anim_len - delay
	if rest > 0.0:
		await get_tree().create_timer(rest).timeout
	_is_attacking = false


## Мгновенный запрос пересечений формы AttackArea.
## (Раньше AttackArea включалась на 1 физический кадр, и get_overlapping_bodies()
## не успевал обновиться — удары не проходили.)
func _apply_attack_hits() -> void:
	var shape_node := attack_area.get_node("CollisionShape2D") as CollisionShape2D
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = shape_node.shape
	params.transform = shape_node.global_transform
	params.collision_mask = attack_area.collision_mask
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.exclude = [get_rid()]

	var results := get_world_2d().direct_space_state.intersect_shape(params, 16)
	var already_hit := {}
	for r in results:
		var body: Object = r.get("collider")
		if body == null or already_hit.has(body):
			continue
		if body.has_method("take_damage"):
			already_hit[body] = true
			body.take_damage(damage, get_feet_position())
	if not already_hit.is_empty():
		_shake_camera(4.0, 0.12)
		Sfx.play(self, Sfx.hit(), -3.0, randf_range(0.9, 1.1))


func _current_anim_length() -> float:
	var frames := animated_sprite.sprite_frames
	var anim := animated_sprite.animation
	if frames == null or not frames.has_animation(anim):
		return 0.3
	var speed := maxf(frames.get_animation_speed(anim), 0.01)
	return frames.get_frame_count(anim) / speed


func _shake_camera(strength: float, duration: float) -> void:
	var cam := get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	var tween := create_tween()
	var steps := 4
	for i in steps:
		var off := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * strength
		tween.tween_property(cam, "offset", off, duration / steps)
	tween.tween_property(cam, "offset", Vector2.ZERO, duration / steps)


## Точка "ног" (центр коллизии тела) — по ней считаются дистанции врагов.
func get_feet_position() -> Vector2:
	var shape := get_node_or_null("CollisionShape2D") as Node2D
	return shape.global_position if shape else global_position


func is_alive() -> bool:
	return hp > 0


func heal(amount: int) -> void:
	if hp <= 0:
		return
	hp = mini(max_hp, hp + amount)
	health_changed.emit(hp, max_hp)
	var standing := Input.get_vector("move_left", "move_right", "move_up", "move_down") == Vector2.ZERO
	if standing and not _is_attacking and not _is_dashing and _hurt_timer <= 0.0:
		_heal_timer = _anim_length("heal_" + _facing, 0.0)
		if _heal_timer > 0.0:
			animated_sprite.play("heal_" + _facing)   # с первого кадра, даже если уже лечился
			return
	# Игрок бежит/занят (или нет анимации) — короткая зелёная вспышка, как раньше.
	animated_sprite.modulate = Color(0.6, 1.0, 0.6)
	var tween := create_tween()
	tween.tween_property(animated_sprite, "modulate", Color.WHITE, 0.3)

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO) -> void:
	if _invuln_timer > 0.0 or hp <= 0:
		return

	hp = max(0, hp - amount)
	_invuln_timer = invuln_time
	Sfx.play(self, Sfx.hurt(), -2.0, randf_range(0.95, 1.05))
	health_changed.emit(hp, max_hp)

	if from_pos != Vector2.ZERO:
		_hurt_knockback = (get_feet_position() - from_pos).normalized() * 220.0
	_shake_camera(6.0, 0.18)
	_heal_timer = 0.0

	if hp <= 0:
		print("Player defeated")
		_dead = true
		set_controls_enabled(false)
		_play_death()
		died.emit()
		return

	# Оглушение с анимацией hurt_* (в ней уже есть белая вспышка). Во время удара
	# анимацию не перебиваем — тогда только красная вспышка.
	var hurt := "hurt_" + _facing
	if not _is_attacking and animated_sprite.sprite_frames.has_animation(hurt):
		_hurt_timer = _anim_length(hurt, 0.25)
		animated_sprite.play(hurt)
		animated_sprite.frame = 0
	else:
		_flash_hurt()

## Смерть: короткое замедление времени, белая->красная вспышка, анимация death_*,
## камера плавно наезжает на героя. Экран поражения (RunEndScreen) оставляет героя в
## «пятне света», так что анимацию видно целиком.
func _play_death() -> void:
	var death := "death_" + _facing
	if animated_sprite.sprite_frames.has_animation(death):
		animated_sprite.play(death)
		animated_sprite.frame = 0
	animated_sprite.modulate = Color(3.0, 3.0, 3.0)
	var flash := create_tween()
	flash.tween_property(animated_sprite, "modulate", Color(1.0, 0.45, 0.45), 0.12)
	flash.tween_property(animated_sprite, "modulate", Color(0.85, 0.75, 0.8), 0.9)
	_shake_camera(9.0, 0.25)

	# Hit-stop: мир замирает на мгновение (таймер — в реальном времени).
	Engine.time_scale = 0.3
	get_tree().create_timer(0.35, true, false, true).timeout.connect(func() -> void:
		Engine.time_scale = 1.0)

	var cam := get_node_or_null("Camera2D") as Camera2D
	if cam:
		var focus := get_feet_position() + Vector2(0, -24)
		var t := create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		if cam.top_level:   # камера по комнатам (RoomView) — подвозим её к герою
			t.tween_property(cam, "global_position", focus, 1.6)
		t.tween_property(cam, "zoom", cam.zoom * 1.3, 1.8)


## На случай смены сцены во время замедления.
func _exit_tree() -> void:
	if _dead:
		Engine.time_scale = 1.0


func _flash_hurt() -> void:
	animated_sprite.modulate = Color(1.0, 0.4, 0.4, 1.0)
	await get_tree().create_timer(0.15).timeout
	if is_instance_valid(animated_sprite):
		animated_sprite.modulate = Color.WHITE

func _update_animation(input_dir: Vector2) -> void:
	animated_sprite.flip_h = false

	if animated_sprite.sprite_frames == null:
		return

	if _dead:
		return
	var prefix := "idle_"
	if _is_dashing:
		prefix = "dash_"
	elif _is_attacking:
		prefix = _attack_prefix
	elif _hurt_timer > 0.0:
		prefix = "hurt_"
	elif input_dir.length() > 0.05:
		prefix = "walk_" if _walking else "run_"
	elif _heal_timer > 0.0:
		prefix = "heal_"

	var anim_name := prefix + _facing
	if animated_sprite.sprite_frames.has_animation(anim_name):
		if animated_sprite.animation != anim_name:
			animated_sprite.play(anim_name)
