class_name SnowAir
extends Node3D
## Снежинки в воздухе внутри шара: снегопад и вихрь после тряски.
## Обе системы в локальных координатах шара, поэтому наклон их не теряет.
## Важно: emission_points работают только при emission_shape = POINTS,
## иначе частицы рождаются в шаре радиуса 1 вокруг центра (так было раньше).

const TOP_Y := 4.0           # высота, с которой падает тихий снег
const SPAWN_RADIUS := 4.3    # зона появления: почти вся площадка
const GLASS_RADIUS := 5.075  # совпадает с art/globe_shell.tscn
const GLASS_HEIGHT := 4.5
const GLASS_BASE_Y := -0.18
const STORM_DIR := Vector3(0.9, -1.0, 0.3)  # косой снос метели
const STORM_SPEED := 4.0     # м/с вдоль направления
const STREAK_WIDTH := 0.09
const STREAK_LENGTH := 0.6
const VIEW_DIR := Vector3(0.0, -0.695, -0.719)  # куда смотрит камера main.tscn
const POINT_COUNT := 384
const CALM_AMOUNT := 110
const STORM_AMOUNT := 200
const LOW_CALM_AMOUNT := 40
const LOW_STORM_AMOUNT := 75
const LOW_BURST_FLAKES := 420
const BURST_SHADER := preload("res://snow/snow_burst.gdshader")
const FLAKES := 1400         # снежинок в одном слое взрыва
const PUFFS := 56            # клубов белой пелены в слое
const BURST_LIFE := 2.6      # секунд: взлёт, вихрь, оседание (парное life в шейдере)
const LAYERS := 2            # слои по очереди: вторая встряска не стирает первую
const FLOATS := 16           # 12 матрица + 4 семя
const CALM_FALL := 0.55      # м/с вниз

## Материал полоски метели: без биллборда и с двумя сторонами.
@export var streak_material: Material

var _storm := false
var _low_density := false
var _flake_mesh: Mesh
var _streak_mesh: Mesh

@onready var _calm: CPUParticles3D = $Calm
var _layers: Array[MultiMeshInstance3D] = []
var _starts: Array[float] = [] # время встряски слоя по _clock; -1 если слой пуст
var _clock := 0.0 # время игры: копится из delta, поэтому подвисание кадра не рвёт взрыв
var _next_layer := 0
var _warm := 3 # кадров прогрева: шейдер компилируется до первой встряски, а не на ней


func _ready() -> void:
	_flake_mesh = _calm.mesh
	_streak_mesh = _make_streak()
	_build_layers()
	_apply_calm()


## Взрыв снежинок после тряски. power от 0 до 1. Всё движение считает шейдер.
func burst(power: float) -> void:
	var layer := _next_layer
	_next_layer = (_next_layer + 1) % LAYERS
	var node := _layers[layer]
	var mat := node.material_override as ShaderMaterial
	mat.set_shader_parameter("power", clampf(power, 0.0, 1.0))
	mat.set_shader_parameter("shake_seed", randf())
	mat.set_shader_parameter("spin", 1.0 if randf() < 0.5 else -1.0)
	mat.set_shader_parameter("age", 0.0)
	_starts[layer] = _clock
	node.visible = true
	set_process(true)
	_warm = 0


## Гасит взрыв сразу (смена уровня).
func clear_burst() -> void:
	if _warm > 0:
		return # идёт прогрев шейдера, взрыва ещё не было
	for layer in LAYERS:
		_starts[layer] = -1.0
		_layers[layer].visible = false
	set_process(false)


## Единственная работа за кадр: одно число на слой.
func _process(delta: float) -> void:
	_clock += delta
	if _warm > 0:
		_warm -= 1
		if _warm == 0:
			for layer in LAYERS:
				_layers[layer].visible = _starts[layer] >= 0.0
			set_process(_starts.any(func(v: float) -> bool: return v >= 0.0))
		return
	var active := false
	for layer in LAYERS:
		if _starts[layer] < 0.0:
			continue
		var age := _clock - _starts[layer]
		if age > BURST_LIFE + 0.2:
			_starts[layer] = -1.0
			_layers[layer].visible = false
			continue
		active = true
		(_layers[layer].material_override as ShaderMaterial).set_shader_parameter("age", age)
	if not active:
		set_process(false)


