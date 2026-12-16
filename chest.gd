class_name ForestChest
extends Area2D
## Сундук в лесу (level_1 ставит 1 штуку, в Treasure Day — 3). Открывается, когда герой
## подходит вплотную: подпрыгивает, вспыхивает, высыпает 3-4 монеты (золото сразу в кошелёк
## при подборе) и с шансом POTION_CHANCE — лечебное зелье (+2 HP). Открытый сундук темнеет.
## Чтобы сундук не путали с декором, над закрытым мерцает золотая искра.

const ICON := "res://Assets/Pixel Art Icon Pack - RPG/Misc/Chest.png"
const PICKUP_SCENE := preload("res://pickup.tscn")
const POTION_CHANCE := 0.3

## Сколько золота внутри (ставит level_1).
var gold: int = 15

var _sprite: Sprite2D
var _opened: bool = false
var _t: float = 0.0


func _ready() -> void:
	monitorable = false
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 30.0
	shape.shape = circle
	add_child(shape)
	_sprite = Sprite2D.new()
	_sprite.texture = load(ICON)
	_sprite.scale = Vector2(2, 2)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_sprite)
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	# Тень под сундуком.
	draw_set_transform(Vector2(0, 26), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 26.0, Color(0, 0, 0, 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _opened:
		return
	# Мерцающая искра над закрытым сундуком.
	var k := 0.5 + 0.5 * sin(_t * 4.0)
	var p := Vector2(14, -34 - 3.0 * k)
	var c := Color(1.0, 0.9, 0.45, 0.5 + 0.5 * k)
	draw_rect(Rect2(p + Vector2(-1, -5), Vector2(2, 10)), c)
	draw_rect(Rect2(p + Vector2(-5, -1), Vector2(10, 2)), c)


func _on_body_entered(body: Node2D) -> void:
	if _opened or not body.is_in_group("player"):
		return
	if body.has_method("is_alive") and not body.is_alive():
		return
	_opened = true
	set_deferred("monitoring", false)
	Sfx.play(self, Sfx.coin(), -4.0, 0.85)
	Sfx.play(self, Sfx.whoosh(), -12.0, 1.4)
	var t := create_tween()
	t.tween_property(_sprite, "scale", Vector2(2.4, 1.7), 0.08)
	t.tween_property(_sprite, "scale", Vector2(1.8, 2.4), 0.08)
	t.tween_property(_sprite, "scale", Vector2(2, 2), 0.12)
	_sprite.modulate = Color(2.2, 2.0, 1.4)
	t.parallel().tween_property(_sprite, "modulate", Color(0.55, 0.5, 0.5), 0.6)
	_spill.call_deferred()


func _spill() -> void:
	var parent := get_parent()
	var coins := 4
	var left := gold
	for i in coins:
		var part := left if i == coins - 1 else gold / coins
		left -= part
		_drop(parent, "gold", part)
	if randf() < POTION_CHANCE:
		_drop(parent, "heal", 2)


func _drop(parent: Node, id: String, amount: int) -> void:
	var p := PICKUP_SCENE.instantiate()
	p.resource_id = id
	p.amount = amount
	parent.add_child(p)
	p.global_position = global_position
	p.pop_to(global_position + Vector2(randf_range(-60, 60), randf_range(10, 50)))
