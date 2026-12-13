class_name Minimap
extends Control
## Миникарта в стиле Isaac (правый верхний угол HUD; ширина берётся у родителя — Root HUD).
##  * белая клетка — текущая комната; светлая — посещённая; тёмная — соседняя, ещё не открытая;
##  * красная точка — в посещённой комнате остались враги, бирюзовая — портал;
##  * проходы рисуются между известными комнатами.
## Данные: level_1.gd (GRID, DOORS, PORTAL_ROOMS) и RoomView (current_room, visited).

const CELL := Vector2(12, 8)
const GAP := 2.0
const PAD := 4.0
const FRAME := preload("res://Assets/UI/Game UI Pixel Art/1 Frames/Frame1.png")

const C_CURRENT := Color(1.0, 1.0, 1.0)
const C_VISITED := Color(0.62, 0.62, 0.68)
const C_KNOWN := Color(0.25, 0.25, 0.3)
const C_DOOR := Color(0.5, 0.5, 0.55)
const C_ENEMY := Color(0.95, 0.3, 0.3)
const C_PORTAL := Color(0.45, 0.95, 1.0)
const C_BG := Color(0.05, 0.05, 0.08, 0.75)

var _level: Node
var _view: RoomView
var _grid_size := Vector2i(3, 3)


func setup(level: Node, view: RoomView) -> void:
	_level = level
	_view = view
	for c: Vector2i in level.GRID.values():
		_grid_size = Vector2i(maxi(_grid_size.x, c.x + 1), maxi(_grid_size.y, c.y + 1))
	var inner := Vector2(_grid_size) * CELL + Vector2(_grid_size - Vector2i.ONE) * GAP
	size = inner + Vector2.ONE * PAD * 2.0
	custom_minimum_size = size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Справа сверху (под циферблатом), с тем же отступом 4px, что и панель статов слева.
	var root_w := (get_parent() as Control).size.x if get_parent() is Control else 640.0
	# Под циферблатом суток (если он есть), по правому краю.
	var top := 6.0
	for above in ["StatusCard", "DayClock"]:
		var node := get_parent().get_node_or_null(above) as Control
		if node:
			top = node.position.y + node.size.y + 3.0
			break
	# Ширина — как у колонки часов/карточки, сетка по центру.
	var col_w := HudWidgets.StatusCard.W
	if size.x < col_w:
		size.x = col_w
	position = Vector2(root_w - 6.0 - size.x, top)
	var frame := HudWidgets.frame(self, Rect2(Vector2.ZERO, size), 0.85)
	frame.show_behind_parent = true

	view.room_changed.connect(queue_redraw.unbind(1))
	GameState.enemies_changed.connect(queue_redraw.unbind(2))
	queue_redraw()


func _cell_rect(c: Vector2i) -> Rect2:
	var inner := Vector2(_grid_size) * CELL + Vector2(_grid_size - Vector2i.ONE) * GAP
	var origin := ((size - inner) * 0.5).floor()
	return Rect2(origin + Vector2(c) * (CELL + Vector2.ONE * GAP), CELL)


func _known(id: String) -> bool:
	if _view.visited.has(id):
		return true
	for door: Array in _level.DOORS:
		if (door[0] == id and _view.visited.has(door[1])) or (door[1] == id and _view.visited.has(door[0])):
			return true
	return false


func _draw() -> void:
	if _level == null:
		return
	draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 5)), C_BG)
	# Проходы — под клетками.
	for door: Array in _level.DOORS:
		var a: String = door[0]
		var b: String = door[1]
		if not (_view.visited.has(a) or _view.visited.has(b)):
			continue
		var ra := _cell_rect(_level.GRID[a])
		var rb := _cell_rect(_level.GRID[b])
		var ca := ra.get_center().floor()
		var cb := rb.get_center().floor()
		if ca.y == cb.y:
			draw_rect(Rect2(minf(ca.x, cb.x), ca.y - 1, absf(cb.x - ca.x), 2), C_DOOR)
		else:
			draw_rect(Rect2(ca.x - 1, minf(ca.y, cb.y), 2, absf(cb.y - ca.y)), C_DOOR)
	for id: String in _level.GRID:
		if not _known(id):
			continue
		var r := _cell_rect(_level.GRID[id])
		var col := C_KNOWN
		if id == _view.current_room:
			col = C_CURRENT
		elif _view.visited.has(id):
			col = C_VISITED
		draw_rect(r, col)
		if not _view.visited.has(id):
			continue
		var center := r.get_center().floor()
		if id in _level.PORTAL_ROOMS:
			draw_rect(Rect2(center - Vector2(1, 1), Vector2(2, 2)), C_PORTAL)
		elif not GameState.is_room_cleared(id):
			draw_rect(Rect2(center - Vector2(1, 1), Vector2(2, 2)), C_ENEMY)
