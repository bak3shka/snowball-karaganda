extends Node
## Godot --headless --fixed-fps 60 --path . res://tests/park_routes.tscn

const MAIN_SCENE := preload("res://main/main.tscn")
const DRAG_ORIGIN := Vector2(370, 380)
const ACTION_FRAME := 690
const RELEASE_FRAME := 810
const FREEZE_FRAME := 835
const BRIDGE_POINT := Vector3(0.38, 0, 0)

var _main: Node
var _globe: Globe
var _hero: Node3D
var _route: StringName
var _outcome: String
var _charges: int
var _northmost: float


func _ready() -> void:
	Events.route_selected.connect(func(route: StringName) -> void: _route = route)
	Events.ice_changed.connect(func(charges: int) -> void: _charges = charges)
	Events.level_lost.connect(func(reason: String) -> void: _outcome = reason)
	Events.level_won.connect(func(_time: float, _gifts: int) -> void: _outcome = "won")

	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	_globe = _main.get_node("Globe")
	_hero = _globe.get_node("GameSession/Postman")

	_main.call("_start_level", 2)
	await _play(Vector2.ZERO, false, 1100)
	var waits := _outcome.is_empty() and _route == &"" and absf(_hero.position.x + 1.62) <= 0.15
	_report(waits, "Щелкунчик ждёт у развилки, если снег не двигать")

	Events.restart_pressed.emit()
	await _play(Vector2(0.53, 0), true, 3000)
	var bridge := _outcome == "won" and _route == &"Bridge" and _charges == 2 and _northmost > -0.4
	_report(bridge, "наклон вправо и правый клик открывают короткий путь")

	Events.restart_pressed.emit()
	await _play(Vector2(0, -0.53), false, 3250)
	var shore := _outcome == "won" and _route == &"Shore" and _charges == 3 and _northmost < -2.0
	_report(shore, "наклон вверх открывает обход без расхода ледка")

	get_tree().quit(0 if waits and bridge and shore else 1)


func _play(tilt: Vector2, freeze: bool, frames: int) -> void:
	_route = &""
	_outcome = ""
	_northmost = 0.0
	for frame in frames:
		if not _outcome.is_empty():
			break
		if tilt != Vector2.ZERO and frame == ACTION_FRAME:
			_push_button(MOUSE_BUTTON_LEFT, true, DRAG_ORIGIN)
			var drag := InputEventMouseMotion.new()
			drag.position = DRAG_ORIGIN + tilt * get_viewport().get_visible_rect().size.y * 0.35
			get_viewport().push_input(drag, true)
		if tilt != Vector2.ZERO and frame == RELEASE_FRAME:
			_push_button(MOUSE_BUTTON_LEFT, false, DRAG_ORIGIN)
		if freeze and frame == FREEZE_FRAME:
			var point := BRIDGE_POINT
			point.y = _globe.snow.get_height(point)
			var screen := get_viewport().get_camera_3d().unproject_position(_globe.to_global(point))
			_push_button(MOUSE_BUTTON_RIGHT, true, screen)
			_push_button(MOUSE_BUTTON_RIGHT, false, screen)
		_northmost = minf(_northmost, _hero.position.z)
		await get_tree().physics_frame


func _push_button(button_index: MouseButton, pressed: bool, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = pressed
	event.position = position
	get_viewport().push_input(event, true)


func _report(passed: bool, check: String) -> void:
	print("%s %s" % ["  ok " if passed else " FAIL", check])
