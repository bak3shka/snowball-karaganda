class_name SnowSurface
extends MeshInstance3D
## Рисует снег и пол одним мешем: полярный диск + юбка по краю.
## Высоты читает вершинный шейдер из текстур. Физики здесь нет.

const RINGS := 56
const SEGMENTS := 160
const SKIRT_BOTTOM := -1.2
const SHADER := preload("res://snow/snow_surface.gdshader")
const NOISE_SIZE := 128
const GRAD_ENCODE := 0.16 # std градиента в текстуре, парный GRAD_DECODE в шейдере

var _size := 64
var _radius := 5.0
var _surface_image: Image
var _surface_tex: ImageTexture
var _ground_image: Image
var _ground_tex: ImageTexture
var _flow_image: Image
var _flow_tex: ImageTexture
var _material: ShaderMaterial


## Один раз: строит меш и текстуры. size это клеток по стороне сетки.
func setup(size: int, radius: float) -> void:
	_size = size
	_radius = radius
	_surface_image = Image.create(size, size, false, Image.FORMAT_RF)
	_surface_tex = ImageTexture.create_from_image(_surface_image)
	_ground_image = Image.create(size, size, false, Image.FORMAT_RGF)
	_ground_tex = ImageTexture.create_from_image(_ground_image)
	_flow_image = Image.create(size, size, false, Image.FORMAT_RGF)
	_flow_tex = ImageTexture.create_from_image(_flow_image)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("flow_tex", _flow_tex)
	_make_noise()
	_material.set_shader_parameter("surface_tex", _surface_tex)
	_material.set_shader_parameter("ground_tex", _ground_tex)
	_material.set_shader_parameter("grid_size", size)
	_material.set_shader_parameter("radius", radius)
	mesh = _build_mesh()
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Редко: сброс уровня, заморозка. ground: пол, ice: 0 или 1.
func update_ground(ground: PackedFloat32Array, ice: PackedFloat32Array) -> void:
	var data := PackedFloat32Array()
	data.resize(_size * _size * 2)
	for i in _size * _size:
		data[i * 2] = ground[i]
		data[i * 2 + 1] = ice[i]
	_ground_image.set_data(_size, _size, false, Image.FORMAT_RGF, data.to_byte_array())
	_ground_tex.update(_ground_image)


## 30 раз в секунду: высота поверхности (пол + снег).
func update_surface(surface: PackedFloat32Array) -> void:
	_surface_image.set_data(_size, _size, false, Image.FORMAT_RF, surface.to_byte_array())
	_surface_tex.update(_surface_image)


## До 60 раз в секунду: поток снега из SnowSim.flow, по 2 числа на клетку (грань +X, грань +Z).
func update_flow(flow: PackedFloat32Array) -> void:
	if flow.size() != _size * _size * 2:
		return
	_flow_image.set_data(_size, _size, false, Image.FORMAT_RGF, flow.to_byte_array())
	_flow_tex.update(_flow_image)


## Текстуры шума для шейдера: градиенты комьев и зерна (для рельефа) и значения (для цвета).
func _make_noise() -> void:
	var n := NOISE_SIZE
	var lump := _noise_field(0.03, 3, 11)
	var grain := _noise_field(0.07, 3, 23)
	var grad := PackedByteArray()
	grad.resize(n * n * 4)
	var val := PackedByteArray()
	val.resize(n * n * 4)
	var lg := _gradient(lump)
	var gg := _gradient(grain)
	var edge := _noise_field(0.04, 2, 37)
	var tint := _noise_field(0.02, 2, 51)
	for i in n * n:
		grad[i * 4] = _encode(lg[i * 2])
		grad[i * 4 + 1] = _encode(lg[i * 2 + 1])
		grad[i * 4 + 2] = _encode(gg[i * 2])
		grad[i * 4 + 3] = _encode(gg[i * 2 + 1])
		val[i * 4] = roundi(clampf(lump[i], 0.0, 1.0) * 255.0)
		val[i * 4 + 1] = roundi(clampf(grain[i], 0.0, 1.0) * 255.0)
		val[i * 4 + 2] = roundi(clampf(edge[i], 0.0, 1.0) * 255.0)
		val[i * 4 + 3] = roundi(clampf(tint[i], 0.0, 1.0) * 255.0)
	_material.set_shader_parameter("noise_grad", _noise_texture(grad))
	_material.set_shader_parameter("noise_val", _noise_texture(val))


