extends Node
## Автопроверка мышей и Мышиного короля. Запуск: tests/enemies_test.tscn, в конце "ENEMIES TEST: OK".
## Быстро: godot --headless --fixed-fps 60 --path . res://tests/enemies_test.tscn

const MAIN_SCENE := preload("res://main/main.tscn")
const FPS := 60.0
const WavesCases := preload("res://tests/enemies_waves.gd")

var _failures: Array[String] = []
var _main: Node
var _globe: Globe
var _enemies: Enemies
var _hero: Node3D
var _lost: Array[String] = []
var _king_events: Array[int] = []
var _holds: Array[bool] = []


func _ready() -> void:
	Events.level_lost.connect(func(reason: String) -> void: _lost.append(reason))
	Events.king_buried.connect(func(count: int) -> void: _king_events.append(count))
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	_globe = _main.get_node("Globe")
	_enemies = _main.get("_enemies")
	_enemies.hero_hold_changed.connect(func(hold: bool) -> void: _holds.append(hold))
	_hero = Node3D.new()
	_globe.add_child(_hero)
	await _test_no_markers()
	await _test_caught_once()
	await _test_burial_and_freeing()
	await _test_ice()
	await _test_flow()
	await _test_walls()
	await _test_king()
	await _test_hold_and_restart()
	await _test_shake_cooldown()
	await WavesCases.new().run(self)
	print("ENEMIES TEST: %s" % ("OK" if _failures.is_empty() else "FAIL"))
	get_tree().quit(0 if _failures.is_empty() else 1)


## Новый уровень с маркерами. walls: [[Vector3 позиция, Vector3 размер]].
## waves[i]: номер волны мыши i (по умолчанию 1).
func _begin(mice: Array[Vector3], king: Variant = null, walls: Array = [], hero_at := Vector3(-1, 0, 0), waves: Array = []) -> void:
	_enemies.stop()
	var root := Node3D.new()
	_add_marker(root, "Start", Vector3(-3.5, 0, 0), "")
	_add_marker(root, "Goal", Vector3(2.8, 0, 0), "")
	for i in mice.size():
		var marker := _add_marker(root, "M", mice[i], "mouse_spawn")
		if i < waves.size():
			marker.set_meta("wave", waves[i])
	if king != null:
		_add_marker(root, "K", king, "king_spawn")
	for w: Array in walls:
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		(box.mesh as BoxMesh).size = w[1]
		box.position = w[0]
		root.add_child(box)
		box.owner = root
		box.add_to_group("snow_wall", true)
	var packed := PackedScene.new()
	packed.pack(root)
	root.free()
	var level := _globe.load_level(packed)
	# Direct fixture loads skip hiding the overview, which normally resumes snow updates.
	_globe.snow.set_physics_process(true)
	_hero.position = hero_at
	_lost.clear()
	_king_events.clear()
	_holds.clear()
	_enemies.start(level, _globe.snow, _hero)


func _add_marker(root: Node3D, node_name: String, pos: Vector3, group: String) -> Marker3D:
	var m := Marker3D.new()
	m.name = node_name
	m.position = pos
	root.add_child(m)
	m.owner = root
	if group != "":
		m.add_to_group(group, true)
	return m


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().physics_frame


## Ждёт условие до max_sec секунд игрового времени. Вернёт, дождались ли.
func _until(cond: Callable, max_sec: float) -> bool:
	for _i in int(max_sec * FPS):
		if cond.call():
			return true
		await get_tree().physics_frame
	return cond.call()


func _set_depth(pos: Vector3, radius: float, value: float) -> void:
	var sim: SnowSim = _globe.snow._sim
	for i in sim.open_idx:
		var dx := -sim.radius + (float(i % sim.size) + 0.5) * sim.cell - pos.x
		var dz := -sim.radius + (float(i / sim.size) + 0.5) * sim.cell - pos.z
		if dx * dx + dz * dz <= radius * radius:
			sim.depth[i] = value


func _test_no_markers() -> void:
	_begin([])
	await _frames(5)
	_check(_enemies.mice.is_empty(), "без маркеров врагов нет")
	_check(not _enemies.is_physics_processing(), "без маркеров Enemies не считает")
	_check(_enemies.get_child_count() == 0, "без маркеров нет узлов")
	_enemies.start(null, _globe.snow, _hero)
	_enemies.start(_globe, _globe.snow, null)
	_check(_enemies.mice.is_empty(), "без героя ничего не делаем")


