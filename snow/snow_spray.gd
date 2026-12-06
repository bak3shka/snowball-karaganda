class_name SnowSpray
extends MultiMeshInstance3D
## Снежная пыль над быстрым снегом: до 160 мягких клубков, ручной пул без аллокаций.
## Вызывать tick() каждый физический тик. Координаты локальные (узел внутри SnowField).
## Ловушка: billboard_mode с нулевым масштабом рисует чёрную точку в начале координат,
## поэтому рисуем только живые клубки (visible_instance_count) и масштаб у них всегда больше нуля.

const MAX_PUFFS := 160
const SAMPLES := 24            # случайных клеток за тик
const KICK_SAMPLES := 4        # во время встряски клеток меньше: пыль там и так вся из воздуха
const MIN_SPEED := 0.8         # м/с: медленнее пыли нет
const MIN_DEPTH := 0.05
const LIFE_MIN := 0.4
const LIFE_MAX := 0.8
const KICK := 0.7              # м/с вверх при рождении
const FALL := 1.2              # м/с2 вниз
const DRAG := 1.6              # 1/с: клубок отстаёт от снега
const SIZE_START := 0.35
const SIZE_END := 0.95
const ALPHA := 0.55
const FLOATS := 16             # 12 матрица + 4 цвет

var _alive := 0
var _buf := PackedFloat32Array()
var _px := PackedFloat32Array()
var _py := PackedFloat32Array()
var _pz := PackedFloat32Array()
var _vx := PackedFloat32Array()
var _vy := PackedFloat32Array()
var _vz := PackedFloat32Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()


func _ready() -> void:
	for a: PackedFloat32Array in [_px, _py, _pz, _vx, _vy, _vz, _age, _life]:
		a.resize(MAX_PUFFS)
	_buf.resize(MAX_PUFFS * FLOATS)
	for k in MAX_PUFFS:
		# постоянные части: нули матрицы и цвет (холодный белый), меняются только масштаб, позиция и альфа
		_buf[k * FLOATS + 12] = 0.8
		_buf[k * FLOATS + 13] = 0.87
		_buf[k * FLOATS + 14] = 1.0
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _make_puff_texture()
	mat.no_depth_test = false
	quad.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = quad
	mm.instance_count = MAX_PUFFS
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, 7, 12))
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visible = false


## Один тик: двигает живые, рождает новые над быстрым снегом. delta в секундах.
func tick(delta: float, sim: SnowSim) -> void:
	_update_puffs(delta)
	_spawn(sim)
	if _alive == 0:
		visible = false
		return
	visible = true
	_write_buffer()


func _spawn(sim: SnowSim) -> void:
	var open := sim.open_idx
	var count := open.size()
	var flow := sim.flow
	if count == 0 or _alive >= MAX_PUFFS or flow.size() < 2 * sim.size * sim.size:
		return
	var size := sim.size
	var depth := sim.depth
	var surface := sim.surface
	var cell := sim.cell
	var radius := sim.radius
	for _s in (KICK_SAMPLES if sim.kicking else SAMPLES):
		var i := open[randi() % count]
		var d := depth[i]
		if d <= MIN_DEPTH:
			continue
		var x := i % size
		var z := i / size
		# поток на грани справа и слева (сверху и снизу) усредняем в центр клетки
		var qx := flow[2 * i]
		if x > 0:
			qx = 0.5 * (qx + flow[2 * i - 2])
		var qz := flow[2 * i + 1]
		if z > 0:
			qz = 0.5 * (qz + flow[2 * (i - size) + 1])
		var vx := qx / d
		var vz := qz / d
		var sp2 := vx * vx + vz * vz
		if sp2 < MIN_SPEED * MIN_SPEED:
			continue
		if randf() > 0.25 + 0.15 * sp2:
			continue # чем быстрее, тем чаще
		var k := _alive
		_alive += 1
		_px[k] = -radius + (float(x) + randf()) * cell
		_pz[k] = -radius + (float(z) + randf()) * cell
		_py[k] = surface[i] + 0.04
		_vx[k] = vx * 0.8
		_vz[k] = vz * 0.8
		_vy[k] = KICK * (0.5 + randf())
		_age[k] = 0.0
		_life[k] = LIFE_MIN + (LIFE_MAX - LIFE_MIN) * randf()
		if _alive >= MAX_PUFFS:
			return


func _update_puffs(delta: float) -> void:
	var drag := maxf(0.0, 1.0 - DRAG * delta)
	var k := 0
	while k < _alive:
		var age := _age[k] + delta
		if age >= _life[k]:
			# удаляем: на это место ставим последний живой
			var last := _alive - 1
			_px[k] = _px[last]
			_py[k] = _py[last]
			_pz[k] = _pz[last]
			_vx[k] = _vx[last]
			_vy[k] = _vy[last]
			_vz[k] = _vz[last]
			_age[k] = _age[last]
			_life[k] = _life[last]
			_alive = last
			continue
		_age[k] = age
		_vx[k] *= drag
		_vz[k] *= drag
		_vy[k] -= FALL * delta
		_px[k] += _vx[k] * delta
		_py[k] += _vy[k] * delta
		_pz[k] += _vz[k] * delta
		k += 1


func _write_buffer() -> void:
	var buf := _buf
	for k in _alive:
		var t := _age[k] / _life[k]
		var s := lerpf(SIZE_START, SIZE_END, sqrt(t))
		# затухание: быстро появляется, долго тает
		var a := ALPHA * minf(t * 8.0, 1.0) * (1.0 - t) * (1.0 - t)
		var o := k * FLOATS
		buf[o] = s
		buf[o + 3] = _px[k]
		buf[o + 5] = s
		buf[o + 7] = _py[k]
		buf[o + 10] = s
		buf[o + 11] = _pz[k]
		buf[o + 15] = a
	multimesh.buffer = buf
	multimesh.visible_instance_count = _alive


## Мягкий круглый клубок: гауссов край без резкой границы.
func _make_puff_texture() -> ImageTexture:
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
