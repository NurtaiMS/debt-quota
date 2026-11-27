extends CharacterBody2D

@export var speed: float = 150.0
@export var damage: int = 1
@export var attack_reach: float = 32.0
@export var attack_origin: Vector2 = Vector2(0.0, 20.0)
@export var attack_hitbox_delay: float = 0.08
@export var max_hp: int = 5
@export var invuln_time: float = 0.6
@export var respawn_delay: float = 0.5

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var attack_area: Area2D = $AttackArea

var hp: int
var last_dir: Vector2 = Vector2.DOWN
var _facing: String = "down"
var _is_attacking: bool = false
var _is_dead: bool = false
var _invuln_timer: float = 0.0
var _hurt_knockback: Vector2 = Vector2.ZERO
var _spawn_pos: Vector2 = Vector2.ZERO

func _ready() -> void:
	if not is_in_group("player"):
		add_to_group("player")
	hp = max_hp
	_spawn_pos = global_position
	attack_area.monitoring = false
	attack_area.position = attack_origin + last_dir * attack_reach

func _physics_process(delta: float) -> void:
	if _is_dead:
		return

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
	if _is_dead:
		return

	_is_attacking = true
	attack_area.position = attack_origin + last_dir * attack_reach
	attack_area.monitoring = true

	if attack_hitbox_delay > 0.0:
		await get_tree().create_timer(attack_hitbox_delay).timeout

	if _is_dead or not is_inside_tree():
		return

	await get_tree().physics_frame
	await get_tree().physics_frame

	if _is_dead or not is_inside_tree():
		return

	for body in attack_area.get_overlapping_bodies():
		if body != self and body.has_method("take_damage"):
			body.take_damage(damage, global_position)

	attack_area.monitoring = false

	await get_tree().create_timer(0.14).timeout
	_is_attacking = false

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO) -> void:
	if _is_dead or _invuln_timer > 0.0 or hp <= 0:
		return

	hp = max(0, hp - amount)
	_invuln_timer = invuln_time
	print("Player HP: ", hp)

	if from_pos != Vector2.ZERO:
		_hurt_knockback = (global_position - from_pos).normalized() * 180.0

	_flash_hurt()

	if hp <= 0:
		_respawn()

func _respawn() -> void:
	_is_dead = true
	_is_attacking = false
	_hurt_knockback = Vector2.ZERO
	_invuln_timer = 0.0
	velocity = Vector2.ZERO
	attack_area.set_deferred("monitoring", false)

	print("Player defeated -> respawning")
	visible = false
	set_physics_process(false)

	await get_tree().create_timer(respawn_delay).timeout

	if not is_inside_tree():
		return

	global_position = _spawn_pos
	hp = max_hp
	_is_dead = false
	visible = true
	if is_instance_valid(animated_sprite):
		animated_sprite.modulate = Color.WHITE
	set_physics_process(true)
	print("Player respawned! HP: ", hp)

func _flash_hurt() -> void:
	animated_sprite.modulate = Color(1.0, 0.4, 0.4, 1.0)
	await get_tree().create_timer(0.15).timeout
	if is_instance_valid(animated_sprite) and not _is_dead:
		animated_sprite.modulate = Color.WHITE

func _update_animation(input_dir: Vector2) -> void:
	animated_sprite.flip_h = false

	if animated_sprite.sprite_frames == null:
		return

	var prefix := "idle_"
	if _is_attacking:
		prefix = "attack1_"
	elif input_dir.length() > 0.05:
		prefix = "run_"

	var anim_name := prefix + _facing
	if animated_sprite.sprite_frames.has_animation(anim_name):
		if animated_sprite.animation != anim_name:
			animated_sprite.play(anim_name)
