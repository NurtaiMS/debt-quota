class_name Harbor
extends Node2D
## Пристань на южном берегу хаба и лодка, на которой приплывает герой (вступительная катсцена).
## Спрайты нарисованы tools/gen_harbor_art.py и увеличены x2, как мост и пропсы.
## Под настилом пристани вода становится проходимой: клетки WaterLayer подменяются
## альтернативой того же тайла без коллизии (анимация воды сохраняется).

const PIER_TEX := preload("res://Sprites/Harbor/pier.png")
const BOAT_TEX := preload("res://Sprites/Harbor/boat.png")
const BOAT_FRONT_TEX := preload("res://Sprites/Harbor/boat_front.png")
## Гребец (tools/gen_harbor_art.py): герой со спины без рук и отдельно вёсла с руками на них,
## по ROW_FRAMES кадров гребка. Пока он гребёт, его рисует лодка, а не спрайт игрока.
## Гребёт «на себя»: первая половина цикла — проводка (лопасти в воде идут от носа к корме),
## вторая — возврат (лопасти над водой).
const ROWER_BODY_TEX := preload("res://Sprites/Harbor/rower_body.png")
const ROWER_ARMS_TEX := preload("res://Sprites/Harbor/rower_arms.png")
const HERO_SCALE := 3.0
const ROW_FRAMES := 12
## Конец правой лопасти по кадрам (координаты лодки; левая — зеркально). Для всплесков.
## Печатает tools/gen_harbor_art.py — менять вместе с кадрами.
const ROW_BLADES := [Vector2(65, -46), Vector2(70, -41), Vector2(81, -25), Vector2(88, -1),
	Vector2(87, 25), Vector2(80, 42), Vector2(77, 48), Vector2(80, 39), Vector2(87, 19),
	Vector2(88, -8), Vector2(81, -31), Vector2(70, -44)]
const PIXEL := 2.0

## Пристань: колонки тайлов 44-45, от берега (ряд 47) на юг.
const PIER_CELLS := Rect2i(44, 47, 2, 8)
const PIER_TOP_LEFT := Vector2(1408, 1504)
const PIER_CROP := 10   # строк спрайта сверху, спрятанных под берегом
## Лодка у пристани (справа от настила) и точка, откуда она выплывает (за нижним краем карты).
const BOAT_MOORED := Vector2(1522, 1690)
const BOAT_START := Vector2(1522, 2030)
## Где стоять на настиле, сойдя с лодки, и где пристань переходит в берег.
const PIER_LANDING := Vector2(1440, 1672)
const PIER_SHORE := Vector2(1440, 1460)
## Герой сидит на скамье спиной к камере (лицом к носу): ниже пояса его закрывает
## передняя часть лодки (boat_front.png), вёсла — у него в руках.
const PLAYER_IN_BOAT := Vector2(0, 2)
## Тень на воде (приглушённая, цвета глубокой воды) — «сажает» пристань и лодку в воду.
const WATER_SHADOW := Color(0.05, 0.25, 0.3, 0.28)

var boat: Boat


func _ready() -> void:
	var shadow := Polygon2D.new()
	shadow.color = WATER_SHADOW
	var r := Rect2(PIER_TOP_LEFT + Vector2(8, 52), Vector2(64, 236))
	shadow.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end,
		Vector2(r.position.x, r.end.y)])
	add_child(shadow)
	var pier := Sprite2D.new()
	pier.texture = PIER_TEX
	pier.centered = false
	pier.scale = Vector2(PIXEL, PIXEL)
	# Верх настила срезан до линии берега: пристань выходит из-под кромки травы, а не лежит на ней.
	pier.region_enabled = true
	pier.region_rect = Rect2(0, PIER_CROP, 32, PIER_TEX.get_height() - PIER_CROP)
	pier.position = PIER_TOP_LEFT + Vector2(0, PIER_CROP * PIXEL)
	pier.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(pier)

	boat = Boat.new()
	boat.position = BOAT_MOORED
	add_child(boat)


## Делает воду под настилом проходимой (вызывает хаб, передавая слой воды).
func make_pier_walkable(water: TileMapLayer) -> void:
	if water == null or water.tile_set == null:
		return
	var cache := {}   # "src:x:y" -> id альтернативы без коллизии
	for x in range(PIER_CELLS.position.x, PIER_CELLS.end.x):
		for y in range(PIER_CELLS.position.y, PIER_CELLS.end.y):
			var cell := Vector2i(x, y)
			var src_id := water.get_cell_source_id(cell)
			if src_id < 0:
				continue
			var coords := water.get_cell_atlas_coords(cell)
			var key := "%d:%d:%d" % [src_id, coords.x, coords.y]
			if not cache.has(key):
				var src := water.tile_set.get_source(src_id) as TileSetAtlasSource
				if src == null:
					continue
				cache[key] = src.create_alternative_tile(coords)   # новая альтернатива — без полигонов
			water.set_cell(cell, src_id, coords, cache[key])


