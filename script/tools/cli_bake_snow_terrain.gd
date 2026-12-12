@tool
extends SceneTree
## Method 1 Baker: Resamples all 224 terrain chunks in scene/main.tscn cleanly and
## bakes real 3D uneven wind-sculpted snow drifts, carved trails, and trail berms
## directly into Chunk_* meshes & ConcavePolygonShape3D colliders (0 extra draw calls).
## Idempotent: snapshots original base terrain once to .antig_cache/terrain_pristine_base.res
## and saves runtime SnowHeightGrid to res://resources/terrain_snow_heightmap.res.

const SnowHeightGridScript := preload("res://script/world/snow_height_grid.gd")
const SCENE_PATH := "res://scene/main.tscn"
const PRISTINE_BASE_PATH := "res://.antig_cache/terrain_pristine_base.res"
const RUNTIME_HEIGHTMAP_PATH := "res://resources/terrain_snow_heightmap.res"
const PATH_MASK_PATH := "res://texture/terrain_path_mask.png"

const WORLD_MIN := Vector2(-160.0, -160.0)
const WORLD_SIZE := Vector2(384.0, 384.0)
const PRISTINE_RES: int = 769   # 0.5m spacing across 384m
const RUNTIME_RES: int = 385    # 1.0m spacing across 384m
const STEP_CORE: float = 2.0    # 2.0m subdivisions on 144 core chunks (~12k visible tris)
const STEP_RING: float = 8.0    # 8.0m subdivisions on 80 outer perimeter chunks
const CORE_MIN_X: float = -96.0
const CORE_MAX_X: float = 160.0
const CORE_MIN_Z: float = -96.0
const CORE_MAX_Z: float = 160.0

var _base_grid: Resource = null
var _path_img: Image = null
var _noise_macro: FastNoiseLite = null
var _noise_warp: FastNoiseLite = null
var _noise_med: FastNoiseLite = null
var _house_pos := Vector3(-22.0, 9.3, -20.0)
var _campfire_pos := Vector3(-18.0, 7.795, -20.5)


