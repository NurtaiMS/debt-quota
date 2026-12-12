extends Node2D
## Хаб-остров: доска контрактов, торговец (диалог -> лавка -> взнос), портал возвращения из леса.
## Цикл: остров -> Accept & Enter Forest -> level_1 -> (победа/смерть) -> остров у портала -> продажа -> взнос.

const MAP_SIZE := Vector2i(80, 58)      # карта в тайлах 32 px
const TILE := 32
const MERCHANT_DIR := "res://Sprites/Merchant and shop/"
## Пользовательские спрайты торговца: если положить их в MERCHANT_DIR, они заменят встроенные.
## Ищутся в MERCHANT_DIR и MERCHANT_DIR/Characters/.
const CUSTOM_MERCHANT_SHEET := "RCg-IjiHOPGgONBa.png"   # 8 кадров idle в ряд
const CUSTOM_MERCHANT_PORTRAIT := "tO3Uj_5-y2.png"      # детальный портрет
## Встроенный портрет — голова/плечи из кадра NPC Merchant-idle.png (110x110 на кадр).
const PORTRAIT_REGION := Rect2(49, 30, 24, 24)   # x2 = 48x48 в рамке 64x64
const MERCHANT_FRAME := 110
## Портрет берётся из исходного детального листа (в мире — NPC Merchant-idle-styled.png, 88x88).
const PORTRAIT_SHEET := "res://Sprites/Merchant and shop/Characters/NPC Merchant-idle.png"
## Анимации разговора (те же 88x88, что и idle-styled; собираются tools/pixel_style.py).
const MERCHANT_TALK_ANIMS := {
	&"talk_entry": ["NPC Merchant-interacting-entry-styled.png", false],
	&"talk_loop": ["NPC Merchant-interacting-loop-styled.png", true],
	&"talk_rest": ["NPC Merchant-interacting-rest-styled.png", false],
}
const MERCHANT_STYLED_FRAME := 88
const SELL_ORDER := ["slime_gel", "mushroom", "wood", "trophy"]
const COLOR_OK := Color(0.55, 1.0, 0.6)
const COLOR_WARN := Color(1.0, 0.55, 0.45)
const COLOR_INFO := Color(0.55, 1.0, 1.0)
const MERCHANT_CHOICES := [["sell", "Продать"], ["buy", "Купить"], ["pay", "Оплатить"], ["bye", "Пока!"]]
const BUY_ORDER := ["potion", "blade", "armor"]

@onready var player: CharacterBody2D = $World/Player
@onready var hud: CanvasLayer = $HUD
@onready var merchant_sprite: AnimatedSprite2D = $World/Merchant/MerchantSprite
@onready var contract_board: Interactable = $World/ContractBoard
@onready var merchant: Interactable = $World/Merchant
@onready var portal: Node2D = $World/ForestPortal
@onready var beep_player: AudioStreamPlayer = $BeepPlayer

@onready var dialogue: DialogueBox = %DialogBox
@onready var prompt_panel: Control = %PromptPanel
@onready var prompt_label: PixelLabel = %PromptLabel
@onready var dim: ColorRect = %Dim
@onready var contract_window: Control = %ContractWindow
@onready var contract_name: PixelLabel = %ContractName
@onready var contract_debt_label: PixelLabel = %ContractDebtLabel
@onready var contract_due_label: PixelLabel = %ContractDueLabel
@onready var contract_gold_label: PixelLabel = %ContractGoldLabel
@onready var contract_status_label: PixelLabel = %ContractStatusLabel
@onready var accept_button: PixelButton = %AcceptButton
@onready var shop_window: Control = %ShopWindow
@onready var shop_items: VBoxContainer = %ShopItems
@onready var shop_value_label: PixelLabel = %ShopValueLabel
@onready var shop_gold_label: PixelLabel = %ShopGoldLabel
@onready var shop_debt_label: PixelLabel = %ShopDebtLabel
@onready var shop_status_label: PixelLabel = %ShopStatusLabel
@onready var sell_all_button: PixelButton = %SellAllButton
@onready var pay_button: PixelButton = %PayButton
@onready var end_panel: Control = %EndPanel
@onready var end_title: PixelLabel = %EndTitle
@onready var end_info_1: PixelLabel = %EndInfo1
@onready var end_info_2: PixelLabel = %EndInfo2

