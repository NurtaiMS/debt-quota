class_name PixelButton
extends Button
## Кнопка в стиле Assets/UI (Button3 — обычная, Button4 — нажатая/недоступная).
## Текст рисуется дочерним PixelLabel, поэтому не мылится внутри CanvasLayer со scale = 3.

const TEX_NORMAL := preload("res://Assets/UI/Game UI Pixel Art/2 Bars/Button3.png")
const TEX_PRESSED := preload("res://Assets/UI/Game UI Pixel Art/2 Bars/Button4.png")

const FACE_TOP := 1.0
const FACE_BOTTOM := 4.0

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
	# Текст центрируется по «лицевой» части текстуры: сверху 1 px рамки,
	# снизу 4 px тёмного торца (texture_margin_bottom) — иначе подпись съезжает вниз.
	_label.offset_top = FACE_TOP
	_label.offset_bottom = -FACE_BOTTOM
	button_down.connect(_set_label_shift.bind(1.0))
	button_up.connect(_set_label_shift.bind(0.0))


## Сдвиг подписи вниз при нажатии (кнопка «вдавливается»).
func _set_label_shift(shift: float) -> void:
	_label.offset_top = FACE_TOP + shift
	_label.offset_bottom = -FACE_BOTTOM + shift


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
