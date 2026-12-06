class_name MouseModel
extends RefCounted
## Вид мыши и Мышиного короля. Берёт модель из art/, а если её нет, собирает заглушку из примитивов.
## Лицом смотрит в -Z, начало координат у ног. Узел Tail (если есть) шевелится под снегом.

const MOUSE_PATH := "res://art/mouse_model.tscn"
const KING_PATH := "res://art/mouse_king_model.tscn"
const MOUSE_HEIGHT := 0.6 # заглушка крупнее 0.4: с камеры шара мелкая мышь не читается
const KING_HEIGHT := 1.1
const VISUAL := 1.45 # во сколько раз заглушка больше базовой мыши
const GREY := Color(0.6, 0.6, 0.68)
const PINK := Color(1.0, 0.55, 0.68)
const DARK := Color(0.05, 0.05, 0.08)
const GOLD := Color(1.0, 0.8, 0.15)
const RED := Color(0.78, 0.1, 0.14)


static func build(king: bool) -> Node3D:
	var path := KING_PATH if king else MOUSE_PATH
	if ResourceLoader.exists(path):
		return (load(path) as PackedScene).instantiate() as Node3D
	return _placeholder(king)


static func height(king: bool) -> float:
	return KING_HEIGHT if king else MOUSE_HEIGHT


static func _placeholder(king: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Placeholder"
	var k := (1.8 if king else 1.0) * VISUAL # король крупнее мыши
	var s := Node3D.new() # всё в масштабе мыши, потом увеличим
	s.scale = Vector3.ONE * k
	root.add_child(s)
	_blob(s, "Body", Vector3(0, 0.15, 0.02), Vector3(0.26, 0.24, 0.36), GREY)
	_blob(s, "Head", Vector3(0, 0.2, -0.17), Vector3(0.2, 0.19, 0.22), GREY)
	_blob(s, "Nose", Vector3(0, 0.19, -0.285), Vector3(0.06, 0.05, 0.05), PINK)
	for side in [-1.0, 1.0]:
		_blob(s, "Eye", Vector3(side * 0.055, 0.24, -0.255), Vector3(0.045, 0.05, 0.03), DARK)
		var ear := _blob(s, "Ear", Vector3(side * 0.12, 0.34, -0.15), Vector3(0.19, 0.22, 0.035), GREY)
		ear.rotation.z = side * -0.4
		var inner := _blob(s, "EarInner", Vector3(side * 0.12, 0.34, -0.17), Vector3(0.13, 0.16, 0.03), PINK)
		inner.rotation.z = side * -0.4
		_blob(s, "Paw", Vector3(side * 0.07, 0.03, -0.12), Vector3(0.06, 0.05, 0.09), PINK)
	var tail := Node3D.new() # хвост: ось у основания, торчит назад (+Z)
	tail.name = "Tail"
	tail.position = Vector3(0, 0.1, 0.19)
	tail.rotation.x = -0.45
	s.add_child(tail)
	var rod := _blob(tail, "Rod", Vector3(0, 0, 0.14), Vector3(0.035, 0.035, 0.3), PINK)
	rod.scale = Vector3.ONE
	rod.rotation.x = PI / 2.0 # капсула лежит вдоль Y, кладём её вдоль Z
	rod.mesh = _capsule(0.3, 0.018)
	if king:
		_dress_king(s)
	return root


static func _dress_king(s: Node3D) -> void:
	var cape := _blob(s, "Cape", Vector3(0, 0.17, 0.12), Vector3(0.3, 0.3, 0.05), RED)
	cape.rotation.x = 0.3
	var crown := Node3D.new()
	crown.name = "Crown"
	crown.position = Vector3(0, 0.345, -0.17)
	s.add_child(crown)
	var ring := _blob(crown, "Ring", Vector3.ZERO, Vector3.ONE, GOLD)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.085
	cyl.bottom_radius = 0.085
	cyl.height = 0.05
	ring.mesh = cyl
	ring.material_override = _mat(GOLD)
	for i in 5:
		var a := TAU * float(i) / 5.0
		var tip := _blob(crown, "Tip", Vector3(cos(a) * 0.075, 0.05, sin(a) * 0.075), Vector3.ONE, GOLD)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.025
		cone.height = 0.06
		tip.mesh = cone
		tip.material_override = _mat(GOLD)


## Эллипсоид из сферы: size это полные размеры по осям.
static func _blob(parent: Node3D, node_name: String, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 12
	sphere.rings = 6
	node.mesh = sphere
	node.scale = size
	node.position = pos
	node.material_override = _mat(color)
	parent.add_child(node)
	return node


static func _capsule(length: float, radius: float) -> CapsuleMesh:
	var cap := CapsuleMesh.new()
	cap.radius = radius
	cap.height = length
	cap.radial_segments = 8
	cap.rings = 2
	return cap


static func _mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	return mat
