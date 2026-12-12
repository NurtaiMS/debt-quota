extends Node2D
## Тени от объектов: пиксельные эллипсы под «ногами», вытянутые от солнца.
## Узел должен стоять в дереве ДО World — тогда тени рисуются под всеми объектами, но над землёй.
## Тень отбрасывает каждое StaticBody2D / CharacterBody2D внутри world_path, у которого есть
## твёрдая коллизия и видимый спрайт (у себя или у родителя: доска, торговец).

@export var world_path: NodePath = ^"../World"
## Направление от объекта к тени (солнце — слева сверху).
@export var sun_dir: Vector2 = Vector2(1.0, 0.45)
@export var shadow_color: Color = Color(0.03, 0.04, 0.1, 0.32)
@export var pixel_px: float = 3.0

## 0..1 — плотность теней (ставит weather.gd: солнце — 1, дождь — слабые).
var strength: float = 1.0

var _casters: Array[Dictionary] = []
var _rescan: float = 0.0


func _ready() -> void:
	_collect.call_deferred()


func _process(delta: float) -> void:
	_rescan -= delta
	if _rescan <= 0.0:
		_rescan = 1.0
		_collect()   # подхватывает новые объекты (постройки, игрок после респавна)
	queue_redraw()


func _collect() -> void:
	_casters.clear()
	var world := get_node_or_null(world_path)
	if world == null:
		return
	for node in world.find_children("*", "PhysicsBody2D", true, false):
		var info := _make_caster(node as PhysicsBody2D)
		if not info.is_empty():
			_casters.append(info)


func _make_caster(body: PhysicsBody2D) -> Dictionary:
	var shape: CollisionShape2D = null
	for c in body.get_children():
		var cs := c as CollisionShape2D
		if cs and cs.shape and not cs.disabled:
			shape = cs
			break
	if shape == null:
		return {}
	var sprite := _find_sprite(body)
	if sprite == null:
		return {}
	var shape_w := _shape_width(shape)
	var vis := _visual_size(sprite)
	var animated := sprite is AnimatedSprite2D
	# У анимированных персонажей кадр с большими прозрачными полями — коэффициенты меньше.
	var width := clampf(vis.x * 0.55, shape_w * 1.1, shape_w * (1.8 if animated else 4.0))
	var length := minf(vis.y * (0.12 if animated else 0.3), 120.0)
	return {"shape": shape, "sprite": sprite, "w": width, "len": length}


func _find_sprite(body: Node) -> CanvasItem:
	for holder in [body, body.get_parent()]:
		if holder == null:
			continue
		for c in holder.get_children():
			if c is Sprite2D or c is AnimatedSprite2D:
				return c as CanvasItem
	return null


func _shape_width(shape: CollisionShape2D) -> float:
	var s := absf(shape.global_scale.x)
	var rect := shape.shape as RectangleShape2D
	if rect:
		return rect.size.x * s
	var circle := shape.shape as CircleShape2D
	if circle:
		return circle.radius * 2.0 * s
	var capsule := shape.shape as CapsuleShape2D
	if capsule:
		return capsule.radius * 2.0 * s
	return 24.0 * s


func _visual_size(sprite: CanvasItem) -> Vector2:
	var sc := (sprite as Node2D).global_scale.abs()
	if sprite is Sprite2D:
		return (sprite as Sprite2D).get_rect().size * sc
	var anim := sprite as AnimatedSprite2D
	if anim.sprite_frames and anim.sprite_frames.has_animation(anim.animation):
		var tex := anim.sprite_frames.get_frame_texture(anim.animation, 0)
		if tex:
			return tex.get_size() * sc
	return Vector2(32, 32) * sc


func _draw() -> void:
	if strength <= 0.01:
		return
	var color := shadow_color
	color.a *= strength
	var dir := sun_dir.normalized()
	var ang := dir.angle()
	for c in _casters:
		var shape: CollisionShape2D = c["shape"]
		var sprite: CanvasItem = c["sprite"]
		if not is_instance_valid(shape) or not is_instance_valid(sprite) or not sprite.is_visible_in_tree():
			continue
		var w: float = c["w"]
		var l: float = c["len"]
		var center := to_local(shape.global_position) + dir * l * 0.5
		_draw_pixel_ellipse(center, w * 0.5 + l * 0.5, w * 0.22, ang, color)


func _draw_pixel_ellipse(center: Vector2, rx: float, ry: float, ang: float, color: Color) -> void:
	var pts := PackedVector2Array()
	var steps := 18
	for i in steps:
		var a := TAU * i / steps
		var p := Vector2(cos(a) * rx, sin(a) * ry).rotated(ang) + center
		var snapped := (p / pixel_px).round() * pixel_px
		# Снаппинг может склеить соседние точки — дубликаты ломают триангуляцию.
		if pts.is_empty() or not pts[pts.size() - 1].is_equal_approx(snapped):
			pts.append(snapped)
	if pts.size() > 1 and pts[0].is_equal_approx(pts[pts.size() - 1]):
		pts.remove_at(pts.size() - 1)
	if pts.size() >= 3:
		draw_colored_polygon(pts, color)