var _focused: Interactable = null
var _open_window: Control = null
var _shop_rows: Dictionary = {}       # item_id -> {row, count, sell, all}
var _buy_rows: Dictionary = {}        # potion/blade/armor -> {row, count, price, buy}
var _shop_mode: String = "sell"       # "sell" | "buy"
var _shop_from_dialogue: bool = false
var _victory_pending: bool = false


func _ready() -> void:
	_setup_camera()
	_setup_merchant()
	for zone: Interactable in [contract_board, merchant]:
		zone.player_entered.connect(_on_zone_entered)
		zone.player_exited.connect(_on_zone_exited)

	%AcceptButton.pressed.connect(_on_accept_pressed)
	%ContractCloseButton.pressed.connect(close_window)
	%SellAllButton.pressed.connect(_on_sell_all_pressed)
	%ModeButton.pressed.connect(func() -> void: _set_shop_mode("buy" if _shop_mode == "sell" else "sell"))
	%PayButton.pressed.connect(_on_pay_pressed)
	%ShopCloseButton.pressed.connect(close_window)
	%RestartButton.pressed.connect(GameState.new_game)
	dialogue.choice_made.connect(_on_dialogue_choice)
	dialogue.closed.connect(_on_dialogue_closed)

	GameState.gold_changed.connect(_refresh_windows.unbind(1))
	GameState.debt_changed.connect(_refresh_windows.unbind(3))
	GameState.resources_changed.connect(_refresh_windows.unbind(2))
	GameState.trophy_coins_changed.connect(_refresh_windows.unbind(1))
	GameState.game_over.connect(_on_game_over)
	GameState.debt_cleared.connect(_on_debt_cleared)
	GameState.potions_changed.connect(_refresh_windows.unbind(1))
	GameState.phase_changed.connect(_refresh_windows.unbind(1))
	GameState.day_changed.connect(_refresh_windows.unbind(1))
	GameState.upgrades_changed.connect(_refresh_windows)

	prompt_panel.hide()
	dim.hide()
	contract_window.hide()
	shop_window.hide()
	end_panel.hide()
	_build_shop_rows()
	_place_player()
	_on_arrival.call_deferred()


## Возвращение из level_1 — у портала, иначе — на поляне в центре.
func _place_player() -> void:
	if GameState.spawn_at_portal:
		GameState.spawn_at_portal = false
		player.global_position = $World/ForestPortal/ArrivalPoint.global_position
		# Пол платформы лежит отдельно (слой земли), подсвечиваем его вместе с камнями.
		var tween := create_tween().set_parallel()
		for node: CanvasItem in [portal, $PortalFloor]:
			node.modulate = Color(2.0, 2.0, 2.0)
			tween.tween_property(node, "modulate", Color.WHITE, 0.8)
	else:
		player.global_position = $SpawnPoint.global_position
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam:
		cam.reset_smoothing()


func _on_arrival() -> void:
	if GameState.is_game_over:
		_on_game_over("")
	elif GameState.debt_total <= 0:
		_on_debt_cleared()
	elif GameState.last_contract_day == 0:
		hud.show_hint("Morning! Take a contract at the board before 09:00. Q drinks a potion.", 4.0)
	else:
		var head := "Welcome back!"
		if GameState.last_run_end == GameState.RunEnd.DEATH:
			head = "You were dragged back - %d items lost." % GameState.last_run_lost
		hud.show_hint("%s %s" % [head, _deadline_text()], 4.0)


## Часы стоят, пока открыто окно, диалог или итоговая панель (время не «съедается» меню).
func _process(_delta: float) -> void:
	GameState.clock_paused = _open_window != null or dialogue.is_open() or end_panel.visible


