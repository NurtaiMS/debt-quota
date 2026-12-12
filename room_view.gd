class_name RoomView
extends Node2D
## Камера «как в Isaac»: кадр стоит на комнате, где находится игрок, а не следует за ним.
## При переходе в соседнюю комнату камера плавно переезжает, а «окно» видимости (всё вне
## текущей комнаты закрыто тьмой) скользит вместе с ней. Невиданные комнаты не видно,
## пока туда не войдёшь.
## Создаётся level_1.gd: setup(level, player). Комнаты и их прямоугольники — в level_1.gd.

signal room_changed(room_id: String)

const TRANSITION_TIME := 0.45
## Насколько окно видимости и зона «вхождения» шире стен комнаты: половина коридора
## между комнатами (2 тайла) — переключение ровно на середине прохода.
const ROOM_MARGIN := 32.0
const FOG_COLOR := Color(0.02, 0.02, 0.04)
const FOG_EXTENT := 20000.0

var current_room: String = ""
var visited: Dictionary = {}            # room_id -> true

var _level: Node
var _player: Node2D
var _cam: Camera2D
var _tween: Tween

## Открытая часть мира (в глобальных координатах), всё остальное — тьма.
var reveal: Rect2 = Rect2():
	set(value):
		reveal = value
		queue_redraw()


func setup(level: Node, player: Node2D) -> void:
	_level = level
	_player = player
	_cam = player.get_node_or_null("Camera2D") as Camera2D
	if _cam:
		# Камера больше не едет за игроком — её позицию задаём сами.
		_cam.top_level = true
		_cam.position_smoothing_enabled = false
	z_index = RenderingServer.CANVAS_ITEM_Z_MAX
	z_as_relative = false
	var start: String = level.room_at(_feet())
	_enter(start if start != "" else "R1", false)


func _feet() -> Vector2:
	return _player.get_feet_position() if _player.has_method("get_feet_position") else _player.global_position


func _physics_process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var id: String = _level.room_at(_feet())
	if id != "" and id != current_room:
		_enter(id, true)


func _enter(id: String, animate: bool) -> void:
	current_room = id
	visited[id] = true
	var room: Rect2 = _level.room_rect(id)
	var target_reveal := room.grow(ROOM_MARGIN)
	var target_cam := room.get_center()
	if _tween:
		_tween.kill()
	if animate and _cam:
		_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.tween_property(_cam, "global_position", target_cam, TRANSITION_TIME)
		_tween.tween_property(self, "reveal", target_reveal, TRANSITION_TIME)
	else:
		reveal = target_reveal
		if _cam:
			_cam.global_position = target_cam
			_cam.reset_smoothing()
	room_changed.emit(id)


func _draw() -> void:
	# Рисуем в глобальных координатах (узел в начале координат уровня).
	var r := Rect2(to_local(reveal.position), reveal.size)
	var e := FOG_EXTENT
	draw_rect(Rect2(-e, -e, e * 2.0, r.position.y + e), FOG_COLOR)                    # сверху
	draw_rect(Rect2(-e, r.end.y, e * 2.0, e - r.end.y), FOG_COLOR)                    # снизу
	draw_rect(Rect2(-e, r.position.y, r.position.x + e, r.size.y), FOG_COLOR)         # слева
	draw_rect(Rect2(r.end.x, r.position.y, e - r.end.x, r.size.y), FOG_COLOR)         # справа
