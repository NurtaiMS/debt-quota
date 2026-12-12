class_name EnemyHPBar
extends Node2D
## Компактная шкала HP врага под его «ногами».
## Рисуется прямоугольниками (без текстур → никакой фильтрации/«мыла»), в сетке 3 px,
## как и остальная пиксель-графика (спрайты увеличены в 3 раза).
## top_level: не наследует масштаб врага (у слайма scale = 3 на корне), позицию ставит enemy.gd.
## Видна, только пока враг ранен (hp < max_hp) и жив.

const PX := 3.0                     # размер «пикселя» арта в мировых единицах
const INNER := Vector2(14, 2)       # внутренняя часть шкалы в пикселях арта
const COLOR_BORDER := Color(0.12, 0.06, 0.12)
const COLOR_EMPTY := Color(0.35, 0.1, 0.12)
const COLOR_FULL := Color(0.45, 0.9, 0.35)
const COLOR_LOW := Color(1.0, 0.55, 0.25)

var _hp: int = 1
var _max_hp: int = 1


func _ready() -> void:
	top_level = true
	z_index = 20
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	visible = false


func set_hp(hp: int, max_hp: int) -> void:
	_max_hp = maxi(1, max_hp)
	_hp = clampi(hp, 0, _max_hp)
	visible = _hp > 0 and _hp < _max_hp
	queue_redraw()


func _draw() -> void:
	var inner := INNER * PX
	var origin := -inner * 0.5
	draw_rect(Rect2(origin - Vector2(PX, PX), inner + Vector2(PX, PX) * 2.0), COLOR_BORDER)
	draw_rect(Rect2(origin, inner), COLOR_EMPTY)
	# Заливка округлена до целых пикселей арта.
	var fill_px := roundf(INNER.x * float(_hp) / float(_max_hp))
	var color := COLOR_LOW if _hp * 3 <= _max_hp else COLOR_FULL
	draw_rect(Rect2(origin, Vector2(fill_px * PX, inner.y)), color)
	# Деления между единицами HP (для 2–6 HP), чтобы урон читался «по ударам».
	if _max_hp > 1 and _max_hp <= 6:
		for i in range(1, _max_hp):
			var x := roundf(INNER.x * float(i) / float(_max_hp)) * PX
			draw_rect(Rect2(origin + Vector2(x - 1.0, 0), Vector2(2, inner.y)), COLOR_BORDER)
