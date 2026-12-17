extends CharacterBody2D
## Общий ИИ ближнего боя для slime / bush_monster / mushroom.
## Состояния: IDLE -> CHASE -> ATTACK (замах -> кадр удара -> восстановление),
## HURT (анимация получения урона + отброс), DEAD (анимация смерти + дроп).
## Урон игроку наносится ТОЛЬКО на кадре удара анимации атаки (без контактного урона).

signal died(enemy: Node)

enum State { IDLE, CHASE, ATTACK, HURT, DEAD }

@export_group("Stats")
@export var speed: float = 80.0
@export var max_hp: int = 3
@export_range(0.0, 0.9) var knockback_resistance: float = 0.3

@export_group("Attack")
@export var attack_damage: int = 1
## Дистанция (между "ногами"), с которой враг начинает атаку.
@export var attack_range: float = 70.0
## Дистанция, на которой удар засчитывается в кадре удара.
@export var attack_reach: float = 95.0
## Номер кадра анимации атаки, на котором наносится урон.
@export var attack_hit_frame: int = 5
@export var attack_cooldown: float = 1.0
## Если false — получение урона не сбивает атаку (тяжёлые враги).
@export var hurt_interrupts_attack: bool = true
## Ночные миньоны: сразу знают, где игрок, не теряют цель и не ждут прямой видимости.
@export var hunt_player: bool = false

@export_group("Animations")
@export var anim_idle: StringName = &"idle"
@export var anim_run: StringName = &"run"
@export var anim_attack: StringName = &"attack"
@export var anim_hit: StringName = &"hit"
@export var anim_die: StringName = &"die"
## Спрайты из пака нарисованы смотрящими влево.
@export var sprite_faces_left: bool = true

@export_group("Room & Drops")
## Комната, к которой привязан враг (для подсчёта зачистки комнат).
@export var room_id: String = ""
## id ресурса из GameState.RESOURCE_DEFS ("" — без дропа).
@export var drop_resource: String = ""
@export var drop_min: int = 1
@export var drop_max: int = 2
## Золото, которое высыпается монетами при смерти (элитные враги, дневные миньоны).
@export var gold_drop: int = 0

## Элитный враг (make_elite): x3 HP, крупнее, золотое свечение, монеты и больше лута.
var elite: bool = false
const ELITE_TINT := Color(1.35, 1.12, 0.55)

const PICKUP_SCENE := preload("res://pickup.tscn")

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var body_shape: CollisionShape2D = $CollisionShape2D

var hp: int
var state: State = State.IDLE
var target: Node2D = null
var knockback: Vector2 = Vector2.ZERO

var _cooldown: float = 0.0
var _hit_applied: bool = false
var _hurt_timer: float = 0.0
var _flash_tween: Tween
var _hp_bar: EnemyHPBar
## Расстояние от центра «ног» до шкалы HP (под коллизией тела).
var _hp_bar_offset: Vector2 = Vector2(0, 24)


func _ready() -> void:
	add_to_group("enemy")
	hp = max_hp
	animated_sprite.animation_finished.connect(_on_animation_finished)
	_play(anim_idle)
	GameState.register_enemy(room_id)
	_setup_hp_bar()
	if hunt_player:
		target = get_tree().get_first_node_in_group("player") as Node2D


func _setup_hp_bar() -> void:
	_hp_bar = EnemyHPBar.new()
	_hp_bar.name = "HPBar"
	add_child(_hp_bar)
	# Шкала — сразу под кругом коллизии, с учётом масштаба (у слайма scale = 3 на корне).
	_update_hp_bar_offset()
	_hp_bar.set_hp(hp, max_hp)
	_update_hp_bar_position()


func _update_hp_bar_offset() -> void:
	var circle := body_shape.shape as CircleShape2D
	var radius: float = circle.radius * absf(body_shape.global_scale.y) if circle else 16.0
	_hp_bar_offset = Vector2(0, roundf(radius) + 12.0)