func _exit_tree() -> void:
	GameState.clock_paused = false


## «Pay 120g within 2 days.» / «before the next run!»
func _deadline_text() -> String:
	var left := GameState.runs_until_deadline()
	var due := GameState.current_due()
	if left <= 1:
		return "Pay %dg TODAY!" % due
	return "Pay %dg within %d days." % [due, left]


# --- Камера и торговец ----------------------------------------------------------

func _setup_camera() -> void:
	var cam := player.get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = MAP_SIZE.x * TILE
	cam.limit_bottom = MAP_SIZE.y * TILE


func _setup_merchant() -> void:
	dialogue.beep_player = beep_player
	beep_player.stream = dialogue.make_beep_stream()

	var sheet: Texture2D = merchant_sprite.sprite_frames.get_frame_texture(&"idle", 0).atlas
	var custom_sheet := _find_custom(CUSTOM_MERCHANT_SHEET)
	var custom_portrait := _find_custom(CUSTOM_MERCHANT_PORTRAIT)
	if custom_sheet != "":
		# Пользовательский лист: 8 кадров в ряд, ноги — по нижнему краю кадра.
		sheet = load(custom_sheet)
		var fw := sheet.get_width() / 8
		var frames := SpriteFrames.new()
		frames.rename_animation(&"default", &"idle")
		frames.set_animation_speed(&"idle", 8.0)
		for i in 8:
			var atlas := AtlasTexture.new()
			atlas.atlas = sheet
			atlas.region = Rect2(i * fw, 0, fw, sheet.get_height())
			frames.add_frame(&"idle", atlas)
		merchant_sprite.sprite_frames = frames
		var s := maxf(1.0, roundf(110.0 / sheet.get_height()))
		merchant_sprite.scale = Vector2(s, s)
		merchant_sprite.offset = Vector2(0, -sheet.get_height() * 0.5 + 54.0 / s)
		merchant_sprite.play(&"idle")
	else:
		_add_merchant_talk_anims()
	merchant_sprite.animation_finished.connect(_on_merchant_anim_finished)

	if custom_portrait != "":
		dialogue.set_portrait(load(custom_portrait))
	else:
		var portrait := AtlasTexture.new()
		portrait.atlas = sheet if custom_sheet != "" else load(PORTRAIT_SHEET)
		portrait.region = PORTRAIT_REGION
		var regions: Array[Rect2] = []
		for i in 8:
			regions.append(Rect2(PORTRAIT_REGION.position + Vector2(i * MERCHANT_FRAME, 0), PORTRAIT_REGION.size))
		dialogue.set_portrait(portrait, regions, 8.0)


func _add_merchant_talk_anims() -> void:
	var frames := merchant_sprite.sprite_frames
	for anim: StringName in MERCHANT_TALK_ANIMS:
		var path: String = MERCHANT_DIR + "Characters/" + MERCHANT_TALK_ANIMS[anim][0]
		if not ResourceLoader.exists(path) or frames.has_animation(anim):
			continue
		var tex: Texture2D = load(path)
		frames.add_animation(anim)
		frames.set_animation_speed(anim, 8.0)
		frames.set_animation_loop(anim, MERCHANT_TALK_ANIMS[anim][1])
		for i in tex.get_width() / MERCHANT_STYLED_FRAME:
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(i * MERCHANT_STYLED_FRAME, 0, MERCHANT_STYLED_FRAME, MERCHANT_STYLED_FRAME)
			frames.add_frame(anim, atlas)


## Торговец «оживает» в разговоре: entry -> loop, после разговора rest -> idle.
func _merchant_talk(talking: bool) -> void:
	var frames := merchant_sprite.sprite_frames
	var anim := merchant_sprite.animation
	if talking:
		if anim == &"idle" or anim == &"talk_rest":
			_play_merchant(&"talk_entry" if frames.has_animation(&"talk_entry") else &"talk_loop")
	elif anim == &"talk_entry" or anim == &"talk_loop":
		_play_merchant(&"talk_rest")


