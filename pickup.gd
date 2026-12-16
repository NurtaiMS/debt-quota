extends Area2D
## Подбираемый ресурс, выпадающий из врагов.
## resource_id — ключ из GameState.RESOURCE_DEFS или "heal" (+amount HP; враги его больше не роняют,
## лечение — только зелья из снаряжения).

@export var resource_id: String = "slime_gel"
@export var amount: int = 1
@export var magnet_radius: float = 110.0
@export var magnet_speed: float = 420.0

@onready var sprite: Sprite2D = $Sprite2D

var _ready_to_collect: bool = false
var _collected: bool = false
var _player: Node2D = null
var _bob_time: float = 0.0


func _ready() -> void:
	add_to_group("pickup")
	body_entered.connect(_on_body_entered)
	var tex := GameState.get_resource_icon(resource_id)
	if tex:
		sprite.texture = tex
	_player = get_tree().get_first_node_in_group("player")
	# Если предмет создан не через pop_to() (например, поставлен в редакторе) — подбирается сразу.
	get_tree().create_timer(0.1).timeout.connect(func():
		if not _popping:
			_enable_collect())


var _popping: bool = false

## Выброс из точки смерти врага по дуге.
func pop_to(dest: Vector2) -> void:
	_popping = true
	var start := global_position
	var tween := create_tween()
	tween.tween_method(func(t: float):
		global_position = start.lerp(dest, t)
		sprite.position.y = -sin(t * PI) * 28.0
	, 0.0, 1.0, 0.35)
	tween.tween_callback(_enable_collect)


func _enable_collect() -> void:
	if _ready_to_collect:
		return
	_ready_to_collect = true
	for body in get_overlapping_bodies():
		_on_body_entered(body)


func _physics_process(delta: float) -> void:
	if not _ready_to_collect or _collected:
		return
	_bob_time += delta
	sprite.position.y = sin(_bob_time * 4.0) * 2.0
	if _player and is_instance_valid(_player):
		var feet: Vector2 = _player.get_feet_position() if _player.has_method("get_feet_position") else _player.global_position
		var to_player := feet - global_position
		if to_player.length() < magnet_radius:
			global_position += to_player.normalized() * minf(magnet_speed * delta, to_player.length())


func _on_body_entered(body: Node2D) -> void:
	if not _ready_to_collect or _collected or not body.is_in_group("player"):
		return
	if body.has_method("is_alive") and not body.is_alive():
		return
	_collected = true
	set_deferred("monitoring", false)
	if resource_id == "heal":
		Sfx.play_global(get_tree(), Sfx.pickup(), -6.0, 0.8)
		if body.has_method("heal"):
			body.heal(amount)
	elif resource_id == "gold":
		Sfx.play_global(get_tree(), Sfx.coin(), -8.0, randf_range(0.95, 1.1))
		GameState.add_gold(amount)
	else:
		Sfx.play_global(get_tree(), Sfx.pickup(), -8.0, randf_range(0.95, 1.1))
		GameState.add_resource(resource_id, amount)
	var tween := create_tween().set_parallel()
	tween.tween_property(sprite, "scale", sprite.scale * 1.6, 0.15)
	tween.tween_property(sprite, "modulate:a", 0.0, 0.15)
	tween.chain().tween_callback(queue_free)
