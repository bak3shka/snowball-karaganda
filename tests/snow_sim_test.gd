extends Node
## Автопроверка симуляции снега (без графики). Запуск: tests/snow_sim_test.tscn.
## В конце печатает "SNOW TEST: OK" или "SNOW TEST: FAIL".

const RADIUS := 5.0
const DT := 1.0 / 60.0
const GRID := 48
const START_DEPTH := 0.3
const RIGHT := Vector2(1, 0)

var _failures: Array[String] = []


func _ready() -> void:
	_test_flat_stays_still()
	_test_tilt_moves_snow()
	_test_half_and_small_tilt()
	_test_release_settles()
	_test_slosh()
	_test_no_noise()
	_test_pit_fills()
	_test_shake_flattens()
	_test_shake_hang_and_landing()
	_test_shake_uneven_but_bounded()
	_test_shake_double_in_air()
	_test_shake_pit_gains()
	_test_shake_sleeps()
	_test_frozen_keeps_height()
	_test_mass_and_walls()
	_test_wind_below_static()
	_test_no_storm()
	_test_storm_adds_and_caps()
	_test_storm_mass_with_tilt_shake()
	_test_sleep_wakes()
	_test_field_storm_group()
	_test_timing(48)
	_test_timing(64)
	print("SNOW TEST: %s" % ("OK" if _failures.is_empty() else "FAIL"))
	get_tree().quit(0 if _failures.is_empty() else 1)


func _test_flat_stays_still() -> void:
	var sim := _make(GRID, [], [])
	var before := sim.surface.duplicate()
	_run(sim, 3.0, Vector2.ZERO)
	_check(_max_diff(before, sim.surface) < 1e-6, "ровный снег без наклона не двигается")


func _test_tilt_moves_snow() -> void:
	var sim := _make(GRID, [], [])
	var com0 := _center_x(sim)
	var fast := 0.0
	var worst_h := 0.0
	var shift := {}
	for k in roundi(3.0 / DT): # три секунды: у стены куча растёт дольше всего
		sim.step(DT, RIGHT)
		var t := float(k + 1) * DT
		if t <= 0.15 + 1e-4:
			fast = maxf(fast, sim.peak_speed)
		worst_h = maxf(worst_h, _max_surface(sim))
		for mark in [0.6, 1.2]:
			if absf(t - mark) < DT * 0.5:
				shift[mark] = _center_x(sim) - com0
	print("  скорость первых клеток за 0.15 с: %.2f м/с; центр снега: 0.6 с %.2f м, 1.2 с %.2f м; макс. высота %.2f м"
			% [fast, shift[0.6], shift[1.2], worst_h])
	_check(fast > 0.3, "полный наклон: первые клетки быстрее 0.3 м/с за 0.15 с")
	_check(shift[0.6] >= 0.5, "полный наклон: центр снега сдвинулся на 0.5 м за 0.6 с")
	_check(shift[1.2] >= 1.5, "полный наклон: центр снега сдвинулся на 1.5 м за 1.2 с")
	_check(worst_h < 2.5, "поверхность не выше 2.5 м при полном наклоне")
	_check(_min_depth(sim) >= 0.0, "глубина не отрицательна")
	_check(sim.peak_speed <= 3.2, "скорость не выше потолка около 3 м/с")


func _test_half_and_small_tilt() -> void:
	var sim := _make(GRID, [], [])
	var com0 := _center_x(sim)
	_run(sim, 1.0, Vector2(0.5, 0))
	var half := _center_x(sim) - com0
	var calm := _make(GRID, [], [])
	var before := calm.surface.duplicate()
	_run(calm, 3.0, Vector2(0.15, 0))
	var small := _max_diff(before, calm.surface)
	print("  половинный наклон за 1 с: центр %.2f м; наклон 15%% за 3 с: поверхность меняется на %.5f" % [half, small])
	_check(half > 0.25, "половинный наклон за 1 с заметно двигает снег")
	_check(small < 1e-6, "наклон 15% ровный снег не двигает")