func _play_merchant(anim: StringName) -> void:
	merchant_sprite.play(anim if merchant_sprite.sprite_frames.has_animation(anim) else &"idle")


func _on_merchant_anim_finished() -> void:
	match merchant_sprite.animation:
		&"talk_entry":
			_play_merchant(&"talk_loop")
		&"talk_rest":
			_play_merchant(&"idle")


func _find_custom(file_name: String) -> String:
	for dir in [MERCHANT_DIR, MERCHANT_DIR + "Characters/"]:
		if ResourceLoader.exists(dir + file_name):
			return dir + file_name
	return ""


# --- Взаимодействие ------------------------------------------------------------

func _on_zone_entered(zone: Interactable) -> void:
	_focused = zone
	if _open_window == null and not dialogue.is_open() and not end_panel.visible:
		prompt_label.text = zone.prompt_text
		prompt_panel.show()


func _on_zone_exited(zone: Interactable) -> void:
	if _focused == zone:
		_focused = null
		prompt_panel.hide()


func _unhandled_input(event: InputEvent) -> void:
	if end_panel.visible:
		return
	if dialogue.is_open():
		if dialogue.handle_input(event):
			get_viewport().set_input_as_handled()
		return
	if _open_window and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("interact")):
		close_window()
		get_viewport().set_input_as_handled()
	elif _open_window == null and _focused and event.is_action_pressed("interact"):
		match _focused.action_id:
			"contract":
				_open(contract_window)
			"merchant":
				_start_merchant_dialogue()
		get_viewport().set_input_as_handled()


func _open(window: Control) -> void:
	_open_window = window
	prompt_panel.hide()
	dim.show()
	_refresh_windows()
	window.pivot_offset = window.size * 0.5
	window.scale = Vector2(0.85, 0.85)
	window.show()
	create_tween().tween_property(window, "scale", Vector2.ONE, 0.12) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	player.set_controls_enabled(false)


func close_window() -> void:
	if _open_window == null:
		return
	var was_shop := _open_window == shop_window
	_open_window.hide()
	_open_window = null
	dim.hide()
	if was_shop and _shop_from_dialogue:
		_shop_from_dialogue = false
		_say([{"text": "Приходи ещё! Лес щедр к смелым."}])
		return
	_resume_play()


func _resume_play() -> void:
	if GameState.is_game_over or end_panel.visible:
		return
	player.set_controls_enabled(true)
	if _focused:
		_on_zone_entered(_focused)


# --- Диалог с торговцем -----------------------------------------------------------

func _say(lines: Array) -> void:
	prompt_panel.hide()
	player.set_controls_enabled(false)
	dialogue.start("Merchant", lines)


func _start_merchant_dialogue() -> void:
	var lines: Array = []
	if GameState.debt_total <= 0:
		lines.append({"text": "Долг закрыт! Теперь ты свободен, путник."})
	elif GameState.runs_until_deadline() <= 1:
		lines.append({"text": "Сегодня последний день взноса! %dg — до рассвета, иначе пеняй на себя." % GameState.current_due()})
	elif GameState.overdue:
		lines.append({"text": "Ты уже просрочил взнос. Ещё раз — и кредиторы заберут всё."})
	if GameState.is_night():
		lines.append({"text": "Ночь на дворе... В лес сейчас не суйся — там бродят големы."})
	elif GameState.phase == GameState.Phase.EVENING:
		lines.append({"text": "Вечереет. Контракты дают только утром — отдохни у доски."})
	lines.append({"text": "Привет, путник! Продать добычу или прикупить зелий?", "choices": MERCHANT_CHOICES})
	_merchant_talk(true)
	_say(lines)


