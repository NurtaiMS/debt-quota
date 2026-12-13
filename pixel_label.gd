@tool
class_name PixelLabel
extends Control
## Чёткий пиксельный текст внутри масштабированного HUD.
## HUD свёрстан в сетке 426x240 и увеличен CanvasLayer.scale = 3. Обычный Label при этом
## растеризует шрифт в маленьком размере и растягивает его — глифы "плывут" или слипаются.
## PixelLabel рисует строку с обратным масштабом, т.е. 1:1 в экранных пикселях, размером
## font_size_px (родная сетка шрифта CraftPixNet Survival Kit — 16 px; кратные 32/48 тоже чёткие).
## Цвета и шрифт берутся из темы типа "Label"; modulate/scale работают как обычно.
## Поддерживает несколько строк через "\n" (используется окном диалога).

@export var text: String = "":
	set(value):
		if text == value:
			return
		text = value
		update_minimum_size()
		queue_redraw()

## Размер шрифта в ЭКРАННЫХ пикселях (16, 32, 48 — пиксель-перфект).
@export var font_size_px: int = 32:
	set(value):
		font_size_px = value
		update_minimum_size()
		queue_redraw()

@export var horizontal_alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT:
	set(value):
		horizontal_alignment = value
		queue_redraw()

## Прижимать текст к верху (для окна диалога: строки не «прыгают» при печати).
@export var align_top: bool = false:
	set(value):
		align_top = value
		queue_redraw()

## Толщина обводки в экранных пикселях (0 — без обводки).
@export var outline_px: int = 6:
	set(value):
		outline_px = value
		update_minimum_size()
		queue_redraw()


const VISUAL_HALF_HEIGHT_EM := 0.25


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _ui_scale() -> float:
	if not is_inside_tree():
		return 1.0
	# Масштаб родителей (без собственного scale — чтобы tween-«пульс» оставался видимым).
	var s := get_global_transform_with_canvas().get_scale().x / maxf(scale.x, 0.001)
	return s if s > 0.001 else 1.0


func _font() -> Font:
	return get_theme_font(&"font", &"Label")


func _get_minimum_size() -> Vector2:
	var f := _font()
	# Вне дерева масштаб неизвестен — не раздуваем размер (пересчёт на ENTER_TREE).
	if f == null or not is_inside_tree():
		return Vector2.ZERO
	var k := _ui_scale()
	var lines := text.split("\n")
	var w := 0.0
	for line in lines:
		w = maxf(w, f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size_px).x)
	w += outline_px
	var h := f.get_height(font_size_px) * lines.size()
	return Vector2(ceilf(w / k), ceilf(h / k))


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_ENTER_TREE:
		update_minimum_size()


func _draw() -> void:
	var f := _font()
	if f == null or text == "":
		return
	var k := _ui_scale()
	var inv := 1.0 / k
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(inv, inv))

	var box := size * k
	var lines := text.split("\n")
	var line_h := f.get_height(font_size_px)
	var font_color := get_theme_color(&"font_color", &"Label")
	var outline_color := get_theme_color(&"font_outline_color", &"Label")
	# Центрируем по видимым буквам, а не по строке целиком (в строке есть место под хвосты
	# g/y/p, из-за которого текст визуально «садится» вниз). Базовая линия = центр + полвысоты
	# между заглавными (0.61 em) и строчными (0.38 em) буквами шрифта.
	var y := box.y * 0.5 + font_size_px * VISUAL_HALF_HEIGHT_EM
	if lines.size() > 1 or align_top:
		y = f.get_ascent(font_size_px)   # многострочный текст прижимаем к верху
	for line in lines:
		var text_w := f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size_px).x
		var x := outline_px * 0.5
		match horizontal_alignment:
			HORIZONTAL_ALIGNMENT_CENTER:
				x = (box.x - text_w) * 0.5
			HORIZONTAL_ALIGNMENT_RIGHT:
				x = box.x - text_w - outline_px * 0.5
		var pos := Vector2(roundf(x), roundf(y))
		if outline_px > 0:
			draw_string_outline(f, pos, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size_px, outline_px, outline_color)
		draw_string(f, pos, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size_px, font_color)
		y += line_h
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
