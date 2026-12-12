@tool
extends SceneTree

const CHUNK_SIZE: float = 32.0
const ORIGINAL_MIN: float = 0.0
const ORIGINAL_MAX: float = 256.0
const RING_CHUNKS: int = 2  # 2 rings of 32m = 64m visible expanse on each side (256m -> 384m)
const SKIRT_START_DIST: float = 44.0 # First 44m outside core extends visibly; outer 20m tapers into fog
const SKIRT_DEPTH: float = 28.0      # Downward Y taper on absolute outermost perimeter edges

const VALID_BOUND_MIN: float = ORIGINAL_MIN - (float(RING_CHUNKS) * CHUNK_SIZE) # -64.0
const VALID_BOUND_MAX: float = ORIGINAL_MAX + (float(RING_CHUNKS) * CHUNK_SIZE) # 320.0

## Boundary validation check: cull and discard any chunk falling outside valid noise data bounds
func _is_inside_valid_noise_bounds(x_pos: float, z_pos: float) -> bool:
	if x_pos < VALID_BOUND_MIN - 0.01 or x_pos > VALID_BOUND_MAX + 0.01:
		return false
	if z_pos < VALID_BOUND_MIN - 0.01 or z_pos > VALID_BOUND_MAX + 0.01:
		return false
	return true

func _init() -> void:
	print("[TerrainExpander CLI] Updating terrain expansion on scene/main.tscn...")
	var scene_path := "res://scene/main.tscn"
	var packed: PackedScene = ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("Failed to load main.tscn")
		quit(1)
		return

	var root := packed.instantiate()
	if root == null:
		push_error("Failed to instantiate main scene")
		quit(1)
		return

	var terrain := root.find_child("terrain12x12", true, false) as Node3D
	if terrain == null:
		push_error("Could not find terrain12x12 in main.tscn")
		quit(1)
		return

	# 1. Purge all previously generated flat / floating ring chunks
	var removed := 0
	for child in terrain.get_children():
		var n: String = child.name
		if n.begins_with("Chunk_L") or n.begins_with("Chunk_R") or n.begins_with("Chunk_T") or n.begins_with("Chunk_B") or n.begins_with("Chunk_Ring_"):
			child.free()
			removed += 1
	print("[TerrainExpander CLI] Purged %d old floating ring chunks." % removed)

	var shared_mat: Material = null
	for child in terrain.get_children():
		if child is MeshInstance3D and child.name.begins_with("Chunk_"):
			var mi := child as MeshInstance3D
			shared_mat = mi.material_override if mi.material_override != null else (mi.mesh.surface_get_material(0) if mi.mesh != null else null)
			if shared_mat != null:
				break

	# 2. Sample exact border edge vertex profiles from all core chunks
	var border_edges := _sample_border_edges(terrain)

	var outer_min := VALID_BOUND_MIN
	var outer_max := VALID_BOUND_MAX
	var total_span_chunks := int(roundf((outer_max - outer_min) / CHUNK_SIZE))
	var added := 0

	# 3. Create boundary skirt grid strictly outside [0, 256]
	for gx in total_span_chunks:
		var x_pos := outer_min + (float(gx) * CHUNK_SIZE) + (CHUNK_SIZE * 0.5)

		for gz in total_span_chunks:
			var z_pos := outer_min + (float(gz) * CHUNK_SIZE) + (CHUNK_SIZE * 0.5)

			# 1. Boundary validation check: cull any chunk outside valid noise bounds
			if not _is_inside_valid_noise_bounds(x_pos, z_pos):
				continue

			# 2. Strict exclusion: NEVER generate a chunk inside the existing 256x256m terrain
			var x_left_edge := x_pos - (CHUNK_SIZE * 0.5)
			var x_right_edge := x_pos + (CHUNK_SIZE * 0.5)
			var z_top_edge := z_pos - (CHUNK_SIZE * 0.5)
			var z_bot_edge := z_pos + (CHUNK_SIZE * 0.5)
			var in_original_x := (x_left_edge >= ORIGINAL_MIN - 0.01 and x_right_edge <= ORIGINAL_MAX + 0.01)
			var in_original_z := (z_top_edge >= ORIGINAL_MIN - 0.01 and z_bot_edge <= ORIGINAL_MAX + 0.01)
			if in_original_x and in_original_z:
				continue

			# Sample nominal elevation for chunk node position from stitched edge profile
			var chunk_y := _eval_ring_world_y(x_pos, z_pos, border_edges)

			var cname := "Chunk_Ring_%d_%d" % [gx, gz]
			_add_skirt_chunk(terrain, root, cname, Vector3(x_pos, chunk_y, z_pos), shared_mat, border_edges)
			added += 1

	print("[TerrainExpander CLI] Added %d seamless expanded terrain chunks (64m apron + outermost tapered skirt)." % added)

	var new_packed := PackedScene.new()
	var pack_err := new_packed.pack(root)
	if pack_err != OK:
		push_error("Failed to pack scene: %d" % pack_err)
		quit(1)
		return

	var save_err := ResourceSaver.save(new_packed, scene_path)
	if save_err != OK:
		push_error("Failed to save main.tscn: %d" % save_err)
		quit(1)
		return

	print("[TerrainExpander CLI] SUCCESS! Seamless tapered skirt terrain saved.")
	quit(0)

