class_name QuestTracker
extends CanvasLayer
## Трекер активного задания под панелью статов HUD.
##  * Хаб, задание взято: «Go to the portal» + стрелка-компас к порталу и расстояние.
##  * Лес: цель и прогресс (полоска), при выполнении — зелёное «Done! Return via a portal».
## Вёрстка в сетке scale = 2; hud.gd двигает трекер под свою панель (set_top).

const UI_SCALE := 2.0
const W := 164.0          # = HudWidgets.HeroPlate.MIN_W
const H := 40.0

var _panel: Panel
var _icon: TextureRect
var _title: PixelLabel
var _goal: PixelLabel
var _count: PixelLabel
var _bar: _Bar
var _arrow: _Arrow
var _last_progress: int = -1


func _ready() -> void:
	layer = 11
	scale = Vector2(UI_SCALE, UI_SCALE)
	var root := Control.new()
	root.theme = UIKit.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(root)
	_panel = HudWidgets.frame(root, Rect2(6, 60, W, H))
	var strip := ColorRect.new()
	strip.color = UIKit.C_GOLD
	strip.position = Vector2(3, 3)
	strip.size = Vector2(2, H - 6)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(strip)
	_icon = UIKit.icon(null, 16)
	_icon.position = Vector2(8, 4)
	_panel.add_child(_icon)
	_title = UIKit.label("", 16, UIKit.C_GOLD)
	_title.position = Vector2(28, 6)
	_title.size = Vector2(W - 32, 10)
	_panel.add_child(_title)
	_goal = UIKit.label("", 16, UIKit.C_TEXT)
	_goal.position = Vector2(8, 18)
	_goal.size = Vector2(W - 30, 10)
	_panel.add_child(_goal)
	_bar = _Bar.new()
	_bar.position = Vector2(8, 30)
	_bar.size = Vector2(W - 52, 6)
	_panel.add_child(_bar)
	_count = UIKit.label("", 16, UIKit.C_TEXT, HORIZONTAL_ALIGNMENT_RIGHT)
	_count.position = Vector2(W - 46, 28)
	_count.size = Vector2(40, 10)
	_panel.add_child(_count)
	_arrow = _Arrow.new()
	_arrow.position = Vector2(W - 18, 22)
	_panel.add_child(_arrow)
	GameState.quest_changed.connect(_on_quest_changed)
	_on_quest_changed()


## Верх трекера в экранных пикселях (под панелью статов HUD).
func set_top(screen_y: float) -> void:
	_panel.position.y = screen_y / UI_SCALE + 3.0


func _on_quest_changed() -> void:
	var was_visible := _panel.visible
	_panel.visible = GameState.has_active_quest()
	_last_progress = -1
	if _panel.visible and not was_visible:
		_panel.position.x = -W
		create_tween().tween_property(_panel, "position:x", 6.0, 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(_delta: float) -> void:
	if not _panel.visible:
		return
	var q := GameState.active_quest
	if q.is_empty():
		return
	_icon.texture = GameState.quest_icon(q)
	_title.text = String(q["title"])
	var amount := int(q.get("amount", 1))
	if GameState.quest_state == GameState.QuestState.ACCEPTED:
		var portal := get_tree().get_first_node_in_group("hub_portal") as Node2D
		var player := get_tree().get_first_node_in_group("player") as Node2D
		_goal.text = "Go to the portal!"
		_goal.modulate = UIKit.C_BLUE
		_bar.visible = false
		_arrow.visible = portal != null and player != null
		if _arrow.visible:
			var diff := portal.global_position - player.global_position
			_arrow.angle = diff.angle()
			_count.text = "%dm" % int(diff.length() / 32.0)
			_count.position.x = W - 66
		return
	_arrow.visible = false
	_bar.visible = true
	_count.position.x = W - 46
	var prog := mini(GameState.quest_progress(), amount)
	var done := prog >= amount
	var done_text := "The Golem has fallen!" if GameState.is_boss_quest() else "Done! Return via a portal."
	_goal.text = done_text if done else GameState.quest_goal_text(q)
	_goal.modulate = UIKit.C_GREEN if done else UIKit.C_TEXT
	_count.text = "%d/%d" % [prog, amount]
	_bar.ratio = float(prog) / amount
	_bar.queue_redraw()
	if _last_progress >= 0 and prog > _last_progress:
		_panel.modulate = Color(1.5, 1.5, 1.2)
		create_tween().tween_property(_panel, "modulate", Color.WHITE, 0.4)
	_last_progress = prog


class _Bar extends Control:
	var ratio: float = 0.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), UIKit.C_INK)
		var col := UIKit.C_GREEN if ratio >= 1.0 else UIKit.C_ORANGE
		draw_rect(Rect2(1, 1, floorf((size.x - 2) * clampf(ratio, 0.0, 1.0)), size.y - 2), col)


## Стрелка-компас к порталу (пиксельный треугольник, покачивается).
class _Arrow extends Control:
	var angle: float = 0.0
	var _t: float = 0.0

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var d := Vector2.from_angle(angle)
		var n := Vector2(-d.y, d.x)
		var c := d * (1.5 + sin(_t * 6.0) * 1.5)
		var pts := PackedVector2Array([c + d * 7, c - d * 5 + n * 5, c - d * 2, c - d * 5 - n * 5])
		draw_colored_polygon(pts, UIKit.C_INK)
		var inner := PackedVector2Array([c + d * 5, c - d * 3.5 + n * 3, c - d * 1.5, c - d * 3.5 - n * 3])
		draw_colored_polygon(inner, UIKit.C_GOLD)
