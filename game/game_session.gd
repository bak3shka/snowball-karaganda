class_name GameSession
extends Node3D
## Логика уровня для Щелкунчика (узел Postman).
## Все позиции локальные относительно шара (position, не global_position).
## Функции start и stop вызывает main, их имена и узел Postman не меняем.

const WALK_SPEED := 0.21 # ~30 с на двор (6.3 м) и ~35 с на парк
const GOAL_REACH_DIST := 0.14
const ICE_CHARGES := 3
const ICE_RADIUS := 0.8

const WALL_PROBE := 0.36
const CLIFF_PROBE := 0.32
const CLIFF_DROP := 0.22
const PIT_FLOOR_LIMIT := -0.06
const FALL_HEIGHT := -0.22
const CLIFF_PATIENCE := 3.0 # секунд ждёт перед обрывом, затем может оступиться

const FLOW_SLIDE_MIN := 0.75
const FLOW_SLIDE_GAIN := 0.20

const BURY_HEIGHT := 0.58 # выше этого (обычный слой 0.3, буран 0.38) начинает засыпать
const FREE_HEIGHT := 0.48 # ниже этого откапывается / спасён встряской
const BURY_DELAY := 1.8 # секунд задержки, чтобы игрок успел спасти встряской
const BURIAL_SLOWDOWN := 0.35
const BURY_SINK_MAX := 0.45

const FALL_GRAVITY := 12.0
const FALL_DURATION := 0.45
const TURN_SPEED := 10.0

const STEER_ANGLES_DEG := [0.0, 25.0, -25.0, 50.0, -50.0, 75.0, -75.0]
const NUTCRACKER_SCENE := "res://art/nutcracker_model.tscn"
const RouteChoice := preload("res://game/route_choice.gd")

var _snow: SnowField
var _goal := Vector3.ZERO
var _route_choice: RouteChoice
var _time := 0.0
var _gifts := 0
var _ice := 0
var _running := false
var _state := ""

var _cliff_wait := 0.0
var _step_off_cliff := false
var _bury_timer := 0.0
var _falling := false
var _fall_timer := 0.0
var _fall_vel := 0.0

@onready var _postman: Node3D = $Postman


func elapsed_time() -> float:
	return _time


func _ready() -> void:
	_setup_model()
	Events.ice_requested.connect(_on_ice_requested)
	Events.level_lost.connect(_on_external_level_lost)
	Events.level_won.connect(_on_external_level_won)
	stop()


func start(level: Node3D, snow: SnowField) -> void:
	_snow = snow
	_goal = (level.get_node("Goal") as Node3D).position
	var layout := level.get_node_or_null("Routes") as Node3D
	_route_choice = RouteChoice.new(level, layout, _goal) if layout != null else null
	var start_pos := (level.get_node("Start") as Node3D).position
	_postman.position = Vector3(start_pos.x, _snow.get_height(start_pos), start_pos.z)
	_postman.rotation = Vector3.ZERO
	_postman.visible = true

	_time = 0.0
	_gifts = 0
	_ice = ICE_CHARGES
	_cliff_wait = 0.0
	_step_off_cliff = false
	_bury_timer = 0.0
	_falling = false
	_fall_timer = 0.0
	_fall_vel = 0.0
	_state = ""
	_running = true

	var to_goal := Vector2(_goal.x - start_pos.x, _goal.z - start_pos.z)
	if to_goal.length() > 0.001:
		_postman.rotation.y = atan2(-to_goal.x, -to_goal.y)

	Events.warmth_changed.emit(1.0)
	Events.ice_changed.emit(_ice)
	Events.gift_collected.emit(_gifts)
	_emit_state("walk")


func stop() -> void:
	_running = false
	_falling = false
	_route_choice = null
	_postman.visible = false


## Время и проверка засыпания идут в _process, чтобы не замирали во время паузы страха (set_physics_process(false)).
func _process(delta: float) -> void:
	if not _running or _snow == null:
		return
	_time += delta

	if _falling:
		_tick_fall(delta)
		return

	_tick_buried(delta)
	_sync_standing_height()


## Ходьба считается в _physics_process: так A может останавливать героя, когда рядом мыши.
func _physics_process(delta: float) -> void:
	if not _running or _falling or _snow == null:
		return

	var pos := _postman.position
	var target := _goal
	if _route_choice != null:
		target = _route_choice.target(pos, _snow, PIT_FLOOR_LIMIT, CLIFF_DROP)
	if target == Vector3.INF:
		_apply_flow_slide(delta)
		_sync_standing_height()
		if not _falling and _bury_timer <= 0.25:
			_emit_state("idle")
		return
	var to_target := Vector2(target.x - pos.x, target.z - pos.z)
	if target == _goal and to_target.length() <= GOAL_REACH_DIST:
		_postman.position = Vector3(_goal.x, _snow.get_height(_goal), _goal.z)
		_win()
		return

	var desired_dir := Vector3(to_target.x, 0.0, to_target.y).normalized()
	var move_dir := _pick_move_dir(pos, desired_dir)
	if move_dir == Vector3.ZERO:
		_apply_flow_slide(delta)
		_sync_standing_height()
		if _bury_timer <= 0.25:
			_emit_state("idle")
		return

	_face_direction(move_dir, delta)

	if _is_cliff_ahead(pos, move_dir):
		if not _step_off_cliff:
			_cliff_wait += delta
			_apply_flow_slide(delta)
			_sync_standing_height()
			if _cliff_wait >= CLIFF_PATIENCE:
				_step_off_cliff = true
			else:
				if _bury_timer <= 0.25:
					_emit_state("idle")
				return
	else:
		_cliff_wait = maxf(_cliff_wait - delta * 0.5, 0.0)
		if _cliff_wait == 0.0:
			_step_off_cliff = false

	var speed := WALK_SPEED * (BURIAL_SLOWDOWN if _bury_timer > 0.0 else 1.0)
	var next := pos + move_dir * speed * delta
	next += _flow_offset(pos, delta)

	var ground_h := _snow.get_height(next)
	if not _snow.is_inside(next) or ground_h < FALL_HEIGHT:
		_postman.position = Vector3(next.x, pos.y, next.z)
		_start_fall()
		return

	var sink := (_bury_timer / BURY_DELAY) * BURY_SINK_MAX
	_postman.position = Vector3(next.x, ground_h - sink, next.z)
	if _bury_timer <= 0.25:
		_emit_state("walk")


