extends Node
## Автопроверка: меню -> все уровни -> финал -> рестарт -> меню, наклон и прицел по снегу.
## Запуск: открыть tests/smoke_test.tscn и нажать F6. В конце печатает OK или FAIL.

const MAIN_SCENE := preload("res://main/main.tscn")
const MAX_LEVELS := 10

var _failures: Array[String] = []
var _started_levels: Array[int] = []
var _menu_count := 0
var _finished := false


func _ready() -> void:
	Events.menu_opened.connect(func() -> void: _menu_count += 1)
	Events.level_started.connect(func(index: int) -> void: _started_levels.append(index))
	Events.game_finished.connect(func(_time: float, _gifts: int) -> void: _finished = true)

	var main := MAIN_SCENE.instantiate()
	add_child(main)
	_check(_menu_count == 1, "при запуске открывается меню")
	await _check_globe(main.get_node("Globe"))
	_check_mouse()
	await _check_playthrough()
	await _check_restart()
	await _check_travel_cancel(main)
	_report()


func _check_globe(globe: Globe) -> void:
	var center := get_viewport().get_camera_3d().unproject_position(globe.position)
	_check(globe.snow.screen_to_snow(center) != Vector3.INF, "клик в центр попадает в снег")
	_check(globe.snow.screen_to_snow(Vector2.ZERO) == Vector3.INF, "клик в угол экрана мимо снега")

	Events.tilt_changed.emit(Vector2(1, 1))
	await get_tree().create_timer(1.5).timeout
	_check((globe.transform * Vector3.RIGHT).y < -0.1, "наклон x=1 опускает правый край")
	_check((globe.transform * Vector3.BACK).y < -0.1, "наклон y=1 опускает ближний край")
	Events.tilt_changed.emit(Vector2.ZERO)


func _check_mouse() -> void:
	var tilts: Array[Vector2] = []
	var remember := func(tilt: Vector2) -> void: tilts.append(tilt)
	Events.tilt_changed.connect(remember)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(100, 100)
	var move := InputEventMouseMotion.new()
	move.position = Vector2(200, 100)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	for event: InputEvent in [press, move, release]:
		get_viewport().push_input(event, true)
	Events.tilt_changed.disconnect(remember)
	_check(tilts.size() == 2 and tilts[0].x > 0.0, "мышь вправо наклоняет шар вправо")
	_check(tilts.size() == 2 and tilts[1] == Vector2.ZERO, "отпустил мышь: шар выравнивается")

## Победу подделываем: тест проверяет переходы, а проходимость уровней проверяют люди.
func _check_playthrough() -> void:
	Events.play_pressed.emit()
	await Events.level_started
	for _i in MAX_LEVELS:
		await get_tree().create_timer(0.5).timeout
		Events.level_won.emit(1.0, 0)
		Events.next_pressed.emit()
		if _finished:
			break
		var count := _started_levels.size()
		Events.next_pressed.emit()
		Events.restart_pressed.emit()
		_check(_started_levels.size() == count, "перелёт блокирует повторный переход и рестарт")
		await Events.level_started
	_check(_finished, "после последнего уровня наступает финал")


func _check_restart() -> void:
	_started_levels.clear()
	Events.play_pressed.emit()
	await Events.level_started
	Events.restart_pressed.emit()
	_check(_started_levels == [1, 1], "рестарт заново запускает тот же уровень")
	Events.next_pressed.emit()
	_check(_started_levels == [1, 1], "без победы дальше не пускает")
	Events.menu_pressed.emit()
	_check(_menu_count == 2, "выход в меню работает")


func _check_travel_cancel(main: Node3D) -> void:
	var travel: DistrictTravel = main.get_node("DistrictTravel")
	var hero: Node3D = main.get_node("Globe/GameSession/Postman")
	var globe: Globe = main.get_node("Globe")
	var camera: Camera3D = main.get_node("Camera3D")
	var menu_view := camera.transform
	_started_levels.clear()
	Events.play_pressed.emit()
	Events.tilt_changed.emit(Vector2.ONE)
	Events.shake_requested.emit(1.0)
	await get_tree().create_timer(0.4).timeout
	_check(travel.is_flying() and not hero.visible and _started_levels.is_empty(), "ходьба начинается после прилёта")
	_check(globe.rotation.is_zero_approx() and is_zero_approx(globe.shake_ready_in()), "во время перелёта шар не принимает наклон и встряску")
	_check(not camera.transform.is_equal_approx(menu_view), "камера движется к району")
	Events.menu_pressed.emit()
	await get_tree().create_timer(1.5).timeout
	_check(not travel.is_flying() and not hero.visible and _started_levels.is_empty() and camera.transform.is_equal_approx(menu_view),
		"выход в меню отменяет перелёт и восстанавливает общий план")


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["  ok  " if ok else " FAIL ", what])
	if not ok:
		_failures.append(what)


func _report() -> void:
	print("SMOKE TEST: %s" % ("OK" if _failures.is_empty() else "FAIL"))
	get_tree().quit(0 if _failures.is_empty() else 1)