func _build_layers() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20241
	var total := PUFFS + FLAKES
	var buf := PackedFloat32Array()
	buf.resize(total * FLOATS)
	for k in total:
		var o := k * FLOATS
		# единичная матрица: нулевая матрица экземпляра даёт чёрную точку в начале координат
		buf[o] = 1.0
		buf[o + 5] = 1.0
		buf[o + 10] = 1.0
		for j in 4:
			buf[o + 12 + j] = rng.randf()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var tex := _make_dot_texture()
	for layer in LAYERS:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = total
		mm.buffer = buf
		mm.custom_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 7, 12))
		var mat := ShaderMaterial.new()
		mat.shader = BURST_SHADER
		mat.set_shader_parameter("dot_tex", tex)
		mat.set_shader_parameter("puff_count", PUFFS)
		mat.set_shader_parameter("life", BURST_LIFE)
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node) # видим первые кадры (age 99: ничего не рисует), чтобы шейдер собрался заранее
		_layers.append(node)
		_starts.append(-1.0)


## Мягкий круглый след: гауссов край без резкой границы.
func _make_dot_texture() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx := (x + 0.5) / n * 2.0 - 1.0
			var dy := (y + 0.5) / n * 2.0 - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var a := exp(-r * r * 3.5) * clampf((1.0 - r) * 4.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


## Метель: гуще, быстрее и косо. Выключена по умолчанию.
func set_storm(enabled: bool) -> void:
	if enabled == _storm:
		return
	_storm = enabled
	_apply_calm()


## Changes the rendered particles. SnowField and SnowSim keep their full update rates.
func reduce_visual_density() -> void:
	_low_density = true
	_calm.amount = LOW_STORM_AMOUNT if _storm else LOW_CALM_AMOUNT
	for layer in _layers:
		layer.multimesh.visible_instance_count = PUFFS + LOW_BURST_FLAKES


## Настройки тихого снегопада или метели.
func _apply_calm() -> void:
	_calm.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	if _storm:
		_setup_storm()
	else:
		_calm.mesh = _flake_mesh
		_calm.emission_points = _dome_points(Vector2.ZERO, SPAWN_RADIUS)
		_calm.direction = Vector3.DOWN
		_calm.initial_velocity_min = CALM_FALL * 0.8
		_calm.initial_velocity_max = CALM_FALL * 1.2
		_calm.spread = 10.0
		_calm.orbit_velocity_min = 0.03
		_calm.orbit_velocity_max = 0.09
		_calm.lifetime_randomness = 0.1
		_calm.lifetime = (TOP_Y - 0.1) / CALM_FALL
		_calm.amount = LOW_CALM_AMOUNT if _low_density else CALM_AMOUNT
	_calm.preprocess = _calm.lifetime
	_calm.restart()
	_calm.emitting = true


## Метель: быстрые косые полоски. Диск появления сдвинут против сноса, чтобы не вылететь за стенку.
func _setup_storm() -> void:
	var dir := STORM_DIR.normalized()
	var fall := TOP_Y - 0.1
	var drift := Vector2(dir.x, dir.z) / -dir.y * fall
	var radius := SPAWN_RADIUS - drift.length() * 0.5 - 0.4
	_calm.mesh = _streak_mesh
	_calm.emission_points = _dome_points(-drift * 0.5, radius)
	_calm.direction = dir
	_calm.initial_velocity_min = STORM_SPEED
	_calm.initial_velocity_max = STORM_SPEED
	_calm.spread = 3.0
	_calm.orbit_velocity_min = 0.0
	_calm.orbit_velocity_max = 0.0
	_calm.lifetime_randomness = 0.0
	_calm.lifetime = fall / (STORM_SPEED * -dir.y)
	_calm.amount = LOW_STORM_AMOUNT if _low_density else STORM_AMOUNT


## Точки рождения под стеклом. У стенок снежинки появляются ниже.
func _dome_points(center: Vector2, radius: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.resize(POINT_COUNT)
	for i in POINT_COUNT:
		var angle := randf() * TAU
		var dist := sqrt(randf()) * radius
		var p := center + Vector2(cos(angle), sin(angle)) * dist
		var radial_fraction := p.length() / GLASS_RADIUS
		var ceiling := GLASS_BASE_Y + GLASS_HEIGHT * sqrt(maxf(0.0, 1.0 - radial_fraction * radial_fraction))
		points[i] = Vector3(p.x, ceiling - randf_range(0.35, 0.65), p.y)
	return points


## Полоска вдоль сноса, повёрнута плоскостью к камере (камера у игры неподвижна).
func _make_streak() -> ArrayMesh:
	var dir := STORM_DIR.normalized()
	var side := dir.cross(VIEW_DIR).normalized() * STREAK_WIDTH * 0.5
	var along := dir * STREAK_LENGTH * 0.5
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([-side - along, side - along, side + along, -side + along])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, streak_material)
	return m
