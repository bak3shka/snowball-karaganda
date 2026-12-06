extends RefCounted

const STEP := 0.26
const REACH := 0.14

class Route:
	var id: StringName
	var waypoints := PackedVector3Array()
	var samples := PackedVector3Array()
	var ice_point := Vector3.INF
	var ramp_point := Vector3.INF
	var ramp_height := 0.0


var _fork: Vector3
var _goal: Vector3
var _routes: Array[Route] = []
var _chosen: Route
var _waypoint := 0
var _at_fork := false


func _init(level: Node3D, layout: Node3D, goal: Vector3) -> void:
	_fork = level.to_local(layout.get_node("Fork").global_position)
	_goal = goal
	# The scene orders the priority: if both routes are ready, take the first.
	for branch in layout.get_children():
		if branch is Marker3D:
			continue
		var route := Route.new()
		route.id = branch.name
		var previous := _fork
		for marker in branch.get_children():
			var point := level.to_local(marker.global_position)
			route.waypoints.append(point)
			if marker.get_meta("requires_ice", false):
				route.ice_point = point
			if marker.has_meta("min_height"):
				route.ramp_point = point
				route.ramp_height = float(marker.get_meta("min_height"))
			_sample_segment(route, previous, point)
			previous = point
		_sample_segment(route, previous, _goal)
		_routes.append(route)


func target(position: Vector3, snow: SnowField, min_height: float, max_drop: float) -> Vector3:
	if not _at_fork:
		if _distance(position, _fork) > REACH:
			return _fork
		_at_fork = true

	if _chosen == null:
		for route in _routes:
			if _is_ready(route, snow, min_height, max_drop):
				_chosen = route
				Events.route_selected.emit(route.id)
				break
		if _chosen == null:
			return Vector3.INF

	if _waypoint < _chosen.waypoints.size():
		var next := _chosen.waypoints[_waypoint]
		if _distance(position, next) > REACH:
			return next
		_waypoint += 1
		if _waypoint < _chosen.waypoints.size():
			return _chosen.waypoints[_waypoint]
	return _goal


func _is_ready(route: Route, snow: SnowField, min_height: float, max_drop: float) -> bool:
	if route.ice_point != Vector3.INF and not snow.is_frozen(route.ice_point):
		return false
	if route.ramp_point != Vector3.INF and snow.get_height(route.ramp_point) < route.ramp_height:
		return false
	var previous_height := snow.get_height(_fork)
	for p in route.samples:
		if snow.is_blocked(p) or not snow.is_inside(p):
			return false
		var height := snow.get_height(p)
		if height < min_height or previous_height - height > max_drop:
			return false
		previous_height = height
	return true


func _distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _sample_segment(route: Route, from: Vector3, to: Vector3) -> void:
	var count := maxi(1, ceili(_distance(from, to) / STEP))
	for step in range(1, count + 1):
		route.samples.append(from.lerp(to, float(step) / count))