func _test_caught_once() -> void:
	_begin([Vector3(3, 0, 0)])
	var got := await _until(func() -> bool: return not _lost.is_empty(), 8.0)
	_check(got and _lost == ["caught"], "мышь догоняет стоящего героя: caught")
	await _frames(120)
	_check(_lost.size() == 1, "caught ровно один раз")


func _settle() -> void:
	await _frames(40) # снег успокоился и спит: принудительная глубина держится


func _test_burial_and_freeing() -> void:
	_begin([Vector3(3, 0, 2)], null, [], Vector3(-4, 0, -2))
	await _settle()
	var mouse := _enemies.mice[0]
	await _until(func() -> bool: return mouse.state == Mouse.State.RUN, 3.0)
	_set_depth(mouse.position, 0.7, 0.9)
	var buried := await _until(func() -> bool: return mouse.state == Mouse.State.BURIED, 1.0)
	_check(buried, "глубокий снег засыпает мышь")
	await _frames(30)
	_check(mouse.state == Mouse.State.BURIED and not mouse.is_threat(), "засыпанная мышь безвредна")
	Events.shake_requested.emit(1.0) # встряска сбрасывает горку, мышь вылезает
	var freed := await _until(func() -> bool: return mouse.state == Mouse.State.RUN, 3.0)
	_check(freed, "после встряски мышь вылезает")
	_set_depth(mouse.position, 0.7, 0.9)
	await _until(func() -> bool: return mouse.state == Mouse.State.BURIED, 1.0)
	_set_depth(mouse.position, 0.7, 0.0)
	freed = await _until(func() -> bool: return mouse.state == Mouse.State.RUN, 2.0)
	_check(freed, "снега нет: мышь вылезает")


func _test_ice() -> void:
	_begin([Vector3(3, 0, 2)], null, [], Vector3(-4, 0, -2))
	await _settle()
	var mouse := _enemies.mice[0]
	await _until(func() -> bool: return mouse.state == Mouse.State.RUN, 3.0)
	_globe.snow.freeze(mouse.position, 0.8)
	var stuck := await _until(func() -> bool: return mouse.state == Mouse.State.BURIED, 1.0)
	_check(stuck, "мышь во льду застряла")
	Events.shake_requested.emit(1.0)
	await _frames(240)
	_check(mouse.state == Mouse.State.BURIED, "изо льда мышь не вылезает даже после встряски")


func _test_flow() -> void:
	_begin([Vector3(0, 0, 0)], null, [], Vector3(-4, 0, 0))
	await _settle()
	var mouse := _enemies.mice[0]
	var start_x := mouse.position.x
	var tumbled := false
	Events.tilt_changed.emit(Vector2(1, 0))
	for _i in 150:
		await get_tree().physics_frame
		tumbled = tumbled or mouse.get("_tumbling")
	Events.tilt_changed.emit(Vector2.ZERO)
	_check(tumbled, "лавина кувыркает мышь")
	_check(mouse.position.x > start_x - 0.5, "снег несёт мышь вправо, против её бега")


func _test_walls() -> void:
	var wall := [Vector3(0, 0.75, 0), Vector3(0.5, 1.5, 3)]
	_begin([Vector3(2.5, 0, 0)], null, [wall], Vector3(-2.5, 0, 0))
	var inside := false
	var done := func() -> bool:
		inside = inside or _globe.snow.is_blocked(_enemies.mice[0].position)
		return not _lost.is_empty()
	var caught := await _until(done, 14.0)
	_check(caught, "мышь обходит стену и добегает")
	_check(not inside, "мышь не заходит в стену")