func _tick_buried(delta: float) -> void:
	var pos := _postman.position
	var height := _snow.get_height(pos)
	var depth := _snow.get_depth(pos)
	var buried_now := not _snow.is_frozen(pos) and height >= BURY_HEIGHT and depth >= BURY_HEIGHT
	if buried_now:
		_bury_timer += delta
		if _bury_timer > 0.25:
			_emit_state("scared")
		if _bury_timer >= BURY_DELAY:
			_lose("buried")
	elif height <= FREE_HEIGHT or _snow.is_frozen(pos):
		_bury_timer = maxf(_bury_timer - delta * 2.0, 0.0)


func _tick_fall(delta: float) -> void:
	_fall_timer += delta
	_fall_vel += FALL_GRAVITY * delta
	_postman.position.y -= _fall_vel * delta
	_postman.rotation.x = lerpf(_postman.rotation.x, -0.8, 1.0 - exp(-8.0 * delta))
	if _fall_timer >= FALL_DURATION:
		_lose("fall")


func _start_fall() -> void:
	if _falling or not _running:
		return
	_falling = true
	_fall_timer = 0.0
	_fall_vel = 1.5
	_emit_state("fall")


func _apply_flow_slide(delta: float) -> void:
	var slide := _flow_offset(_postman.position, delta)
	if slide == Vector3.ZERO:
		return
	var next := _postman.position + slide
	if _snow.is_blocked(next):
		return
	_postman.position = Vector3(next.x, _postman.position.y, next.z)
	if not _snow.is_inside(next) or _snow.get_height(next) < FALL_HEIGHT:
		_start_fall()


func _flow_offset(pos: Vector3, delta: float) -> Vector3:
	var flow := _snow.get_flow(pos)
	var speed := Vector2(flow.x, flow.z).length()
	if speed < FLOW_SLIDE_MIN:
		return Vector3.ZERO
	return Vector3(flow.x, 0.0, flow.z) * FLOW_SLIDE_GAIN * delta


func _sync_standing_height() -> void:
	if _falling:
		return
	var h := _snow.get_height(_postman.position)
	if not _snow.is_inside(_postman.position) or h < FALL_HEIGHT:
		_start_fall()
		return
	var sink := (_bury_timer / BURY_DELAY) * BURY_SINK_MAX
	_postman.position.y = h - sink


func _is_cliff_ahead(pos: Vector3, move_dir: Vector3) -> bool:
	var probe := pos + move_dir * CLIFF_PROBE
	if not _snow.is_inside(probe):
		return true
	var current_h := _snow.get_height(pos)
	var ahead_h := _snow.get_height(probe)
	return ahead_h < PIT_FLOOR_LIMIT or ahead_h < current_h - CLIFF_DROP


func _pick_move_dir(pos: Vector3, desired_dir: Vector3) -> Vector3:
	for angle_deg: float in STEER_ANGLES_DEG:
		var cand := desired_dir.rotated(Vector3.UP, deg_to_rad(angle_deg))
		if not _snow.is_blocked(pos + cand * WALL_PROBE):
			return cand
	return Vector3.ZERO


func _face_direction(dir: Vector3, delta: float) -> void:
	var target_yaw := atan2(-dir.x, -dir.z)
	_postman.rotation.y = lerp_angle(_postman.rotation.y, target_yaw, 1.0 - exp(-TURN_SPEED * delta))


func _win() -> void:
	if not _running:
		return
	_running = false
	_emit_state("win")
	Events.level_won.emit(_time, _gifts)


func _lose(reason: String) -> void:
	if not _running:
		return
	_running = false
	_falling = false
	_emit_state(reason)
	Events.level_lost.emit(reason)


func _emit_state(next_state: String) -> void:
	if next_state == _state:
		return
	_state = next_state
	Events.postman_state_changed.emit(_state)


func _on_external_level_lost(_reason: String) -> void:
	if _running:
		_running = false
		_falling = false


func _on_external_level_won(_time: float, _gifts_count: int) -> void:
	if _running:
		_running = false
		_falling = false


func _on_ice_requested(screen_pos: Vector2) -> void:
	if not _running or _ice <= 0:
		return
	var point := _snow.screen_to_snow(screen_pos)
	if point == Vector3.INF:
		return
	_snow.freeze(point, ICE_RADIUS)
	_ice -= 1
	Events.ice_changed.emit(_ice)


func _setup_model() -> void:
	if not ResourceLoader.exists(NUTCRACKER_SCENE):
		return
	var stub := _postman.get_node_or_null("StubMesh")
	if stub != null:
		stub.queue_free()
	var model := (load(NUTCRACKER_SCENE) as PackedScene).instantiate()
	_postman.add_child(model)
