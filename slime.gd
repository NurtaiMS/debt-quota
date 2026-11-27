extends CharacterBody2D

@export var speed: float = 75.0
@export var max_hp: int = 3
@export var damage: int = 1
@export var attack_range: float = 42.0
@export var attack_cooldown: float = 1.1
@export var knockback_force: float = 220.0
@export var knockback_friction: float = 750.0
@export var target_y_offset: float = -10.0
@export var sprite_faces_left: bool = true

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var detection_area: Area2D = $DetectionArea

var hp: int
var _target: Node2D = null
var _hurt_knockback: Vector2 = Vector2.ZERO
var _is_dead: bool = false
var _is_hit: bool = false
var _is_attacking: bool = false
var _attack_timer: float = 0.0

func _ready() -> void:
	hp = max_hp
	if animated_sprite and animated_sprite.sprite_frames:
		for anim_name in ["hit_ground", "die_ground", "attack_ground"]:
			if animated_sprite.sprite_frames.has_animation(anim_name):
				animated_sprite.sprite_frames.set_animation_loop(anim_name, false)

	if detection_area:
		if not detection_area.body_entered.is_connected(_on_detection_body_entered):
			detection_area.body_entered.connect(_on_detection_body_entered)
		if not detection_area.body_exited.is_connected(_on_detection_body_exited):
			detection_area.body_exited.connect(_on_detection_body_exited)

func _physics_process(delta: float) -> void:
	if _is_dead:
		return

	if _attack_timer > 0.0:
		_attack_timer -= delta

	_hurt_knockback = _hurt_knockback.move_toward(Vector2.ZERO, knockback_friction * delta)

	var move_dir := Vector2.ZERO
	if _target != null and is_instance_valid(_target):
		var aim_pos := _target.global_position + Vector2(0.0, target_y_offset)
		var to_target := aim_pos - global_position
		var dist := to_target.length()

		if dist > 0.001:
			_face_direction(to_target.x)

		if not _is_attacking:
			if dist > attack_range:
				move_dir = to_target.normalized()
			elif _attack_timer <= 0.0:
				_perform_attack()

	velocity = move_dir * speed + _hurt_knockback
	move_and_slide()

	_update_animation(move_dir)

func _face_direction(x_delta: float) -> void:
	if animated_sprite == null or abs(x_delta) < 1.0:
		return
	var moving_right := x_delta > 0.0
	animated_sprite.flip_h = moving_right if sprite_faces_left else not moving_right

func _perform_attack() -> void:
	if _is_dead or _is_attacking:
		return

	_is_attacking = true
	_attack_timer = attack_cooldown

	if animated_sprite and animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation("attack_ground"):
		animated_sprite.play("attack_ground")

	# Небольшая пауза под момент выпада/удара
	await get_tree().create_timer(0.35).timeout

	if _is_dead or not is_inside_tree():
		return

	if _target != null and is_instance_valid(_target):
		var aim_pos := _target.global_position + Vector2(0.0, target_y_offset)
		if global_position.distance_to(aim_pos) <= attack_range + 14.0:
			if _target.has_method("take_damage"):
				_target.take_damage(damage, global_position)

	if animated_sprite and animated_sprite.animation == "attack_ground" and animated_sprite.is_playing():
		await animated_sprite.animation_finished

	_is_attacking = false

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO) -> void:
	if _is_dead:
		return

	hp = max(0, hp - amount)
	print("Slime hit! HP: ", hp, " dmg: ", amount)

	if from_pos != Vector2.ZERO:
		_hurt_knockback = (global_position - from_pos).normalized() * knockback_force

	if hp <= 0:
		_die()
		return

	_play_hit_reaction()

func _play_hit_reaction() -> void:
	_is_hit = true
	if animated_sprite and animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation("hit_ground"):
		animated_sprite.play("hit_ground")
		await animated_sprite.animation_finished
	_is_hit = false

func _die() -> void:
	_is_dead = true
	_is_attacking = false
	velocity = Vector2.ZERO
	_hurt_knockback = Vector2.ZERO
	set_physics_process(false)

	if has_node("CollisionShape2D"):
		$CollisionShape2D.set_deferred("disabled", true)
	if detection_area:
		detection_area.set_deferred("monitoring", false)

	if animated_sprite and animated_sprite.sprite_frames and animated_sprite.sprite_frames.has_animation("die_ground"):
		animated_sprite.play("die_ground")
		await animated_sprite.animation_finished

	queue_free()

func _update_animation(move_dir: Vector2) -> void:
	if _is_dead or _is_hit or _is_attacking:
		return
	if animated_sprite == null or animated_sprite.sprite_frames == null:
		return

	var next_anim := "move" if move_dir.length() > 0.05 else "idle"
	if animated_sprite.sprite_frames.has_animation(next_anim) and animated_sprite.animation != next_anim:
		animated_sprite.play(next_anim)

func _on_detection_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		_target = body

func _on_detection_body_exited(body: Node2D) -> void:
	if body == _target:
		_target = null
