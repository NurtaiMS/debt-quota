class_name Sfx
extends RefCounted
## Синтезированные звуки арены (как «вжух» телепорта в teleport_fx.gd — без аудиофайлов).
## Каждый звук генерируется один раз и кэшируется.
##   roar   — рык голема: низкий «пилообразный» рёв с вибрато + рычащий шум, ~2.2с
##   rumble — подземный гул (катсцена, призыв миньонов)
##   whoosh — вспышка огня в жаровне
##   boom   — удар камня о землю (удар кулаком, падение камня)
##   swing  — взмах меча;  hit — попадание по врагу;  hurt — урон по герою
##   pickup — подбор предмета;  coin — звон монет (золото, сундук);  click — кнопка меню
## Музыка меню — Audio/music_loop.wav (tools/gen_music.py), её крутит GameState.
## Птицы в хабе — Audio/hub_birds.wav (tools/gen_ambience.py), их крутит hub.gd.

const RATE := 22050

static var _cache: Dictionary = {}


static func play(host: Node, stream: AudioStream, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	host.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## WAV-петля из файла: включает бесконечный повтор (null, если файла нет).
static func load_loop(path: String) -> AudioStreamWAV:
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStreamWAV
	if stream:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	return stream


## Звук, который не оборвётся вместе с узлом (подбор предмета, смерть врага): играет в корне сцены.
static func play_global(tree: SceneTree, stream: AudioStream, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var host: Node = tree.current_scene if tree.current_scene else tree.root
	play(host, stream, volume_db, pitch)


static func click() -> AudioStreamWAV:
	return _stream(&"click")


static func swing() -> AudioStreamWAV:
	return _stream(&"swing")


static func hit() -> AudioStreamWAV:
	return _stream(&"hit")


static func hurt() -> AudioStreamWAV:
	return _stream(&"hurt")


static func pickup() -> AudioStreamWAV:
	return _stream(&"pickup")


static func coin() -> AudioStreamWAV:
	return _stream(&"coin")


static func roar() -> AudioStreamWAV:
	return _stream(&"roar")


static func rumble() -> AudioStreamWAV:
	return _stream(&"rumble")


static func whoosh() -> AudioStreamWAV:
	return _stream(&"whoosh")


static func boom() -> AudioStreamWAV:
	return _stream(&"boom")


## Сердцебиение: «тук-тук» (герой лежит оглушённый).
static func heartbeat() -> AudioStreamWAV:
	return _stream(&"heartbeat")


## Волочение по камням: шершавый шум с «зернистыми» толчками (героя тащат за ногу).
static func scrape() -> AudioStreamWAV:
	return _stream(&"scrape")


static func _stream(key: StringName) -> AudioStreamWAV:
	if not _cache.has(key):
		var samples: PackedFloat32Array
		match key:
			&"roar":
				samples = _make_roar()
			&"rumble":
				samples = _make_rumble()
			&"whoosh":
				samples = _make_whoosh()
			&"scrape":
				samples = _make_scrape()
			&"heartbeat":
				samples = _make_heartbeat()
			&"click":
				samples = _make_click()
			&"swing":
				samples = _make_swing()
			&"hit":
				samples = _make_hit()
			&"hurt":
				samples = _make_hurt()
			&"pickup":
				samples = _make_pickup()
			&"coin":
				samples = _make_coin()
			_:
				samples = _make_boom()
		_cache[key] = _to_wav(samples)
	return _cache[key]


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav


static func _make_roar() -> PackedFloat32Array:
	var length := 2.2
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph1 := 0.0
	var ph2 := 0.0
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var k := float(i) / n
		# Рёв нарастает, держится и проседает вниз к концу.
		var f := lerpf(95.0, 58.0, k) * (1.0 + 0.06 * sin(k * TAU * 22.0))
		ph1 = fmod(ph1 + f / RATE, 1.0)
		ph2 = fmod(ph2 + f * 1.51 / RATE, 1.0)
		var saw := (ph1 * 2.0 - 1.0) * 0.6 + (ph2 * 2.0 - 1.0) * 0.3
		# «Рык»: шум, промодулированный низкой частотой (дребезг связок).
		var noise := randf_range(-1.0, 1.0)
		lp += (noise - lp) * 0.08
		lp2 += (lp - lp2) * 0.3
		var growl := lp2 * (0.6 + 0.4 * sin(k * TAU * 38.0))
		var env := minf(1.0, k * 7.0) * (1.0 - smoothstep(0.65, 1.0, k))
		var s := (saw * 0.55 + growl * 2.2) * env
		out[i] = tanh(s * 2.2) * 0.55
	return out


static func _make_rumble() -> PackedFloat32Array:
	var length := 1.4
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var ph := 0.0
	for i in n:
		var k := float(i) / n
		lp += (randf_range(-1.0, 1.0) - lp) * 0.02
		ph += TAU * lerpf(42.0, 34.0, k) / RATE
		var env := sin(k * PI)
		out[i] = (lp * 3.0 + sin(ph) * 0.35) * env * 0.6
	return out


static func _make_whoosh() -> PackedFloat32Array:
	var length := 0.55
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var k := float(i) / n
		var cutoff := lerpf(0.04, 0.35, sqrt(k)) * (1.0 - k * 0.6)
		lp += (randf_range(-1.0, 1.0) - lp) * cutoff
		var crackle := randf_range(-1.0, 1.0) * 0.4 if randf() < 0.004 else 0.0
		var env := minf(1.0, k * 12.0) * (1.0 - k)
		out[i] = (lp * 1.2 + crackle) * env * 0.7
	return out


static func _make_boom() -> PackedFloat32Array:
	var length := 0.45
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var k := float(i) / n
		ph += TAU * lerpf(90.0, 38.0, sqrt(k)) / RATE
		lp += (randf_range(-1.0, 1.0) - lp) * lerpf(0.5, 0.05, k)
		var env := pow(1.0 - k, 2.2)
		out[i] = tanh((sin(ph) * 0.9 + lp * 0.8) * env * 1.8) * 0.7
	return out


static func _make_scrape() -> PackedFloat32Array:
	var length := 0.55
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var k := float(i) / n
		var noise := randf_range(-1.0, 1.0)
		lp += (noise - lp) * 0.35
		hp = lp - hp * 0.6
		# Камешки под телом: редкие щелчки.
		var grit := randf_range(-1.0, 1.0) * 0.8 if randf() < 0.01 else 0.0
		var env := sin(k * PI) * (0.6 + 0.4 * sin(k * TAU * 9.0))
		out[i] = (hp * 0.5 + grit) * env * 0.55
	return out


static func _make_heartbeat() -> PackedFloat32Array:
	var length := 0.7
	var n := int(RATE * length)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for beat: Array in [[0.0, 1.0], [0.2, 0.7]]:
			var dt: float = t - float(beat[0])
			if dt >= 0.0 and dt < 0.25:
				var f := lerpf(70.0, 42.0, dt / 0.25)
				s += sin(TAU * f * dt) * exp(-dt * 22.0) * float(beat[1])
		out[i] = tanh(s * 2.5) * 0.8
	return out


## Взмах: короткий шумовой «вжик», полоса частот уезжает вверх.
static func _make_swing() -> PackedFloat32Array:
	var n := int(RATE * 0.16)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var prev := 0.0
	for i in n:
		var k := float(i) / n
		lp += (randf_range(-1.0, 1.0) - lp) * lerpf(0.08, 0.5, k)
		var hp := lp - prev
		prev = lp
		out[i] = (lp * 0.6 + hp * 1.4) * sin(k * PI) * 0.5
	return out


## Попадание: глухой удар + щелчок по «мясу» (плотный шум с быстрым спадом).
static func _make_hit() -> PackedFloat32Array:
	var n := int(RATE * 0.14)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var k := float(i) / n
		ph += TAU * lerpf(220.0, 70.0, k) / RATE
		lp += (randf_range(-1.0, 1.0) - lp) * 0.4
		var env := pow(1.0 - k, 3.0)
		var click := randf_range(-1.0, 1.0) * (1.0 if i < 120 else 0.0)
		out[i] = tanh((sin(ph) * 0.9 + lp * 0.7 + click * 0.5) * env * 2.2) * 0.6
	return out


## Урон по герою: ниже и длиннее, с «хрустом».
static func _make_hurt() -> PackedFloat32Array:
	var n := int(RATE * 0.25)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var ph2 := 0.0
	for i in n:
		var k := float(i) / n
		ph += TAU * lerpf(160.0, 60.0, sqrt(k)) / RATE
		ph2 += TAU * lerpf(330.0, 120.0, k) / RATE
		var env := pow(1.0 - k, 2.0)
		var crush := signf(sin(ph2)) * 0.25
		out[i] = tanh((sin(ph) + crush + randf_range(-0.3, 0.3)) * env * 1.8) * 0.55
	return out


## Подбор: два коротких тона вверх (квинта), мягкая «квадратная» волна.
static func _make_pickup() -> PackedFloat32Array:
	var n := int(RATE * 0.16)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var k := float(i) / n
		var f := 660.0 if k < 0.45 else 990.0
		ph += f / RATE
		var sq := 1.0 if fmod(ph, 1.0) < 0.5 else -1.0
		var env := (1.0 - fmod(k, 0.45) / 0.45 * 0.6) * (1.0 - k * 0.5)
		out[i] = sq * env * 0.16
	return out


## Монеты: яркий звон — два высоких тона с металлическим призвуком.
static func _make_coin() -> PackedFloat32Array:
	var n := int(RATE * 0.35)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for note: Array in [[0.0, 1318.5], [0.07, 1975.5]]:
			var dt: float = t - float(note[0])
			if dt >= 0.0:
				var f: float = note[1]
				s += (sin(TAU * f * dt) + 0.35 * sin(TAU * f * 2.76 * dt)) * exp(-dt * 11.0)
		out[i] = s * 0.22
	return out


## Кнопка меню: короткий «тук» деревянной клавиши + светлый щелчок сверху.
static func _make_click() -> PackedFloat32Array:
	var n := int(RATE * 0.09)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var ph2 := 0.0
	for i in n:
		var k := float(i) / n
		ph += TAU * lerpf(420.0, 260.0, k) / RATE
		ph2 += 1500.0 / RATE
		var body := sin(ph) * pow(1.0 - k, 4.0)
		var tick := (1.0 if fmod(ph2, 1.0) < 0.5 else -1.0) * exp(-k * 40.0) * 0.35
		out[i] = tanh((body + tick) * 1.6) * 0.5
	return out
