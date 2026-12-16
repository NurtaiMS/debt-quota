extends "res://enemy.gd"
## Каменный Голем — босс арены (golem_arena.tscn). ИИ на базе enemy.gd, но со своим боем:
##  * Удар — кулак о землю, из него по земле в сторону героя бегут каменные шипы (кадры 10-16
##    анимации attack). Перед ударом на полу горит красная полоса-предупреждение: уйди с линии.
##  * Голем не стоит «впритык»: он встаёт на одну линию с героем (по Y) и бьёт издалека.
##  * Обычные удары его не сбивают; каждые STAGGER_SHARE от макс. HP он ненадолго оглушён.
##  * Фаза 2 (HP <= 50%): рык (неуязвим), краснеет, ходит и бьёт быстрее. Арена в ответ
##    призывает миньонов и обрушивает камни с потолка (сигнал phase_started).
## Пока active = false (катсцена), голем спит грудой камней и не получает урон.
## Анимации: idle, walk, attack, hurt, death, roar (ROAR.png: присед -> корпус назад, пасть
## открыта, в груди разгорается каменное сердце), rise (груда камней собирается в голема),
## rubble (спящая груда).

signal health_changed(hp: int, max_hp: int)
signal phase_started(phase: int)
## Кулак ударил о землю (тряска камеры и пыль на арене).
signal slammed(at: Vector2)
signal roar_finished

const SPIKE_LENGTH := 300.0
const SPIKE_HALF_WIDTH := 36.0
const SPIKE_FIRST_FRAME := 10      # кулак касается земли
const SPIKE_FULL_FRAME := 13       # шипы добежали до конца
const SPIKE_LAST_FRAME := 16       # после — шипы осыпаются, урона нет
## Насколько герой может стоять выше/ниже линии, чтобы голем начал удар.
const ALIGN_TOLERANCE := 40.0
const STAGGER_SHARE := 0.2
const ENRAGE_TINT := Color(1.25, 0.82, 0.72)

## false — статуя (катсцена). Будит арена через wake().
var active: bool = false
var phase: int = 1
## Слой пола арены для предупреждения об ударе (под персонажами). По умолчанию — родитель.
var fx_layer: Node2D

var _dir: float = -1.0
var _slam_done: bool = false
var _stagger_acc: int = 0
var _roaring: bool = false
var _tint: Color = Color.WHITE
var _base_speed: float
var _telegraph: _Telegraph


func _ready() -> void:
	super()
	_base_speed = speed
	# Своя большая полоса HP в HUD арены — маленькая под ногами не нужна.
	if _hp_bar:
		_hp_bar.queue_free()
		_hp_bar = null
	_telegraph = _Telegraph.new()
	_telegraph.length = SPIKE_LENGTH
	_telegraph.half_width = SPIKE_HALF_WIDTH
	var layer := fx_layer if fx_layer else get_parent()
	layer.add_child.call_deferred(_telegraph)


func _exit_tree() -> void:
	if is_instance_valid(_telegraph):
		_telegraph.queue_free()


## Конец катсцены: бой начинается.
func wake() -> void:
	active = true
	_cooldown = 0.8
	state = State.CHASE
	health_changed.emit(hp, max_hp)


## Спит грудой камней (катсцена до пробуждения).
func sleep_as_rubble() -> void:
	_roaring = true
	_play(&"rubble", true)


## Пробуждение: груда камней собирается в голема. Возвращает длительность.
func rise() -> float:
	_roaring = true
	_play(&"rise", true)
	return _anim_length(&"rise")


## Рык (катсцена и переход в фазу 2). Возвращает длительность анимации.
func roar() -> float:
	_roaring = true
	velocity = Vector2.ZERO
	_hide_telegraph()
	_play(&"roar", true)
	return _anim_length(&"roar") / maxf(animated_sprite.speed_scale, 0.01)


func is_roaring() -> bool:
	return _roaring


# --- Цикл ------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not active or _roaring:
		velocity = Vector2.ZERO
		_update_telegraph()
		return
	super(delta)
	_update_telegraph()


func _process_chase() -> void:
	if not _target_valid():
		state = State.IDLE
		velocity = knockback
		_play(anim_idle)
		return
	state = State.CHASE
	var feet := get_feet_position()
	var t := _target_feet()
	var d := t - feet
	if absf(d.y) <= ALIGN_TOLERANCE and absf(d.x) <= SPIKE_LENGTH - 30.0:
		_face(d.x)
		velocity = knockback
		if _cooldown <= 0.0:
			_start_attack()
		else:
			_play(anim_idle)
		return
	# Встаём на одну линию с героем, на удобной для удара дистанции.
	var side := -1.0 if d.x < 0.0 else 1.0
	var want := Vector2(t.x - side * minf(absf(d.x), SPIKE_LENGTH * 0.55), t.y)
	var to := want - feet
	_face(d.x)
	if to.length() < 6.0:
		velocity = knockback
		_play(anim_idle)
		return
	velocity = to.normalized() * speed + knockback
	_play(anim_run)


func _start_attack() -> void:
	var d := _target_feet() - get_feet_position()
	_dir = -1.0 if d.x < 0.0 else 1.0
	_face(_dir)
	_slam_done = false
	super()


func _process_attack() -> void:
	if animated_sprite.animation != anim_attack:
		return
	var f := animated_sprite.frame
	if f >= SPIKE_FIRST_FRAME and not _slam_done:
		_slam_done = true
		slammed.emit(get_feet_position() + Vector2(_dir * 50.0, 0))
	if _hit_applied or f < SPIKE_FIRST_FRAME or f > SPIKE_LAST_FRAME or not _target_valid():
		return
	var grow := float(f - SPIKE_FIRST_FRAME + 1) / float(SPIKE_FULL_FRAME - SPIKE_FIRST_FRAME + 1)
	var reach := SPIKE_LENGTH * clampf(grow, 0.0, 1.0)
	var rel := _target_feet() - get_feet_position()
	var along := rel.x * _dir
	if along > -50.0 and along < reach and absf(rel.y) < SPIKE_HALF_WIDTH:
		_hit_applied = true
		if target.has_method("take_damage"):
			target.take_damage(attack_damage, get_feet_position())