func _test_slosh() -> void:
	var sim := _make(GRID, [], [])
	var right_peak := 0.0
	var left_peak := 0.0
	for k in roundi(1.5 / DT):
		sim.step(DT, RIGHT)
		right_peak = maxf(right_peak, sim.peak_speed)
	var worst_noise := 0.0
	for k in roundi(1.5 / DT):
		sim.step(DT, -RIGHT)
		left_peak = maxf(left_peak, sim.peak_speed)
		if k % 6 == 0:
			worst_noise = maxf(worst_noise, _roughness(sim))
	print("  разворот наклона: пик скорости вправо %.2f, влево %.2f м/с; шум %.4f" % [right_peak, left_peak, worst_noise])
	_check(left_peak > right_peak * 0.7, "при развороте наклона снег возвращается с той же скоростью")
	_check(worst_noise < 0.01, "нет шахматки при развороте на полном наклоне")


func _test_release_settles() -> void:
	var sim := _make(GRID, [], [])
	_run(sim, 3.0, RIGHT)
	var rest_at := -1.0
	var prev := sim.surface.duplicate()
	for k in roundi(4.0 / DT):
		sim.step(DT, Vector2.ZERO)
		if rest_at < 0.0 and _max_diff(prev, sim.surface) < 1e-4:
			rest_at = float(k + 1) * DT
		prev = sim.surface.duplicate()
	var heap := _max_depth(sim, 0) - _min_depth(sim)
	print("  после отпускания: покой через %.2f с, куча высотой %.2f м" % [rest_at, heap])
	_check(rest_at > 0.0 and rest_at <= 2.5, "после отпускания снег замирает за 2.5 с")
	_check(heap >= 0.25, "после отпускания остаётся куча с перепадом высоты не меньше 0.25 м")
	_check(not sim.step(DT, Vector2.ZERO), "после покоя симуляция спит")
	_check(_all_zero(sim.flow), "в покое поток обнулён")


func _test_no_noise() -> void:
	var sim := _make(GRID, [], [])
	var worst := 0.0
	for t in 40:
		_run(sim, 0.1, RIGHT if t < 30 else Vector2(-1, 1))
		worst = maxf(worst, _roughness(sim))
	print("  шум (лапласиан поверхности), худший: %.4f" % worst)
	_check(worst < 0.01, "нет шахматных колебаний между соседними клетками")


func _test_pit_fills() -> void:
	var pit := _box(Vector3(0.5, -0.5, 0.0), Vector3(0.6, 0.5, 1.5))
	var sim := _make(GRID, [], [pit])
	var cells := _footprint(sim, 0.5, 0.0, 0.6, 1.5)
	var before := _fill(sim, cells)
	_run(sim, 1.5, RIGHT)
	var after := _fill(sim, cells)
	print("  яма заполнена: было %.0f%%, стало %.0f%%" % [before * 100.0, after * 100.0])
	_check(after > 0.7, "яма почти заполняется снегом за 1.5 с наклона")


func _test_shake_flattens() -> void:
	var sim := _make(GRID, [], [])
	_run(sim, 4.0, RIGHT)
	var rough_before := _depth_spread(sim)
	var total := sim.total()
	sim.shake(1.0)
	_check(absf(sim.total() - total) < total * 0.001, "встряска не теряет снег")
	_run(sim, 3.0, Vector2.ZERO)
	var rough_after := _depth_spread(sim)
	print("  разброс глубины: до встряски %.3f, после %.3f" % [rough_before, rough_after])
	_check(rough_after < rough_before * 0.7, "встряска разравнивает кучу")
	_check(sim.airborne < 1e-4, "снег из воздуха осел")


## Пауза в воздухе: первые 0.3 с ничего не оседает, потом всё оседает за 2 с, масса цела всю дорогу.
func _test_shake_hang_and_landing() -> void:
	var sim := _make(GRID, [], [])
	var total := sim.total()
	sim.shake(1.0)
	var lifted := sim.airborne
	var worst_mass := 0.0
	var min_depth := 1e9
	var moved_in_hang := false
	for k in roundi(2.0 / DT):
		sim.step(DT, Vector2.ZERO)
		var t := float(k + 1) * DT
		if t <= SnowSim.HANG_TIME - 0.05 and absf(sim.airborne - lifted) > 1e-6:
			moved_in_hang = true
		worst_mass = maxf(worst_mass, absf(sim.total() - total) / total)
		min_depth = minf(min_depth, _min_depth(sim))
	print("  встряска: в воздух %.1f, осталось через 2 с %.6f, макс. отклонение массы %.5f%%" % [lifted, sim.airborne, worst_mass * 100.0])
	_check(lifted > 0.3 * total, "встряска поднимает заметную часть снега")
	_check(not moved_in_hang, "во время паузы ничего не оседает")
	_check(sim.airborne < 1e-5, "весь снег осел за 2 с")
	_check(worst_mass < 0.001, "масса постоянна на всём протяжении встряски")
	_check(min_depth >= 0.0, "после встряски глубина не отрицательна")