func _sample_border_edges(terrain: Node3D) -> Dictionary:
	var left_pts: Array[Vector2] = []
	var right_pts: Array[Vector2] = []
	var top_pts: Array[Vector2] = []
	var bottom_pts: Array[Vector2] = []

	for child in terrain.get_children():
		if not (child is MeshInstance3D):
			continue
		var n: String = child.name
		if not n.begins_with("Chunk_") or n.begins_with("Chunk_Ring_") or n.begins_with("Chunk_L") or n.begins_with("Chunk_R") or n.begins_with("Chunk_T") or n.begins_with("Chunk_B"):
			continue
		var mi := child as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var arrays := mi.mesh.surface_get_arrays(0)
		if arrays.is_empty():
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var xf := mi.transform
		for v in verts:
			var p := xf * v
			if absf(p.x - ORIGINAL_MIN) <= 0.08:
				left_pts.append(Vector2(p.z, p.y))
			if absf(p.x - ORIGINAL_MAX) <= 0.08:
				right_pts.append(Vector2(p.z, p.y))
			if absf(p.z - ORIGINAL_MIN) <= 0.08:
				top_pts.append(Vector2(p.x, p.y))
			if absf(p.z - ORIGINAL_MAX) <= 0.08:
				bottom_pts.append(Vector2(p.x, p.y))

	return {
		"left": _sort_and_dedup_edge(left_pts),
		"right": _sort_and_dedup_edge(right_pts),
		"top": _sort_and_dedup_edge(top_pts),
		"bottom": _sort_and_dedup_edge(bottom_pts),
	}


func _sort_and_dedup_edge(pts: Array[Vector2]) -> Array[Vector2]:
	if pts.is_empty():
		return pts
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var out: Array[Vector2] = [pts[0]]
	for i in range(1, pts.size()):
		if absf(pts[i].x - out[out.size() - 1].x) > 0.02:
			out.append(pts[i])
	return out


func _eval_edge_profile(pts: Array, coord: float) -> float:
	if pts.is_empty():
		return 0.0
	var c := clampf(coord, ORIGINAL_MIN, ORIGINAL_MAX)
	if c <= (pts[0] as Vector2).x:
		return (pts[0] as Vector2).y
	var last := pts.size() - 1
	if c >= (pts[last] as Vector2).x:
		return (pts[last] as Vector2).y
	for i in range(last):
		var a := pts[i] as Vector2
		var b := pts[i + 1] as Vector2
		if c >= a.x and c <= b.x:
			var span := b.x - a.x
			var t := ((c - a.x) / span) if span > 0.0001 else 0.0
			return lerpf(a.y, b.y, t)
	return (pts[last] as Vector2).y


func _sample_skirt_height(wx: float, wz: float, border: Dictionary) -> float:
	var left_pts: Array = border.get("left", [])
	var right_pts: Array = border.get("right", [])
	var top_pts: Array = border.get("top", [])
	var bottom_pts: Array = border.get("bottom", [])

	const EPS := 0.005
	var out_left := wx <= ORIGINAL_MIN + EPS
	var out_right := wx >= ORIGINAL_MAX - EPS
	var out_top := wz <= ORIGINAL_MIN + EPS
	var out_bot := wz >= ORIGINAL_MAX - EPS

	if (out_left or out_right) and (out_top or out_bot):
		var dx := maxf(0.0, (ORIGINAL_MIN - wx) if out_left else (wx - ORIGINAL_MAX))
		var dz := maxf(0.0, (ORIGINAL_MIN - wz) if out_top else (wz - ORIGINAL_MAX))
		var y_x := _eval_edge_profile(left_pts if out_left else right_pts, clampf(wz, ORIGINAL_MIN, ORIGINAL_MAX))
		var y_z := _eval_edge_profile(top_pts if out_top else bottom_pts, clampf(wx, ORIGINAL_MIN, ORIGINAL_MAX))
		var denom := dx + dz
		if denom <= 0.0001:
			return (y_x + y_z) * 0.5
		return (y_x * dx + y_z * dz) / denom
	if out_left:
		return _eval_edge_profile(left_pts, wz)
	if out_right:
		return _eval_edge_profile(right_pts, wz)
	if out_top:
		return _eval_edge_profile(top_pts, wx)
	if out_bot:
		return _eval_edge_profile(bottom_pts, wx)
	return 0.0


