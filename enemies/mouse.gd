class_name Mouse
extends Node3D
## Мышь или Мышиный король. Позиция локальная (относительно шара), y это поверхность снега.
## Состояния: WAIT (пауза после старта), RUN, BURIED, LEAP (король), DEFEATED (король побеждён, остальные уходят в норки).
## Тикает его Enemies, сам по себе ничего не считает.

signal buried(mouse: Mouse, count: int)
signal popped(at: Vector3) # всплеск снега: засыпало, выпрыгнул

enum State { WAIT, RUN, BURIED, LEAP, DEFEATED }

const BURY_DEPTH := 0.4 # снега больше этого: засыпает
const KING_BURY_DEPTH := 0.5 # королю нужен снег глубже: он крупный
const BURY_TIME := 0.15
const FREE_DEPTH := 0.35 # снега меньше этого: вылезает
const FREE_TIME := 0.4
const RUN_SPEED := 1.1
const KING_SPEED := 0.9
const FLOW_MIN := 0.8 # м/с: быстрее этот снег уже несёт
const FLOW_GAIN := 0.85
const TUMBLE_RUN := 0.3 # доля своего бега, пока мышь кувыркается
const SEPARATION := 0.4
const KING_UNDER := 10.0 # с король лежит под снегом, потом выпрыгивает
const KING_LIVES := 3
const LEAP_TIME := 0.8
const LEAP_ARC := 1.1
const LEAP_IMMUNE := 3.5
const LEAP_FASTER := 1.12 # во столько раз быстрее после каждого прыжка
const WARN_TIME := 0.8 # с новая мышь стоит на виду, прежде чем побежит
const DIG_MIN := 10.0 # с под снегом, потом мышь сама роет выход
const DIG_MAX := 14.0
const DIG_WARN := 1.2 # с мышь возится под снегом перед выходом
const TUMBLE_BURY := 3.0 # с кувырков подряд: лавина накрыла мышь
const ANGER_AFTER := 15.0 # с непрерывного бега: мышь звереет, чтобы схватка не тянулась вечно
const ANGER_RATE := 0.06 # прибавка скорости за секунду после этого (не больше вдвое)
const DIG_MAX_DEPTH := 0.8 # снега больше этого: сама не выберется

var is_king := false
var state := State.WAIT
var burials := 0 # сколько раз засыпало (у короля это счёт 1, 2, 3)
var catch_radius := 0.45
var dug_out := false # уже выбиралась сама (второй раз сама не выберется)

var _snow: SnowField
var _height := 0.4
var _speed := RUN_SPEED
var _delay := 0.0
var _t := 0.0
var _deep := 0.0
var _calm := 0.0
var _immune := 0.0
var _under_left := 0.0
var _steer := MouseSteer.new()
var _tumbling := false
var _spin := 0.0
var _sink := 0.0
var _hero := Vector3.ZERO
var _leap_t := 0.0
var _leap_from := Vector3.ZERO
var _leap_to := Vector3.ZERO
var _stuck_in_ice := false
var _buried_t := 0.0
var _run_t := 0.0
var _tumble_t := 0.0
var _bury_at := BURY_DEPTH
var _dig_at := 12.0
var _body: Node3D
var _tumbler: Node3D
var _tail: Node3D
var _crown: Node3D
var _anim: AnimationPlayer


## emerge: мышь вылезает из снега и стоит WARN_TIME с на виду (вторая и следующие волны).
func setup(snow: SnowField, king: bool, start: Vector3, emerge := false) -> void:
	_snow = snow
	is_king = king
	_height = MouseModel.height(king)
	_bury_at = KING_BURY_DEPTH if king else BURY_DEPTH
	_speed = KING_SPEED if king else RUN_SPEED
	catch_radius = 0.6 if king else 0.35
	_delay = WARN_TIME if emerge else randf_range(0.5, 1.5)
	_sink = _height if emerge else 0.0
	position = Vector3(start.x, snow.get_height(start), start.z)
	rotation.y = randf() * TAU
	_body = Node3D.new()
	add_child(_body)
	_tumbler = Node3D.new() # вертушка вокруг центра тела
	_tumbler.position.y = _height * 0.4
	_body.add_child(_tumbler)
	var model := MouseModel.build(king)
	model.position.y = -_height * 0.4
	_tumbler.add_child(model)
	_tail = model.find_child("Tail", true, false) as Node3D
	_crown = model.find_child("Crown", true, false) as Node3D
	_anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_play("run")


