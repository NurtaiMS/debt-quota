extends Area2D
## Подбираемый трофей. Увеличивает счётчик в GameState и удаляется.

@export var bob_height: float = 3.0
@export var bob_time: float = 0.8

@onready var sprite: Sprite2D = $Sprite2D

var _picked: bool = false


func _ready() -> void:
	add_to_group("trophy")
	body_entered.connect(_on_body_entered)
	GameState.register_trophy()
	_start_bob()


func _on_body_entered(body: Node2D) -> void:
	if _picked or not body.is_in_group("player"):
		return
	_picked = true
	set_deferred("monitoring", false)
	GameState.add_trophy()
	_play_pickup_and_free()


func _start_bob() -> void:
	var base_y := sprite.position.y
	var tween := create_tween().set_loops()
	tween.tween_property(sprite, "position:y", base_y - bob_height, bob_time * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(sprite, "position:y", base_y, bob_time * 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _play_pickup_and_free() -> void:
	var tween := create_tween().set_parallel()
	tween.tween_property(sprite, "scale", sprite.scale * 1.6, 0.15)
	tween.tween_property(sprite, "modulate:a", 0.0, 0.15)
	tween.chain().tween_callback(queue_free)
