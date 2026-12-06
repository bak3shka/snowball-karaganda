class_name GameAudio
extends Node

const SETTINGS_PATH := "user://audio.cfg"
const FALLBACK_MUSIC := preload("res://audio/winter_music.ogg")
const DISTRICT_MUSIC := [
	"res://audio/music/sugar_plum.ogg",
	"res://audio/music/flowers.ogg",
	"res://audio/music/russian_dance.ogg",
]
const MUSIC_FADE := 1.5
const DUCK_TIME := 2.0
const DUCK_DB := -9.0
const SILENT_DB := -80.0
const FLOW := preload("res://audio/snow_flow.ogg")
const CUES := {
	&"button": preload("res://audio/button.ogg"),
	&"shake": preload("res://audio/shake.ogg"),
	&"pit": preload("res://audio/pit_filled.ogg"),
	&"fall": preload("res://audio/hero_fall.ogg"),
	&"buried": preload("res://audio/hero_buried.ogg"),
	&"caught": preload("res://audio/hero_caught.ogg"),
	&"king": preload("res://audio/king_buried.ogg"),
	&"win": preload("res://audio/star_win.ogg"),
	&"defeat": preload("res://audio/defeat.ogg"),
}

@onready var _globe: Globe = $"../Globe"
var _has_output := DisplayServer.get_name() != "headless"
var _enabled := true
var _active := false
var _pit_samples: Array[Vector3] = []
var _pit_announced := false
var _check_wait := 0.0
var _flow_gain := 0.0
var _flow_target := 0.0
var _music: AudioStreamPlayer
var _other_music: AudioStreamPlayer
var _crossfade: Tween
var _duck: Tween
var _music_bus: int
var _music_bus_db: float
var _music_started := false
var _flow: AudioStreamPlayer
var _cues: Dictionary[StringName, AudioStreamPlayer] = {}


func _ready() -> void:
	_music = _player(null, &"Music")
	_other_music = _player(null, &"Music")
	_music_bus = AudioServer.get_bus_index(&"Music")
	_music_bus_db = AudioServer.get_bus_volume_db(_music_bus)
	_flow = _player(FLOW, &"SFX")
	for cue: StringName in CUES:
		_cues[cue] = _player(CUES[cue], &"SFX")
	_cues[&"defeat"].volume_db = -6.0
	var settings := ConfigFile.new()
	if settings.load(SETTINGS_PATH) == OK:
		_enabled = bool(settings.get_value("audio", "enabled", true))
	_apply_mute()
	Events.play_pressed.connect(_start_music)
	Events.menu_opened.connect(func() -> void:
		_stop_level()
		_select_music(1))
	Events.district_travel_started.connect(func(_from: int, destination: int) -> void:
		_stop_level()
		_select_music(destination))
	Events.level_won.connect(_on_win)
	Events.level_lost.connect(_on_loss)
	Events.king_buried.connect(func(_count: int) -> void:
		if _active:
			_play(&"king"))
	_globe.shake_accepted.connect(func() -> void:
		if _active:
			_play(&"shake"))


func _exit_tree() -> void:
	AudioServer.set_bus_volume_db(_music_bus, _music_bus_db)
	for player: AudioStreamPlayer in get_children():
		player.stop()