func _eval_ring_world_y(wx: float, wz: float, border_edges: Dictionary) -> float:
	var base_y := _sample_skirt_height(wx, wz, border_edges)
	var dx := maxf(0.0, (ORIGINAL_MIN - wx) if wx < ORIGINAL_MIN else ((wx - ORIGINAL_MAX) if wx > ORIGINAL_MAX else 0.0))
	var dz := maxf(0.0, (ORIGINAL_MIN - wz) if wz < ORIGINAL_MIN else ((wz - ORIGINAL_MAX) if wz > ORIGINAL_MAX else 0.0))
	var dist_out := maxf(dx, dz)
	if dist_out <= 0.001:
		return base_y

	var max_dist := float(RING_CHUNKS) * CHUNK_SIZE
	var outer_span := maxf(max_dist - SKIRT_START_DIST, 1.0)
	var outer_taper := clampf((dist_out - SKIRT_START_DIST) / outer_span, 0.0, 1.0)

	# Visible 0..44m rolling lowland extension locked to 0 offset at the core border
	var roll := sin(wx * 0.048) * cos(wz * 0.042) * 0.55 * clampf(dist_out / 12.0, 0.0, 1.0) * (1.0 - outer_taper)
	var gentle_slope := -0.02 * minf(dist_out, SKIRT_START_DIST)
	# Absolute outermost edge tapers cleanly downward into fog
	var skirt_drop := (outer_taper * outer_taper) * SKIRT_DEPTH
	return base_y + roll + gentle_slope - skirt_drop


## Builds stitched expanded chunk mesh: inner edges lock onto exact core vertices, outer edges extend visibly then taper into fog
func _build_skirt_mesh(pos: Vector3, border_edges: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	const SUBDIV: int = 8
	var hs: float = CHUNK_SIZE * 0.5
	var grid_verts: Array[Vector3] = []
	var grid_uvs: Array[Vector2] = []

	for iz in range(SUBDIV + 1):
		var v_frac := float(iz) / float(SUBDIV)
		var lz := -hs + (v_frac * CHUNK_SIZE)
		var wz := pos.z + lz

		for ix in range(SUBDIV + 1):
			var u_frac := float(ix) / float(SUBDIV)
			var lx := -hs + (u_frac * CHUNK_SIZE)
			var wx := pos.x + lx

			var world_y := _eval_ring_world_y(wx, wz, border_edges)
			grid_verts.append(Vector3(lx, world_y - pos.y, lz))
			grid_uvs.append(Vector2(u_frac, v_frac))

	for iz in range(SUBDIV):
		for ix in range(SUBDIV):
			var i0 := iz * (SUBDIV + 1) + ix
			var i1 := i0 + 1
			var i2 := (iz + 1) * (SUBDIV + 1) + ix
			var i3 := i2 + 1

			# Front-facing (CCW) triangles with normal pointing upwards
			st.set_uv(grid_uvs[i0])
			st.add_vertex(grid_verts[i0])
			st.set_uv(grid_uvs[i1])
			st.add_vertex(grid_verts[i1])
			st.set_uv(grid_uvs[i2])
			st.add_vertex(grid_verts[i2])

			st.set_uv(grid_uvs[i1])
			st.add_vertex(grid_verts[i1])
			st.set_uv(grid_uvs[i3])
			st.add_vertex(grid_verts[i3])
			st.set_uv(grid_uvs[i2])
			st.add_vertex(grid_verts[i2])

	st.generate_normals()
	st.index()
	return st.commit()

func _add_skirt_chunk(parent: Node3D, owner_node: Node, cname: String, pos: Vector3, mat: Material, border_edges: Dictionary) -> void:
	var mesh := _build_skirt_mesh(pos, border_edges)
	var mi := MeshInstance3D.new()
	mi.name = cname
	mi.mesh = mesh
	mi.position = pos
	if mat != null:
		mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	parent.add_child(mi)
	mi.owner = owner_node

	# Assign StaticBody3D trimesh collider on layer 1 for ground movement & raycasts
	var body := StaticBody3D.new()
	body.name = "%s_col" % cname
	body.collision_layer = 1
	body.collision_mask = 1
	mi.add_child(body)
	body.owner = owner_node

	var col := CollisionShape3D.new()
	col.name = "CollisionShape3D"
	col.shape = mesh.create_trimesh_shape()
	body.add_child(col)
	col.owner = owner_node