func _on_dialogue_choice(choice_id: String) -> void:
	match choice_id:
		"sell", "buy":
			_shop_from_dialogue = true
			_set_shop_mode(choice_id)
			_open(shop_window)
			dialogue.close()
		"pay":
			var due := GameState.current_due()
			if GameState.can_pay_installment():
				GameState.pay_installment()
				if GameState.debt_total <= 0:
					_say([{"text": "Последний взнос! Долг закрыт — ты свободен, путник!"}])
				else:
					_say([
						{"text": "Спасибо! Взнос %dg принят. Осталось %dg." % [due, GameState.debt_total]},
						{"text": "Следующий — к %d-му дню. Что-нибудь ещё?" % GameState.deadline_day,
							"choices": MERCHANT_CHOICES},
					])
			else:
				_say([{"text": "Не хватает %dg. Продай добычу — я всё куплю." % (due - GameState.gold),
					"choices": MERCHANT_CHOICES}])
		"bye":
			_say([{"text": "Удачи, путник! Береги себя в лесу."}])


func _on_dialogue_closed() -> void:
	if _open_window:
		return   # диалог закрылся, чтобы открыть лавку
	_merchant_talk(false)
	if _victory_pending:
		_victory_pending = false
		_show_victory()
		return
	_resume_play()


# --- Доска контрактов ----------------------------------------------------------

func _refresh_contract() -> void:
	var step := mini(GameState.installments_paid + 1, GameState.get_installments_total())
	contract_name.text = "Day %d %s - Contract #%d of %d" % [GameState.day, GameState.phase_name(), step, GameState.get_installments_total()]
	contract_debt_label.text = "Debt left: %dg   Potions: %d/%d" % [GameState.debt_total, GameState.potions, GameState.POTION_MAX]
	contract_due_label.text = "Installment: %dg  (by day %d)" % [GameState.current_due(), GameState.deadline_day]
	contract_gold_label.text = "Your gold: %dg   Loot value: %dg" % [GameState.gold, GameState.get_loot_value()]
	# Утром — «Accept», в остальное время — «Rest until morning» (перемотка к 06:00).
	var can_run := GameState.can_start_run()
	accept_button.label_text = "Accept & Enter Forest" if can_run else "Rest until morning"
	accept_button.disabled = not (can_run or GameState.can_sleep())
	var left := GameState.runs_until_deadline()
	var blocked := GameState.contract_block_reason()
	if GameState.debt_total <= 0:
		contract_status_label.text = "Your debt is paid. You are free!"
		contract_status_label.modulate = COLOR_OK
	elif blocked != "":
		contract_status_label.text = blocked
		contract_status_label.modulate = COLOR_WARN
	elif left <= 1:
		contract_status_label.text = "Last day to pay %dg - or get a strike!" % GameState.current_due()
		contract_status_label.modulate = COLOR_WARN
	elif GameState.potions == 0:
		contract_status_label.text = "No potions! The merchant sells them."
		contract_status_label.modulate = COLOR_WARN
	else:
		contract_status_label.text = "Leave before night or fight the golems. Clear: +%dg." % GameState.CLEAR_BONUS
		contract_status_label.modulate = COLOR_INFO


func _on_accept_pressed() -> void:
	if GameState.can_start_run():
		if GameState.start_run():
			accept_button.disabled = true
		return
	if GameState.can_sleep():
		_rest_until_morning()


## Отдых: затемнение -> новое утро (новый день; просрочки обрабатывает GameState).
func _rest_until_morning() -> void:
	close_window()
	player.set_controls_enabled(false)
	var fade := ColorRect.new()
	fade.color = Color(0, 0, 0, 0)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.get_parent().add_child(fade)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, 0.5)
	tw.tween_callback(GameState.sleep_until_morning)
	tw.tween_interval(0.4)
	tw.tween_property(fade, "color:a", 0.0, 0.6)
	tw.tween_callback(fade.queue_free)
	await tw.finished
	if GameState.is_game_over:
		return
	_resume_play()
	hud.show_hint("Day %d - a new morning! %s" % [GameState.day, _deadline_text()], 3.5)


# --- Лавка ---------------------------------------------------------------------

