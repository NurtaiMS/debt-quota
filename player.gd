extends CharacterBody2D

signal health_changed(hp: int, max_hp: int)
signal died

@export var speed: float = 150.0
@export var damage: int = 1
@export var attack_reach: float = 28.0
@export var attack_origin: Vector2 = Vector2(0.0, 20.0)
@export var attack_hitbox_delay: float = 0.15
@export var max_hp: int = 5
@export var invuln_time: float = 0.6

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

func _ready() -> void:
	if not is_in_group("player"):
		add_to_group("player")
	hp = max_hp
	attack_area.monitoring = false
	attack_area.position = attack_origin + last_dir * attack_reach
	# Отложенно, чтобы HUD успел подключиться к сигналу.
	health_changed.emit.call_deferred(hp, max_hp)

## Включает/выключает управление и движение игрока (выход с уровня, смерть).
func set_controls_enabled(enabled: bool) -> void:
	_controls_enabled = enabled
	set_physics_process(enabled)
	if not enabled:
		velocity = Vector2.ZERO
		_hurt_knockback = Vector2.ZERO
		var idle_anim := "idle_" + _facing
		if animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation(idle_anim):
			animated_sprite.play(idle_anim)

func is_controls_enabled() -> bool:
	return _controls_enabled

func _physics_process(delta: float) -> void:
	if _invuln_timer > 0.0:
		_invuln_timer -= delta

	_hurt_knockback = _hurt_knockback.move_toward(Vector2.ZERO, 600.0 * delta)

	var input_dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if input_dir != Vector2.ZERO:
		last_dir = input_dir.normalized()
		_facing = _get_facing_name(last_dir)

	if Input.is_action_just_pressed("attack") and not _is_attacking:
		_perform_attack()

	if _is_attacking:
		velocity = _hurt_knockback
	else:
		velocity = input_dir * speed + _hurt_knockback

	_update_animation(input_dir)
	move_and_slide()

func _get_facing_name(dir: Vector2) -> String:
	if abs(dir.x) > abs(dir.y):
		return "right" if dir.x > 0.0 else "left"
	else:
		return "down" if dir.y > 0.0 else "up"

func _perform_attack() -> void:
	_is_attacking = true
	_attack_combo = 1 - _attack_combo
	_attack_prefix = "attack1_" if _attack_combo == 0 else "attack2_"
	attack_area.position = attack_origin + last_dir * attack_reach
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
	animated_sprite.modulate = Color(0.6, 1.0, 0.6)
	var tween := create_tween()
	tween.tween_property(animated_sprite, "modulate", Color.WHITE, 0.3)

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO) -> void:
	if _invuln_timer > 0.0 or hp <= 0:
		return

	hp = max(0, hp - amount)
	_invuln_timer = invuln_time
	print("Player HP: ", hp)
	health_changed.emit(hp, max_hp)

	if from_pos != Vector2.ZERO:
		_hurt_knockback = (get_feet_position() - from_pos).normalized() * 220.0
	_shake_camera(6.0, 0.18)

	_flash_hurt()

	if hp <= 0:
		print("Player defeated")
		set_controls_enabled(false)
		died.emit()

func _flash_hurt() -> void:
	animated_sprite.modulate = Color(1.0, 0.4, 0.4, 1.0)
	await get_tree().create_timer(0.15).timeout
	if is_instance_valid(animated_sprite):
		animated_sprite.modulate = Color.WHITE

func _update_animation(input_dir: Vector2) -> void:
	animated_sprite.flip_h = false

	if animated_sprite.sprite_frames == null:
		return

	var prefix := "idle_"
	if _is_attacking:
		prefix = _attack_prefix
	elif input_dir.length() > 0.05:
		prefix = "run_"

	var anim_name := prefix + _facing
	if animated_sprite.sprite_frames.has_animation(anim_name):
		if animated_sprite.animation != anim_name:
			animated_sprite.play(anim_name)