## Посадка мягко неровная: разброс глубины на ровном месте от 5% до 45%.
func _test_shake_uneven_but_bounded() -> void:
	for power in [1.0, 0.5]:
		var sim := _make(GRID, [], [])
		sim.shake(power)
		_run(sim, 2.5, Vector2.ZERO)
		var spread := _open_spread(sim, 3.8)
		print("  мощность %.1f: относительный разброс глубины после посадки %.1f%%" % [power, spread * 100.0])
		if power == 1.0:
			_check(spread >= 0.05 and spread <= 0.45, "посадка неровная, но в пределах (5%..45%)")
		else:
			_check(spread >= 0.02 and spread <= 0.45, "слабая встряска тоже неровная в пределах")
	var a := _make(GRID, [], [])
	var b := _make(GRID, [], [])
	a.shake(1.0)
	_run(a, 2.5, Vector2.ZERO)
	b.shake(1.0)
	b.shake(1.0)
	_run(b, 2.5, Vector2.ZERO)
	_check(_max_diff(a.depth, b.depth) > 0.01, "каждая встряска даёт новый узор")


## Вторая встряска в воздухе: снег копится, пауза начинается заново, ничего не теряется.
func _test_shake_double_in_air() -> void:
	var sim := _make(GRID, [], [])
	var total := sim.total()
	var worst := 0.0
	var min_depth := 1e9
	sim.shake(1.0)
	var first := sim.airborne
	_run(sim, 0.4, Vector2.ZERO) # первая уже начала оседать
	var mid := sim.airborne
	sim.shake(1.0)
	_check(sim.airborne > mid, "вторая встряска в воздухе добавляет снег в воздух")
	var after_second := sim.airborne
	for k in roundi(0.3 / DT):
		sim.step(DT, Vector2.ZERO)
		worst = maxf(worst, absf(sim.total() - total) / total)
	_check(absf(sim.airborne - after_second) < 1e-6, "после второй встряски пауза началась заново")
	for k in roundi(2.5 / DT):
		sim.step(DT, Vector2.ZERO)
		worst = maxf(worst, absf(sim.total() - total) / total)
		min_depth = minf(min_depth, _min_depth(sim))
	print("  двойная встряска: первая подняла %.1f, в воздухе после второй %.1f, отклонение массы %.5f%%" % [first, after_second, worst * 100.0])
	_check(sim.airborne < 1e-5, "двойная встряска: всё осело")
	_check(worst < 0.001, "двойная встряска: масса цела")
	_check(min_depth >= 0.0, "двойная встряска: глубина не отрицательна")


## Яма набирает снег от одной встряски без наклона.
func _test_shake_pit_gains() -> void:
	var pit := _box(Vector3(0.5, -0.5, 0.0), Vector3(0.6, 0.5, 1.5))
	var sim := _make(GRID, [], [pit])
	var cells := _footprint(sim, 0.5, 0.0, 0.6, 1.5)
	var before := _fill(sim, cells)
	sim.shake(1.0)
	_run(sim, 3.0, Vector2.ZERO)
	var after := _fill(sim, cells)
	print("  яма после встряски: было %.0f%%, стало %.0f%%" % [before * 100.0, after * 100.0])
	_check(after > before + 0.05, "встряска подсыпает снег в яму")


## После встряски симуляция засыпает не позже чем через 4 с.
func _test_shake_sleeps() -> void:
	var sim := _make(GRID, [], [])
	sim.shake(1.0)
	var slept := -1.0
	for k in roundi(6.0 / DT):
		if not sim.step(DT, Vector2.ZERO):
			slept = float(k + 1) * DT
			break
	print("  сон после встряски: через %.2f с" % slept)
	_check(slept > 0.0 and slept <= 4.0, "после встряски симуляция засыпает за 4 с")
	_check(_min_depth(sim) >= 0.0, "после встряски глубина не отрицательна")


