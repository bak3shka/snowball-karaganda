class_name Globe
extends Node3D
## Шар. Всё, что внутри (снег, уровень, почтальон), наклоняется вместе с ним.
## Поворачивает шар только этот скрипт.

signal shake_accepted

const TILT_SMOOTHNESS := 16.0
const JOLT_HZ := 10.0 # частота тряски шара
const JOLT_TAU := 0.13 # за столько секунд размах падает в e раз (за 0.45 с почти замирает)
const JOLT_MOVE := 0.25 # м: размах по высоте при полной силе
const JOLT_SIDE := 0.12 # м: размах вбок
const JOLT_ROLL := 5.0 # градусов крена
const JOLT_PITCH := 2.5 # градусов наклона вперёд-назад
const JOLT_LIMIT := 1.6 # до скольких «полных» встрясок копится размах
const JOLT_EPS := 0.0005 # меньше этого шар считаем стоящим точно на месте
const SHAKE_COOLDOWN := 5.0 # с между принятыми встряхами
const WOBBLE_POWER := 0.12 # лёгкая дрожь, если шар ещё не готов
const WOBBLE_GAP := 0.5 # дрожь не чаще, чем раз в столько секунд

var _target_tilt := Vector2.ZERO
var _tilt := Vector2.ZERO
var _level: Node3D
var _rest_position := Vector3.ZERO
var _jolt_pos := Vector3.ZERO # смещение от тряски и его скорость
var _jolt_pos_v := Vector3.ZERO
var _jolt_rot := Vector3.ZERO # поворот от тряски (x: вперёд-назад, z: крен), радианы
var _jolt_rot_v := Vector3.ZERO
var _jolt_count := 0
var _shake_wait := 0.0 # сколько ещё шар не принимает встряску
var _wobble_wait := 0.0
var _controls_enabled := true

@onready var snow: SnowField = $SnowField


func _ready() -> void:
	Events.tilt_changed.connect(_on_tilt_changed)
	_rest_position = position
	Events.shake_requested.connect(_on_shake_requested)


func _process(delta: float) -> void:
	_shake_wait = maxf(_shake_wait - delta, 0.0)
	_wobble_wait = maxf(_wobble_wait - delta, 0.0)
	_tilt = _tilt.lerp(_target_tilt, 1.0 - exp(-TILT_SMOOTHNESS * delta))
	_update_jolt(delta)
	snow.set_tilt(_tilt) # снегу идёт чистый наклон, тряска только для глаз


func load_level(scene: PackedScene) -> Node3D:
	clear_level()
	_level = scene.instantiate()
	add_child(_level)
	snow.setup(_level)
	return _level


func clear_level() -> void:
	_target_tilt = Vector2.ZERO
	_tilt = Vector2.ZERO
	_reset_jolt()
	_shake_wait = 0.0
	_wobble_wait = 0.0
	if _level == null:
		return
	remove_child(_level)
	_level.queue_free()
	_level = null


func set_controls_enabled(enabled: bool) -> void:
	_controls_enabled = enabled
	if not enabled:
		_target_tilt = Vector2.ZERO


func _on_tilt_changed(tilt: Vector2) -> void:
	if _controls_enabled:
		_target_tilt = tilt.clamp(-Vector2.ONE, Vector2.ONE)


## Через сколько секунд шар снова примет встряску (для индикатора). 0: готов.
func shake_ready_in() -> float:
	return _shake_wait


func _on_shake_requested(power: float) -> void:
	if not _controls_enabled:
		return
	var p := clampf(power, 0.0, 1.0)
	if _shake_wait > 0.0:
		# не готов: снегу ничего, только дрожь, чтобы игрок понял
		if _wobble_wait <= 0.0:
			_wobble_wait = WOBBLE_GAP
			_add_jolt(p * WOBBLE_POWER)
			_apply_transform()
		return
	_shake_wait = SHAKE_COOLDOWN
	snow.shake(power)
	_add_jolt(p)
	_apply_transform()
	shake_accepted.emit()


## Толчок: добавляет скорость затухающим колебаниям, поэтому повторные встряски складываются плавно.
func _add_jolt(power: float) -> void:
	_jolt_count += 1
	var angle := float(_jolt_count) * 2.399963 # золотой угол: направление каждый раз новое
	var omega := TAU * JOLT_HZ
	var side := Vector3(cos(angle), 0.0, sin(angle)) * JOLT_SIDE
	_jolt_pos_v += (Vector3(0.0, JOLT_MOVE, 0.0) + side) * power * omega
	_jolt_pos_v = _jolt_pos_v.limit_length(JOLT_MOVE * JOLT_LIMIT * omega)
	var roll := deg_to_rad(JOLT_ROLL) * (1.0 if _jolt_count % 2 == 0 else -1.0)
	var pitch := deg_to_rad(JOLT_PITCH) * sin(angle)
	_jolt_rot_v += Vector3(pitch, 0.0, roll) * power * omega
	var rot_cap := deg_to_rad(JOLT_ROLL) * JOLT_LIMIT * omega
	_jolt_rot_v = _jolt_rot_v.limit_length(rot_cap)


## Точное решение затухающей пружины: не зависит от длины кадра.
func _update_jolt(delta: float) -> void:
	if _jolt_pos_v != Vector3.ZERO or _jolt_pos != Vector3.ZERO or _jolt_rot_v != Vector3.ZERO or _jolt_rot != Vector3.ZERO:
		var a := 1.0 / JOLT_TAU
		var wd := TAU * JOLT_HZ
		var decay := exp(-a * delta)
		var c := cos(wd * delta)
		var s := sin(wd * delta)
		var pos := _spring(_jolt_pos, _jolt_pos_v, a, wd, decay, c, s)
		var rot := _spring(_jolt_rot, _jolt_rot_v, a, wd, decay, c, s)
		_jolt_pos = pos[0]
		_jolt_pos_v = pos[1]
		_jolt_rot = rot[0]
		_jolt_rot_v = rot[1]
		if _jolt_pos.length() + _jolt_pos_v.length() / wd < JOLT_EPS and _jolt_rot.length() + _jolt_rot_v.length() / wd < JOLT_EPS:
			_reset_jolt()
	_apply_transform()


func _spring(x: Vector3, v: Vector3, a: float, wd: float, decay: float, c: float, s: float) -> Array[Vector3]:
	var b := (v + a * x) / wd
	var nx := decay * (x * c + b * s)
	var nv := decay * ((wd * b - a * x) * c + (-a * b - wd * x) * s)
	return [nx, nv]


func _apply_transform() -> void:
	var max_angle := deg_to_rad(SnowField.MAX_TILT_DEGREES)
	rotation = Vector3(_tilt.y * max_angle, 0.0, -_tilt.x * max_angle) + _jolt_rot
	position = _rest_position + _jolt_pos


func _reset_jolt() -> void:
	_jolt_pos = Vector3.ZERO
	_jolt_pos_v = Vector3.ZERO
	_jolt_rot = Vector3.ZERO
	_jolt_rot_v = Vector3.ZERO
	_apply_transform()
