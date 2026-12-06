extends Node3D


func _ready() -> void:
	for facade: Node3D in [$WestBlock, $MiddleBlock, $EastBlock]:
		_batch_details(facade)


func _batch_details(facade: Node3D) -> void:
	var by_mesh := {}
	for detail in facade.get_children():
		if detail is MeshInstance3D and detail.visible and detail.mesh is BoxMesh \
				and detail.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
				and detail.material_override == null and detail.get_surface_override_material(0) == null:
			if not by_mesh.has(detail.mesh):
				by_mesh[detail.mesh] = [] as Array[MeshInstance3D]
			by_mesh[detail.mesh].append(detail)

	# Keep the individually placed details editable in the scene.
	for mesh: Mesh in by_mesh:
		var details: Array[MeshInstance3D] = by_mesh[mesh]
		if details.size() < 2:
			continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = details.size()
		for i in details.size():
			batch.set_instance_transform(i, details[i].transform)
			details[i].hide()
		var instances := MultiMeshInstance3D.new()
		instances.multimesh = batch
		instances.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		facade.add_child(instances)