func _init() -> void:
	print("[SnowTerrainBaker] Loading %s..." % SCENE_PATH)
	var packed := ResourceLoader.load(SCENE_PATH, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("[SnowTerrainBaker] Failed to load main.tscn")
		quit(1)
		return

	var root := packed.instantiate()
	var terrain := root.get_node_or_null("terrain12x12") as Node3D
	if terrain == null:
		push_error("[SnowTerrainBaker] terrain12x12 not found")
		root.free()
		quit(1)
		return

	var house_n := root.get_node_or_null("House") as Node3D
	if house_n != null:
		_house_pos = house_n.position
	var fire_n := root.get_node_or_null("Campfire") as Node3D
	if fire_n != null:
		_campfire_pos = fire_n.position

	_init_noise()
	_load_path_mask()
	_ensure_pristine_base(terrain)

	var chunks: Array[MeshInstance3D] = []
	for ch in terrain.get_children():
		if ch is MeshInstance3D and ch.name.begins_with("Chunk_"):
			chunks.append(ch as MeshInstance3D)

	print("[SnowTerrainBaker] Rebuilding %d chunks with real 3D uneven snow drifts..." % chunks.size())
	var total_tris := 0
	var shared_mat: Material = null
	for ch in chunks:
		if shared_mat == null:
			shared_mat = ch.material_override if ch.material_override != null else (ch.mesh.surface_get_material(0) if ch.mesh != null and ch.mesh.get_surface_count() > 0 else null)
		total_tris += _rebuild_chunk(terrain, ch, shared_mat)

	print("[SnowTerrainBaker] Rebuilt %d chunks -> total world terrain triangles: %d (~%d visible)." % [chunks.size(), total_tris, total_tris / 4])

	_snap_props_to_drifted_snow(root, terrain)
	_save_runtime_heightmap()

	var save_packed := PackedScene.new()
	var pack_err := save_packed.pack(root)
	if pack_err != OK:
		push_error("[SnowTerrainBaker] Failed to pack scene (err=%d)" % pack_err)
		root.free()
		quit(1)
		return

	var save_err := ResourceSaver.save(save_packed, SCENE_PATH)
	root.free()
	if save_err != OK:
		push_error("[SnowTerrainBaker] Failed to save main.tscn (err=%d)" % save_err)
		quit(1)
		return

	print("[SnowTerrainBaker] DONE! Saved main.tscn and %s." % RUNTIME_HEIGHTMAP_PATH)
	quit(0)


func _init_noise() -> void:
	_noise_macro = FastNoiseLite.new()
	_noise_macro.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_macro.seed = 771
	_noise_macro.frequency = 0.085

	_noise_warp = FastNoiseLite.new()
	_noise_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_warp.seed = 772
	_noise_warp.frequency = 0.14

	_noise_med = FastNoiseLite.new()
	_noise_med.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_med.seed = 773
	_noise_med.frequency = 0.24


func _load_path_mask() -> void:
	var abs_p := ProjectSettings.globalize_path(PATH_MASK_PATH)
	if FileAccess.file_exists(abs_p):
		var img := Image.new()
		if img.load(abs_p) == OK:
			if img.is_compressed():
				img.decompress()
			_path_img = img


func _sample_path_mask(wx: float, wz: float) -> float:
	if _path_img == null:
		return 0.0
	var pw: int = _path_img.get_width()
	var ph: int = _path_img.get_height()
	var fx: float = clampf((wx - WORLD_MIN.x) / WORLD_SIZE.x * float(pw) - 0.5, 0.0, float(pw - 1))
	var fz: float = clampf((wz - WORLD_MIN.y) / WORLD_SIZE.y * float(ph) - 0.5, 0.0, float(ph - 1))
	var x0: int = clampi(floori(fx), 0, pw - 2)
	var z0: int = clampi(floori(fz), 0, ph - 2)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var c00: float = _path_img.get_pixel(x0, z0).r
	var c10: float = _path_img.get_pixel(x0 + 1, z0).r
	var c01: float = _path_img.get_pixel(x0, z0 + 1).r
	var c11: float = _path_img.get_pixel(x0 + 1, z0 + 1).r
	return lerpf(lerpf(c00, c10, tx), lerpf(c01, c11, tx), tz)


func _ensure_pristine_base(terrain: Node3D) -> void:
	var abs_base := ProjectSettings.globalize_path(PRISTINE_BASE_PATH)
	if FileAccess.file_exists(abs_base):
		var loaded: Resource = ResourceLoader.load(PRISTINE_BASE_PATH)
		if loaded != null and (loaded.get("heights") as PackedFloat32Array).size() == PRISTINE_RES * PRISTINE_RES:
			_base_grid = loaded
			print("[SnowTerrainBaker] Loaded pristine base snapshot (%dx%d)." % [PRISTINE_RES, PRISTINE_RES])
			return

	print("[SnowTerrainBaker] Snapshotting pristine base terrain (%dx%d) from untouched chunks..." % [PRISTINE_RES, PRISTINE_RES])
	var total := PRISTINE_RES * PRISTINE_RES
	var heights := PackedFloat32Array()
	heights.resize(total)
	heights.fill(NAN)

	var cell_x: float = WORLD_SIZE.x / float(PRISTINE_RES - 1)
	var cell_z: float = WORLD_SIZE.y / float(PRISTINE_RES - 1)
	var inv_cx: float = 1.0 / cell_x
	var inv_cz: float = 1.0 / cell_z

	for ch in terrain.get_children():
		if not (ch is MeshInstance3D and ch.name.begins_with("Chunk_")):
			continue
		var mi := ch as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var xf := terrain.transform * mi.transform
		var faces := mi.mesh.get_faces()
		var fi := 0
		while fi + 2 < faces.size():
			var p0: Vector3 = xf * faces[fi]
			var p1: Vector3 = xf * faces[fi + 1]
			var p2: Vector3 = xf * faces[fi + 2]
			fi += 3
			var min_wx := minf(p0.x, minf(p1.x, p2.x))
			var max_wx := maxf(p0.x, maxf(p1.x, p2.x))
			var min_wz := minf(p0.z, minf(p1.z, p2.z))
			var max_wz := maxf(p0.z, maxf(p1.z, p2.z))
			var gx0 := clampi(floori((min_wx - WORLD_MIN.x) * inv_cx) - 1, 0, PRISTINE_RES - 1)
			var gx1 := clampi(ceili((max_wx - WORLD_MIN.x) * inv_cx) + 1, 0, PRISTINE_RES - 1)
			var gz0 := clampi(floori((min_wz - WORLD_MIN.y) * inv_cz) - 1, 0, PRISTINE_RES - 1)
			var gz1 := clampi(ceili((max_wz - WORLD_MIN.y) * inv_cz) + 1, 0, PRISTINE_RES - 1)

			var v0x := p2.x - p0.x
			var v0z := p2.z - p0.z
			var v1x := p1.x - p0.x
			var v1z := p1.z - p0.z
			var dot00 := v0x * v0x + v0z * v0z
			var dot01 := v0x * v1x + v0z * v1z
			var dot11 := v1x * v1x + v1z * v1z
			var denom := dot00 * dot11 - dot01 * dot01
			if absf(denom) < 1e-8:
				continue
			var inv_d := 1.0 / denom

			for gz in range(gz0, gz1 + 1):
				var wz: float = WORLD_MIN.y + float(gz) * cell_z
				var v2z: float = wz - p0.z
				var row := gz * PRISTINE_RES
				for gx in range(gx0, gx1 + 1):
					var wx: float = WORLD_MIN.x + float(gx) * cell_x
					var v2x: float = wx - p0.x
					var dot02 := v0x * v2x + v0z * v2z
					var dot12 := v1x * v2x + v1z * v2z
					var bu := (dot11 * dot02 - dot01 * dot12) * inv_d
					var bv := (dot00 * dot12 - dot01 * dot02) * inv_d
					if bu >= -0.025 and bv >= -0.025 and (bu + bv) <= 1.025:
						var cu := clampf(bu, 0.0, 1.0)
						var cv := clampf(bv, 0.0, 1.0 - cu)
						var cw := 1.0 - cu - cv
						var hy := cw * p0.y + cv * p1.y + cu * p2.y
						var idx := row + gx
						if is_nan(heights[idx]) or hy > heights[idx]:
							heights[idx] = hy

	# Fill any sparse NaNs near sharp cliff seams cleanly
	for _pass in 12:
		var any_nan := false
		var copy_h := heights.duplicate()
		for gz in PRISTINE_RES:
			var row := gz * PRISTINE_RES
			for gx in PRISTINE_RES:
				var idx := row + gx
				if not is_nan(copy_h[idx]):
					continue
				var sum_h := 0.0
				var cnt := 0
				for dz in [-1, 0, 1]:
					var nz: int = gz + int(dz)
					if nz < 0 or nz >= PRISTINE_RES:
						continue
					for dx in [-1, 0, 1]:
						var nx: int = gx + int(dx)
						if nx < 0 or nx >= PRISTINE_RES:
							continue
						var nh := copy_h[nz * PRISTINE_RES + nx]
						if not is_nan(nh):
							sum_h += nh
							cnt += 1
				if cnt > 0:
					heights[idx] = sum_h / float(cnt)
				else:
					any_nan = true
		if not any_nan:
			break

	var nys := PackedFloat32Array()
	nys.resize(total)
	for gz in PRISTINE_RES:
		var z_prev := maxi(gz - 1, 0)
		var z_next := mini(gz + 1, PRISTINE_RES - 1)
		var dz_m := float(z_next - z_prev) * cell_z
		var row := gz * PRISTINE_RES
		for gx in PRISTINE_RES:
			var x_prev := maxi(gx - 1, 0)
			var x_next := mini(gx + 1, PRISTINE_RES - 1)
			var dx_m := float(x_next - x_prev) * cell_x
			var dhx := (heights[row + x_next] - heights[row + x_prev]) / maxf(dx_m, 0.01)
			var dhz := (heights[z_next * PRISTINE_RES + gx] - heights[z_prev * PRISTINE_RES + gx]) / maxf(dz_m, 0.01)
			var n := Vector3(-dhx, 1.0, -dhz).normalized()
			nys[row + gx] = n.y

	_base_grid = SnowHeightGridScript.new()
	_base_grid.bounds_min = WORLD_MIN
	_base_grid.bounds_size = WORLD_SIZE
	_base_grid.grid_w = PRISTINE_RES
	_base_grid.grid_h = PRISTINE_RES
	_base_grid.heights = heights
	_base_grid.normals_y = nys
	DirAccess.make_dir_recursive_absolute(abs_base.get_base_dir())
	ResourceSaver.save(_base_grid, PRISTINE_BASE_PATH)


func _eval_drifted_snow_y(wx: float, wz: float) -> float:
	var base_y: float = _base_grid.sample_height(wx, wz)
	var base_ny: float = _base_grid.sample_ny(wx, wz)
	var pm: float = _sample_path_mask(wx, wz)

	# 1. Domain-warped wind-sculpted drifts & rolling mounds (-0.06..+0.46m)
	var warp_x: float = _noise_warp.get_noise_2d(wx, wz) * 2.4
	var warp_z: float = _noise_warp.get_noise_2d(wx + 91.7, wz - 53.3) * 2.4
	var m_raw: float = clampf(_noise_macro.get_noise_2d(wx + warp_x, wz + warp_z) * 0.5 + 0.5, 0.0, 1.0)
	var macro_bank: float = pow(m_raw, 1.35) * 0.34

	# Asymmetric windward/leeward sastrugi wave along wind (0.86, 0.51)
	var wind_proj: float = (wx + warp_x * 0.6) * 0.86 + (wz + warp_z * 0.6) * 0.51
	var sas_raw: float = sin(wind_proj * 0.85 + warp_z * 0.7) * 0.5 + 0.5
	var sastrugi: float = pow(sas_raw, 1.65) * 0.18

	var med_swell: float = _noise_med.get_noise_2d(wx - warp_z * 0.5, wz + warp_x * 0.5) * 0.12
	var drift_h: float = macro_bank + sastrugi + med_swell

	# 2. Carve trampled snow trail + raise snow berms along path shoulders
	var trail_carve: float = smoothstep(0.26, 0.64, pm)
	var trail_berm: float = clampf(smoothstep(0.05, 0.22, pm) * (1.0 - smoothstep(0.28, 0.60, pm)) * 1.45, 0.0, 1.0)
	drift_h = lerpf(drift_h, -0.05, trail_carve * 0.90) + trail_berm * 0.11

	# 3. Exclusion masks (water, steep cliffs, house & porch, campfire hearth, dock, signpost)
	var water_mask: float = smoothstep(0.35, 1.25, base_y)
	var slope_mask: float = smoothstep(0.68, 0.86, base_ny)

	var h_dx: float = maxf(absf(wx - _house_pos.x) - 2.6, 0.0)
	var h_dz: float = maxf(absf(wz - (_house_pos.z + 0.35)) - 3.6, 0.0)
	var house_d: float = sqrt(h_dx * h_dx + h_dz * h_dz)
	var house_mask: float = smoothstep(0.8, 3.2, house_d)

	var fire_d: float = Vector2(wx - _campfire_pos.x, wz - _campfire_pos.z).length()
	var fire_mask: float = smoothstep(2.2, 4.2, fire_d)

	var dock_d: float = Vector2(wx - 10.0, wz - 85.4).length()
	var dock_mask: float = smoothstep(4.0, 6.8, dock_d)

	var sign_d: float = Vector2(wx - 0.35, wz + 4.75).length()
	var sign_mask: float = smoothstep(1.0, 2.2, sign_d)

	var edge_d := minf(
		minf(wx - WORLD_MIN.x, WORLD_MIN.x + WORLD_SIZE.x - wx),
		minf(wz - WORLD_MIN.y, WORLD_MIN.y + WORLD_SIZE.y - wz)
	)
	var outer_mask: float = smoothstep(4.0, 24.0, edge_d)

	var mask := water_mask * slope_mask * house_mask * fire_mask * dock_mask * sign_mask * outer_mask
	return base_y + drift_h * mask


func _eval_stitched_y(wx: float, wz: float, is_ring: bool) -> float:
	if is_ring:
		return _eval_drifted_snow_y(wx, wz)
	# Match core edge exactly onto outer ring STEP_RING=8m vertices so 0 cracks occur at -96/+160 borders
	var on_x_seam := (absf(wx - CORE_MIN_X) < 0.02 or absf(wx - CORE_MAX_X) < 0.02)
	var on_z_seam := (absf(wz - CORE_MIN_Z) < 0.02 or absf(wz - CORE_MAX_Z) < 0.02)
	if on_x_seam and not on_z_seam:
		var z0 := floorf((wz - CORE_MIN_Z) / STEP_RING) * STEP_RING + CORE_MIN_Z
		var tz := clampf((wz - z0) / STEP_RING, 0.0, 1.0)
		return lerpf(_eval_drifted_snow_y(wx, z0), _eval_drifted_snow_y(wx, z0 + STEP_RING), tz)
	elif on_z_seam and not on_x_seam:
		var x0 := floorf((wx - CORE_MIN_X) / STEP_RING) * STEP_RING + CORE_MIN_X
		var tx := clampf((wx - x0) / STEP_RING, 0.0, 1.0)
		return lerpf(_eval_drifted_snow_y(x0, wz), _eval_drifted_snow_y(x0 + STEP_RING, wz), tx)
	return _eval_drifted_snow_y(wx, wz)


func _eval_seamless_normal(wx: float, wz: float) -> Vector3:
	const EPS := 0.75
	var hx0 := _eval_drifted_snow_y(wx - EPS, wz)
	var hx1 := _eval_drifted_snow_y(wx + EPS, wz)
	var hz0 := _eval_drifted_snow_y(wx, wz - EPS)
	var hz1 := _eval_drifted_snow_y(wx, wz + EPS)
	return Vector3(-(hx1 - hx0) / (2.0 * EPS), 1.0, -(hz1 - hz0) / (2.0 * EPS)).normalized()


func _rebuild_chunk(terrain: Node3D, ch: MeshInstance3D, shared_mat: Material) -> int:
	var old_aabb: AABB = ch.mesh.get_aabb() if ch.mesh != null else ch.custom_aabb
	var world_xf: Transform3D = terrain.transform * ch.transform
	var center_w := world_xf.origin
	var min_wx := center_w.x + old_aabb.position.x
	var max_wx := min_wx + old_aabb.size.x
	var min_wz := center_w.z + old_aabb.position.z
	var max_wz := min_wz + old_aabb.size.z

	var span_x := maxf(roundf(old_aabb.size.x), 8.0)
	var span_z := maxf(roundf(old_aabb.size.z), 8.0)
	# Snap clean chunk corners to avoid any floating precision drift
	var cx_min := roundf(min_wx * 2.0) * 0.5
	var cz_min := roundf(min_wz * 2.0) * 0.5
	var cx_max := cx_min + span_x
	var cz_max := cz_min + span_z

	var is_ring: bool = ch.name.begins_with("Chunk_Ring_")
	var step: float = STEP_RING if is_ring else STEP_CORE
	var nx: int = maxi(int(roundf(span_x / step)), 1)
	var nz: int = maxi(int(roundf(span_z / step)), 1)
	var step_x: float = span_x / float(nx)
	var step_z: float = span_z / float(nz)

	var grid_y := PackedFloat32Array()
	var grid_n := PackedVector3Array()
	grid_y.resize((nx + 1) * (nz + 1))
	grid_n.resize((nx + 1) * (nz + 1))

	var y_min := INF
	var y_max := -INF
	for iz in range(nz + 1):
		var wz: float = cz_min + float(iz) * step_z
		for ix in range(nx + 1):
			var wx: float = cx_min + float(ix) * step_x
			var wy: float = _eval_stitched_y(wx, wz, is_ring)
			var wn: Vector3 = _eval_seamless_normal(wx, wz)
			var i := iz * (nx + 1) + ix
			grid_y[i] = wy
			grid_n[i] = wn
			y_min = minf(y_min, wy)
			y_max = maxf(y_max, wy)

	var mid_wx := (cx_min + cx_max) * 0.5
	var mid_wz := (cz_min + cz_max) * 0.5
	var mid_wy := (y_min + y_max) * 0.5
	var new_world_origin := Vector3(mid_wx, mid_wy, mid_wz)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(nz + 1):
		var wz: float = cz_min + float(iz) * step_z
		var lz: float = wz - new_world_origin.z
		var v_uv: float = (wz - WORLD_MIN.y) / WORLD_SIZE.y
		for ix in range(nx + 1):
			var wx: float = cx_min + float(ix) * step_x
			var lx: float = wx - new_world_origin.x
			var u_uv: float = (wx - WORLD_MIN.x) / WORLD_SIZE.x
			var i := iz * (nx + 1) + ix
			var ly: float = grid_y[i] - new_world_origin.y
			st.set_normal(grid_n[i])
			st.set_uv(Vector2(u_uv, v_uv))
			st.add_vertex(Vector3(lx, ly, lz))

	# Verified Godot 4 CW upward-facing triangle winding: (c - a).cross(b - a).y > 0
	for iz in range(nz):
		for ix in range(nx):
			var i00 := iz * (nx + 1) + ix
			var i10 := i00 + 1
			var i01 := (iz + 1) * (nx + 1) + ix
			var i11 := i01 + 1
			st.add_index(i00); st.add_index(i10); st.add_index(i11)
			st.add_index(i00); st.add_index(i11); st.add_index(i01)

	var new_mesh := st.commit()
	if shared_mat != null and ch.material_override == null:
		new_mesh.surface_set_material(0, shared_mat)
	var old_ch_pos := ch.position
	ch.mesh = new_mesh
	ch.position = new_world_origin - terrain.position
	ch.custom_aabb = new_mesh.get_aabb()
	var pos_delta := ch.position - old_ch_pos

	# Update chunk collision shape WITHOUT disturbing LandmarkNavigation world placement
	for child in ch.get_children():
		if child is StaticBody3D:
			for col_child in child.get_children():
				if col_child is CollisionShape3D:
					var cs := col_child as CollisionShape3D
					var shape := ConcavePolygonShape3D.new()
					shape.set_faces(new_mesh.get_faces())
					cs.shape = shape
				elif col_child.name == "LandmarkNavigation":
					(col_child as Node3D).position -= pos_delta
			break

	return nx * nz * 2


func _snap_props_to_drifted_snow(root: Node, terrain: Node3D) -> void:
	var tm := root.get_node_or_null("TreeManager")
	var stone_flower_offsets := {}
	if tm != null:
		for v in range(1, 17):
			var m := tm.get("mesh_%d" % v) as Mesh
			if m != null and m.resource_path != "":
				var off_v := float(tm.get("offset_%d" % v)) if ("offset_%d" % v in tm) else 0.0
				var fname := m.resource_path.get_file()
				# Keep small stones, flowers, and bushes cleanly resting on drifted snow
				if fname.begins_with("stone") or fname.begins_with("flower") or fname.begins_with("bush"):
					stone_flower_offsets[m.resource_path] = off_v

	for ch in terrain.get_children():
		if not (ch is MeshInstance3D and ch.name.begins_with("Chunk_")):
			continue
		for sub in ch.get_children():
			if sub is MultiMeshInstance3D and sub.name.begins_with("ChunkTree_"):
				var mmi := sub as MultiMeshInstance3D
				var mm := mmi.multimesh
				if mm == null or mm.mesh == null:
					continue
				if not stone_flower_offsets.has(mm.mesh.resource_path):
					continue
				var off_v: float = float(stone_flower_offsets[mm.mesh.resource_path])
				var ch_inv := (terrain.transform * (ch as Node3D).transform).affine_inverse()
				var ch_xf := terrain.transform * (ch as Node3D).transform
				for idx in mm.instance_count:
					var t := mm.get_instance_transform(idx)
					var w_pos: Vector3 = ch_xf * t.origin
					var sy: float = _eval_drifted_snow_y(w_pos.x, w_pos.z)
					var s_y: float = t.basis.y.length()
					w_pos.y = sy - off_v * s_y
					t.origin = ch_inv * w_pos
					mm.set_instance_transform(idx, t)

	# Snap GlobalStickMMI sticks onto drifted snow surface
	var stick_mmi := root.get_node_or_null("StickSpawner/GlobalStickMMI") as MultiMeshInstance3D
	if stick_mmi != null and stick_mmi.multimesh != null:
		var smm := stick_mmi.multimesh
		for idx in smm.instance_count:
			var t := smm.get_instance_transform(idx)
			var sy: float = _eval_drifted_snow_y(t.origin.x, t.origin.z)
			t.origin.y = sy + 0.06
			smm.set_instance_transform(idx, t)

	# Ensure player spawns safely above drifted snow
	var player_n := root.get_node_or_null("Player") as Node3D
	if player_n != null:
		var psy := _eval_drifted_snow_y(player_n.position.x, player_n.position.z)
		player_n.position.y = psy + 1.05


func _save_runtime_heightmap() -> void:
	var grid: Resource = SnowHeightGridScript.new()
	grid.bounds_min = WORLD_MIN
	grid.bounds_size = WORLD_SIZE
	grid.grid_w = RUNTIME_RES
	grid.grid_h = RUNTIME_RES
	var tot := RUNTIME_RES * RUNTIME_RES
	var h_arr := PackedFloat32Array()
	var ny_arr := PackedFloat32Array()
	h_arr.resize(tot)
	ny_arr.resize(tot)
	var step_x := WORLD_SIZE.x / float(RUNTIME_RES - 1)
	var step_z := WORLD_SIZE.y / float(RUNTIME_RES - 1)
	for iz in RUNTIME_RES:
		var wz := WORLD_MIN.y + float(iz) * step_z
		var row := iz * RUNTIME_RES
		for ix in RUNTIME_RES:
			var wx := WORLD_MIN.x + float(ix) * step_x
			h_arr[row + ix] = _eval_drifted_snow_y(wx, wz)
			ny_arr[row + ix] = _eval_seamless_normal(wx, wz).y
	grid.heights = h_arr
	grid.normals_y = ny_arr
	var abs_rt := ProjectSettings.globalize_path(RUNTIME_HEIGHTMAP_PATH)
	DirAccess.make_dir_recursive_absolute(abs_rt.get_base_dir())
	ResourceSaver.save(grid, RUNTIME_HEIGHTMAP_PATH)
