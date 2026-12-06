class_name SnowSim
extends RefCounted
## Симуляция сыпучего снега: мелкая вода с трением. Чистые данные, без узлов.
## Между соседними открытыми клетками лежит поток q (с инерцией). Масса не теряется.
## Координаты локальные: площадка круг радиуса radius, пол y = 0, индекс i = z * size + x.

const GRAVITY := 25.0 # как быстро снег разгоняется по склону
const STATIC_FRICTION := 0.2 # трение покоя: стоящий снег держит склон положе этого
const KINETIC_FRICTION := 0.2 # трение хода: уже текущий снег тормозит только им
const DAMPING := 8.0 # лёгкое вязкое торможение, гасит рябь
const MAX_TILT_TAN := 0.4663 # tan(25 градусов)
const REST_SPEED := 0.3 # м/с: если самый быстрый поток медленнее, снег почти лежит
const QUIET_TIME := 0.25 # секунд такой тишины, и снег считаем лежащим, остатки ползучести гасим
const TILT_GAIN := 1.9 # усиление наклона только в симуляции (шар крутится на настоящие 25)
const MAX_MOVE := 0.24 # за шаг клетка отдаёт соседу не больше этой доли своего снега
const SHAKE_LIFT := 0.6 # доля снега, которую встряска поднимает в воздух
const HANG_TIME := 0.35 # секунд снег висит в воздухе, потом начинает оседать
const LAND_TIME := 1.2 # за столько секунд он оседает: сначала быстро, потом тоньше
const KICK_TIME := 0.5 # столько секунд встряска подталкивает оставшийся снег
const HALO_LAYERS := 2
const STORM_RATE := 0.01 # метель: прирост глубины в секунду на каждую открытую клетку
const STORM_MAX := 0.08 # больше нельзя: слой 0.3 + 0.08 должен быть ниже 0.4, где тонут мыши (Mouse.BURY_DEPTH)
const REST_FLUX := 1e-5 # потоки слабее этого считаем покоем
const FLOW_MIN_DEPTH := 0.04 # тоньше этого скорость снега считаем нулевой

var size: int
var radius: float
var cell: float
var ground := PackedFloat32Array() # пол вместе с ямами и льдом
var depth := PackedFloat32Array() # рыхлый снег
var surface := PackedFloat32Array() # ground + depth, это рисуем
var ice := PackedFloat32Array() # 0 или 1
var ice_thick := PackedFloat32Array() # толщина льда в клетке
var open := PackedByteArray() # 1 если клетка свободна
var open_idx := PackedInt32Array()
var edge_a := PackedInt32Array()
var edge_b := PackedInt32Array()
var flow := PackedFloat32Array() # поток q ребра: flow[2*i] ребро +X от клетки i, flow[2*i+1] ребро +Z
var peak_speed := 0.0 # макс. |q| / глубина донора за последний шаг, м/с
var edge_split := 0 # первые edge_split рёбер идут по X, остальные по Z
var airborne := 0.0
var frozen_total := 0.0
var storm := false # метель идёт
var kicking := false # встряска ещё подталкивает снег (брызги держим тише)
var added_total := 0.0 # сколько снега добавила метель с последнего reset

var _delta := PackedFloat32Array()
var _halo := PackedInt32Array() # закрытые клетки у открытых: копируют surface
var _halo_src := PackedInt32Array() # ближайшая открытая клетка для каждой из них
var _pool := 0.0 # сколько снега в воздухе было к началу посадки
var _hang := 0.0 # сколько ещё висит
var _land_t := 0.0 # сколько уже оседает
var _weights := PackedFloat32Array() # пятна посадки, сумма 1
var _kick := PackedFloat32Array() # уклон-толчок на ребре, формат как у flow
var _kick_t := 0.0 # сколько ещё толкает
var _shakes := 0 # номер встряски, из него семя узора
var _quiet := 0.0 # сколько секунд подряд поток медленнее REST_SPEED
var _resting := false # снег лежит, считать нечего, пока не изменится наклон
var _rest_tilt := Vector2.ZERO


func _init(grid_size: int, platform_radius: float) -> void:
	size = grid_size
	radius = platform_radius
	cell = 2.0 * radius / float(size)
	reset(0.0, [], [])


