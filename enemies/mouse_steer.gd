class_name MouseSteer
extends RefCounted
## Куда бежать мыши: прямо к цели, а перед стеной идём вдоль неё к ближнему краю и держим выбор.

const LOOK_AHEAD := 0.35 # м вперёд проверяем, свободно ли
const DETOUR_TIME := 0.5 # с держим выбранный обход, чтобы не метаться у стены
const DETOUR_REACH := 3.0 # м вдоль стены ищем её край
const MAX_RADIUS := 4.8
const MIN_HERO_GAP := 4.2 # м: приземляться и вылезать не ближе этого к герою

var _detour := Vector3.ZERO
var _detour_left := 0.0


## want: единичный вектор к цели. Вернёт направление шага, ноль если некуда.
func direction(snow: SnowField, pos: Vector3, want: Vector3, dt: float) -> Vector3:
	if _detour_left > 0.0:
		_detour_left -= dt
		if snow.is_blocked(pos + _detour * 0.15):
			_detour_left = 0.0
		else:
			return _detour
	if not snow.is_blocked(pos + want * LOOK_AHEAD):
		return want
	var best := INF
	for side in [1.0, -1.0]:
		var along := want.rotated(Vector3.UP, PI / 2.0 * side)
		var reach := _edge_distance(snow, pos, want, along)
		if reach < best:
			best = reach
			_detour = along
	_detour_left = DETOUR_TIME if best < INF else 0.0
	return _detour if best < INF else Vector3.ZERO


## Сколько метров идти вдоль стены, пока дорога к цели не освободится. INF: не нашли.
func _edge_distance(snow: SnowField, pos: Vector3, want: Vector3, along: Vector3) -> float:
	var t := 0.2
	while t <= DETOUR_REACH:
		var p := pos + along * t
		if snow.is_blocked(p):
			return INF
		if not snow.is_blocked(p + want * 0.6):
			return t
		t += 0.2
	return INF


## Куда прыгнуть королю: мелкое место поближе к центру, подальше от героя. Нет такого: остаёмся где были.
static func landing(snow: SnowField, hero: Vector3, from: Vector3) -> Vector3:
	for limit in [[0.4, 3.2], [0.55, 4.5]]:
		var best := Vector3.INF
		var best_score := INF
		for _i in 30:
			var a := randf() * TAU
			var r: float = sqrt(randf()) * limit[1]
			var p := Vector3(cos(a) * r, 0.0, sin(a) * r)
			if snow.is_blocked(p) or snow.is_frozen(p) or snow.get_depth(p) >= limit[0]:
				continue
			if Vector2(p.x - hero.x, p.z - hero.z).length() < MIN_HERO_GAP:
				continue
			var score := r + randf() * 1.5
			if score < best_score:
				best_score = score
				best = p
		if best != Vector3.INF:
			return best
	return from


## Где вылезти помощнику короля: с противоположной от героя стороны, не ближе MIN_HERO_GAP к нему.
static func helper_spot(snow: SnowField, hero: Vector3) -> Vector3:
	var base := atan2(-hero.z, -hero.x)
	for _i in 30:
		var a := base + randf_range(-1.2, 1.2)
		var p := Vector3(cos(a), 0.0, sin(a)) * randf_range(2.8, 4.0)
		if not snow.is_blocked(p) and not snow.is_frozen(p) and Vector2(p.x - hero.x, p.z - hero.z).length() >= MIN_HERO_GAP:
			return p
	return Vector3.INF


## Шаг по плоскости: стена не пускает (скользим вдоль неё), от края шара не уходим дальше MAX_RADIUS.
static func moved(snow: SnowField, pos: Vector3, step: Vector3) -> Vector3:
	var p := pos + step
	if snow.is_blocked(p):
		var along_x := pos + Vector3(step.x, 0.0, 0.0)
		var along_z := pos + Vector3(0.0, 0.0, step.z)
		if not snow.is_blocked(along_x):
			p = along_x
		elif not snow.is_blocked(along_z):
			p = along_z
		else:
			return pos
	var flat := Vector2(p.x, p.z)
	if flat.length() > MAX_RADIUS:
		flat = flat.normalized() * MAX_RADIUS
	return Vector3(flat.x, pos.y, flat.y)
