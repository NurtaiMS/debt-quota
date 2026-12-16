extends Node
## ОТЛАДКА: посмотреть финал, не проходя игру. Открой debug_ending.tscn и нажми F6
## (запустить текущую сцену). В инспекторе корня можно выбрать, с чего начать:
##   Arena finale — арена: голем теряет половину HP (рык, разрушение арены), погибает,
##                  обвал, синий луч портала, потом финал в хабе (небо, подъём, торговец, лодка, титры);
##   Hub only     — сразу финал в хабе (небо от первого лица, подъём у портала, торговец...).
## На обычную игру не влияет.

@export_enum("Arena finale", "Hub only") var start: int = 0


func _ready() -> void:
	GameState.intro_pending = false
	GameState.last_contract_day = GameState.day
	GameState.installments_paid = 1
	if start == 0:
		GameState.debug_finale = true
		get_tree().change_scene_to_file.call_deferred(GameState.ARENA_SCENE)
	else:
		GameState.add_resource("stone_heart", 1)
		GameState.boss_defeated = true
		GameState.start_ending("golem")
		get_tree().change_scene_to_file.call_deferred(GameState.HUB_SCENE)