func _noise_texture(bytes: PackedByteArray) -> ImageTexture:
	var img := Image.create_from_data(NOISE_SIZE, NOISE_SIZE, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Бесшовный шум 0..1 по пикселям (frequency на пиксель).
func _noise_field(frequency: float, octaves: int, noise_seed: int) -> PackedFloat32Array:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.frequency = frequency
	noise.seed = noise_seed
	var bytes := noise.get_seamless_image(NOISE_SIZE, NOISE_SIZE, false, false, 0.2, true).get_data()
	var out := PackedFloat32Array()
	out.resize(bytes.size())
	for i in bytes.size():
		out[i] = bytes[i] / 255.0
	return out


## Градиент поля (по замкнутой сетке), нормированный на std = 1. Пары x, y.
func _gradient(field: PackedFloat32Array) -> PackedFloat32Array:
	var n := NOISE_SIZE
	var out := PackedFloat32Array()
	out.resize(n * n * 2)
	var sum := 0.0
	for y in n:
		for x in n:
			var gx := field[y * n + (x + 1) % n] - field[y * n + (x + n - 1) % n]
			var gy := field[((y + 1) % n) * n + x] - field[((y + n - 1) % n) * n + x]
			out[(y * n + x) * 2] = gx
			out[(y * n + x) * 2 + 1] = gy
			sum += gx * gx + gy * gy
	var inv := 1.0 / maxf(sqrt(sum / float(n * n * 2)), 1e-6)
	for i in out.size():
		out[i] *= inv
	return out


func _encode(g: float) -> int:
	return roundi(clampf(0.5 + g * GRAD_ENCODE, 0.0, 1.0) * 255.0)


func _build_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()  # r: 0 диск, 1 юбка; g: 1 верх юбки
	var indices := PackedInt32Array()
	# Диск: кольцо 0 лежит в центре (вырожденные треугольники, щелей нет).
	for r in RINGS + 1:
		var rad := _radius * float(r) / RINGS
		for s in SEGMENTS:
			var a := TAU * float(s) / SEGMENTS
			verts.append(Vector3(cos(a) * rad, 0.0, sin(a) * rad))
			normals.append(Vector3.UP)
			colors.append(Color(0, 0, 0, 1))
	for r in RINGS:
		for s in SEGMENTS:
			var s2 := (s + 1) % SEGMENTS
			var a := r * SEGMENTS + s
			var b := r * SEGMENTS + s2
			var c := (r + 1) * SEGMENTS + s
			var d := (r + 1) * SEGMENTS + s2
			indices.append_array([a, c, b, b, c, d])
	# Юбка: верх на краю диска (высота из текстуры), низ на SKIRT_BOTTOM.
	var skirt_start := verts.size()
	for s in SEGMENTS:
		var a := TAU * float(s) / SEGMENTS
		var dir := Vector3(cos(a), 0.0, sin(a))
		verts.append(dir * _radius)
		verts.append(dir * _radius)
		normals.append(dir)
		normals.append(dir)
		colors.append(Color(1, 1, 0, 1))
		colors.append(Color(1, 0, 0, 1))
	for s in SEGMENTS:
		var s2 := (s + 1) % SEGMENTS
		var t0 := skirt_start + s * 2
		var t1 := skirt_start + s2 * 2
		indices.append_array([t0, t0 + 1, t1, t1, t0 + 1, t1 + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.custom_aabb = AABB(Vector3(-_radius, -1.5, -_radius), Vector3(_radius * 2.0, 5.5, _radius * 2.0))
	return m
