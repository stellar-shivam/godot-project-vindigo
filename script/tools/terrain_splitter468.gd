@tool
class_name TerrainSplitter
extends Node3D

@export var source_mesh_instance: MeshInstance3D
@export var grid_divisions: int = 6

@export var split_terrain: bool = false:
	set(val):
		if val and source_mesh_instance and source_mesh_instance.mesh:
			_split_mesh()
		split_terrain = false

func _split_mesh() -> void:
	for child in get_children():
		child.free()

	var mesh: Mesh = source_mesh_instance.mesh
	var mdt = MeshDataTool.new()
	
	if mdt.create_from_surface(mesh, 0) != OK:
		printerr("Failed to create MeshDataTool from mesh.")
		return

	var aabb = mesh.get_aabb()
	var min_pos = aabb.position
	var size = aabb.size
	
	var cell_size_x = size.x / grid_divisions
	var cell_size_z = size.z / grid_divisions

	print("--- Terrain Splitter Info ---")
	print("Calculated Chunk Size: Width = ", cell_size_x, ", Depth = ", cell_size_z)

	var chunk_surfaces = {}

	for i in range(mdt.get_face_count()):
		var v1_idx = mdt.get_face_vertex(i, 0)
		var v2_idx = mdt.get_face_vertex(i, 1)
		var v3_idx = mdt.get_face_vertex(i, 2)

		var p1 = mdt.get_vertex(v1_idx)
		var p2 = mdt.get_vertex(v2_idx)
		var p3 = mdt.get_vertex(v3_idx)

		var center = (p1 + p2 + p3) / 3.0
		
		var cx = clamp(int((center.x - min_pos.x) / cell_size_x), 0, grid_divisions - 1)
		var cz = clamp(int((center.z - min_pos.z) / cell_size_z), 0, grid_divisions - 1)
		var cell_key = Vector2i(cx, cz)

		if not chunk_surfaces.has(cell_key):
			var st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			chunk_surfaces[cell_key] = st

		var st: SurfaceTool = chunk_surfaces[cell_key]

		for v_idx in [v1_idx, v2_idx, v3_idx]:
			st.set_uv(mdt.get_vertex_uv(v_idx))
			st.set_normal(mdt.get_vertex_normal(v_idx))
			st.set_color(mdt.get_vertex_color(v_idx))
			st.add_vertex(mdt.get_vertex(v_idx))

	for cell_key in chunk_surfaces.keys():
		var st: SurfaceTool = chunk_surfaces[cell_key]
		var raw_mesh = st.commit()
		
		# Compute the raw AABB of this specific chunk piece
		var chunk_aabb = raw_mesh.get_aabb()
		var chunk_center = chunk_aabb.position + (chunk_aabb.size * 0.5)
		
		# Re-center the mesh vertices locally so the local origin (0,0,0) is at the chunk's center
		var st_centered = SurfaceTool.new()
		st_centered.begin(Mesh.PRIMITIVE_TRIANGLES)
		
		var mdt_chunk = MeshDataTool.new()
		mdt_chunk.create_from_surface(raw_mesh, 0)
		
		for v in range(mdt_chunk.get_vertex_count()):
			var vert_pos = mdt_chunk.get_vertex(v) - chunk_center
			st_centered.set_uv(mdt_chunk.get_vertex_uv(v))
			st_centered.set_normal(mdt_chunk.get_vertex_normal(v))
			st_centered.set_color(mdt_chunk.get_vertex_color(v))
			st_centered.add_vertex(vert_pos)
			
		for f in range(mdt_chunk.get_face_count()):
			st_centered.add_index(mdt_chunk.get_face_vertex(f, 0))
			st_centered.add_index(mdt_chunk.get_face_vertex(f, 1))
			st_centered.add_index(mdt_chunk.get_face_vertex(f, 2))
			
		var centered_mesh = st_centered.commit()
		
		var new_instance = MeshInstance3D.new()
		new_instance.mesh = centered_mesh
		new_instance.name = "Chunk_%d_%d" % [cell_key.x, cell_key.y]
		
		# Position the node at its actual world center offset
		new_instance.global_position = chunk_center
		
		# Assign tight custom AABB matching the centered mesh bounds
		new_instance.custom_aabb = centered_mesh.get_aabb()
		
		if source_mesh_instance.material_override:
			new_instance.material_override = source_mesh_instance.material_override
		elif source_mesh_instance.get_surface_override_material(0):
			new_instance.set_surface_override_material(0, source_mesh_instance.get_surface_override_material(0))

		add_child(new_instance)
		new_instance.owner = get_tree().edited_scene_root

		# Generate collision safely
		new_instance.create_trimesh_collision()
		var static_body = new_instance.get_node_or_null("StaticBody3D")
		if static_body:
			static_body.owner = get_tree().edited_scene_root
			for child in static_body.get_children():
				child.owner = get_tree().edited_scene_root

	print("Terrain split successfully with centered local geometry and clean AABBs!")