## walls и pits: [{ "to_box": Transform3D, "half": Vector3 }].
func reset(start_depth: float, walls: Array[Dictionary], pits: Array[Dictionary]) -> void:
	var n := size * size
	ground = PackedFloat32Array()
	ground.resize(n)
	depth = PackedFloat32Array()
	depth.resize(n)
	surface = PackedFloat32Array()
	surface.resize(n)
	ice = PackedFloat32Array()
	ice.resize(n)
	ice_thick = PackedFloat32Array()
	ice_thick.resize(n)
	_delta = PackedFloat32Array()
	_delta.resize(n)
	open = PackedByteArray()
	open.resize(n)
	open_idx = PackedInt32Array()
	airborne = 0.0
	frozen_total = 0.0
	_pool = 0.0
	_hang = 0.0
	_land_t = 0.0
	_kick_t = 0.0
	_shakes = 0
	kicking = false
	storm = false
	added_total = 0.0

	for z in size:
		for x in size:
			var i := z * size + x
			var p := Vector3(_center(x), 0.0, _center(z))
			if Vector2(p.x, p.z).length() > radius or _in_boxes(p, walls, 0.25 * cell):
				continue
			open[i] = 1
			open_idx.append(i)
			depth[i] = start_depth
			for pit in pits:
				var q: Vector3 = (pit["to_box"] as Transform3D) * p
				var half: Vector3 = pit["half"]
				if absf(q.x) <= half.x and absf(q.z) <= half.z:
					ground[i] = -2.0 * half.y
	_build_edges()
	_build_halo()
	_refresh_surface()


func _center(i: int) -> float:
	return -radius + (float(i) + 0.5) * cell


func _in_boxes(p: Vector3, boxes: Array[Dictionary], margin: float) -> bool:
	for box in boxes:
		var q: Vector3 = (box["to_box"] as Transform3D) * p
		var half: Vector3 = box["half"]
		if absf(q.x) <= half.x + margin and absf(q.z) <= half.z + margin:
			return true
	return false


func _build_edges() -> void:
	edge_a = PackedInt32Array()
	edge_b = PackedInt32Array()
	for z in size:
		for x in size - 1:
			var i := z * size + x
			if open[i] == 1 and open[i + 1] == 1:
				edge_a.append(i)
				edge_b.append(i + 1)
	edge_split = edge_a.size()
	for z in size - 1:
		for x in size:
			var i := z * size + x
			if open[i] == 1 and open[i + size] == 1:
				edge_a.append(i)
				edge_b.append(i + size)
	flow = PackedFloat32Array()
	flow.resize(2 * size * size)


## Закрытые клетки в 2 слоях от открытых: список и откуда копировать.
func _build_halo() -> void:
	_halo = PackedInt32Array()
	_halo_src = PackedInt32Array()
	var src := PackedInt32Array()
	src.resize(size * size)
	src.fill(-1)
	for i in open_idx:
		src[i] = i
	var frontier := open_idx.duplicate()
	for _layer in HALO_LAYERS:
		var next := PackedInt32Array()
		for i in frontier:
			var x := i % size
			var z := i / size
			var around := [[x - 1, z], [x + 1, z], [x, z - 1], [x, z + 1]]
			for c: Array in around:
				if c[0] < 0 or c[0] >= size or c[1] < 0 or c[1] >= size:
					continue
				var j: int = c[1] * size + c[0]
				if src[j] != -1:
					continue
				src[j] = src[i]
				_halo.append(j)
				_halo_src.append(src[i])
				next.append(j)
		frontier = next


func _refresh_surface() -> void:
	_resting = false
	_quiet = 0.0
	for i in open_idx:
		surface[i] = ground[i] + depth[i]
	for k in _halo.size():
		ground[_halo[k]] = ground[_halo_src[k]]
		surface[_halo[k]] = surface[_halo_src[k]]