func _test_frozen_keeps_height() -> void:
	var sim := _make(GRID, [], [])
	var spot := Vector3(-2.0, 0.0, 0.0)
	sim.freeze(spot, 1.0)
	var cells := _footprint(sim, -2.0, 0.0, 0.6, 0.6)
	var before := _values(sim.ground, cells)
	var total := sim.total()
	_run(sim, 3.0, RIGHT)
	sim.shake(0.5)
	_run(sim, 3.0, Vector2(0, -1))
	_check(_values(sim.ground, cells) == before, "замёрзший участок не меняет высоту при наклоне")
	_check(sim.ice[cells[0]] == 1.0, "лёд остаётся льдом")
	_check(sim.frozen_total > 0.0 and absf(sim.total() - total) < total * 0.001, "замёрзший снег входит в общую массу")


## Длинная случайная последовательность: масса постоянна, глубина >= 0, в стенах пусто.
func _test_mass_and_walls() -> void:
	var wall := _box(Vector3(-1.0, 0.75, -2.5), Vector3(0.25, 0.75, 1.0))
	var pit := _box(Vector3(0.5, -0.5, 0.5), Vector3(0.6, 0.5, 1.5))
	var sim := _make(GRID, [wall], [pit])
	var total0 := sim.total()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var worst_mass := 0.0
	var min_depth := 1e9
	var in_walls := 0.0
	for k in 60:
		var tilt := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if k % 7 == 3:
			sim.shake(rng.randf())
		if k % 11 == 5:
			sim.freeze(Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3)), 0.8)
		for _s in 20:
			sim.step(DT, tilt)
			worst_mass = maxf(worst_mass, absf(sim.total() - total0) / total0)
			min_depth = minf(min_depth, _min_depth(sim))
	for i in sim.depth.size():
		if sim.open[i] == 0:
			in_walls = maxf(in_walls, sim.depth[i])
	print("  масса: макс. отклонение %.5f%%, минимальная глубина %.6f" % [worst_mass * 100.0, min_depth])
	_check(worst_mass < 0.001, "масса постоянна (0.1%) после длинной последовательности")
	_check(min_depth >= 0.0, "глубина никогда не отрицательна")
	_check(in_walls == 0.0, "в стенах и за краем снега нет")
	_check(sim.sample(sim.surface, Vector3(0.1, 0, 0.1)) > -2.0, "sample отдаёт число")


func _test_wind_below_static() -> void:
	var wind_slope: float = SnowField.WIND_MAX * SnowSim.MAX_TILT_TAN * SnowSim.TILT_GAIN
	_check(wind_slope < SnowSim.STATIC_FRICTION, "ветер один (%.3f) не сдвигает ровный снег (порог %.2f)" % [wind_slope, SnowSim.STATIC_FRICTION])


func _test_no_storm() -> void:
	var sim := _make(GRID, [], [])
	var total0 := sim.total()
	_run(sim, 3.0, RIGHT)
	_check(sim.added_total == 0.0 and absf(sim.total() - total0) < 1e-3, "без метели added_total равен 0")


func _test_storm_adds_and_caps() -> void:
	var sim := _make(GRID, [], [])
	var start := sim.total()
	var n := float(sim.open_idx.size())
	sim.set_storm(true)
	_run(sim, 5.0, Vector2.ZERO)
	var expect := SnowSim.STORM_RATE * 5.0 * n
	_check(absf(sim.added_total - expect) < expect * 0.01, "метель добавляет STORM_RATE * время * клетки")
	_check(absf(sim.total() - (start + sim.added_total)) < 1e-2, "total() == старт + added_total")
	_run(sim, 40.0, Vector2.ZERO)
	var cap := SnowSim.STORM_MAX * n
	_check(absf(sim.added_total - cap) < 1e-3, "метель останавливается на потолке STORM_MAX")
	# float32: 2700 мелких добавок по 1.7e-4 теряют около 2e-5 доли, поэтому допуск относительный 1e-4
	_check(absf(sim.total() - (start + cap)) < 1e-4 * (start + cap), "после потолка масса равна старт + потолок")
	_check(not sim.step(DT, Vector2.ZERO), "после потолка и покоя симуляция снова засыпает")
	sim.reset(START_DEPTH, [], [])
	_check(sim.added_total == 0.0 and not sim.storm, "reset сбрасывает метель")