func _player(stream: AudioStreamOggVorbis, bus_name: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	if OS.has_feature("web"):
		player.playback_type = AudioServer.PLAYBACK_TYPE_SAMPLE
	player.stream = stream
	player.bus = bus_name
	add_child(player)
	return player


func is_enabled() -> bool:
	return _enabled


func toggle_sound() -> void:
	_enabled = not _enabled
	_apply_mute()
	var settings := ConfigFile.new()
	settings.set_value("audio", "enabled", _enabled)
	settings.save(SETTINGS_PATH)
	if not _enabled:
		_stop_flow()
	else:
		play_click()


func _apply_mute() -> void:
	for bus_name in [&"Music", &"SFX"]:
		AudioServer.set_bus_mute(AudioServer.get_bus_index(bus_name), not _enabled)


func play_click() -> void:
	_play(&"button")


func _start_music() -> void:
	_music_started = _has_output
	_select_music(1)


func _select_music(index: int) -> void:
	if not _music_started:
		return
	var path: String = DISTRICT_MUSIC[clampi(index - 1, 0, DISTRICT_MUSIC.size() - 1)]
	var track := load(path) as AudioStreamOggVorbis if ResourceLoader.exists(path) else FALLBACK_MUSIC
	if _music.playing and _music.stream == track:
		return
	if not _music.playing:
		_music.stream = track
		_music.volume_db = 0.0
		_music.play()
		return
	if _crossfade != null:
		_crossfade.kill()
	var outgoing := _music
	var incoming := _other_music
	if not incoming.playing or incoming.stream != track:
		incoming.stop()
		incoming.stream = track
		incoming.volume_db = SILENT_DB
		incoming.play()
	_music = incoming
	_other_music = outgoing
	var fade_out := db_to_linear(outgoing.volume_db)
	var fade_in := db_to_linear(incoming.volume_db)
	_crossfade = create_tween()
	_crossfade.tween_method(func(weight: float) -> void:
		outgoing.volume_db = linear_to_db(maxf(0.0001, fade_out * (1.0 - weight)))
		incoming.volume_db = linear_to_db(lerpf(fade_in, 1.0, weight)),
		0.0, 1.0, MUSIC_FADE)
	_crossfade.tween_callback(outgoing.stop)


func _duck_music() -> void:
	if not _music_started:
		return
	if _duck != null:
		_duck.kill()
	_duck = create_tween()
	_duck.tween_method(_set_music_bus_db, AudioServer.get_bus_volume_db(_music_bus), _music_bus_db + DUCK_DB, 0.12)
	_duck.tween_interval(DUCK_TIME - 0.12 - 0.35)
	_duck.tween_method(_set_music_bus_db, _music_bus_db + DUCK_DB, _music_bus_db, 0.35)


func _set_music_bus_db(volume_db: float) -> void:
	AudioServer.set_bus_volume_db(_music_bus, volume_db)


func start_level(level: Node3D, index: int) -> void:
	_stop_level()
	_select_music(index)
	_active = true
	_pit_announced = false
	if index != 1:
		return
	var pit := level.get_node_or_null("Pit") as MeshInstance3D
	if pit == null or not pit.mesh is BoxMesh:
		return
	# Sample along the courtyard crossing, using the same floor threshold as the hero.
	var half_width := (pit.mesh as BoxMesh).size.x * 0.5
	for fraction in [-0.65, 0.0, 0.65]:
		_pit_samples.append(pit.position + Vector3(half_width * fraction, 0, 0))


func _stop_flow() -> void:
	_flow.stop()
	_flow_gain = 0.0
	_flow_target = 0.0


func _stop_level() -> void:
	_active = false
	_pit_samples.clear()
	_check_wait = 0.0
	_stop_flow()


func _on_win(_time: float, _gifts: int) -> void:
	if _active:
		_stop_level()
		_duck_music()
		_play(&"win")


func _on_loss(reason: String) -> void:
	if not _active:
		return
	_stop_level()
	_duck_music()
	var cue := StringName(reason)
	if cue in [&"fall", &"buried", &"caught"]:
		_play(cue)
	_play(&"defeat")


func _play(cue: StringName) -> void:
	if _has_output and _enabled:
		_cues[cue].play()


func _process(delta: float) -> void:
	if not _active or not _has_output:
		return
	_check_wait -= delta
	if _check_wait <= 0.0:
		_check_wait = 0.10
		if not _pit_announced and not _pit_samples.is_empty() and _pit_samples.all(
			func(pos: Vector3) -> bool: return _globe.snow.get_height(pos) >= GameSession.PIT_FLOOR_LIMIT
		):
			_pit_announced = true
			_play(&"pit")
		if _enabled:
			_update_flow_target()
	if not _enabled:
		return
	_flow_gain = lerpf(_flow_gain, _flow_target, 1.0 - exp(-8.0 * delta))
	if _flow_gain > 0.015:
		_flow.volume_db = linear_to_db(_flow_gain * 0.40)
		if not _flow.playing:
			_flow.play()
	elif _flow.playing:
		_flow.stop()


func _update_flow_target() -> void:
	var speed := 0.0
	for x in range(-3, 4):
		for z in range(-3, 4):
			speed += _globe.snow.get_flow(Vector3(x, 0, z)).length()
	_flow_target = smoothstep(0.025, 1.10, speed / 49.0)
