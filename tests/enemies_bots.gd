extends Node
## Боты для подбора баланса мышей: настоящая сцена main, демо-уровень, много забегов.
## Запуск: godot --headless --fixed-fps 60 --path . res://tests/enemies_bots.tscn -- --demo=mice --bot=idle --runs=20
## bot: idle (ничего), sweep (мыши: наклон от героя к ближней мыши), king (король: к ближнему к нему краю 1.5 с, пауза 0.5 с).
## Ограничения как у человека: видит мир с задержкой REACTION, решает не чаще DECIDE_EVERY.

const MAIN_SCENE := preload("res://main/main.tscn")
const MAX_SEC := 75.0
const REACTION := 0.35 # с: задержка взгляда
const STALE_DEFAULT := "3" # с: так долго стоим на месте, значит топчемся: меняем приём (снег к краю)
const GIVE_UP_SEC := 30.0 # с: совсем застряли, на 5 с из 10 бросаем наклон: пусть подходят
const DECIDE_EVERY := 0.5 # с: как часто меняет наклон

var _main: Node
var _outcome := ""
var _time := 0.0
var _next_shake := 3.5
var stale_sec := float(_options().get("stale", STALE_DEFAULT))
var _held := 0.0 # сколько секунд подряд герой стоит
var _view: Array[Dictionary] = [] # снимки мира по кадрам, последний свежий
var bot_rim := OS.get_cmdline_user_args().has("--rim=1") # наклон к ближнему краю, а не от героя
var bot_range := float(_options().get("range", "99")) # дальше этого мышь не трогаем
var _verbose := OS.get_cmdline_user_args().has("--verbose=1")


func _ready() -> void:
	var opts := _options()
	Events.level_won.connect(func(_t: float, _g: int) -> void: _outcome = "won")
	Events.level_lost.connect(func(reason: String) -> void: _outcome = reason)
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	var results := {}
	var won_times: Array[float] = []
	var all_times: Array[float] = []
	for run in int(opts.get("runs", "10")):
		if run == 0:
			Events.play_pressed.emit()
		else:
			Events.restart_pressed.emit()
		await _play_one(opts.get("bot", "idle"))
		results[_outcome] = int(results.get(_outcome, 0)) + 1
		var enemies: Enemies = _main.get("_enemies")
		all_times.append(_time)
		if _outcome == "won":
			won_times.append(_time)
		print("run %d: %s by %s, king %d, %.1f s" % [run, _outcome, "king" if enemies.caught_by != null and enemies.caught_by.is_king else "mouse", enemies.king_count, _time])
	won_times.sort()
	all_times.sort()
	print("BOT %s %s: %s, won times %s, max any %.1f s" % [opts.get("demo", ""), opts.get("bot", "idle"), str(results), str(won_times.map(func(t: float) -> float: return snappedf(t, 0.1))), all_times.back()])
	get_tree().quit()


func _options() -> Dictionary:
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=")
		if kv.size() == 2:
			opts[kv[0]] = kv[1]
	return opts


## Встряска: always (по таймеру), off, calm (только когда страшных мышей нет: сровнять снег).
func _may_shake(enemies: Enemies) -> bool:
	var mode: String = _options().get("shake", "off" if _options().get("bot", "") == "king" else "always")
	if mode == "off":
		return false
	if mode == "calm":
		return enemies.mice.all(func(m: Mouse) -> bool: return not m.is_scary())
	return true


## Снимок мира: герой и мыши (позиция, страшная ли, король ли).
func _snapshot(enemies: Enemies, hero: Node3D) -> Dictionary:
	var mice: Array = []
	for m in enemies.mice:
		mice.append([m.position, m.is_scary(), m.is_king])
	return {"hero": hero.position, "mice": mice}


func _play_one(bot: String) -> void:
	_outcome = ""
	_time = 0.0
	_next_shake = 3.5
	_view.clear()
	_held = 0.0
	var decide_at := 0.0
	var tilt := Vector2.ZERO
	var enemies: Enemies = _main.get("_enemies")
	var hero: Node3D = _main.get("_session").get_node("Postman")
	while _outcome == "" and _time < MAX_SEC:
		await get_tree().physics_frame
		_time += 1.0 / 60.0
		_view.append(_snapshot(enemies, hero))
		if _view.size() > int(REACTION * 60.0) + 1:
			_view.pop_front()
		if _time >= decide_at and bot != "idle":
			decide_at = _time + DECIDE_EVERY + randf() * 0.3 # человек не метроном
			var seen: Dictionary = _view[0]
			tilt = _sweep(seen) if bot == "sweep" else _king(seen, _time)
			_held = _held + DECIDE_EVERY if enemies.is_holding() else 0.0
			if _held > GIVE_UP_SEC and fmod(_held - GIVE_UP_SEC, 10.0) < 5.0:
				tilt = Vector2.ZERO # надоело: пусть подходят
		Events.tilt_changed.emit(tilt)
		if _time > _next_shake and bot != "idle" and _may_shake(enemies):
			_next_shake = _time + 5.2 + randf() * 1.5 # снег снова разровнен по всей площадке
			Events.shake_requested.emit(1.0)
		if _verbose and int(_time * 60.0) % 30 == 0:
			print("%.1f hero %s hold %s mice %s" % [_time, hero.position.snapped(Vector3.ONE * 0.1), enemies.is_holding(), enemies.mice.map(func(m: Mouse) -> String: return "%s:%d" % [str(m.position.snapped(Vector3.ONE * 0.1)), m.state])])
	if _outcome == "":
		_outcome = "timeout"
	Events.tilt_changed.emit(Vector2.ZERO)


## Ближайшая страшная мышь к герою: [позиция, король ли], или null.
func _nearest(seen: Dictionary, king_bonus: float) -> Variant:
	var hero: Vector3 = seen["hero"]
	var best: Variant = null
	var best_gap := 1e9
	for m: Array in seen["mice"]:
		var p: Vector3 = m[0]
		var gap := Vector2(p.x - hero.x, p.z - hero.z).length() - (king_bonus if m[2] else 0.0)
		if m[1] and gap < best_gap:
			best_gap = gap
			best = m
	return best


## Наклон так, чтобы снег шёл от героя к ближней мыши: её сносит к краю.
func _sweep(seen: Dictionary) -> Vector2:
	var best: Variant = _nearest(seen, 0.0)
	if best == null:
		return Vector2.ZERO
	var p: Vector3 = (best as Array)[0]
	var hero: Vector3 = seen["hero"]
	if Vector2(p.x - hero.x, p.z - hero.z).length() > bot_range:
		return Vector2.ZERO # далеко: не трогаем, пусть подходит
	var rim := bot_rim != (_held > stale_sec)
	if rim and Vector2(p.x, p.z).length() > 1.5:
		return Vector2(p.x, p.z).normalized() # снег к краю, где мышь: там она утонет
	return Vector2(p.x - hero.x, p.z - hero.z).normalized()


## К ближнему к герою врагу (король в приоритете): наклон 1.5 с, потом пауза 0.5 с.
func _king(seen: Dictionary, now: float) -> Vector2:
	if fmod(now, 2.0) > 1.5:
		return Vector2.ZERO
	var best: Variant = _nearest(seen, 3.0)
	if best == null:
		return Vector2.ZERO
	var p: Vector3 = (best as Array)[0]
	var hero: Vector3 = seen["hero"]
	if bot_rim:
		return Vector2(p.x, p.z).normalized()
	return Vector2(p.x - hero.x, p.z - hero.z).normalized()
