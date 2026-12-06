extends Node3D

var _snow: SnowField
var _material: ShaderMaterial

@onready var _pit: MeshInstance3D = $"../Pit"
@onready var _mound: Marker3D = $SnowPileCenter


func _ready() -> void:
	_snow = get_parent().get_parent().get_node_or_null("SnowField") as SnowField
	if _snow == null:
		set_process(false)
		return
	var surface := _snow.get_node("Surface") as MeshInstance3D
	_material = surface.material_override as ShaderMaterial
	var half_size := (_pit.mesh as BoxMesh).size * 0.5
	_material.set_shader_parameter("courtyard_pit", Vector4(_pit.position.x, _pit.position.z, half_size.x, half_size.z))
	_material.set_shader_parameter("courtyard_mound", Vector4(_mound.position.x, _mound.position.z, 1.14, 0.84))
	_material.set_shader_parameter("courtyard_guides", true)


func _process(_delta: float) -> void:
	# Read-only. The highlight fades as the existing simulation fills the opening.
	var open := 1.0 - smoothstep(-0.19, -0.04, _snow.get_height(_pit.position))
	_material.set_shader_parameter("courtyard_open", open)


func _exit_tree() -> void:
	if is_instance_valid(_material):
		_material.set_shader_parameter("courtyard_guides", false)
