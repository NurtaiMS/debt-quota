class_name PixelButton
extends Button
## Кнопка в стиле Assets/UI (Button3 — обычная, Button4 — нажатая/недоступная).
## Текст рисуется дочерним PixelLabel, поэтому не мылится внутри CanvasLayer со scale = 3.

const TEX_NORMAL := preload("res://Assets/UI/Game UI Pixel Art/2 Bars/Button3.png")
const TEX_PRESSED := preload("res://Assets/UI/Game UI Pixel Art/2 Bars/Button4.png")

@export var label_text: String = "":
	set(value):
		label_text = value
		if _label:
			_label.text = value

@export var font_size_px: int = 32

var _label: PixelLabel


func _ready() -> void:
	text = ""
	focus_mode = Control.FOCUS_NONE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_theme_stylebox_override(&"normal", _box(TEX_NORMAL, Color.WHITE))
	add_theme_stylebox_override(&"hover", _box(TEX_NORMAL, Color(1.12, 1.12, 1.12)))
	add_theme_stylebox_override(&"pressed", _box(TEX_PRESSED, Color.WHITE))
	add_theme_stylebox_override(&"disabled", _box(TEX_PRESSED, Color(0.55, 0.5, 0.5)))
	add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())

	_label = PixelLabel.new()
	_label.text = label_text
	_label.font_size_px = font_size_px
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.offset_bottom = -1.0   # нижняя тень кнопки
	button_down.connect(func(): _label.position.y = 1.0)
	button_up.connect(func(): _label.position.y = 0.0)


func _draw() -> void:
	if _label:
		_label.modulate.a = 0.45 if disabled else 1.0


func _box(tex: Texture2D, tint: Color) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = tex
	box.texture_margin_left = 3
	box.texture_margin_right = 3
	box.texture_margin_top = 3
	box.texture_margin_bottom = 4
	box.modulate_color = tint
	return box