func _test_storm_mass_with_tilt_shake() -> void:
	var sim := _make(GRID, [_box(Vector3(-1.0, 0.75, -2.5), Vector3(0.25, 0.75, 1.0))], [_box(Vector3(0.5, -0.5, 0.5), Vector3(0.6, 0.5, 1.5))])
	var start := sim.total()
	sim.set_storm(true)
	var worst := 0.0
	var min_depth := 1e9
	for k in 40:
		if k % 9 == 4:
			sim.shake(0.7)
		for _s in 20:
			sim.step(DT, Vector2(1, 0) if k % 2 == 0 else Vector2(0, -1))
			worst = maxf(worst, absf(sim.total() - (start + sim.added_total)))
			min_depth = minf(min_depth, _min_depth(sim))
	print("  метель+наклон+встряска: макс. расхождение массы %.6f, добавлено %.2f" % [worst, sim.added_total])
	_check(worst < 0.01, "масса сходится с метелью, наклоном и встряской")
	_check(min_depth >= 0.0, "с метелью глубина не отрицательна")


func _test_sleep_wakes() -> void:
	var sim := _make(GRID, [], [])
	_check(not sim.step(DT, Vector2.ZERO) or not sim.step(DT, Vector2.ZERO), "ровный снег засыпает")
	_check(not sim.step(DT, Vector2.ZERO), "спящая симуляция ничего не считает")
	_check(sim.step(DT, Vector2(0.5, 0)), "смена наклона будит")
	var sim2 := _make(GRID, [], [])
	sim2.step(DT, Vector2.ZERO)
	sim2.step(DT, Vector2.ZERO)
	sim2.shake(0.5)
	_check(sim2.step(DT, Vector2.ZERO), "встряска будит")
	var sim3 := _make(GRID, [], [])
	sim3.step(DT, Vector2.ZERO)
	sim3.step(DT, Vector2.ZERO)
	sim3.freeze(Vector3.ZERO, 1.0)
	_check(sim3.step(DT, Vector2.ZERO), "заморозка будит")
	var sim4 := _make(GRID, [], [])
	sim4.step(DT, Vector2.ZERO)
	sim4.step(DT, Vector2.ZERO)
	sim4.set_storm(true)
	_check(sim4.step(DT, Vector2.ZERO), "метель будит")


## SnowField: группа "storm" в уровне включает метель, следующий setup без неё выключает.
func _test_field_storm_group() -> void:
	var field: SnowField = (load("res://snow/snow_field.tscn") as PackedScene).instantiate()
	add_child(field)
	var air_ready := field.get_node("Air").has_method("set_storm")
	if not air_ready:
		print("  SKIP: у SnowAir ещё нет set_storm, проверяю только флаг SnowField")
	var level := Node3D.new()
	var marker := Node3D.new()
	marker.add_to_group("storm")
	level.add_child(marker)
	add_child(level)
	field.setup(level)
	_check(field.is_storm(), "setup с узлом группы storm включает метель")
	level.queue_free()
	var calm := Node3D.new()
	add_child(calm)
	field.setup(calm)
	_check(not field.is_storm(), "следующий setup без storm выключает метель")
	var other := Node3D.new()
	var stray := Node3D.new()
	stray.add_to_group("storm")
	add_child(stray)
	add_child(other)
	field.setup(other)
	_check(not field.is_storm(), "storm вне уровня не считается")
	for node in [stray, other, calm, field]:
		node.queue_free()


func _test_timing(grid: int) -> void:
	var sim := _make(grid, [], [])
	_run(sim, 1.0, RIGHT)
	var steps := 60
	var start := Time.get_ticks_usec()
	for _i in steps:
		sim.step(DT, RIGHT)
	var avg_ms := float(Time.get_ticks_usec() - start) / 1000.0 / float(steps)
	print("  размер %d: шаг в среднем %.2f мс" % [grid, avg_ms])


# --- помощники ---

func _make(grid: int, walls: Array[Dictionary], pits: Array[Dictionary]) -> SnowSim:
	var sim := SnowSim.new(grid, RADIUS)
	sim.reset(START_DEPTH, walls, pits)
	return sim


func _box(pos: Vector3, half: Vector3) -> Dictionary:
	return { "to_box": Transform3D(Basis.IDENTITY, pos).affine_inverse(), "half": half }


func _run(sim: SnowSim, seconds: float, tilt: Vector2) -> void:
	for _i in roundi(seconds / DT):
		sim.step(DT, tilt)


