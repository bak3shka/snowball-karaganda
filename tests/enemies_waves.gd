extends RefCounted
## Проверки страха, волн, самовыхода и помощников короля. Зовёт enemies_test: await WavesCases.new().run(self).
## t это enemies_test: берём у него _begin, _frames, _until, _set_depth, _check и поля.

var t


func run(test: Node) -> void:
	t = test
	await _test_fear()
	await _test_fear_min_hold()
	await _test_waves()
	await _test_cap()
	await _test_dig_out_once()
	await _test_hold_until_waves_over()
	await _test_king_helpers()
	await _test_restart_mid_wave()


## Мышь стоит на месте надолго: управляем её появлением сами.
func _parked(mouse: Mouse) -> void:
	mouse.set("_delay", 600.0)


func _begin(mice: Array, king: Variant = null, hero := Vector3(-1, 0, 0), waves: Array = []) -> void:
	var typed: Array[Vector3] = []
	typed.assign(mice)
	t._begin(typed, king, [], hero, waves)


## Держит глубокий снег под мышью sec секунд (сам он бы растёкся).
func _hold_depth(mouse: Mouse, value: float, sec: float) -> void:
	for _i in int(sec * 6.0):
		t._set_depth(mouse.position, 0.8, value)
		await t._frames(10)


## Закапывает всех, кроме короля (помощники не должны ловить героя посреди проверки).
static func bury_others(test: Node, king: Mouse) -> void:
	for m: Mouse in test._enemies.mice:
		if m != king and m.state != Mouse.State.BURIED:
			test._set_depth(m.position, 0.8, 0.9)


func _bury(mouse: Mouse) -> void:
	t._set_depth(mouse.position, 0.8, 0.9)


func _test_fear() -> void:
	_begin([Vector3(0, 0, 0)], null, Vector3(-1.5, 0, 0))
	_parked(t._enemies.mice[0])
	await t._frames(3)
	t._check(t._holds == [true] and t._enemies.is_holding(), "страх: мышь ближе 2.2 м, герой замирает")
	t._hero.position = Vector3(-2.4, 0, 0) # 2.4 м: между 2.2 и 2.6
	await t._frames(40)
	t._check(t._enemies.is_holding(), "страх: на 2.4 м герой ещё стоит (гистерезис)")
	t._hero.position = Vector3(-3.0, 0, 0)
	await t._frames(5)
	t._check(t._holds == [true, false], "страх: дальше 2.6 м герой идёт снова")
	t._hero.position = Vector3(-2.4, 0, 0) # снова 2.4 м, но страха ещё нет
	await t._frames(5)
	t._check(not t._enemies.is_holding(), "страх: 2.4 м не пугает сам по себе")
	t._hero.position = Vector3(-1.0, 0, 0)
	await t._frames(3)
	var mouse: Mouse = t._enemies.mice[0]
	mouse.set("_delay", 0.0)
	_bury(mouse)
	var freed: bool = await t._until(func() -> bool: return not t._enemies.is_holding(), 3.0)
	t._check(freed and mouse.state == Mouse.State.BURIED, "страх: мышь закопана, герой отпущен")


func _test_fear_min_hold() -> void:
	_begin([Vector3(0, 0, 0)], null, Vector3(-1.5, 0, 0))
	_parked(t._enemies.mice[0])
	await t._frames(2)
	t._hero.position = Vector3(-4, 0, 0) # сразу убежал далеко
	await t._frames(10)
	t._check(t._enemies.is_holding(), "страх: минимум 0.4 с стоит, даже если опасность ушла")
	await t._frames(30)
	t._check(not t._enemies.is_holding(), "страх: через 0.4 с отпускает")


func _test_waves() -> void:
	var far := Vector3(-4, 0, -3)
	_begin([Vector3(4, 0, 3), Vector3(-2, 0, 3), Vector3(2, 0, 3.5)], null, far, [1, 2, 2])
	var first: Mouse = t._enemies.mice[0]
	_parked(first)
	t._check(t._enemies.mice.size() == 1, "волна 1 сразу, остальные ждут")
	await t._until(func() -> bool: return t._enemies.mice.size() > 1, 8.5)
	t._check(t._enemies.mice.size() == 1, "волна 2 не раньше 9 с, пока мышь стоит или бежит")
	var ok: bool = await t._until(func() -> bool: return t._enemies.mice.size() == 3, 1.5)
	t._check(ok, "волна 2 появляется через 9 с (2 мыши)")
	var fresh: Mouse = t._enemies.mice[1]
	t._check(fresh.state == Mouse.State.WAIT and fresh.is_scary() and not fresh.is_threat(), "новая мышь 0.8 с на виду, не опасна")
	await t._frames(int(Mouse.WARN_TIME * 60.0) + 6)
	t._check(fresh.state == Mouse.State.RUN, "через 0.8 с новая мышь бежит")
	t._check(t._lost.is_empty(), "волны: героя не поймали")


func _test_cap() -> void:
	var spots: Array[Vector3] = [Vector3(3, 0, 3), Vector3(-3, 0, 3), Vector3(3, 0, -3), Vector3(-3.5, 0, -3), Vector3(0, 0, 4), Vector3(0, 0, -4)]
	_begin(spots, null, Vector3(0, 0, 0), [1, 1, 1, 1, 2, 2])
	for m: Mouse in t._enemies.mice:
		_parked(m)
	await t._frames(60 * 10)
	t._check(t._enemies.mice.size() == 4, "лимит 5: волна 2 (2 мыши) не лезет к 4, ждёт")
	t._globe.snow.freeze(t._enemies.mice[0].position, 0.8)
	var ok: bool = await t._until(func() -> bool: return t._enemies.mice.size() == 6, 3.0)
	t._check(ok and t._enemies._count(false) == 5, "мышь вмёрзла: волна вошла, в игре ровно 5")