## Один шаг. tilt: каждая ось от -1 до 1, x=1 это правый край (+X) вниз.
## Вернёт false, если снег лежит неподвижно и перерисовывать нечего.
func step(dt: float, tilt: Vector2) -> bool:
	var snowing := storm and added_total < STORM_MAX * float(open_idx.size())
	if _resting and not snowing and tilt.distance_squared_to(_rest_tilt) < 1e-6:
		return false
	var d := depth
	var g := ground
	var s := surface
	var f := flow
	var ea := edge_a
	var eb := edge_b
	var delta := _delta
	var inv_cell := 1.0 / cell
	var damp := maxf(0.0, 1.0 - DAMPING * dt)
	var lim_k := MAX_MOVE * cell / dt
	var step_k := dt * inv_cell
	var split := edge_split
	var gain := MAX_TILT_TAN * TILT_GAIN
	var tl := tilt.x * gain
	var off := 0 # 0 для рёбер по X, 1 для рёбер по Z
	var accel := GRAVITY * dt
	var grip := KINETIC_FRICTION * GRAVITY * dt
	var hold := STATIC_FRICTION
	var sources := airborne > 0.0 or snowing or _kick_t > 0.0
	var busy := false
	var fastest := 0.0

	if airborne > 0.0:
		if _hang > 0.0:
			_hang -= dt # снег висит в воздухе
		else:
			# посадка: доля пула по кривой 1-(1-u)^3, сначала быстро, потом тоньше
			var u0 := minf(_land_t / LAND_TIME, 1.0)
			_land_t += dt
			var u1 := minf(_land_t / LAND_TIME, 1.0)
			var dep := _pool * ((1.0 - u0) * (1.0 - u0) * (1.0 - u0) - (1.0 - u1) * (1.0 - u1) * (1.0 - u1))
			if u1 >= 1.0 or airborne - dep < 1e-6:
				dep = airborne
			dep = minf(dep, airborne)
			airborne -= dep
			var wts := _weights
			for i in open_idx:
				var each := dep * wts[i]
				d[i] += each
				s[i] += each

	if _kick_t > 0.0:
		# толчок встряски: вихрь и волны добавляются в поток, лимит MAX_MOVE ниже всё равно держит
		var push := GRAVITY * dt * _kick_t / KICK_TIME
		var kick := _kick
		for e in ea.size():
			var ka := ea[e]
			var kk := 2 * ka + (0 if e < split else 1)
			f[kk] += push * kick[kk] * 0.5 * (d[ka] + d[eb[e]])
		_kick_t = maxf(_kick_t - dt, 0.0)
	kicking = _kick_t > 0.0

	if snowing:
		# единственный законный источник снега: ровно на все открытые клетки
		var cap := STORM_MAX * float(open_idx.size())
		var add := minf(STORM_RATE * dt * float(open_idx.size()), cap - added_total)
		if cap - added_total - add < 1e-6:
			add = cap - added_total
		added_total += add
		var each_new := add / float(open_idx.size())
		for i in open_idx:
			d[i] += each_new
			s[i] += each_new

	delta.fill(0.0)
	for e in ea.size():
		if e == split:
			tl = tilt.y * gain
			off = 1
		var a := ea[e]
		var b := eb[e]
		var k := 2 * a + off
		var da := d[a]
		var db := d[b]
		if da == 0.0 and db == 0.0:
			f[k] = 0.0 # сухой край: считать нечего
			continue
		var slope := (s[a] - s[b]) * inv_cell + tl
		var q := f[k]
		if q == 0.0 and slope <= hold and slope >= -hold:
			continue # стоит и склон не дотягивает до трения покоя
		q += accel * (da if slope > 0.0 else db) * slope
		var dd := da
		if q > 0.0:
			q = (q - grip * da) * damp
			if q <= 0.0:
				f[k] = 0.0
				continue
			if q > lim_k * da:
				q = lim_k * da
		else:
			dd = db
			q = (q + grip * db) * damp
			if q >= 0.0:
				f[k] = 0.0
				continue
			if q < -lim_k * db:
				q = -lim_k * db
		var aq := absf(q)
		f[k] = q
		if aq > REST_FLUX:
			busy = true
			fastest = maxf(fastest, aq / dd)
		var m := q * step_k
		delta[a] -= m
		delta[b] += m
	peak_speed = fastest

	for i in open_idx:
		var v := d[i] + delta[i]
		if v < 0.0:
			v = 0.0
		d[i] = v
		s[i] = g[i] + v
	var halo := _halo
	var halo_src := _halo_src
	for k in halo.size():
		s[halo[k]] = s[halo_src[k]]
	var asleep := not busy and not sources
	if busy or sources:
		if fastest > REST_SPEED or sources:
			_quiet = 0.0
		else:
			_quiet += dt
			asleep = _quiet >= QUIET_TIME
	if asleep and not _resting:
		f.fill(0.0) # засыпаем: рисование получит последний нулевой поток
		peak_speed = 0.0
	_resting = asleep
	_rest_tilt = tilt
	return true