# --- Лодка ----------------------------------------------------------------------------

class Boat extends Node2D:
	signal arrived

	## 0..1 — сила гребли (амплитуда вёсел, пена). 0 — вёсла лежат неподвижно.
	var rowing: float = 0.0
	## Покачивание на волнах (px).
	var bob_amount: float = 2.0
	## Фаза гребка (радианы), кадр гребца — row_frame().
	## Проводка (лопасти в воде, лодку толкает) — когда cos(фаза) < 0.
	var stroke_phase: float = 0.0
	var _t: float = 0.0
	var _hull: Sprite2D
	var _front: Sprite2D
	var _wake: _Wake
	var _oars: _Oars
	var _rower: Sprite2D
	var _arms: Sprite2D
	## Гребец в лодке (герой со спины + руки на вёслах). Пока true, спрайт героя прячут.
	var rower_visible: bool = false
	var _tilt: float = 0.0
	var _tilt_v: float = 0.0
	var _target: Vector2
	var _traveling: bool = false
	var _speed: float = 0.0

	const STROKE_RATE := 4.0      # рад/с: ~1.6 с на гребок
	const PUSH := 270.0           # разгон во время проводки
	const DRAG := 1.1             # сопротивление воды

	func _ready() -> void:
		_wake = _Wake.new()
		_wake.boat = self
		add_child(_wake)
		_hull = _sprite(Harbor.BOAT_TEX)
		_front = _sprite(Harbor.BOAT_FRONT_TEX)
		_rower = _hero_sheet(Harbor.ROWER_BODY_TEX, 1)
		_arms = _hero_sheet(Harbor.ROWER_ARMS_TEX, 4)   # вёсла лежат на бортах, поверх лодки
		move_child(_front, -1)
		_front.z_index = 2   # поверх героя: он сидит в лодке
		_oars = _Oars.new()
		_oars.boat = self
		_oars.z_index = 3    # рукояти вёсел — в руках героя, поверх него
		add_child(_oars)

	func _hero_sheet(tex: Texture2D, z: int) -> Sprite2D:
		var s := _sprite(tex)
		s.scale = Vector2(Harbor.HERO_SCALE, Harbor.HERO_SCALE)
		s.hframes = Harbor.ROW_FRAMES
		s.z_index = z
		s.visible = false
		return s

	func _sprite(tex: Texture2D) -> Sprite2D:
		var s := Sprite2D.new()
		s.texture = tex
		s.scale = Vector2(Harbor.PIXEL, Harbor.PIXEL)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(s)
		return s

	## Показать/спрятать гребца (герой сидит на вёслах, руки двигаются в такт гребку).
	func set_rower(on: bool) -> void:
		rower_visible = on
		_rower.visible = on
		_arms.visible = on
		_oars.queue_redraw()

	## Кадр гребка: 0 — захват (руки и лопасти впереди), ROW_FRAMES/2 — конец проводки
	## (руки у пояса, лопасти у кормы). Проводка (лопасти в воде) — первая половина цикла.
	## Конец лопасти в текущем кадре (координаты лодки).
	func blade(side: int) -> Vector2:
		var b: Vector2 = Harbor.ROW_BLADES[row_frame()]
		return Vector2(b.x * side, b.y)

	func row_frame() -> int:
		var k := fposmod(stroke_phase - PI * 0.5, TAU) / TAU
		return int(k * Harbor.ROW_FRAMES) % Harbor.ROW_FRAMES

	## Грести к точке: лодка движется рывками в такт гребкам, у цели — по инерции.
	func row_to(target: Vector2) -> void:
		_target = target
		_traveling = true
		rowing = 1.0
		_speed = 60.0   # в кадр лодка входит уже на ходу

	## Толчок (герой спрыгнул, лодка ткнулась в пристань) — лодка раскачивается.
	func bump(strength: float) -> void:
		_tilt_v += strength

	## Сила проводки 0..1 (лопасти в воде).
	func drive() -> float:
		return maxf(0.0, -cos(stroke_phase)) * rowing

	## Смещение корпуса от покачивания (герой в лодке качается вместе с ней).
	func bob_offset() -> Vector2:
		return Vector2(0, roundf(sin(_t * 2.2) * bob_amount))

	func _process(delta: float) -> void:
		_t += delta
		if rowing > 0.0:
			stroke_phase += delta * STROKE_RATE
		if _traveling:
			var to := _target - position
			var dist := to.length()
			_speed += drive() * PUSH * delta
			_speed -= _speed * DRAG * delta
			_speed = minf(_speed, dist * 1.3 + 4.0)     # плавно подходим к причалу
			if dist < 70.0:
				rowing = move_toward(rowing, 0.0, delta * 0.9)   # последние метры — по инерции
			var step := minf(_speed * delta, dist)
			position += to.normalized() * step if dist > 0.0 else Vector2.ZERO
			# Нос приподнимается на рывке.
			_tilt_v -= drive() * 0.25 * delta
			if dist < 0.6:
				position = _target
				_traveling = false
				_speed = 0.0
				rowing = 0.0
				arrived.emit()
		_tilt_v += (-_tilt * 40.0 - _tilt_v * 4.0) * delta
		_tilt += _tilt_v * delta
		var off := bob_offset()
		for n: Node2D in [_hull, _front, _oars]:
			n.position = off
			n.rotation = _tilt + sin(_t * 1.3) * 0.01
		var frame := row_frame()
		for n: Sprite2D in [_rower, _arms]:
			n.position = off + Harbor.PLAYER_IN_BOAT
			n.rotation = _hull.rotation
			n.frame = frame
		_wake.queue_redraw()
		_oars.queue_redraw()


