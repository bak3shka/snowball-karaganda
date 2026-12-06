class_name DistrictTravel
extends Node

const CITY_SCENE := preload("res://art/karaganda_overview.tscn")
const COVER := 0.13
const ARRIVAL := 0.30

@onready var _camera: Camera3D = $"../Camera3D"
@onready var _globe: Globe = $"../Globe"
@onready var _veil: ColorRect = $Veil/Fade
@onready var _play_view: Transform3D = _camera.transform

var _city: Node3D
var _star: Node3D
var _flight: Tween
var _menu_framing := false


func _ready() -> void:
	_city = CITY_SCENE.instantiate()
	_star = _city.get_node("RouteStar")
	_globe.add_child(_city)
	_city.hide()
	get_viewport().size_changed.connect(_fit_menu)


func is_flying() -> bool:
	return _flight != null


func show_menu() -> void:
	cancel()
	_menu_framing = true
	_show_city(true)
	_star.hide()
	_camera.transform = _view(Vector3(0, -0.05, 0.32), Vector3(0, 12.65, 8.2))
	_fit_menu()


func _fit_menu() -> void:
	if _menu_framing:
		var wide := get_viewport().get_visible_rect().size.aspect() >= 1.46
		_camera.h_offset = -3.65 if wide else 0.0


func reset_for_level() -> void:
	cancel()
	_menu_framing = false
	_show_city(false)
	_camera.transform = _play_view
	_camera.h_offset = 0.0


func cancel() -> void:
	if _flight != null:
		_flight.kill()
		_flight = null
	_veil.color.a = 0.0
	_globe.set_controls_enabled(true)


func fly(from: int, destination: int, depart: Callable, prepare: Callable, arrive: Callable) -> void:
	_menu_framing = false
	_globe.set_controls_enabled(false)
	_flight = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if from > 0 or not _city.visible:
		_flight.tween_property(_camera, "transform", _wide_play_view(), 0.32)
		_fade_to(1.0, COVER)
		_flight.tween_callback(_show_departure.bind(from, depart))
		_fade_to(0.0, 0.18)
		_flight.parallel().tween_property(_camera, "transform", _overview_view(), 0.47)
		_flight.tween_interval(0.18)
	else:
		_position_star(destination)
		_flight.tween_interval(0.18)

	_flight.tween_property(_camera, "transform", _district_view(destination), 0.71)
	_flight.parallel().tween_property(_camera, "h_offset", 0.0, 0.71)
	_flight.parallel().tween_property(_star, "position", _stop_position(destination) + Vector3.UP * 0.42, 0.71)
	_fade_to(1.0, COVER)
	_flight.tween_callback(_prepare_arrival.bind(prepare))
	_fade_to(0.0, ARRIVAL)
	_flight.parallel().tween_property(_camera, "transform", _play_view, ARRIVAL)
	_flight.tween_callback(_arrive.bind(arrive))


func _show_departure(from: int, depart: Callable) -> void:
	depart.call()
	_show_city(true)
	_position_star(from)
	_camera.transform = _district_view(from)


func _prepare_arrival(prepare: Callable) -> void:
	_show_city(false)
	prepare.call()
	_camera.transform = _wide_play_view()
	_camera.h_offset = 0.0


func _arrive(arrive: Callable) -> void:
	_flight = null
	_globe.set_controls_enabled(true)
	arrive.call()


func _fade_to(alpha: float, duration: float) -> void:
	_flight.tween_property(_veil, "color:a", alpha, duration)


func _show_city(show: bool) -> void:
	_city.visible = show
	_globe.snow.visible = not show
	_globe.snow.set_physics_process(not show)


func _overview_view() -> Transform3D:
	return _view(Vector3(0, 0.35, 0), Vector3(0, 13.1, 8.0))


func _district_view(district: int) -> Transform3D:
	var focus := _stop_position(district) * 0.52
	return _view(focus, focus + Vector3(0, 10.1, 7.15))


func _position_star(district: int) -> void:
	_star.position = _stop_position(district) + Vector3.UP * 0.42
	_star.show()


func _stop_position(district: int) -> Vector3:
	var marker := _city.get_node_or_null("Stops/Stop%d" % district) as Node3D
	return marker.position if marker != null else Vector3(0, 0.45, 0)


func _wide_play_view() -> Transform3D:
	return _view(Vector3(0, 0.3, 0), _play_view.origin + Vector3(0, 1.45, 0.9))


func _view(focus: Vector3, origin: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, origin).looking_at(focus)