func _test_dig_out_once() -> void:
	_begin([Vector3(3, 0, 2)], null, Vector3(-4, 0, -2))
	await t._settle()
	var mouse: Mouse = t._enemies.mice[0]
	await t._until(func() -> bool: return mouse.state == Mouse.State.RUN, 3.0)
	t._set_depth(mouse.position, 0.8, 0.95) # слишком глубоко: сама не вылезет
	await t._until(func() -> bool: return mouse.state == Mouse.State.BURIED, 1.0)
	mouse.set("_dig_at", 1.5)
	await _hold_depth(mouse, 0.95, 3.0)
	t._check(mouse.state == Mouse.State.BURIED and not mouse.dug_out, "снег глубже 0.8: сама не выбирается")
	t._check(mouse.is_wriggling(), "время пришло: мышь возится, ждёт")
	t._set_depth(mouse.position, 0.8, 0.6)
	var out: bool = await t._until(func() -> bool: return mouse.state == Mouse.State.RUN, 2.0)
	t._check(out and mouse.dug_out, "снег не глубже 0.8: мышь вылезла сама")
	t._set_depth(mouse.position, 0.8, 0.6)
	await t._until(func() -> bool: return mouse.state == Mouse.State.BURIED, 1.0)
	mouse.set("_dig_at", 1.0)
	await _hold_depth(mouse, 0.6, 3.0)
	t._check(mouse.state == Mouse.State.BURIED, "сама выбирается только один раз")
	t._set_depth(mouse.position, 0.8, 0.0)
	var freed: bool = await t._until(func() -> bool: return mouse.state == Mouse.State.RUN, 2.0)
	t._check(freed, "без снега вылезает и после этого")
	_begin([Vector3(3, 0, 2)], null, Vector3(-4, 0, -2))
	await t._settle()
	var iced: Mouse = t._enemies.mice[0]
	await t._until(func() -> bool: return iced.state == Mouse.State.RUN, 3.0)
	t._globe.snow.freeze(iced.position, 0.8)
	await t._until(func() -> bool: return iced.state == Mouse.State.BURIED, 1.0)
	iced.set("_dig_at", 0.5)
	await t._frames(60 * 2)
	t._check(iced.state == Mouse.State.BURIED, "во льду сама не выбирается")


func _test_hold_until_waves_over() -> void:
	_begin([Vector3(-3, 0, 2), Vector3(-3, 0, -2)], null, Vector3(2.0, 0, 0), [1, 2])
	var first: Mouse = t._enemies.mice[0]
	_parked(first)
	await t._frames(5)
	t._check(t._holds == [true], "у цели ждём: будут волны")
	_bury(first)
	var ok: bool = await t._until(func() -> bool: return t._enemies.mice.size() == 2, WavePlan.MIN_GAP + 2.0)
	t._check(ok and t._enemies.is_holding(), "волна 2 пришла, герой всё ещё у цели ждёт")
	var second: Mouse = t._enemies.mice[1]
	await t._frames(10)
	_bury(second)
	var freed: bool = await t._until(func() -> bool: return not t._enemies.is_holding(), 2.0)
	t._check(freed and t._holds == [true, false], "все волны были, бегущих нет: герой идёт к цели")


func _test_king_helpers() -> void:
	# Test helper spawning without letting a random landing end the entire level.
	var far := Vector3(-6, 0, 4.5)
	_begin([], Vector3(3, 0, -2), far)
	var king: Mouse = t._enemies.king
	var counts: Array[int] = []
	for want in 3:
		var ok: bool = await t._until(func() -> bool: return king.state == Mouse.State.RUN and king.get("_immune") <= 0.0, 20.0)
		t._check(ok, "помощники: король бежит перед засыпанием %d" % (want + 1))
		_bury(king)
		await t._until(func() -> bool: return t._king_events.size() > want, 1.0)
		counts.append(t._enemies.mice.size())
		t._set_depth(king.position, 1.0, 0.3)
		bury_others(t, king)
	t._check(counts == [2, 3, 3], "король зовёт помощника после 1 и 2 засыпания, не после 3: %s" % str(counts))
	var helper: Mouse = t._enemies.mice[1]
	t._check(not helper.is_king and helper.get("_height") < 0.7, "помощник это обычная мышь")


func _test_restart_mid_wave() -> void:
	var far := Vector3(-4, 0, -3)
	var spots: Array[Vector3] = [Vector3(3, 0, 2), Vector3(-2, 0, 3), Vector3(2, 0, 3.5)]
	_begin(spots, null, Vector3(2.0, 0, 0), [1, 2, 2])
	_parked(t._enemies.mice[0])
	_bury(t._enemies.mice[0])
	await t._until(func() -> bool: return t._enemies.mice.size() == 3, WavePlan.MIN_GAP + 2.0)
	t._hero.position = Vector3(1.5, 0, 2.5)
	await t._frames(5) # страх держит героя
	_begin(spots, null, far, [1, 2, 2])
	t._check(t._enemies.mice.size() == 1 and t._enemies.get_child_count() == 1, "рестарт посреди волны: только первая волна, старых нет")
	await t._frames(5)
	t._check(not t._enemies.is_holding() and t._holds.is_empty(), "рестарт: страх не переходит на новый забег")
	_parked(t._enemies.mice[0])
	_bury(t._enemies.mice[0])
	await t._until(func() -> bool: return t._enemies.mice.size() > 1, WavePlan.MIN_GAP + 2.0)
	await t._frames(60)
	t._check(t._enemies.mice.size() == 3, "после рестарта волна 2 приходит ровно раз")
