@tool
extends EditorScenePostImport
## Strips unused ARRAY_COLOR and ARRAY_TANGENT from imported meshes so every model
## keeps only Pos + Normal + UV (+ UV2 if present) for minimal Mali-G57 VRAM/bandwidth.


func _post_import(scene: Node) -> Object:
	_strip_recursive(scene)
	return scene


func _strip_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh is ArrayMesh:
			mi.mesh = _strip_array_mesh(mi.mesh as ArrayMesh)
	for child in node.get_children():
		_strip_recursive(child)


func _strip_array_mesh(src: ArrayMesh) -> ArrayMesh:
	var dirty := false
	for s in src.get_surface_count():
		var fmt: int = int(src.surface_get_format(s))
		if (fmt & (Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TANGENT)) != 0:
			dirty = true
			break
	if not dirty:
		return src

	var dst := ArrayMesh.new()
	dst.resource_name = src.resource_name
	dst.blend_shape_mode = src.blend_shape_mode
	dst.custom_aabb = src.custom_aabb
	if src.shadow_mesh != null:
		dst.shadow_mesh = src.shadow_mesh

	for s in src.get_surface_count():
		var fmt: int = int(src.surface_get_format(s))
		var arrays := src.surface_get_arrays(s)
		arrays[Mesh.ARRAY_COLOR] = null
		arrays[Mesh.ARRAY_TANGENT] = null
		var keep_flags: int = fmt & (
			Mesh.ARRAY_FLAG_USE_2D_VERTICES
			| Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			| Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		)
		var prim: Mesh.PrimitiveType = src.surface_get_primitive_type(s)
		dst.add_surface_from_arrays(prim, arrays, [], {}, keep_flags)
		var new_s := dst.get_surface_count() - 1
		dst.surface_set_name(new_s, src.surface_get_name(s))
		var mat := src.surface_get_material(s)
		if mat != null:
			dst.surface_set_material(new_s, mat)
	return dst
