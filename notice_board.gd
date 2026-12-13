extends Node2D
## Доска объявлений в хабе (вместо свитка). Нарисована пиксель-артом в коде (пиксель = PX),
## чтобы листки с заданиями были «живыми»: висят столько, сколько заданий на доске сегодня,
## взятый листок исчезает, листки слегка колышутся. Над доской прыгает «!», пока можно взять задание.
## Начало координат — земля под доской (её ноги).

const PX := 3.0
const WOOD_DARK := Color("4a2a1c")
const WOOD := Color("7a4a2c")
const WOOD_LIGHT := Color("9c6438")
const ROOF := Color("5b3a52")
const ROOF_LIGHT := Color("7d5470")
const PAPER := Color("e6deca")
const PAPER_SHADE := Color("c9b994")
const INK := Color("25131a")
const PIN := [Color("e84444"), Color("5d96d0"), Color("a9c548")]
const MARK := Color("ffd569")

var _time: float = 0.0


func _ready() -> void:
	GameState.quest_changed.connect(queue_redraw)
	GameState.day_changed.connect(queue_redraw.unbind(1))
	GameState.phase_changed.connect(queue_redraw.unbind(1))


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## Прямоугольник в «пикселях» доски.
func _r(x: float, y: float, w: float, h: float, c: Color) -> void:
	draw_rect(Rect2(x * PX, y * PX, w * PX, h * PX), c)


func _draw() -> void:
	# Тень на земле.
	draw_set_transform(Vector2(6, 2), 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, 52.0, Color(0.03, 0.04, 0.1, 0.28))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Столбы.
	for x: float in [-14.0, 12.0]:
		_r(x, -33, 2, 33, WOOD_DARK)
		_r(x, -33, 1, 33, WOOD)
	# Крыша-козырёк.
	_r(-17, -37, 34, 3, ROOF)
	_r(-16, -38, 32, 1, ROOF_LIGHT)
	_r(-17, -34, 34, 1, INK)
	for x in range(-16, 17, 4):
		_r(x, -37, 1, 3, Color(ROOF, 0.7).darkened(0.25))
	# Щит доски: рамка + доски.
	_r(-13, -32, 26, 19, WOOD_DARK)
	_r(-12, -31, 24, 17, WOOD)
	for y in [-27, -22, -17]:
		_r(-12, y, 24, 1, WOOD_DARK.lightened(0.1))
	_r(-12, -31, 24, 1, WOOD_LIGHT)
	# Сучки.
	_r(-9, -19, 1, 1, WOOD_DARK)
	_r(8, -29, 1, 1, WOOD_DARK)

	# Листки с заданиями.
	var quests := GameState.get_board_quests()
	var slots := [-10.0, -3.0, 4.0]
	for i in mini(quests.size(), slots.size()):
		if quests[i]["taken"]:
			# Оборванный уголок от прибитого листка.
			_r(slots[i] + 2, -30, 2, 1, PAPER_SHADE)
			_r(slots[i] + 2.5, -30, 1, 1, PIN[i % PIN.size()].darkened(0.3))
			continue
		var x: float = slots[i]
		var y := -29.0 + (1.0 if i == 1 else 0.0)
		var flutter := 1.0 if sin(_time * 2.2 + i * 1.7) > 0.6 else 0.0
		_r(x, y, 6, 9, PAPER)
		_r(x, y + 8, 6, 1, PAPER_SHADE)
		_r(x + 5, y + 8 - flutter, 1, 1 + flutter, PAPER_SHADE)   # загибается уголок
		var stars: int = quests[i].get("stars", 1)
		for line in 3:
			var w := 4.0 if line < 2 else 2.0
			_r(x + 1, y + 2 + line * 2, w, 1, Color(INK, 0.55))
		_r(x + 1, y + 7, stars, 1, Color("d1851e"))
		_r(x + 2.5, y - 0.5, 1, 1, PIN[i % PIN.size()])

	# «!» — можно взять задание.
	if GameState.can_start_run():
		var bob := roundf(sin(_time * 4.0) * 1.5)
		var mx := -1.5
		var my := -52.0 + bob
		_r(mx - 1, my - 1, 5, 10, INK)
		_r(mx - 1, my + 10, 5, 5, INK)
		_r(mx, my, 3, 8, MARK)
		_r(mx, my, 1, 8, Color.WHITE)
		_r(mx, my + 11, 3, 3, MARK)
