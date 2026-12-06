extends Node
## ЗАГОТОВКА для B: мышь и клавиатура. Камера рук посылает те же самые сигналы.

## Какую долю высоты окна надо протянуть мышью до полного наклона.
const DRAG_SHARE := 0.35
const SHAKE_POWER := 1.0

var _dragging := false
var _drag_start := Vector2.ZERO
var _finger := -1
var _touch_start := Vector2.ZERO
var _touch_dragged := false


func _ready() -> void:
	Events.level_started.connect(func(_index: int) -> void: _reset_touch())
	Events.menu_opened.connect(_reset_touch)
	Events.district_travel_started.connect(func(_from: int, _to: int) -> void: _reset_touch())


func touch_is_active() -> bool:
	return _finger >= 0


func _reset_touch() -> void:
	if _finger >= 0:
		_finger = -1
		Events.tilt_changed.emit(Vector2.ZERO)


func _input(event: InputEvent) -> void:
	# Release even when the finger ends on top of a button.
	if event is InputEventScreenTouch and event.index == _finger and not event.pressed:
		_reset_touch()
		if not _touch_dragged and not event.canceled:
			Events.ice_requested.emit(event.position)
		get_viewport().set_input_as_handled()



# _unhandled_input не срабатывает, когда игрок нажимает кнопки интерфейса.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and _finger < 0:
		_finger = event.index
		_touch_start = event.position
		_touch_dragged = false
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index == _finger:
		var move: Vector2 = event.position - _touch_start
		if move.length() > 12.0 or _touch_dragged:
			_touch_dragged = true
			_emit_tilt(move)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		_handle_button(event)
	elif event is InputEventMouseMotion and _dragging and event.device != InputEvent.DEVICE_ID_EMULATION:
		_emit_tilt(event.position - _drag_start)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)


func _emit_tilt(move: Vector2) -> void:
	var frame := get_viewport().get_visible_rect().size
	var reach := minf(frame.x, frame.y) * DRAG_SHARE
	Events.tilt_changed.emit((move / reach).clamp(-Vector2.ONE, Vector2.ONE))


func _handle_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_drag_start = event.position
		if not event.pressed:
			Events.tilt_changed.emit(Vector2.ZERO)
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		Events.ice_requested.emit(event.position)


# physical_keycode: клавиша работает и в русской, и в казахской раскладке.
func _handle_key(event: InputEventKey) -> void:
	if event.physical_keycode == KEY_SPACE:
		Events.shake_requested.emit(SHAKE_POWER)
	elif event.physical_keycode == KEY_R:
		Events.restart_pressed.emit()