func _center_x(sim: SnowSim) -> float:
	var sum := 0.0
	var mass := 0.0
	for i in sim.open_idx:
		sum += sim.depth[i] * (-RADIUS + (float(i % sim.size) + 0.5) * sim.cell)
		mass += sim.depth[i]
	return sum / mass


func _bare_fraction(sim: SnowSim, x_min: float, x_max: float) -> float:
	var bare := 0
	var count := 0
	for i in sim.open_idx:
		var x := -RADIUS + (float(i % sim.size) + 0.5) * sim.cell
		if x < x_min or x > x_max:
			continue
		count += 1
		if sim.depth[i] < 0.02:
			bare += 1
	return float(bare) / float(maxi(count, 1))


func _all_zero(array: PackedFloat32Array) -> bool:
	for v in array:
		if v != 0.0:
			return false
	return true


func _max_surface(sim: SnowSim) -> float:
	var high := -1e9
	for i in sim.open_idx:
		high = maxf(high, sim.surface[i])
	return high


func _min_depth(sim: SnowSim) -> float:
	var low := 1e9
	for v in sim.depth:
		low = minf(low, v)
	return low


func _max_depth(sim: SnowSim, _unused: int) -> float:
	var high := 0.0
	for v in sim.depth:
		high = maxf(high, v)
	return high


## Средний модуль лапласиана поверхности: шахматка даёт большое число, склон почти ноль.
func _roughness(sim: SnowSim) -> float:
	var n := sim.size
	var sum := 0.0
	var count := 0
	for z in range(1, n - 1):
		for x in range(1, n - 1):
			var i := z * n + x
			if sim.open[i] == 0 or sim.open[i - 1] == 0 or sim.open[i + 1] == 0 \
					or sim.open[i - n] == 0 or sim.open[i + n] == 0:
				continue
			sum += absf(0.25 * (sim.surface[i - 1] + sim.surface[i + 1] + sim.surface[i - n]
					+ sim.surface[i + n]) - sim.surface[i])
			count += 1
	return sum / float(maxi(count, 1))


func _depth_spread(sim: SnowSim) -> float:
	var mean := 0.0
	for i in sim.open_idx:
		mean += sim.depth[i]
	mean /= float(sim.open_idx.size())
	var variance := 0.0
	for i in sim.open_idx:
		variance += (sim.depth[i] - mean) * (sim.depth[i] - mean)
	return sqrt(variance / float(sim.open_idx.size()))


## Относительный разброс глубины (std / среднее) на открытых клетках внутри круга radius_max.
func _open_spread(sim: SnowSim, radius_max: float) -> float:
	var values: Array[float] = []
	for i in sim.open_idx:
		var x := -RADIUS + (float(i % sim.size) + 0.5) * sim.cell
		var z := -RADIUS + (float(i / sim.size) + 0.5) * sim.cell
		if x * x + z * z <= radius_max * radius_max:
			values.append(sim.depth[i])
	var mean := 0.0
	for v in values:
		mean += v
	mean /= float(values.size())
	var variance := 0.0
	for v in values:
		variance += (v - mean) * (v - mean)
	return sqrt(variance / float(values.size())) / mean


func _footprint(sim: SnowSim, cx: float, cz: float, hx: float, hz: float) -> Array[int]:
	var cells: Array[int] = []
	for i in sim.open_idx:
		var x := -RADIUS + (float(i % sim.size) + 0.5) * sim.cell
		var z := -RADIUS + (float(i / sim.size) + 0.5) * sim.cell
		if absf(x - cx) <= hx and absf(z - cz) <= hz:
			cells.append(i)
	return cells


## Доля заполнения ямы: 0 пусто, 1 вровень с краем.
func _fill(sim: SnowSim, cells: Array[int]) -> float:
	var sum := 0.0
	for i in cells:
		sum += (sim.surface[i] - sim.ground[i]) / -sim.ground[i]
	return sum / float(cells.size())


func _values(array: PackedFloat32Array, cells: Array[int]) -> Array[float]:
	var out: Array[float] = []
	for i in cells:
		out.append(array[i])
	return out


func _max_diff(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var worst := 0.0
	for i in a.size():
		worst = maxf(worst, absf(a[i] - b[i]))
	return worst


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["  ok  " if ok else " FAIL ", what])
	if not ok:
		_failures.append(what)
