class_name SnowField
extends Node3D
## Снег: склеивает симуляцию (SnowSim), рисование (Surface) и снежинки (Air).
## Все точки (pos) и высоты ЛОКАЛЬНЫЕ, относительно шара (узел Globe).
## Поэтому наклон шара на них не влияет. Имена функций не менять без A, B и C.

const RADIUS := 5.0
const MAX_TILT_DEGREES := 25.0
const GRID_SIZE := 48
const START_DEPTH := 0.3
const SIM_STEP := 1.0 / 60.0
const MAX_STEPS_PER_TICK := 2
const RAY_STEP := 0.1
const RAY_TOP := 4.0
const RAY_BOTTOM := -1.2
const WIND_MAX := 0.2 # сила порыва в единицах наклона (0.2 * 0.466 * TILT_GAIN < STATIC_FRICTION: ветер один снег не сдвинет)
const WIND_TURN := 0.15 # рад/с: как быстро поворачивается направление ветра
const WIND_PULSE := 0.9 # рад/с: частота пульсации порывов

var _sim: SnowSim
var _tilt := Vector2.ZERO
var _accumulator := 0.0
var _storm := false
var _wind_time := 0.0 # время с последнего сброса, по нему считается ветер

@onready var _surface: SnowSurface = $Surface
@onready var _air: SnowAir = $Air
@onready var _spray: Node = get_node_or_null("Spray") # брызги, рисует SnowSpray


func _ready() -> void:
	_sim = SnowSim.new(GRID_SIZE, RADIUS)
	_surface.setup(GRID_SIZE, RADIUS)
	_reset([], [])


func _physics_process(delta: float) -> void:
	_accumulator += delta
	var steps := 0
	var changed := false
	while _accumulator >= SIM_STEP and steps < MAX_STEPS_PER_TICK:
		changed = _sim.step(SIM_STEP, _step_tilt()) or changed
		if _storm:
			_wind_time += SIM_STEP
		_accumulator -= SIM_STEP
		steps += 1
	if steps == MAX_STEPS_PER_TICK:
		_accumulator = 0.0 # не успеваем: не копим долг
	if changed:
		_surface.update_surface(_sim.surface)
		_surface.update_flow(_sim.flow)
	if _spray != null:
		_spray.tick(delta, _sim)


## Вызывает Globe при загрузке уровня. Читает группы "snow_wall" и "pit".
func setup(level: Node3D) -> void:
	_tilt = Vector2.ZERO
	_storm = _has_storm(level)
	_air.set_storm(_storm)
	_reset(_boxes(level, "snow_wall"), _boxes(level, "pit"))


## Идёт ли метель (включает уровень группой "storm").
func is_storm() -> bool:
	return _storm


## Вызывает Globe. Каждая ось от -1 до 1.
func set_tilt(tilt: Vector2) -> void:
	_tilt = tilt.clamp(-Vector2.ONE, Vector2.ONE)


## Вызывает Globe. power от 0 до 1.
func shake(power: float) -> void:
	_sim.shake(power)
	_air.burst(power)


## Замораживает снег вокруг точки. Вызывает B, он же считает заряды.
func freeze(pos: Vector3, radius: float) -> void:
	_sim.freeze(pos, radius)
	_surface.update_ground(_sim.ground, _sim.ice)
	_surface.update_surface(_sim.surface)


## Высота поверхности снега (y) в точке.
func get_height(pos: Vector3) -> float:
	return _sim.sample(_sim.surface, pos)


## Read-only accounting for the result screen: current snow and storm additions.
func snow_inventory() -> Vector2:
	return Vector2(_sim.total(), _sim.added_total)


## Толщина снега в точке (рыхлый + лёд). За краем площадки ноль.
func get_depth(pos: Vector3) -> float:
	if not is_inside(pos):
		return 0.0
	return _sim.sample(_sim.depth, pos) + _sim.sample(_sim.ice_thick, pos)


func is_frozen(pos: Vector3) -> bool:
	return is_inside(pos) and _sim.sample(_sim.ice, pos) > 0.5


## Скорость снега (м/с, локально, y = 0) в точке. Ноль вне площадки и на тонком снегу.
func get_flow(pos: Vector3) -> Vector3:
	return _sim.flow_velocity(pos)


## Закрыта ли точка: стена или за краем площадки.
func is_blocked(pos: Vector3) -> bool:
	return _sim.is_blocked(pos)


func is_inside(pos: Vector3) -> bool:
	return Vector2(pos.x, pos.z).length() <= RADIUS


## Точка на снегу под точкой экрана. Если там нет снега, вернёт Vector3.INF.
func screen_to_snow(screen_pos: Vector2) -> Vector3:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return Vector3.INF
	var to_local_space := global_transform.affine_inverse()
	var origin := to_local_space * camera.project_ray_origin(screen_pos)
	var direction := (to_local_space.basis * camera.project_ray_normal(screen_pos)).normalized()
	if direction.y >= -0.001:
		return Vector3.INF
	# идём по лучу сверху вниз, пока не нырнём под поверхность
	var t := maxf(0.0, (RAY_TOP - origin.y) / direction.y)
	var t_end := (RAY_BOTTOM - origin.y) / direction.y
	var prev := t
	while t <= t_end:
		var p := origin + direction * t
		if is_inside(p) and p.y <= get_height(p):
			return _refine(origin, direction, prev, t)
		prev = t
		t += RAY_STEP
	return Vector3.INF


func _refine(origin: Vector3, direction: Vector3, above: float, below: float) -> Vector3:
	for _i in 8:
		var mid := 0.5 * (above + below)
		var p := origin + direction * mid
		if p.y <= get_height(p):
			below = mid
		else:
			above = mid
	var hit := origin + direction * below
	return hit if is_inside(hit) else Vector3.INF


func _reset(walls: Array[Dictionary], pits: Array[Dictionary]) -> void:
	_sim.reset(START_DEPTH, walls, pits)
	_sim.set_storm(_storm)
	_air.clear_burst()
	_accumulator = 0.0
	_wind_time = 0.0
	_surface.update_ground(_sim.ground, _sim.ice)
	_surface.update_surface(_sim.surface)


## Коробки узлов группы внутри уровня, в системе координат снега.
func _boxes(level: Node3D, group: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for node in get_tree().get_nodes_in_group(group):
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or not level.is_ancestor_of(mesh_node) or not mesh_node.mesh is BoxMesh:
			continue
		var size := (mesh_node.mesh as BoxMesh).size
		result.append({
			"to_box": mesh_node.global_transform.affine_inverse() * global_transform,
			"half": size * 0.5,
		})
	return result


func _has_storm(level: Node3D) -> bool:
	for node in get_tree().get_nodes_in_group("storm"):
		if level.is_ancestor_of(node):
			return true
	return false


## Наклон игрока плюс порыв ветра (без случайности, от времени с сброса).
func _step_tilt() -> Vector2:
	if not _storm:
		return _tilt
	var angle := _wind_time * WIND_TURN
	var strength := WIND_MAX * (0.5 + 0.5 * sin(_wind_time * WIND_PULSE))
	return (_tilt + Vector2(cos(angle), sin(angle)) * strength).clamp(-Vector2.ONE, Vector2.ONE)