## Единая сетка колонок для обеих вкладок (ширина тела лавки — 306px):
## [иконка 14][название 90][кол-во/эффект 60][цена 40][кнопки 80] + отступы 4.
const COL_NAME := 90.0
const COL_INFO := 60.0
const COL_PRICE := 40.0
const COL_BUTTONS := 80.0


func _shop_row(row_name: String, tex: Texture2D) -> Array:
	var row := HBoxContainer.new()
	row.name = row_name
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 4)
	row.custom_minimum_size = Vector2(0, 16)
	shop_items.add_child(row)
	var icon := TextureRect.new()
	icon.texture = tex
	icon.custom_minimum_size = Vector2(14, 14)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var labels: Array[PixelLabel] = []
	for w: float in [COL_NAME, COL_INFO, COL_PRICE]:
		var l := PixelLabel.new()
		l.custom_minimum_size = Vector2(w, 0)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)
		labels.append(l)
	labels[2].modulate = Color(1.0, 0.85, 0.4)
	return [row, labels]


func _shop_button(row: HBoxContainer, text: String, width: float) -> PixelButton:
	var b := PixelButton.new()
	b.label_text = text
	b.custom_minimum_size = Vector2(width, 16)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(b)
	return b


func _build_shop_rows() -> void:
	for child in shop_items.get_children():
		child.queue_free()
	_shop_rows.clear()
	_buy_rows.clear()
	for id: String in SELL_ORDER:
		var made := _shop_row("Sell_" + id, GameState.get_item_icon(id))
		var labels: Array = made[1]
		labels[0].text = GameState.get_item_name(id)
		labels[2].text = "%dg ea" % GameState.get_sell_price(id)
		var sell := _shop_button(made[0], "Sell 1", 44)
		sell.pressed.connect(_on_sell_pressed.bind(id, 1))
		var all := _shop_button(made[0], "All", COL_BUTTONS - 44 - 4)
		all.pressed.connect(_on_sell_pressed.bind(id, -1))
		_shop_rows[id] = {"row": made[0], "count": labels[1], "sell": sell, "all": all}

	for id: String in BUY_ORDER:
		var tex: Texture2D = GameState.get_resource_icon("potion") if id == "potion" 			else load(GameState.UPGRADES[id]["icon"])
		var made := _shop_row("Buy_" + id, tex)
		var labels: Array = made[1]
		labels[1].text = "+%d HP" % GameState.POTION_HEAL if id == "potion" else GameState.UPGRADES[id]["short"]
		var buy := _shop_button(made[0], "Buy", COL_BUTTONS)
		buy.pressed.connect(_on_buy_pressed.bind(id))
		_buy_rows[id] = {"row": made[0], "name": labels[0], "price": labels[2], "buy": buy}
	_set_shop_mode(_shop_mode)


func _set_shop_mode(mode: String) -> void:
	_shop_mode = mode
	for id: String in _shop_rows:
		_shop_rows[id]["row"].visible = mode == "sell"
	for id: String in _buy_rows:
		_buy_rows[id]["row"].visible = mode == "buy"
	sell_all_button.visible = mode == "sell"
	%ShopTitle.text = "SELL LOOT" if mode == "sell" else "BUY GEAR"
	%ModeButton.label_text = "Buy >" if mode == "sell" else "< Sell"
	_refresh_shop()


func _on_buy_pressed(id: String) -> void:
	var ok := GameState.buy_potion() if id == "potion" else GameState.buy_upgrade(id)
	if ok:
		hud.show_hint("Bought!", 0.8)


