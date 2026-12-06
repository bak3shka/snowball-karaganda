class_name SnowShake
extends RefCounted
## Узоры встряски для SnowSim: где снег приземлится и как закрутит остаток.
## Чистые функции, всё зависит только от seed (одна встряска даёт один узор).

const WAVES := 4
const WAVE_MIN := 1.6 # м: самая короткая волна пятен
const WAVE_MAX := 4.5
const LAND_SPREAD := 0.35 # +-35% к ровной посадке
const KICK_SWIRL := 0.55 # наклоны-эквиваленты: полный наклон игрока это около 0.9
const KICK_RADIAL := 0.4
const KICK_JOLT := 0.3
const KICK_MAX := 0.9


## Веса посадки для каждой клетки: мягкие пятна, сумма по открытым клеткам ровно 1.
static func landing_weights(open_idx: PackedInt32Array, size: int, radius: float, noise_seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed
	var cell := 2.0 * radius / float(size)
	var kx := PackedFloat32Array()
	var kz := PackedFloat32Array()
	var ph := PackedFloat32Array()
	for _w in WAVES:
		var k := TAU / rng.randf_range(WAVE_MIN, WAVE_MAX)
		var a := rng.randf() * TAU
		kx.append(cos(a) * k)
		kz.append(sin(a) * k)
		ph.append(rng.randf() * TAU)
	var weights := PackedFloat32Array()
	weights.resize(size * size)
	var peak := 1e-6
	for i in open_idx:
		var x := -radius + (float(i % size) + 0.5) * cell
		var z := -radius + (float(i / size) + 0.5) * cell
		var n := 0.0
		for w in WAVES:
			n += sin(kx[w] * x + kz[w] * z + ph[w])
		weights[i] = n
		peak = maxf(peak, absf(n))
	var sum := 0.0
	for i in open_idx:
		weights[i] = 1.0 + LAND_SPREAD * weights[i] / peak
		sum += weights[i]
	var inv := 1.0 / sum
	for i in open_idx:
		weights[i] *= inv
	return weights


## Уклон-толчок для каждого ребра (индекс как у flow: 2*a + ось): вихрь, радиальные волны и общий рывок.
static func kick_slopes(edge_a: PackedInt32Array, split: int, size: int,
		radius: float, power: float, noise_seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = noise_seed
	var cell := 2.0 * radius / float(size)
	var spin := 1.0 if rng.randf() < 0.5 else -1.0
	var wave_k := rng.randf_range(1.2, 2.2) * PI
	var wave_ph := rng.randf() * TAU
	var jolt_a := rng.randf() * TAU
	var jolt := Vector2(cos(jolt_a), sin(jolt_a)) * KICK_JOLT
	var out := PackedFloat32Array()
	out.resize(2 * size * size)
	var p := clampf(power, 0.0, 1.0)
	for e in edge_a.size():
		var a := edge_a[e]
		var x := -radius + (float(a % size) + 0.5) * cell
		var z := -radius + (float(a / size) + 0.5) * cell
		var off := 0
		if e < split:
			x += 0.5 * cell
		else:
			z += 0.5 * cell
			off = 1
		var r := maxf(sqrt(x * x + z * z), 0.01)
		var u := minf(r / radius, 1.0)
		var swirl := spin * KICK_SWIRL * (0.25 + sin(PI * u))
		var radial := KICK_RADIAL * sin(wave_k * u + wave_ph)
		var vx := (-z / r) * swirl + (x / r) * radial + jolt.x
		var vz := (x / r) * swirl + (z / r) * radial + jolt.y
		var v := vx if off == 0 else vz
		out[2 * a + off] = clampf(v * p, -KICK_MAX, KICK_MAX)
	return out
