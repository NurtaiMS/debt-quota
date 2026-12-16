class_name InventorySlot
extends Control
## Ячейка инвентаря: рамка по редкости, иконка 2x, счётчик, подсветка наведения/выбора.
## Ячейки сумки (kind = "bag") поддерживают перетаскивание (drag & drop меняет их местами).
## Правая кнопка мыши — «использовать» (зелье).

signal hovered(slot: InventorySlot)
signal unhovered(slot: InventorySlot)
signal clicked(slot: InventorySlot)
signal used(slot: InventorySlot)
signal swap_requested(from_index: int, to_index: int)

const SIZE := 36.0

var index: int = 0
var kind: String = "bag"           # "bag" | "equip"
var item_id: String = ""
var count: int = 0
var icon: Texture2D
var rarity_color: Color = UIKit.C_BORDER
var caption: String = ""           # для снаряжения: «Lv1», «x3»
var placeholder: Texture2D         # тусклая иконка пустого слота снаряжения
var dimmed: bool = false
var selected: bool = false
var _hover: bool = false
var _drop_hover: bool = false
var _pop: float = 0.0


func _init() -> void:
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = Vector2(SIZE, SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ready() -> void:
	mouse_entered.connect(func() -> void:
		_hover = true
		hovered.emit(self)
		queue_redraw())
	mouse_exited.connect(func() -> void:
		_hover = false
		_drop_hover = false
		unhovered.emit(self)
		queue_redraw())


func set_item(id: String, n: int, tex: Texture2D, color: Color, text: String = "") -> void:
	if id == item_id and n > count and id != "":
		pop()
	item_id = id
	count = n
	icon = tex
	rarity_color = color
	caption = text
	queue_redraw()


func pop() -> void:
	_pop = 1.0
	var t := create_tween()
	t.tween_property(self, "_pop", 0.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.parallel().tween_method(func(_v: float) -> void: queue_redraw(), 0.0, 1.0, 0.35)


func has_item() -> bool:
	return item_id != ""


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		clicked.emit(self)
	elif mb.button_index == MOUSE_BUTTON_RIGHT and has_item():
		used.emit(self)
		accept_event()


# --- Drag & drop ------------------------------------------------------------------------

func _get_drag_data(_at: Vector2) -> Variant:
	if kind != "bag" or not has_item():
		return null
	var preview := Control.new()
	var tex := TextureRect.new()
	tex.texture = icon
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.size = Vector2(64, 64)
	tex.position = Vector2(-32, -32)
	tex.modulate = Color(1, 1, 1, 0.85)
	preview.add_child(tex)
	set_drag_preview(preview)
	return {"inv_slot": index}


func _can_drop_data(_at: Vector2, data: Variant) -> bool:
	var ok := kind == "bag" and data is Dictionary and (data as Dictionary).has("inv_slot")
	if ok != _drop_hover:
		_drop_hover = ok
		queue_redraw()
	return ok


func _drop_data(_at: Vector2, data: Variant) -> void:
	_drop_hover = false
	swap_requested.emit(int(data["inv_slot"]), index)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_drop_hover = false
		queue_redraw()


# --- Отрисовка --------------------------------------------------------------------------

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var border := rarity_color if has_item() else UIKit.C_BORDER.darkened(0.25)
	draw_rect(r, UIKit.C_INK)
	var inner := UIKit.C_PANEL_2
	if _hover and has_item():
		inner = inner.lightened(0.12)
	if _drop_hover:
		inner = Color("56587b")
	draw_rect(r.grow(-2), inner)
	# Внутренняя «фаска»: светлая сверху, тёмная снизу.
	draw_rect(Rect2(2, 2, size.x - 4, 1), Color(1, 1, 1, 0.06))
	draw_rect(Rect2(2, size.y - 3, size.x - 4, 1), Color(0, 0, 0, 0.25))
	# Рамка цвета редкости (уголки ярче).
	draw_rect(r.grow(-1), Color(border, 0.75), false, 1.0)
	for c: Vector2 in [Vector2(1, 1), Vector2(size.x - 4, 1), Vector2(1, size.y - 4), Vector2(size.x - 4, size.y - 4)]:
		draw_rect(Rect2(c, Vector2(3, 3)), border)
	if has_item() and icon:
		var s := 32.0 * (1.0 + _pop * 0.25)
		var off := (size - Vector2(s, s)) * 0.5
		if _hover:
			off.y -= 1.0
		var tint := Color(1, 1, 1, 0.35) if dimmed else Color.WHITE
		# Тень иконки.
		draw_texture_rect(icon, Rect2(off + Vector2(1, 2), Vector2(s, s)), false, Color(0, 0, 0, 0.35 * tint.a))
		draw_texture_rect(icon, Rect2(off, Vector2(s, s)), false, tint)
	elif placeholder:
		draw_texture_rect(placeholder, Rect2((size - Vector2(32, 32)) * 0.5, Vector2(32, 32)), false, Color(0, 0, 0, 0.45))
	if selected:
		draw_rect(r.grow(1), UIKit.C_GOLD, false, 2.0)
	# Счётчик/подпись — чёткий текст 1:1 в экранных пикселях.
	var text := caption
	if text == "" and has_item() and count > 1:
		text = str(count)
	if text != "" and not dimmed:
		_draw_corner_text(text)


func _draw_corner_text(text: String) -> void:
	var f := UIKit.font()
	var k := get_global_transform_with_canvas().get_scale().x
	if k <= 0.0:
		k = 1.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0 / k, 1.0 / k))
	var fs := PixelLabel.px(16)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pos := Vector2(size.x * k - w - 4.0, size.y * k - 5.0)
	draw_string_outline(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, UIKit.C_INK)
	draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