## Включает или выключает метель. Будит симуляцию.
func set_storm(enabled: bool) -> void:
	storm = enabled
	_resting = false


## Встряска: power 0..1. Снег уходит в воздух, остаток встряхивает, потом снег оседает пятнами.
## Вторая встряска в воздухе копит снег и заново запускает паузу.
func shake(power: float) -> void:
	var p := clampf(power, 0.0, 1.0)
	var lift := SHAKE_LIFT * p
	var taken := 0.0
	for i in open_idx:
		var part := depth[i] * lift
		depth[i] -= part
		taken += part
	_shakes += 1
	var pattern_seed := _shakes * 7919 + 101
	_kick = SnowShake.kick_slopes(edge_a, edge_split, size, radius, p, pattern_seed)
	_kick_t = KICK_TIME
	if taken > 0.0:
		var fresh := SnowShake.landing_weights(open_idx, size, radius, pattern_seed + 1)
		if airborne > 0.0:
			var old_share := airborne / (airborne + taken)
			for i in open_idx:
				fresh[i] = old_share * _weights[i] + (1.0 - old_share) * fresh[i]
		_weights = fresh
		airborne += taken
	_pool = airborne
	_hang = HANG_TIME
	_land_t = 0.0
	flow.fill(0.0)
	_refresh_surface()


## Замораживает снег в круге: он становится полом (льдом).
func freeze(pos: Vector3, freeze_radius: float) -> void:
	for i in open_idx:
		if depth[i] <= 0.01:
			continue
		var dx := _center(i % size) - pos.x
		var dz := _center(i / size) - pos.z
		if dx * dx + dz * dz > freeze_radius * freeze_radius:
			continue
		ground[i] += depth[i]
		ice_thick[i] += depth[i]
		frozen_total += depth[i]
		depth[i] = 0.0
		ice[i] = 1.0
	_refresh_surface()


## Весь снег: рыхлый + в воздухе + замёрзший. Меняется только на added_total (метель).
func total() -> float:
	var sum := airborne + frozen_total
	for i in open_idx:
		sum += depth[i]
	return sum


## Билинейная выборка массива сетки в точке (x, z) локальных координат.
func sample(array: PackedFloat32Array, pos: Vector3) -> float:
	var fx := clampf((pos.x + radius) / cell - 0.5, 0.0, float(size - 1))
	var fz := clampf((pos.z + radius) / cell - 0.5, 0.0, float(size - 1))
	var x0 := mini(int(fx), size - 2)
	var z0 := mini(int(fz), size - 2)
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	var i := z0 * size + x0
	var top := lerpf(array[i], array[i + 1], tx)
	var bottom := lerpf(array[i + size], array[i + size + 1], tx)
	return lerpf(top, bottom, tz)

## Скорость снега в точке (м/с, y = 0): средний поток рёбер клетки, делённый на глубину.
## Вне площадки, у стены и на тонком снегу ноль. Дёшево: одна клетка, без билинейки.
func flow_velocity(pos: Vector3) -> Vector3:
	var x := int(floorf((pos.x + radius) / cell))
	var z := int(floorf((pos.z + radius) / cell))
	if x < 0 or x >= size or z < 0 or z >= size:
		return Vector3.ZERO
	var i := z * size + x
	if open[i] == 0 or depth[i] < FLOW_MIN_DEPTH:
		return Vector3.ZERO
	var qx := flow[2 * i]
	var qz := flow[2 * i + 1]
	if x > 0:
		qx += flow[2 * (i - 1)]
	if z > 0:
		qz += flow[2 * (i - size) + 1]
	return Vector3(qx, 0.0, qz) * (0.5 / depth[i])


## Закрыта ли точка: за краем площадки или внутри стены.
func is_blocked(pos: Vector3) -> bool:
	var x := int(floorf((pos.x + radius) / cell))
	var z := int(floorf((pos.z + radius) / cell))
	if x < 0 or x >= size or z < 0 or z >= size:
		return true
	return open[z * size + x] == 0