func _on_animation_finished() -> void:
	if animated_sprite.animation == &"rise":
		_play(anim_idle)
		return
	if animated_sprite.animation == &"roar":
		_roaring = false
		if state != State.DEAD:
			state = State.CHASE
			_play(anim_idle)
		roar_finished.emit()
		return
	super()


# --- Предупреждение об ударе -----------------------------------------------------------

func _update_telegraph() -> void:
	if not is_instance_valid(_telegraph) or not _telegraph.is_inside_tree():
		return
	var attacking := state == State.ATTACK and animated_sprite.animation == anim_attack
	if not attacking or animated_sprite.frame > SPIKE_LAST_FRAME:
		_hide_telegraph()
		return
	_telegraph.global_position = get_feet_position()
	_telegraph.dir = _dir
	_telegraph.charge = clampf(float(animated_sprite.frame) / SPIKE_FIRST_FRAME, 0.0, 1.0)
	_telegraph.striking = animated_sprite.frame >= SPIKE_FIRST_FRAME
	_telegraph.alpha = 1.0
	_telegraph.queue_redraw()


func _hide_telegraph() -> void:
	if is_instance_valid(_telegraph) and _telegraph.alpha > 0.0:
		_telegraph.alpha = 0.0
		_telegraph.queue_redraw()


# --- Урон, фазы, смерть ----------------------------------------------------------------

func take_damage(amount: int, from_pos: Vector2 = Vector2.ZERO) -> void:
	if state == State.DEAD or not active:
		return
	if _roaring:
		# Во время рыка камень не пробить — только искра.
		_flash(Color(1.6, 1.6, 1.6))
		return
	hp = maxi(0, hp - amount)
	health_changed.emit(hp, max_hp)
	_flash_hit()
	if hp <= 0:
		_die()
		return
	if phase == 1 and hp * 2 <= max_hp:
		_enter_phase_2()
		return
	_stagger_acc += amount
	if _stagger_acc >= maxi(1, int(max_hp * STAGGER_SHARE)) and state != State.ATTACK:
		_stagger_acc = 0
		state = State.HURT
		_hurt_timer = _anim_length(anim_hit) / maxf(animated_sprite.speed_scale, 0.01)
		_play(anim_hit, true)
		if from_pos != Vector2.ZERO:
			knockback = (get_feet_position() - from_pos).normalized() * 140.0


func _enter_phase_2() -> void:
	phase = 2
	_stagger_acc = 0
	state = State.IDLE
	speed = _base_speed * 1.45
	attack_cooldown *= 0.55
	_tint = ENRAGE_TINT
	roar()
	# Ярость: ходит и бьёт быстрее (после рыка).
	roar_finished.connect(_on_enrage_roar_done, CONNECT_ONE_SHOT)
	phase_started.emit(2)


func _on_enrage_roar_done() -> void:
	animated_sprite.speed_scale = 1.3


func _flash_hit() -> void:
	_flash(Color(1.0, 0.35, 0.3))


func _flash(c: Color) -> void:
	if _flash_tween:
		_flash_tween.kill()
	animated_sprite.modulate = c
	_flash_tween = create_tween()
	_flash_tween.tween_property(animated_sprite, "modulate", _tint, 0.2)


func _die() -> void:
	_roaring = false
	_hide_telegraph()
	animated_sprite.speed_scale = 1.0
	health_changed.emit(0, max_hp)
	super()


# =======================================================================================
## Красная полоса на полу — куда побегут шипы. Наливается за время замаха,
## в момент удара вспыхивает и гаснет.
class _Telegraph extends Node2D:
	var length: float = 300.0
	var half_width: float = 36.0
	var dir: float = -1.0
	var charge: float = 0.0
	var striking: bool = false
	var alpha: float = 0.0

	func _draw() -> void:
		if alpha <= 0.0:
			return
		var x0 := -40.0 if dir > 0.0 else -length
		var w := length + 40.0
		var r := Rect2(x0, -half_width, w, half_width * 2.0)
		if dir < 0.0:
			r.position.x = -length
			r.size.x = length + 40.0
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.02)
		var base := Color(0.9, 0.12, 0.08, (0.14 + 0.1 * pulse) * alpha)
		draw_rect(r, base)
		# Заливка «бежит» от голема к концу полосы по мере замаха.
		var fill := r
		fill.size.x = r.size.x * charge
		if dir < 0.0:
			fill.position.x = r.end.x - fill.size.x
		draw_rect(fill, Color(1.0, 0.25, 0.1, (0.22 if not striking else 0.5) * alpha))
		var edge := Color(1.0, 0.35, 0.2, 0.85 * alpha)
		draw_rect(r, edge, false, 2.0)
		# Шевроны-стрелки по направлению удара.
		var n := int(length / 48.0)
		for i in n:
			var cx := dir * (30.0 + i * 48.0)
			var k := clampf(charge * n - i, 0.0, 1.0)
			var c := Color(1.0, 0.8, 0.4, 0.75 * k * alpha)
			draw_line(Vector2(cx - dir * 8.0, -10), Vector2(cx + dir * 4.0, 0), c, 3.0)
			draw_line(Vector2(cx + dir * 4.0, 0), Vector2(cx - dir * 8.0, 10), c, 3.0)