func _test_king() -> void:
	# Keep the test target beyond the enemies' reachable radius during random leaps.
	_begin([Vector3(3, 0, 2.5)], Vector3(3, 0, -2), [], Vector3(-6, 0, 4.5))
	await _settle()
	var king := _enemies.king
	_check(king != null and king.is_king, "король создан")
	var helper := _enemies.mice[0] # обычную мышь закапываем, чтобы не мешала счёту
	await _until(func() -> bool: return helper.state == Mouse.State.RUN, 3.0)
	_set_depth(helper.position, 0.8, 0.9)
	await _until(func() -> bool: return helper.state == Mouse.State.BURIED, 1.0)
	for want in 3:
		var ok := await _until(func() -> bool: return king.state == Mouse.State.RUN and king._immune <= 0.0, 20.0)
		_check(ok, "король бежит перед засыпанием %d" % (want + 1))
		_set_depth(king.position, 0.8, 0.9)
		var buried := await _until(func() -> bool: return _king_events.size() > want, 1.0)
		_check(buried and _enemies.king_count == want + 1, "счёт короля после засыпания %d" % (want + 1))
		_set_depth(king.position, 1.0, 0.3)
		WavesCases.bury_others(self, king) # помощники короля не мешают счёту
		if want == 0:
			await _frames(30) # пока лежит, прыжка ещё нет
			_check(king.state == Mouse.State.BURIED, "король лежит под снегом")
			var leaped := await _until(func() -> bool: return king.state == Mouse.State.LEAP, Mouse.KING_UNDER + 1.0)
			_check(leaped, "король выпрыгивает")
	_check(_king_events == [1, 2, 3], "король засыпан ровно 1, 2, 3: %s" % str(_king_events))
	_check(king.state == Mouse.State.DEFEATED, "после третьего король побеждён")
	await _frames(90)
	_check(_king_events.size() == 3, "после победы счёт не растёт")
	var others_gone := true
	for m in _enemies.mice:
		others_gone = others_gone and m.state == Mouse.State.DEFEATED
	_check(others_gone, "остальные мыши уходят в норки")
	_check(_lost.is_empty(), "король побеждён, героя не поймали")


func _test_hold_and_restart() -> void:
	_begin([], Vector3(3.5, 0, -3), [], Vector3(1.0, 0, 0))
	await _frames(5)
	_check(_holds == [true] and _enemies.is_holding(), "король жив, герой у цели: держим")
	_check(_enemies._hint != null and _enemies._hint.text == tr("HOLD_KING"), "над героем подсказка про короля")
	_main.call("_on_hero_hold_changed", true)
	var session: Node = _main.get("_session")
	_check(not session.is_physics_processing(), "main останавливает героя")
	_hero.position = Vector3(-3, 0, 0)
	await _frames(5)
	_check(_holds == [true, false], "герой далеко: не держим")
	_check(_enemies._hint == null, "не держим: подсказки нет")
	_hero.position = Vector3(1.0, 0, 0)
	await _frames(5)
	_enemies.king.state = Mouse.State.DEFEATED
	await _frames(5)
	_check(_holds == [true, false, true, false], "король побеждён: герой свободен")
	_main.call("_on_hero_hold_changed", false)
	_check(session.is_physics_processing(), "main отпускает героя")
	# рестарт: всё с нуля, поймать снова можно
	_begin([Vector3(2, 0, 0)], Vector3(3.5, 0, -3), [], Vector3(-1, 0, 0))
	_check(_enemies.king_count == 0 and _enemies.king.state == Mouse.State.WAIT, "рестарт: король как новый")
	_check(_enemies.mice.size() == 2, "рестарт: старых мышей нет")
	var got := await _until(func() -> bool: return not _lost.is_empty(), 8.0)
	_check(got, "после рестарта мышь снова ловит")
	_main.call("_open_menu")
	_check(_enemies.mice.is_empty() and _enemies.get_child_count() == 0, "меню убирает врагов")
	_check(session.is_physics_processing(), "меню не оставляет героя остановленным")


func _test_shake_cooldown() -> void:
	_begin([])
	var sim: SnowSim = _globe.snow._sim
	_check(is_zero_approx(_globe.shake_ready_in()), "сначала шар готов к встряске")
	Events.shake_requested.emit(1.0)
	var air := sim.airborne
	_check(air > 0.0 and absf(_globe.shake_ready_in() - Globe.SHAKE_COOLDOWN) < 0.1, "встряска принята, кулдаун 5 с")
	await _frames(10)
	Events.shake_requested.emit(1.0)
	_check(sim.airborne <= air + 1e-6, "во время кулдауна снег не трогаем")
	_check(_globe.shake_ready_in() < Globe.SHAKE_COOLDOWN - 0.1, "кулдаун не сбрасывается просьбой")
	await _frames(int(Globe.SHAKE_COOLDOWN * FPS) + 30)
	_check(is_zero_approx(_globe.shake_ready_in()), "через 5 с шар снова готов")
	Events.shake_requested.emit(1.0)
	_check(_globe.shake_ready_in() > 4.5, "вторая встряска принята")
	_globe.clear_level()
	_check(is_zero_approx(_globe.shake_ready_in()), "clear_level сбрасывает кулдаун")


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["  ok  " if ok else " FAIL ", what])
	if not ok:
		_failures.append(what)