func _update_hp_bar_position() -> void:
	if _hp_bar and _hp_bar.visible:
		_hp_bar.global_position = (get_feet_position() + _hp_bar_offset).round()


# --- Утилиты ------------------------------------------------------------------

func get_feet_position() -> Vector2:
	return body_shape.global_position


func _target_feet() -> Vector2:
	if target.has_method("get_feet_position"):
		return target.get_feet_position()
	return target.global_position


func _target_valid() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if target.has_method("is_alive") and not target.is_alive():
		return false
	return true


func _has_line_of_sight() -> bool:
	var query := PhysicsRayQueryParameters2D.create(get_feet_position(), _target_feet())
	query.exclude = [get_rid(), target.get_rid()]
	query.collision_mask = collision_mask
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	# Стены — TileMapLayer; другие враги обзор не перекрывают.
	return hit.is_empty() or not (hit.collider is TileMapLayer)


func _face(dir_x: float) -> void:
	if absf(dir_x) < 0.05:
		return
	animated_sprite.flip_h = (dir_x > 0.0) if sprite_faces_left else (dir_x < 0.0)


func _play(anim: StringName, restart: bool = false) -> void:
	var frames := animated_sprite.sprite_frames
	if frames == null or not frames.has_animation(anim):
		return
	if restart or animated_sprite.animation != anim or not animated_sprite.is_playing():
		animated_sprite.play(anim)
		if restart:
			animated_sprite.frame = 0


func _anim_length(anim: StringName) -> float:
	var frames := animated_sprite.sprite_frames
	if frames == null or not frames.has_animation(anim):
		return 0.0
	return frames.get_frame_count(anim) / maxf(frames.get_animation_speed(anim), 0.01)


# --- Цикл ИИ ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	knockback = knockback.move_toward(Vector2.ZERO, 700.0 * delta)

	_update_hp_bar_position()

	match state:
		State.IDLE, State.CHASE:
			_process_chase()
		State.ATTACK:
			velocity = knockback
			_process_attack()
		State.HURT:
			velocity = knockback
			_hurt_timer -= delta
			if _hurt_timer <= 0.0:
				state = State.CHASE
		State.DEAD:
			velocity = Vector2.ZERO
			return

	move_and_slide()


func _process_chase() -> void:
	if not _target_valid() or (not hunt_player and not _has_line_of_sight()):
		state = State.IDLE
		velocity = knockback
		_play(anim_idle)
		return

	state = State.CHASE
	var to_target := _target_feet() - get_feet_position()
	var dist := to_target.length()
	_face(to_target.x)

	if dist <= attack_range:
		velocity = knockback
		if _cooldown <= 0.0:
			_start_attack()
		else:
			_play(anim_idle)
	else:
		velocity = to_target / dist * speed + knockback
		_play(anim_run)


func _start_attack() -> void:
	state = State.ATTACK
	_hit_applied = false
	_play(anim_attack, true)


func _process_attack() -> void:
	if _hit_applied or animated_sprite.animation != anim_attack:
		return
	if animated_sprite.frame >= attack_hit_frame:
		_hit_applied = true
		if _target_valid():
			var dist := get_feet_position().distance_to(_target_feet())
			if dist <= attack_reach and target.has_method("take_damage"):
				target.take_damage(attack_damage, get_feet_position())


func _on_animation_finished() -> void:
	if state == State.ATTACK and animated_sprite.animation == anim_attack:
		_cooldown = attack_cooldown
		state = State.CHASE
	elif state == State.HURT and animated_sprite.animation == anim_hit:
		state = State.CHASE