func _refresh_shop() -> void:
	for id: String in _shop_rows:
		var n := GameState.get_item_count(id)
		_shop_rows[id]["count"].text = "x%d" % n
		_shop_rows[id]["sell"].disabled = n <= 0 or GameState.is_game_over
		_shop_rows[id]["all"].disabled = n <= 0 or GameState.is_game_over
	for id: String in _buy_rows:
		var r: Dictionary = _buy_rows[id]
		if id == "potion":
			r["name"].text = "Potion %d/%d" % [GameState.potions, GameState.POTION_MAX]
			r["price"].text = "%dg" % GameState.POTION_PRICE if GameState.potions < GameState.POTION_MAX else "FULL"
			r["buy"].disabled = not GameState.can_buy_potion()
		else:
			var lvl: int = GameState.upgrade_levels.get(id, 0)
			var cost := GameState.upgrade_cost(id)
			r["name"].text = "%s Lv%d" % [GameState.UPGRADES[id]["name"], lvl]
			r["price"].text = "%dg" % cost if cost >= 0 else "MAX"
			r["buy"].disabled = not GameState.can_buy_upgrade(id)
	var value := GameState.get_loot_value()
	var due := GameState.current_due()
	if _shop_mode == "buy":
		shop_value_label.text = "Damage %d   Max HP %d" % [GameState.player_damage(), GameState.player_max_hp()]
	else:
		shop_value_label.text = "Loot value: %dg" % value
	shop_gold_label.text = "Gold: %dg" % GameState.gold
	shop_debt_label.text = "Installment: %dg (day %d) / Debt: %dg" % [due, GameState.deadline_day, GameState.debt_total]
	sell_all_button.disabled = value <= 0 or GameState.is_game_over
	pay_button.label_text = "Pay %dg" % due
	pay_button.disabled = not GameState.can_pay_installment()
	var left := GameState.runs_until_deadline()
	if GameState.debt_total <= 0:
		shop_status_label.text = "Debt paid off. Pleasure doing business!"
		shop_status_label.modulate = COLOR_OK
	elif GameState.gold >= due:
		shop_status_label.text = "You can pay the installment now (%d day%s left)." % [maxi(left, 0), "" if left == 1 else "s"]
		shop_status_label.modulate = COLOR_OK
	else:
		shop_status_label.text = "Need %dg more. %s" % [due - GameState.gold, _deadline_text()]
		shop_status_label.modulate = COLOR_WARN if left <= 1 else COLOR_INFO


func _on_sell_pressed(item_id: String, amount: int) -> void:
	var earned := GameState.sell_item(item_id, amount)
	if earned > 0:
		hud.show_hint("+%dg" % earned, 0.8)


func _on_sell_all_pressed() -> void:
	var earned := GameState.sell_all()
	if earned > 0:
		hud.show_hint("Sold everything: +%dg" % earned, 1.2)


func _on_pay_pressed() -> void:
	var due := GameState.current_due()
	if GameState.pay_installment() and GameState.debt_total > 0:
		hud.show_hint("Paid %dg. Next one due by day %d." % [due, GameState.deadline_day], 2.0)


func _refresh_windows() -> void:
	if not is_node_ready():
		return
	_refresh_contract()
	_refresh_shop()


# --- Конец игры ----------------------------------------------------------------

func _on_game_over(reason: String) -> void:
	dialogue.close()
	_show_end("GAME OVER", reason if reason != "" else "You missed the installment twice.",
		"The creditors take everything...")


func _on_debt_cleared() -> void:
	if dialogue.is_open() or _open_window == shop_window:
		_victory_pending = true   # покажем после реплики торговца / закрытия лавки
		if _open_window == shop_window:
			_shop_from_dialogue = false
			close_window()
			_victory_pending = false
			_show_victory()
		return
	_show_victory()


func _show_victory() -> void:
	_show_end("DEBT CLEARED!", "All %dg paid in %d days." % [GameState.START_DEBT, GameState.day],
		"The island is yours. Thanks for playing!")


func _show_end(title: String, line_1: String, line_2: String) -> void:
	if _open_window:
		_open_window.hide()
		_open_window = null
	prompt_panel.hide()
	player.set_controls_enabled(false)
	end_title.text = title
	end_title.modulate = COLOR_WARN if title == "GAME OVER" else COLOR_OK
	end_info_1.text = line_1
	end_info_2.text = line_2
	dim.show()
	end_panel.pivot_offset = end_panel.size * 0.5
	end_panel.scale = Vector2(0.6, 0.6)
	end_panel.show()
	create_tween().tween_property(end_panel, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
