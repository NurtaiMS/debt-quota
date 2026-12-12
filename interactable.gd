class_name Interactable
extends Area2D
## Зона взаимодействия в хабе (доска контрактов, лавка скупщика).
## Сообщает хабу, когда игрок вошёл/вышел; нажатие E обрабатывает hub.gd.
## Пока игрок рядом, подсвечивает спрайт highlight_node.

signal player_entered(zone: Interactable)
signal player_exited(zone: Interactable)

## Текст подсказки, например "Press E — Contract Board".
@export var prompt_text: String = "Press E"
## Идентификатор окна, которое откроет hub.gd ("contract" / "shop").
@export var action_id: String = ""
## Узел, который подсвечивается при приближении игрока.
@export var highlight_node: NodePath

var player_inside: bool = false
var _highlight: CanvasItem


func _ready() -> void:
	monitorable = false
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_highlight = get_node_or_null(highlight_node) as CanvasItem


func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("player"):
		return
	player_inside = true
	if _highlight:
		_highlight.modulate = Color(1.25, 1.2, 1.0)
	player_entered.emit(self)


func _on_body_exited(body: Node2D) -> void:
	if not body.is_in_group("player"):
		return
	player_inside = false
	if _highlight:
		_highlight.modulate = Color.WHITE
	player_exited.emit(self)