# --- Урон и смерть ------------------------------------------------------------

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO) -> void:
	if state == State.DEAD:
		return
	hp = maxi(0, hp - amount)
	if _hp_bar:
		_hp_bar.set_hp(hp, max_hp)
		_update_hp_bar_position()

	var push_dir := Vector2.RIGHT
	if from_pos != Vector2.ZERO:
		push_dir = (get_feet_position() - from_pos).normalized()
	knockback = push_dir * 260.0 * (1.0 - knockback_resistance)
	_flash_hit()

	if hp <= 0:
		_die()
		return

	if state == State.ATTACK and not hurt_interrupts_attack:
		return
	state = State.HURT
	var hit_len := _anim_length(anim_hit)
	_hurt_timer = hit_len if hit_len > 0.0 else 0.2
	_play(anim_hit, true)


func _flash_hit() -> void:
	if _flash_tween:
		_flash_tween.kill()
	animated_sprite.modulate = Color(1.0, 0.3, 0.3)
	_flash_tween = create_tween()
	_flash_tween.tween_property(animated_sprite, "modulate", Color.WHITE, 0.2)


func _die() -> void:
	state = State.DEAD
	remove_from_group("enemy")
	GameState.enemy_defeated(room_id)
	died.emit(self)

	velocity = Vector2.ZERO
	collision_layer = 0
	collision_mask = 0
	var detection := get_node_or_null("DetectionArea") as Area2D
	if detection:
		detection.set_deferred("monitoring", false)

	_spawn_drops.call_deferred()

	var die_len := _anim_length(anim_die)
	if die_len > 0.0:
		_play(anim_die, true)
		await get_tree().create_timer(die_len).timeout
	var tween := create_tween()
	tween.tween_property(animated_sprite, "modulate:a", 0.0, 0.3)
	await tween.finished
	queue_free()


func _spawn_drops() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var origin := get_feet_position()
	if drop_resource != "":
		var count := randi_range(drop_min, drop_max) * GameState.loot_multiplier()
		for i in count:
			_spawn_pickup(parent, origin, drop_resource)
	# Золото — 3-4 монетами, чтобы красиво разлетелось.
	if gold_drop > 0:
		var coins := mini(4, gold_drop)
		var left := gold_drop
		for i in coins:
			var part := left if i == coins - 1 else gold_drop / coins
			left -= part
			_spawn_pickup(parent, origin, "gold", part)


## Сделать врага элитным (можно и после _ready): больше HP, монеты, золотое свечение.
func make_elite(gold: int) -> void:
	elite = true
	max_hp *= 3
	hp = max_hp
	gold_drop = gold
	drop_min += 1
	drop_max += 2
	knockback_resistance = maxf(knockback_resistance, 0.75)
	speed *= 1.1
	if not is_node_ready():
		await ready
	scale *= 1.25
	animated_sprite.self_modulate = ELITE_TINT
	if _hp_bar:
		_update_hp_bar_offset()        # элита крупнее — шкала ниже, чтобы не налезала на тело
		_hp_bar.set_hp(hp, max_hp)
	var sparks := CPUParticles2D.new()
	sparks.amount = 10
	sparks.lifetime = 1.2
	sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 10.0
	sparks.direction = Vector2.UP
	sparks.spread = 40.0
	sparks.gravity = Vector2(0, -12)
	sparks.initial_velocity_min = 4.0
	sparks.initial_velocity_max = 10.0
	sparks.scale_amount_min = 0.7
	sparks.scale_amount_max = 1.0
	sparks.color = Color(1.0, 0.85, 0.35, 0.9)
	sparks.position = animated_sprite.position
	add_child(sparks)


func _spawn_pickup(parent: Node, origin: Vector2, resource_id: String, amount: int = 1) -> void:
	var pickup := PICKUP_SCENE.instantiate()
	pickup.resource_id = resource_id
	pickup.amount = amount
	parent.add_child(pickup)
	pickup.global_position = origin
	pickup.pop_to(origin + Vector2(randf_range(-50, 50), randf_range(-30, 30)))


# --- Обнаружение игрока -------------------------------------------------------

func _on_detection_area_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		target = body


func _on_detection_area_body_exited(body: Node2D) -> void:
	if body == target and not hunt_player:
		target = null
