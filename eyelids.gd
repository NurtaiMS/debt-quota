class_name Eyelids
extends Control
## «Взгляд от первого лица»: веки сверху и снизу экрана. open = 0 — глаза закрыты (чёрный экран),
## 1 — открыты полностью. Край век — дуга (как у прищура), с мягкой тёмной кромкой.
## Плюс виньетка: края экрана темнее центра (vignette 0..1) — фокус на центре кадра.
## Ставится на CanvasLayer поверх мира, на весь экран (1280x720).

var open: float = 0.0:
	set(v):
		open = clampf(v, 0.0, 1.0)
		queue_redraw()
var vignette: float = 0.0:
	set(v):
		vignette = clampf(v, 0.0, 1.0)
		queue_redraw()

const STEPS := 48

var _vig_tex: GradientTexture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Плавная радиальная виньетка: прозрачный центр -> тёмные края.
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 0.8, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.05), Color(0, 0, 0, 0.55), Color(0, 0, 0, 0.95)])
	_vig_tex = GradientTexture2D.new()
	_vig_tex.gradient = g
	_vig_tex.fill = GradientTexture2D.FILL_RADIAL
	_vig_tex.fill_from = Vector2(0.5, 0.5)
	_vig_tex.fill_to = Vector2(1.05, 0.5)
	_vig_tex.width = 256
	_vig_tex.height = 144


## Открыть/закрыть до значения to за время t (await eyelids.blink_to(...)).
func blink_to(to: float, t: float) -> Signal:
	var tw := create_tween()
	tw.tween_property(self, "open", to, t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return tw.finished


## Моргание: быстро закрыть и снова открыть до текущего значения.
func flutter() -> Signal:
	var keep := open
	var tw := create_tween()
	tw.tween_property(self, "open", keep * 0.25, 0.12)
	tw.tween_property(self, "open", keep, 0.22)
	return tw.finished


func _draw() -> void:
	var w := size.x
	var h := size.y
	if vignette > 0.0:
		draw_texture_rect(_vig_tex, Rect2(0, 0, w, h), false, Color(1, 1, 1, vignette))
	if open >= 0.999:
		return
	# Полуоткрытая щель: половина высоты просвета в центре.
	var half := h * 0.5 * ease(open, 0.6) * 1.15
	if half < 2.0:
		# Глаза закрыты: дуга вырождается в прямую, и многоугольник не триангулируется.
		draw_rect(Rect2(0, 0, w, h), Color.BLACK)
		return
	# Внешний край века — всегда за самой дальней точкой дуги, иначе при широко открытых глазах
	# дуга пересекает край и многоугольник становится самопересекающимся.
	var outer := maxf(2.0, half - h * 0.5 + 2.0)
	var top := PackedVector2Array([Vector2(0, -outer), Vector2(w, -outer)])
	var bottom := PackedVector2Array([Vector2(0, h + outer), Vector2(w, h + outer)])
	for i in range(STEPS, -1, -1):
		var x := w * i / STEPS
		var arc := sin(PI * x / w)
		top.append(Vector2(x, h * 0.5 - half * pow(arc, 0.6)))
	for i in range(STEPS, -1, -1):
		var x := w * i / STEPS
		var arc := sin(PI * x / w)
		bottom.append(Vector2(x, h * 0.5 + half * pow(arc, 0.6)))
	draw_colored_polygon(top, Color.BLACK)
	draw_colored_polygon(bottom, Color.BLACK)
	# Мягкая кромка век.
	for j in 4:
		var off := (j + 1) * 6.0
		var c := Color(0, 0, 0, 0.22 - j * 0.05)
		var edge_t := PackedVector2Array()
		var edge_b := PackedVector2Array()
		for i in STEPS + 1:
			var x := w * i / STEPS
			var arc := sin(PI * x / w)
			edge_t.append(Vector2(x, h * 0.5 - half * pow(arc, 0.6) + off))
			edge_b.append(Vector2(x, h * 0.5 + half * pow(arc, 0.6) - off))
		draw_polyline(edge_t, c, 12.0)
		draw_polyline(edge_b, c, 12.0)