func is_threat() -> bool:
	return state == State.RUN


## Страшна герою: бежит или уже стоит на виду перед бегом.
func is_scary() -> bool:
	return state == State.RUN or state == State.WAIT


func is_stuck() -> bool: # закопана во льду: не выберется никогда
	return state == State.BURIED and _stuck_in_ice


func is_wriggling() -> bool:
	return state == State.BURIED and not is_king and _buried_t >= _dig_at - DIG_WARN


## Король побеждён или мышей надо убрать: уходим под снег и остаёмся там.
func retire() -> void:
	if state == State.DEFEATED:
		return
	state = State.DEFEATED
	if _crown != null and is_king:
		_crown.reparent(self, true) # корона остаётся лежать на снегу
		_crown.position = Vector3(0.0, 0.05, 0.0)
		_crown.rotation = Vector3(0.3, 0.0, 0.2)
	_play("defeated")


func tick(dt: float, hero: Vector3, others: Array[Mouse]) -> void:
	_t += dt
	_hero = hero
	_immune = maxf(_immune - dt, 0.0)
	match state:
		State.WAIT:
			_delay -= dt
			if _delay <= 0.0:
				state = State.RUN
			_run(dt, others) # стоит, но снег уже может нести
			_watch_depth(dt)
		State.RUN:
			_run(dt, others)
			_watch_depth(dt)
		State.BURIED:
			_under(dt)
		State.LEAP:
			_leap(dt)
	_pose(dt)


func _effective_depth() -> float:
	var depth := _snow.get_depth(position)
	if _snow.is_frozen(position):
		depth += _bury_at # во льду засыпан навсегда
	return depth


func _watch_depth(dt: float) -> void:
	if _immune > 0.0 or _effective_depth() <= _bury_at:
		_deep = 0.0
		return
	_deep += dt
	if _deep >= BURY_TIME:
		_bury()


func _bury() -> void:
	_deep = 0.0
	_calm = 0.0
	_tumbling = false
	_stuck_in_ice = _snow.is_frozen(position)
	burials += 1
	state = State.BURIED
	_under_left = KING_UNDER
	_buried_t = 0.0
	_run_t = 0.0
	_dig_at = randf_range(DIG_MIN, DIG_MAX)
	popped.emit(position)
	_play("buried")
	if is_king and burials >= KING_LIVES:
		retire() # раньше сигнала: слушатель сразу видит, что король побеждён
	buried.emit(self, burials)


func _under(dt: float) -> void:
	if is_king:
		_under_left -= dt
		if _under_left <= 0.0:
			_start_leap()
		return
	var depth := _effective_depth()
	if not _stuck_in_ice and depth < FREE_DEPTH:
		_calm += dt
	else:
		_calm = 0.0
	_buried_t += dt
	var dig := not _stuck_in_ice and not dug_out and _buried_t >= _dig_at and depth <= DIG_MAX_DEPTH
	if _calm >= FREE_TIME or dig:
		dug_out = dug_out or dig
		state = State.RUN
		_play("run")
		popped.emit(position)


