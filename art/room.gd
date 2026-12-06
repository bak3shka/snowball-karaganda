extends CanvasLayer

@onready var _camera: Camera3D = $"../Camera3D"
@onready var _globe: Node3D = $"../Globe"
@onready var _shadow: ColorRect = $ContactShadow


func _process(_delta: float) -> void:
	var center := _globe.position
	var right := _camera.global_basis.x * 4.6
	var front := _camera.global_basis.z
	front.y = 0.0
	var foot := center + front.normalized() * 4.38 - Vector3.UP * 0.90
	var width := _camera.unproject_position(center + right).distance_to(_camera.unproject_position(center - right))
	var size := Vector2(width * 1.24, width * 0.31)
	_shadow.size = size
	_shadow.position = _camera.unproject_position(foot) - size * Vector2(0.52, 0.39)
