class_name DistrictScore
extends RefCounted

const STORE_KEY := "snowball.best.v1"
const SAVE_PATH := "user://district_scores.json"
const TARGET_SECONDS := [32.0, 50.0, 65.0]

var _best: Dictionary = {}
var _initial := 0.0
var _snow: SnowField


func load_records() -> void:
	var raw := ""
	if OS.has_feature("web"):
		raw = String(JavaScriptBridge.eval(
			"(()=>{try{return localStorage.getItem('snowball.best.v1')||''}catch{return ''}})()"))
	elif FileAccess.file_exists(SAVE_PATH):
		raw = FileAccess.get_file_as_string(SAVE_PATH)
	if raw.is_empty():
		return
	var parsed := JSON.new()
	if parsed.parse(raw) == OK and parsed.data is Dictionary:
		_best = parsed.data


func begin(snow: SnowField) -> void:
	_snow = snow
	_initial = snow.snow_inventory().x


func finish(district: int, seconds: float) -> Dictionary:
	var amounts := _snow.snow_inventory()
	var loss := clampf((_initial + amounts.y - amounts.x) / maxf(_initial, 0.001), 0.0, 1.0)
	var target := float(TARGET_SECONDS[clampi(district - 1, 0, TARGET_SECONDS.size() - 1)])
	var stars := 1
	if seconds <= target and loss <= 0.02:
		stars = 3
	elif seconds <= target * 1.35 and loss <= 0.08:
		stars = 2
	var key := str(district)
	var stored: Variant = _best.get(key)
	var previous: Dictionary = stored if stored is Dictionary else {}
	var previous_stars := int(previous.get("stars", 0))
	if stars > previous_stars or (stars == previous_stars and seconds < float(previous.get("seconds", INF))):
		_best[key] = {"stars": stars, "seconds": seconds}
		_save_records()
	return {"stars": stars, "loss": loss, "best": _best[key]}


func _save_records() -> void:
	var raw := JSON.stringify(_best)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("(()=>{try{localStorage.setItem('%s',%s)}catch{}})()" % [STORE_KEY, JSON.stringify(raw)])
	else:
		var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if file != null:
			file.store_string(raw)
