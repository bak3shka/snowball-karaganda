extends Node3D

@onready var _body: Node3D = $Body
@onready var _left_leg: Node3D = $Body/LeftLeg
@onready var _right_leg: Node3D = $Body/RightLeg
@onready var _left_arm: Node3D = $Body/LeftArm

var _walking := false
var _phase := 0.0
var _final_level := false


func _ready() -> void:
	Events.postman_state_changed.connect(_on_state_changed)
	Events.level_started.connect(_on_level_started)


func _on_level_started(index: int) -> void:
	_final_level = index == 3
	$Body/CarriedStar.show()


func _on_state_changed(state: String) -> void:
	_walking = state == "walk"
	if _final_level and state == "win":
		$Body/CarriedStar.hide()


func _process(delta: float) -> void:
	var stride := 0.0
	if _walking:
		_phase += delta * 8.0
		stride = sin(_phase)
	var blend := 1.0 - exp(-delta * 16.0)
	_left_leg.rotation.x = lerpf(_left_leg.rotation.x, stride * 0.33, blend)
	_right_leg.rotation.x = lerpf(_right_leg.rotation.x, -stride * 0.33, blend)
	_left_arm.rotation.x = lerpf(_left_arm.rotation.x, -0.16 - stride * 0.18, blend)
	_body.position.y = lerpf(_body.position.y, absf(stride) * 0.021, blend)
