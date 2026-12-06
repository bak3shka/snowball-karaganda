extends SceneTree

const WARMUP := 24
const SAMPLES := 42

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run the profiler with a graphical display.")
		quit(2)
		return
	seed(46)
	root.size = Vector2i(1280, 720)
	var scene := (load("res://main/main.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var sun: DirectionalLight3D = scene.get_node("Sun")
	print("RENDER ", RenderingServer.get_video_adapter_name(), " ", root.size)
	await _record("overview")
	scene.call("_start_level", 1)
	await _record("yard")
	sun.shadow_enabled = false
	await _record("yard_without_shadows")
	sun.shadow_enabled = true
	scene.call("_start_level", 2)
	await _record("park")
	scene.call("_start_level", 3)
	scene.get_node("Globe/GameSession").set_process(false)
	scene.get_node("Globe/GameSession").set_physics_process(false)
	scene.get_node("Globe/Enemies").set_physics_process(false)
	await _record("square_storm")
	quit()


func _record(label: String) -> void:
	for frame in WARMUP:
		await RenderingServer.frame_post_draw
	var times: Array[float] = []
	var draws: Array[int] = []
	var tris: Array[int] = []
	var previous := Time.get_ticks_usec()
	for frame in SAMPLES:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - previous) / 1000.0)
		previous = now
		draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		tris.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	times.sort()
	draws.sort()
	tris.sort()
	print("SAMPLE,%s,%.1f,%.1f,%d,%d" % [label, times[SAMPLES/2], times[ceili(SAMPLES * 0.95) - 1], draws[SAMPLES/2], tris[SAMPLES/2]])
