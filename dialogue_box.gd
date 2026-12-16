class_name DialogueBox
extends NinePatchRect
## Окно диалога внизу экрана (Undertale / Terraria style):
## портрет слева, имя, текст печатается по буквам с «пиканьем», варианты ответа.
## Строка: {"text": String, "choices": [[id, label], ...]} (choices — необязательно).
## Управление: E / Enter — пропустить печать / дальше / выбрать; A/D или стрелки — выбор; Esc — закрыть.

signal choice_made(choice_id: String)
signal closed

@export var chars_per_second: float = 40.0
## Пикать на каждой N-й букве.
@export var beep_every: int = 2
## Частота «голоса» (Гц) — у каждого персонажа можно сделать свою.
@export var beep_freq: float = 520.0
@export var beep_volume_db: float = -10.0

const SILENT := " \n.,!?:;-—…"
const COLOR_IDLE := Color(0.8, 0.8, 0.8)
const COLOR_ACTIVE := Color(1.15, 1.15, 1.15)

@onready var portrait: TextureRect = %Portrait
@onready var speaker_label: PixelLabel = %SpeakerLabel
@onready var text_label: PixelLabel = %DialogText
@onready var next_indicator: PixelLabel = %NextIndicator
@onready var choice_row: HBoxContainer = %ChoiceRow

var beep_player: AudioStreamPlayer

var _lines: Array = []
var _full: String = ""
var _shown: float = 0.0
var _typing: bool = false
var _choices: Array = []
var _choice_index: int = 0
var _time: float = 0.0
var _buttons: Array[PixelButton] = []
var _portrait_frames: Array[Rect2] = []
var _portrait_fps: float = 8.0


func _ready() -> void:
	hide()
	for child in choice_row.get_children():
		if child is PixelButton:
			var idx := _buttons.size()
			_buttons.append(child)
			child.pressed.connect(func(): _select(idx))
			child.mouse_entered.connect(func(): _highlight(idx))


## Голос для пиканья: короткий квадратный тон с затуханием (синтезируется один раз).
func make_beep_stream() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.045)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / rate
		var env := pow(1.0 - float(i) / n, 1.5)
		var square := 1.0 if fmod(t * beep_freq, 1.0) < 0.5 else -1.0
		data.encode_s16(i * 2, int(square * env * 0.3 * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


## Портрет: текстура + (необязательно) кадры региона для «дыхания» в такт idle.
func set_portrait(tex: Texture2D, frames: Array[Rect2] = [], fps: float = 8.0) -> void:
	portrait.texture = tex
	_portrait_frames = frames
	_portrait_fps = fps


func start(speaker: String, lines: Array) -> void:
	speaker_label.text = speaker
	_lines = lines.duplicate(true)
	if not visible:
		show()
		pivot_offset = size * 0.5
		scale = Vector2(1.0, 0.2)
		create_tween().tween_property(self, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_next_line()


func close() -> void:
	if not visible:
		return
	hide()
	_typing = false
	_lines.clear()
	closed.emit()


func is_open() -> bool:
	return visible


func _next_line() -> void:
	if _lines.is_empty():
		close()
		return
	var line: Dictionary = _lines.pop_front()
	_full = _wrap(line.get("text", ""))
	_choices = line.get("choices", [])
	_shown = 0.0
	_typing = true
	text_label.text = ""
	next_indicator.hide()
	choice_row.hide()


func _finish_typing() -> void:
	_typing = false
	text_label.text = _full
	if _choices.is_empty():
		next_indicator.show()
		return
	choice_row.show()
	for i in _buttons.size():
		var b := _buttons[i]
		b.visible = i < _choices.size()
		if b.visible:
			b.label_text = _choices[i][1]
	_highlight(0)


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	if not _portrait_frames.is_empty() and portrait.texture is AtlasTexture:
		var f := int(_time * _portrait_fps) % _portrait_frames.size()
		(portrait.texture as AtlasTexture).region = _portrait_frames[f]
	if _typing:
		var prev := int(_shown)
		_shown += delta * chars_per_second
		var n := mini(int(_shown), _full.length())
		for i in range(prev, n):
			if i % beep_every == 0 and not SILENT.contains(_full[i]):
				_beep()
		text_label.text = _full.substr(0, n)
		if n >= _full.length():
			_finish_typing()
	elif next_indicator.visible:
		next_indicator.modulate.a = 0.4 + 0.6 * absf(sin(_time * 4.0))


func _beep() -> void:
	if beep_player == null or beep_player.stream == null:
		return
	beep_player.volume_db = beep_volume_db
	beep_player.pitch_scale = randf_range(0.92, 1.08)
	beep_player.play()


## Обработка ввода (вызывается хабом). Возвращает true, если событие съедено.
func handle_input(event: InputEvent) -> bool:
	if not visible:
		return false
	if event.is_action_pressed("ui_cancel"):
		close()
		return true
	var confirm := event.is_action_pressed("interact") or event.is_action_pressed("ui_accept")
	if _typing:
		if confirm:
			_finish_typing()
			return true
		return false
	if not _choices.is_empty():
		if event.is_action_pressed("move_left") or event.is_action_pressed("ui_left"):
			_highlight(wrapi(_choice_index - 1, 0, _choices.size()))
			return true
		if event.is_action_pressed("move_right") or event.is_action_pressed("ui_right"):
			_highlight(wrapi(_choice_index + 1, 0, _choices.size()))
			return true
		if confirm:
			_select(_choice_index)
			return true
		return false
	if confirm:
		_next_line()
		return true
	return false


func _highlight(idx: int) -> void:
	_choice_index = idx
	for i in _buttons.size():
		_buttons[i].modulate = COLOR_ACTIVE if i == idx else COLOR_IDLE


func _select(idx: int) -> void:
	if _typing or idx >= _choices.size():
		return
	var id: String = _choices[idx][0]
	_choices = []
	choice_row.hide()
	choice_made.emit(id)


## Перенос по словам под ширину текстового поля (в экранных пикселях шрифта).
func _wrap(src: String) -> String:
	var f := text_label.get_theme_font(&"font", &"Label")
	if f == null:
		return src
	var scale_k := text_label.get_global_transform_with_canvas().get_scale().x
	var max_w := text_label.size.x * maxf(scale_k, 1.0) - text_label.outline_px
	var out: PackedStringArray = []
	for paragraph in src.split("\n"):
		var line := ""
		for word in paragraph.split(" "):
			var test := word if line == "" else line + " " + word
			if f.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, PixelLabel.px(text_label.font_size_px)).x > max_w and line != "":
				out.append(line)
				line = word
			else:
				line = test
		out.append(line)
	return "\n".join(out)
