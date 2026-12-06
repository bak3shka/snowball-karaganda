extends CanvasLayer
## Web rendering budget. The selected stage lasts until the game is reloaded.

const SAMPLE_USEC := 3_000_000
const LEVEL_WARMUP_USEC := 5_000_000
const MIN_FPS := 40.0
const LAST_STAGE := 3

var _auto_quality := OS.has_feature("web")
var _playing := false
var _focused := true
var _tab_visible := true
var _document: JavaScriptObject
var _visibility_callback: JavaScriptObject
var _warmup_left := LEVEL_WARMUP_USEC
var _warmup_tick := 0
var _stage := 0
var _sample_start := 0
var _frames := 0
var _hud_wait := 0.0
var _sun: DirectionalLight3D
var _air: SnowAir
var _glass: MeshInstance3D

@onready var _hud: Label = $FPS


func configure(sun: DirectionalLight3D, air: SnowAir, glass: MeshInstance3D) -> void:
	_sun = sun
	_air = air
	_glass = glass


func _ready() -> void:
	Events.level_started.connect(func(_index: int) -> void: _set_playing(true))
	Events.district_travel_started.connect(func(_from: int, _to: int) -> void: _set_playing(false))
	Events.level_won.connect(func(_time: float, _gifts: int) -> void: _set_playing(false))
	Events.level_lost.connect(func(_reason: String) -> void: _set_playing(false))
	Events.menu_opened.connect(func() -> void: _set_playing(false))
	get_window().focus_entered.connect(func() -> void: _set_focused(true))
	get_window().focus_exited.connect(func() -> void: _set_focused(false))
	if OS.has_feature("web"):
		_document = JavaScriptBridge.get_interface("document")
		if _document != null:
			_visibility_callback = JavaScriptBridge.create_callback(_on_visibility_changed)
			_document.addEventListener("visibilitychange", _visibility_callback)
			_on_visibility_changed([])


func _exit_tree() -> void:
	if _document != null:
		_document.removeEventListener("visibilitychange", _visibility_callback)


func _on_visibility_changed(_args: Array) -> void:
	_tab_visible = not bool(_document.hidden)
	_reset_measurement_clock()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F3 and event.pressed and not event.echo:
		_hud.visible = not _hud.visible
		_hud_wait = 0.0
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _hud.visible:
		_hud_wait -= delta
		if _hud_wait <= 0.0:
			_hud.text = tr("FPS_FMT") % [Engine.get_frames_per_second(), _stage]
			_hud_wait = 0.25
	if not _playing or not _focused or not _tab_visible:
		return
	var now := Time.get_ticks_usec()
	if _warmup_left > 0:
		if _warmup_tick > 0:
			_warmup_left -= now - _warmup_tick
		_warmup_tick = now
		if _warmup_left > 0:
			return
	if _hud.visible or (_auto_quality and _stage < LAST_STAGE):
		_sample(now)


func _set_playing(playing: bool) -> void:
	_playing = playing
	if _playing:
		_warmup_left = LEVEL_WARMUP_USEC
	_reset_measurement_clock()


func _set_focused(focused: bool) -> void:
	_focused = focused
	_reset_measurement_clock()


func _reset_measurement_clock() -> void:
	_warmup_tick = 0
	_reset_sample()


func _reset_sample() -> void:
	_sample_start = 0
	_frames = 0


func _sample(now: int) -> void:
	if _sample_start == 0:
		_sample_start = now
		return
	_frames += 1
	var elapsed := now - _sample_start
	if elapsed < SAMPLE_USEC:
		return
	var fps := _frames * 1_000_000.0 / elapsed
	if _hud.visible:
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		print("Render quality %d: %.2f FPS, %d frames / %.2f s, %d draws/frame" % [
			_stage, fps, _frames, elapsed / 1_000_000.0, draws,
		])
	_reset_sample()
	if _auto_quality and _stage < LAST_STAGE and fps < MIN_FPS:
		_lower_quality()


func _lower_quality() -> void:
	_stage += 1
	match _stage:
		1:
			_sun.shadow_enabled = false
		2:
			_air.reduce_visual_density()
		3:
			if _glass != null:
				var dome := _glass.mesh.duplicate() as SphereMesh
				dome.radial_segments = 32
				dome.rings = 16
				var material := dome.material.duplicate() as ShaderMaterial
				material.set_shader_parameter("simple_glass", true)
				dome.material = material
				_glass.mesh = dome