func _run(dt: float, others: Array[Mouse]) -> void:
	var to_hero := Vector3(_hero.x - position.x, 0.0, _hero.z - position.z)
	var dir := _steer.direction(_snow, position, to_hero.normalized(), dt) if to_hero.length_squared() > 0.0001 else Vector3.ZERO
	if state == State.RUN:
		_run_t += dt
	var run := dir * _speed * minf(1.0 + maxf(_run_t - ANGER_AFTER, 0.0) * ANGER_RATE, 2.0)
	if state == State.WAIT:
		run = Vector3.ZERO
		dir = Vector3.ZERO
	for other in others:
		if other == self or other.state != State.RUN:
			continue
		var away := Vector3(position.x - other.position.x, 0.0, position.z - other.position.z)
		var gap := away.length()
		if gap > 0.001 and gap < SEPARATION:
			run += away / gap * (SEPARATION - gap) / SEPARATION * _speed
	var flow := _snow.get_flow(position)
	_tumbling = flow.length() > FLOW_MIN
	_tumble_t = _tumble_t + dt if _tumbling else 0.0
	if _tumble_t >= TUMBLE_BURY and not is_king and _immune <= 0.0:
		_tumble_t = 0.0
		_bury()
		return
	if _tumbling:
		run = run * TUMBLE_RUN + flow * FLOW_GAIN
	_move(run * dt)
	if dir != Vector3.ZERO and not _tumbling:
		var want := atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, want, 1.0 - exp(-12.0 * dt))


func _move(step: Vector3) -> void:
	position = MouseSteer.moved(_snow, position, step)


func _start_leap() -> void:
	_leap_from = position
	_leap_to = MouseSteer.landing(_snow, _hero, _leap_from)
	_leap_t = 0.0
	state = State.LEAP
	popped.emit(position)
	_play("run")


func _leap(dt: float) -> void:
	_leap_t = minf(_leap_t + dt / LEAP_TIME, 1.0)
	var flat := _leap_from.lerp(_leap_to, _leap_t)
	position = Vector3(flat.x, _snow.get_height(flat) + sin(PI * _leap_t) * LEAP_ARC, flat.z)
	var away := _leap_to - _leap_from
	if away.length_squared() > 0.01:
		rotation.y = lerp_angle(rotation.y, atan2(-away.x, -away.z), 1.0 - exp(-10.0 * dt))
	if _leap_t >= 1.0:
		state = State.RUN
		_immune = LEAP_IMMUNE
		_speed *= LEAP_FASTER
		popped.emit(position)


func _pose(dt: float) -> void:
	var sink_goal := 0.0
	if state == State.BURIED:
		sink_goal = _height * (0.5 if is_wriggling() else 0.68) # возится: выглядывает
	elif state == State.DEFEATED:
		sink_goal = _height * 1.3
	_sink = move_toward(_sink, sink_goal, dt * _height * 6.0)
	if state != State.LEAP:
		position.y = _snow.get_height(position)
	var hop := 0.0
	if state == State.RUN and not _tumbling:
		hop = absf(sin(_t * 11.0)) * 0.07 * _height / 0.4
	if _tumbling:
		_spin += 13.0 * dt
		hop = 0.05
	else:
		_spin = lerpf(_spin, roundf(_spin / TAU) * TAU, 1.0 - exp(-10.0 * dt))
	_body.position.y = -_sink + hop
	_tumbler.rotation.x = _spin
	if state == State.LEAP:
		_tumbler.rotation.x = -sin(PI * _leap_t) * 0.6
	_tumbler.rotation.z = sin(_t * 38.0) * 0.16 if is_wriggling() else 0.0 # уши и спина трясутся
	if _tail != null and state == State.BURIED:
		_tail.rotation.x = -1.35 + sin(_t * 9.0) * 0.3 # кончик хвоста торчит и дёргается
	elif _tail != null:
		_tail.rotation.x = lerpf(_tail.rotation.x, -0.45, 1.0 - exp(-8.0 * dt))
	if state == State.DEFEATED and _sink >= _height * 1.29 and not is_king:
		visible = false # мышь ушла в норку
	_body.visible = not (state == State.DEFEATED and _sink >= _height * 1.29)


func _play(anim: String) -> void:
	if _anim != null and _anim.has_animation(anim):
		_anim.play(anim)