# --- След на воде и тень ----------------------------------------------------------------

class _Wake extends Node2D:
	var boat: Boat
	var _foam: Array = []   # [глобальная позиция, возраст, сторона]
	var _spawn: float = 0.0
	var _was_driving: bool = false

	func _process(delta: float) -> void:
		# Пена остаётся «на воде»: точки живут в глобальных координатах.
		_spawn -= delta
		var d := boat.drive()
		if boat._speed > 8.0 and _spawn <= 0.0:
			_spawn = 0.09
			for side in [-1, 1]:
				_foam.append([boat.global_position + Vector2(side * 28, 74), 0.0, side])
		# Всплеск у лопастей в начале проводки.
		var driving := d > 0.3
		if driving and not _was_driving:
			for side in [-1, 1]:
				_foam.append([boat.to_global(boat.blade(side)), 0.0, side * 0.3])
		_was_driving = driving
		for f in _foam:
			f[1] += delta
			f[0] += Vector2(f[2] * 16.0, 12.0) * delta
		_foam = _foam.filter(func(f: Array) -> bool: return f[1] < 1.3)

	func _draw() -> void:
		# Тень корпуса на воде.
		var shadow := PackedVector2Array()
		for j in 24:
			var a := j * TAU / 24.0
			shadow.append(Vector2(cos(a) * 40.0 + 6.0, sin(a) * 78.0 + 10.0))
		draw_colored_polygon(shadow, Harbor.WATER_SHADOW)
		# Рябь вокруг корпуса (у причала — слабая).
		var t := boat._t
		var ring := 0.35 + 0.65 * clampf(boat._speed / 50.0, 0.0, 1.0)
		for i in 2:
			var k := fmod(t * 0.6 + i * 0.5, 1.0)
			var c := Color(0.85, 0.97, 1.0, (1.0 - k) * 0.3 * ring)
			var pts := PackedVector2Array()
			for j in 25:
				var a := j * TAU / 24.0
				pts.append(Vector2(cos(a) * (44.0 + k * 16.0), sin(a) * (84.0 + k * 16.0) + 4.0).round())
			draw_polyline(pts, c, 2.0, false)
		for f in _foam:
			var p: Vector2 = to_local(f[0])
			var a: float = 1.0 - f[1] / 1.3
			var s := 4.0 if a > 0.5 else 2.0
			draw_rect(Rect2(p.round() - Vector2(s, s * 0.5), Vector2(s * 2.0, s)), Color(0.9, 1.0, 1.0, a * 0.75))


# --- Вёсла ------------------------------------------------------------------------------

class _Oars extends Node2D:
	## Пока гребец сидит, вёсла — часть его кадров (rower_arms.png); здесь — рябь у лопастей
	## и вёсла, сложенные вдоль бортов пустой лодки.
	var boat: Boat
	const SHAFT := Color("8e704f")
	const BLADE := Color("b18664")
	const EDGE := Color("5f433c")

	func _draw() -> void:
		for side in [-1, 1]:
			if boat.rower_visible:
				# Лопасть в воде — рябь вокруг.
				if boat.rowing > 0.1 and boat.drive() > 0.2:
					var b := boat.blade(side)
					draw_rect(Rect2(b + Vector2(-9, 6), Vector2(18, 3)), Color(0.9, 1.0, 1.0, 0.6 * boat.drive()))
				continue
			var handle := Vector2(side * 30.0, 46.0)
			var pivot := Vector2(side * 37.0, 10.0)
			var dir := (pivot - handle).normalized()
			var blade := pivot + dir * 44.0
			var shaft_end := pivot + dir * 30.0
			draw_line(handle, shaft_end, EDGE, 5.0)
			draw_line(handle, shaft_end, SHAFT, 3.0)
			var bdir := (blade - shaft_end).normalized()
			var n := Vector2(-bdir.y, bdir.x) * 5.0
			draw_colored_polygon(PackedVector2Array([shaft_end + n * 0.5, blade + n, blade - n, shaft_end - n * 0.5]), EDGE)
			draw_colored_polygon(PackedVector2Array([shaft_end + n * 0.25, blade + n * 0.6, blade - n * 0.6, shaft_end - n * 0.25]), BLADE)
