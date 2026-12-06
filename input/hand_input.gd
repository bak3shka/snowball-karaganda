extends Node
## Управление руками в веб-сборке через MediaPipe Hands (input/hand_tracking/hand_tracker.js) и JavaScriptBridge.
## Посылает те же сигналы Events, что и mouse_input.gd. Если камера выключена, запрещена
## или рук не видно, сразу уступает управление мыши и клавиатуре.

# Enable once the model's redistribution terms have been documented.
const GESTURES_AVAILABLE := false
const TILT_SMOOTHNESS := 14.0
const TILT_EPS := 0.005

var _want_enabled := false
var _bridge_started := false
var _status := "off"
var _hands_driving_tilt := false
var _smoothed_tilt := Vector2.ZERO
var _last_emitted_tilt := Vector2.ZERO
var _last_shake_seq := 0
var _last_ice_seq := 0


func _ready() -> void:
	Events.camera_toggled.connect(_on_camera_toggled)
	_set_status("off")


func _unhandled_input(event: InputEvent) -> void:
	if not GESTURES_AVAILABLE or not OS.has_feature("web"):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_C:
			Events.camera_toggled.emit(not _want_enabled)


func _process(delta: float) -> void:
	if not OS.has_feature("web") or not _want_enabled:
		return

	if not _is_tracker_ready():
		return

	if not _bridge_started:
		_bridge_started = true
		_start_tracker()
		return

	var raw := String(JavaScriptBridge.eval("window.SnowBallHands.getStateJson()"))
	if raw.is_empty():
		return
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	var data := parsed as Dictionary

	var next_status := String(data.get("status", "off"))
	_set_status(next_status)

	if next_status == "denied":
		_want_enabled = false
		_bridge_started = false
		_release_hand_tilt()
		return

	if next_status != "ok":
		_release_hand_tilt()
		return

	_handle_tilt(data, delta)
	_handle_gestures(data)


func _handle_tilt(data: Dictionary, delta: float) -> void:
	# Если игрок тянет мышью, руки не мешают.
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or $"../MouseInput".touch_is_active():
		_hands_driving_tilt = false
		return

	var target := Vector2(
		float(data.get("tiltX", 0.0)),
		float(data.get("tiltY", 0.0))
	).clamp(-Vector2.ONE, Vector2.ONE)

	_smoothed_tilt = _smoothed_tilt.lerp(target, 1.0 - exp(-TILT_SMOOTHNESS * delta))
	if _smoothed_tilt.length() < TILT_EPS and target == Vector2.ZERO:
		_smoothed_tilt = Vector2.ZERO

	if not _hands_driving_tilt or not _smoothed_tilt.is_equal_approx(_last_emitted_tilt):
		_hands_driving_tilt = true
		_last_emitted_tilt = _smoothed_tilt
		Events.tilt_changed.emit(_smoothed_tilt)


func _handle_gestures(data: Dictionary) -> void:
	var shake_seq := int(data.get("shakeSeq", 0))
	if shake_seq > _last_shake_seq:
		_last_shake_seq = shake_seq
		var power := clampf(float(data.get("shakePower", 1.0)), 0.0, 1.0)
		Events.shake_requested.emit(power)

	var ice_seq := int(data.get("iceSeq", 0))
	if ice_seq > _last_ice_seq:
		_last_ice_seq = ice_seq
		var vp_size := get_viewport().get_visible_rect().size
		var screen_pos := Vector2(
			clampf(float(data.get("iceX", 0.5)), 0.0, 1.0) * vp_size.x,
			clampf(float(data.get("iceY", 0.5)), 0.0, 1.0) * vp_size.y
		)
		Events.ice_requested.emit(screen_pos)


func _on_camera_toggled(enabled: bool) -> void:
	if not GESTURES_AVAILABLE or not OS.has_feature("web"):
		_want_enabled = false
		_set_status("off")
		return

	_want_enabled = enabled
	if enabled:
		_status = "off"
		_ensure_tracker_script()
		if _is_tracker_ready() and not _bridge_started:
			_bridge_started = true
			_start_tracker()
	else:
		_bridge_started = false
		if _is_tracker_ready():
			JavaScriptBridge.eval("window.SnowBallHands.stop()")
		_release_hand_tilt()
		_set_status("off")


func _start_tracker() -> void:
	var labels := {
		"one": tr("CAMERA_ONE"), "two": tr("CAMERA_TWO"),
		"show": tr("CAMERA_SHOW"), "loading": tr("CAMERA_LOAD"),
	}
	JavaScriptBridge.eval("window.SnowBallHands.setLabels(%s); window.SnowBallHands.start()" % JSON.stringify(labels))


func _release_hand_tilt() -> void:
	_smoothed_tilt = Vector2.ZERO
	if _hands_driving_tilt:
		_hands_driving_tilt = false
		_last_emitted_tilt = Vector2.ZERO
		Events.tilt_changed.emit(Vector2.ZERO)


func _set_status(next_status: String) -> void:
	if next_status == _status:
		return
	_status = next_status
	Events.camera_status.emit(_status)


func _is_tracker_ready() -> bool:
	return bool(JavaScriptBridge.eval("Boolean(window.SnowBallHands)"))


func _ensure_tracker_script() -> void:
	JavaScriptBridge.eval(
		"(function(){"
		+ "if(window.SnowBallHands||document.getElementById('snowball-hand-tracker'))return;"
		+ "var s=document.createElement('script');"
		+ "s.id='snowball-hand-tracker';"
		+ "s.src='./hand_tracker.js';"
		+ "document.head.appendChild(s);"
		+ "})();"
	)
