extends Node3D
class_name ClipmapGrass
## Real-time camera-centric clipmap grass system modeled after DynamicLightMap.
## Snaps a 38x38m grass grid around the camera to fixed world cell intervals,
## caches terrain height/slope/path/obstacle checks per world cell, and updates
## a single MultiMeshInstance3D only when crossing cell boundaries (0 ms when idle).

const GRID_N: int = 46
const MAX_INSTANCES: int = GRID_N * GRID_N
const CELL_STEP: float = 0.84 # ~38.6x38.6m inner clipmap (~19.3m radius, tight non-overlapping coverage)
const INNER_RADIUS: float = float(GRID_N / 2) * CELL_STEP
const GRID_FAR_N: int = 44
const MAX_FAR_INSTANCES: int = GRID_FAR_N * GRID_FAR_N
const CELL_STEP_FAR: float = 2.65 # ~116x116m outer horizon clipmap (~58m radius)
const MAX_LOD2_INSTANCES: int = 2400
const RAY_HEIGHT: float = 80.0
const RAY_DEPTH: float = 160.0
const MAX_CACHE_ENTRIES: int = 16000
const HIDDEN_XF := Transform3D(Basis(Vector3(0.0001, 0.0, 0.0), Vector3(0.0, 0.0001, 0.0), Vector3(0.0, 0.0, 0.0001)), Vector3(0.0, -9999.0, 0.0))

@export_category("LOD Meshes")
@export var grass_mesh: Mesh = null
@export var grass_mesh_lod1: Mesh = null
@export var grass_mesh_lod2: Mesh = null

@export_category("LOD Start Ranges")
@export_range(2.0, 20.0, 0.5) var lod1_start: float = 8.0
@export_range(4.0, 22.0, 0.5) var lod2_start: float = 14.0

var grass_material: Material = null
var terrain_parent: Node3D = null

var _mmi: MultiMeshInstance3D = null
var _mm: MultiMesh = null
var _mm_buf: PackedFloat32Array = PackedFloat32Array()
var _mmi_lod1: MultiMeshInstance3D = null
var _mm_lod1: MultiMesh = null
var _mm_buf_lod1: PackedFloat32Array = PackedFloat32Array()
var _mmi_lod2: MultiMeshInstance3D = null
var _mm_lod2: MultiMesh = null
var _mm_buf_lod2: PackedFloat32Array = PackedFloat32Array()
var _slot_xfs: Array[Transform3D] = []
var _slot_positions: PackedVector3Array = PackedVector3Array()
var _slot_valid: PackedByteArray = PackedByteArray()
var _far_slot_xfs: Array[Transform3D] = []
var _far_slot_positions: PackedVector3Array = PackedVector3Array()
var _far_slot_valid: PackedByteArray = PackedByteArray()
var _active_near_slots: Array[int] = []
var _near_active_pos: Array[int] = []
var _active_far_slots: Array[int] = []
var _far_active_pos: Array[int] = []

var _noise: FastNoiseLite = null
var _path_mask_img: Image = null
var _world_min: Vector2 = Vector2(-160.0, -160.0)
var _world_inv: Vector2 = Vector2(1.0 / 384.0, 1.0 / 384.0)
var _obstacle_boxes: Array[AABB] = []
var _cell_cache: Dictionary = {} # Vector2i(gx, gz) -> Transform3D or null
var _far_cell_cache: Dictionary = {}

var _last_cam_cell: Vector2i = Vector2i(999999, 999999)
var _last_cam_far_cell: Vector2i = Vector2i(999999, 999999)
var _last_max_r: float = -1.0
var _cached_cam: Camera3D = null

var _min_scale: float = 0.7
var _max_scale: float = 1.0
var _clumping: float = 0.786
var _clump_size: float = 4.5
var _water_level: float = 0.0
var _min_height_above_water: float = 0.15
var _max_slope_cos: float = 0.5
var _path_avoid_threshold: float = 0.28


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 5
	global_transform = Transform3D.IDENTITY
	_resolve_config()
	_hide_legacy_baked_grass()
	_init_multimesh()
	call_deferred("_initial_populate")


func _initial_populate() -> void:
	_collect_obstacle_boxes()
	force_update()


func _resolve_config() -> void:
	var parent_n := get_parent()
	if parent_n != null:
		terrain_parent = parent_n.get_node_or_null("terrain12x12") as Node3D
		var gm := parent_n.get_node_or_null("GrassManager")
		if gm != null:
			if grass_mesh == null:
				grass_mesh = gm.get("grass_mesh") as Mesh
			if grass_mesh_lod1 == null and "grass_mesh_lod1" in gm:
				grass_mesh_lod1 = gm.get("grass_mesh_lod1") as Mesh
			if grass_mesh_lod2 == null and "grass_mesh_lod2" in gm:
				grass_mesh_lod2 = gm.get("grass_mesh_lod2") as Mesh
			if grass_material == null:
				grass_material = gm.get("grass_material") as Material
			if "min_scale" in gm:
				_min_scale = float(gm.get("min_scale"))
			if "max_scale" in gm:
				_max_scale = float(gm.get("max_scale"))
			if "clumping" in gm:
				_clumping = float(gm.get("clumping"))
			if "clump_size" in gm:
				_clump_size = maxf(float(gm.get("clump_size")), 1.0)
			if "water_level" in gm:
				_water_level = float(gm.get("water_level"))
			if "min_height_above_water" in gm:
				_min_height_above_water = float(gm.get("min_height_above_water"))
			if "max_slope_degrees" in gm:
				_max_slope_cos = cos(deg_to_rad(float(gm.get("max_slope_degrees"))))
			if "path_avoid_threshold" in gm:
				_path_avoid_threshold = float(gm.get("path_avoid_threshold"))
			var pmask: String = str(gm.get("path_mask_path")) if "path_mask_path" in gm else "res://texture/terrain_path_mask.png"
			if not pmask.is_empty() and ResourceLoader.exists(pmask):
				var tex := load(pmask) as Texture2D
				if tex != null:
					_path_mask_img = tex.get_image()
					if _path_mask_img != null and _path_mask_img.is_compressed():
						_path_mask_img.decompress()

	if grass_mesh == null and ResourceLoader.exists("res://models/game_ready/grass_optimized2.tres"):
		grass_mesh = load("res://models/game_ready/grass_optimized2.tres") as Mesh
	if _path_mask_img == null and ResourceLoader.exists("res://texture/terrain_path_mask.png"):
		var t2 := load("res://texture/terrain_path_mask.png") as Texture2D
		if t2 != null:
			_path_mask_img = t2.get_image()
			if _path_mask_img != null and _path_mask_img.is_compressed():
				_path_mask_img.decompress()

	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.seed = 4242
	_noise.frequency = 1.0 / maxf(_clump_size, 1.0)

	if terrain_parent != null:
		var b := AABB()
		var has_b := false
		for ch in terrain_parent.get_children():
			if ch is MeshInstance3D and ch.name.begins_with("Chunk_"):
				var mi := ch as MeshInstance3D
				var aabb := mi.global_transform * mi.get_aabb()
				if not has_b:
					b = aabb
					has_b = true
				else:
					b = b.merge(aabb)
		if has_b:
			_world_min = Vector2(b.position.x, b.position.z)
			_world_inv = Vector2(1.0 / maxf(b.size.x, 1.0), 1.0 / maxf(b.size.z, 1.0))


func _hide_legacy_baked_grass() -> void:
	var parent_n := get_parent()
	if parent_n == null:
		return
	var fb := parent_n.get_node_or_null("FoliageBatches")
	if fb != null:
		for ch in fb.get_children():
			if ch is MultiMeshInstance3D and (ch.name.begins_with("MacroGrass_") or ch.name.begins_with("SubGrass_")):
				(ch as MultiMeshInstance3D).visible = false
	if terrain_parent != null:
		for chunk in terrain_parent.get_children():
			for ch in chunk.get_children():
				if ch is MultiMeshInstance3D and ch.name.begins_with("ChunkGrass"):
					(ch as MultiMeshInstance3D).visible = false


func _create_lod_mmi(node_name: String, mesh_res: Mesh, cap_instances: int = MAX_INSTANCES) -> Dictionary:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.extra_cull_margin = 2.0
	if grass_material != null:
		mmi.material_override = grass_material

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.use_custom_data = false
	mm.mesh = mesh_res
	mm.instance_count = cap_instances
	mm.visible_instance_count = 0
	mmi.multimesh = mm

	var buf := PackedFloat32Array()
	buf.resize(cap_instances * 12)
	buf.fill(0.0)
	add_child(mmi)
	return {"mmi": mmi, "mm": mm, "buf": buf}


func _init_multimesh() -> void:
	var d0 := _create_lod_mmi("ClipmapGrassMMI", grass_mesh, MAX_INSTANCES)
	_mmi = d0["mmi"] as MultiMeshInstance3D
	_mm = d0["mm"] as MultiMesh
	_mm_buf = d0["buf"] as PackedFloat32Array

	if grass_mesh_lod1 != null:
		var d1 := _create_lod_mmi("ClipmapGrassMMI_LOD1", grass_mesh_lod1, MAX_INSTANCES)
		_mmi_lod1 = d1["mmi"] as MultiMeshInstance3D
		_mm_lod1 = d1["mm"] as MultiMesh
		_mm_buf_lod1 = d1["buf"] as PackedFloat32Array

	var far_mesh: Mesh = grass_mesh_lod2 if grass_mesh_lod2 != null else (grass_mesh_lod1 if grass_mesh_lod1 != null else grass_mesh)
	if far_mesh != null:
		var d2 := _create_lod_mmi("ClipmapGrassMMI_LOD2", far_mesh, MAX_LOD2_INSTANCES)
		_mmi_lod2 = d2["mmi"] as MultiMeshInstance3D
		_mm_lod2 = d2["mm"] as MultiMesh
		_mm_buf_lod2 = d2["buf"] as PackedFloat32Array

	_slot_xfs.resize(MAX_INSTANCES)
	_slot_xfs.fill(HIDDEN_XF)
	_slot_positions.resize(MAX_INSTANCES)
	_slot_valid.resize(MAX_INSTANCES)
	_slot_valid.fill(0)

	_far_slot_xfs.resize(MAX_FAR_INSTANCES)
	_far_slot_xfs.fill(HIDDEN_XF)
	_far_slot_positions.resize(MAX_FAR_INSTANCES)
	_far_slot_valid.resize(MAX_FAR_INSTANCES)
	_far_slot_valid.fill(0)

	_near_active_pos.resize(MAX_INSTANCES)
	_near_active_pos.fill(-1)
	_active_near_slots.clear()

	_far_active_pos.resize(MAX_FAR_INSTANCES)
	_far_active_pos.fill(-1)
	_active_far_slots.clear()


func _set_slot_active(slot_idx: int, active: bool, is_far: bool) -> void:
	var active_arr: Array[int] = _active_far_slots if is_far else _active_near_slots
	var pos_arr: Array[int] = _far_active_pos if is_far else _near_active_pos
	var cur_pos: int = pos_arr[slot_idx]
	if active:
		if cur_pos < 0:
			pos_arr[slot_idx] = active_arr.size()
			active_arr.append(slot_idx)
	elif cur_pos >= 0:
		var last_idx: int = active_arr.size() - 1
		if cur_pos != last_idx:
			var moved_slot: int = active_arr[last_idx]
			active_arr[cur_pos] = moved_slot
			pos_arr[moved_slot] = cur_pos
		active_arr.resize(last_idx)
		pos_arr[slot_idx] = -1


func set_lod_ranges(l1_start: float, l2_start: float) -> void:
	lod1_start = clampf(l1_start, 2.0, 20.0)
	lod2_start = clampf(maxf(l2_start, lod1_start + 0.5), 4.0, 22.0)
	force_update(true)


func get_lod1_start() -> float:
	return lod1_start


func get_lod2_start() -> float:
	return lod2_start


func get_grass_material() -> ShaderMaterial:
	return grass_material as ShaderMaterial


func _collect_obstacle_boxes() -> void:
	_obstacle_boxes.clear()
	var cs := get_tree().current_scene
	if cs == null:
		return
	for node in get_tree().get_nodes_in_group("game_obj"):
		if node is Node3D:
			var n3 := node as Node3D
			var aabb := _calc_node_aabb(n3)
			if aabb.size.length_squared() > 0.001 and aabb.size.x < 120.0:
				_obstacle_boxes.append(aabb.grow(0.5))


func _calc_node_aabb(n: Node3D) -> AABB:
	var out := AABB()
	var has := false
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		out = n.global_transform * (n as MeshInstance3D).mesh.get_aabb()
		has = true
	for child in n.get_children():
		if child is Node3D:
			var sub := _calc_node_aabb(child as Node3D)
			if sub.size.length_squared() > 0.001:
				out = sub if not has else out.merge(sub)
				has = true
	return out


func _get_max_grass_range() -> float:
	var max_r: float = 54.0
	var parent_n := get_parent()
	if parent_n != null:
		var tm := parent_n.get_node_or_null("TimeManager")
		if tm != null and "_last_g_cull" in tm:
			var cp: Variant = tm.get("_last_g_cull")
			var end_v: float = (cp as Vector4).y if cp is Vector4 else 54.0
			var fog_end_v: float = 58.0
			if "_last_g_fog" in tm:
				var fp: Variant = tm.get("_last_g_fog")
				if fp is Color and (fp as Color).a > 1.0:
					fog_end_v = (fp as Color).a
				elif fp is Vector4 and (fp as Vector4).w > 1.0:
					fog_end_v = (fp as Vector4).w
			max_r = clampf(minf(end_v, fog_end_v + 1.5), 14.0, 58.0)
	return max_r


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _mm == null:
		return
	force_update(false)


func force_update(force_pack: bool = true) -> void:
	if _mm == null or _mm.mesh == null:
		return
	if _cached_cam == null or not is_instance_valid(_cached_cam):
		var vp := get_viewport()
		_cached_cam = vp.get_camera_3d() if vp != null else null
	var cam_pos: Vector3 = _cached_cam.global_position if _cached_cam != null else Vector3(-2.0, 6.0, -2.0)

	var max_r: float = _get_max_grass_range()
	var range_changed: bool = absf(max_r - _last_max_r) > 0.5

	var cam_gx: int = floori(cam_pos.x / CELL_STEP)
	var cam_gz: int = floori(cam_pos.z / CELL_STEP)
	var cell_changed: bool = (Vector2i(cam_gx, cam_gz) != _last_cam_cell)

	var far_gx: int = floori(cam_pos.x / CELL_STEP_FAR)
	var far_gz: int = floori(cam_pos.z / CELL_STEP_FAR)
	var use_far: bool = (_mm_lod2 != null and max_r > INNER_RADIUS)
	var far_changed: bool = (use_far and Vector2i(far_gx, far_gz) != _last_cam_far_cell)

	# 360-degree GPU buffers only repack on world cell crossings -> 0.00 ms CPU & 0 buffer uploads when turning camera!
	if not cell_changed and not far_changed and not force_pack and not range_changed:
		return

	_last_max_r = max_r
	if cell_changed or far_changed:
		var w3d := get_world_3d()
		if w3d == null:
			return
		var space_state := w3d.direct_space_state
		if cell_changed:
			_last_cam_cell = _step_toroidal_grid(cam_gx, cam_gz, _last_cam_cell, GRID_N, CELL_STEP, false, space_state)
			var clip_aabb := AABB(
				Vector3(cam_pos.x - 28.0, cam_pos.y - 40.0, cam_pos.z - 28.0),
				Vector3(56.0, 80.0, 56.0)
			)
			_mmi.custom_aabb = clip_aabb
			if _mmi_lod1 != null:
				_mmi_lod1.custom_aabb = clip_aabb

		if far_changed:
			_last_cam_far_cell = _step_toroidal_grid(far_gx, far_gz, _last_cam_far_cell, GRID_FAR_N, CELL_STEP_FAR, true, space_state)
		if _mmi_lod2 != null:
			_mmi_lod2.custom_aabb = AABB(
				Vector3(cam_pos.x - 64.0, cam_pos.y - 45.0, cam_pos.z - 64.0),
				Vector3(128.0, 90.0, 128.0)
			)

	var max_r2: float = max_r * max_r
	var inner_r2: float = INNER_RADIUS * INNER_RADIUS
	var inner_cap2: float = minf(max_r2, inner_r2)
	var l1_r2: float = lod1_start * lod1_start
	var l2_r2: float = maxf(lod2_start, lod1_start + 0.5)
	l2_r2 *= l2_r2
	var has_l1: bool = (_mm_lod1 != null)
	var has_l2: bool = (_mm_lod2 != null)
	var vis0: int = 0
	var vis1: int = 0
	var vis2: int = 0
	for i in _active_near_slots:
		var p: Vector3 = _slot_positions[i]
		var dx: float = p.x - cam_pos.x
		var dz: float = p.z - cam_pos.z
		var d2: float = dx * dx + dz * dz
		if d2 > inner_cap2:
			continue

		var xf: Transform3D = _slot_xfs[i]
		if d2 < l1_r2 or (not has_l1 and not has_l2):
			_write_xf_to_buf(_mm_buf, vis0, xf)
			vis0 += 1
		elif has_l2 and d2 >= l2_r2:
			if vis2 < MAX_LOD2_INSTANCES:
				_write_xf_to_buf(_mm_buf_lod2, vis2, xf)
				vis2 += 1
		elif has_l1:
			_write_xf_to_buf(_mm_buf_lod1, vis1, xf)
			vis1 += 1
		else:
			_write_xf_to_buf(_mm_buf, vis0, xf)
			vis0 += 1

	if use_far:
		for i in _active_far_slots:
			var fp: Vector3 = _far_slot_positions[i]
			var fdx: float = fp.x - cam_pos.x
			var fdz: float = fp.z - cam_pos.z
			var fd2: float = fdx * fdx + fdz * fdz
			if fd2 <= inner_r2 or fd2 > max_r2:
				continue
			if vis2 < MAX_LOD2_INSTANCES:
				_write_xf_to_buf(_mm_buf_lod2, vis2, _far_slot_xfs[i])
				vis2 += 1
			else:
				break

	if vis0 > 0:
		_mm.buffer = _mm_buf
	_mm.visible_instance_count = vis0
	if has_l1:
		if vis1 > 0:
			_mm_lod1.buffer = _mm_buf_lod1
		_mm_lod1.visible_instance_count = vis1
	if has_l2:
		if vis2 > 0:
			_mm_lod2.buffer = _mm_buf_lod2
		_mm_lod2.visible_instance_count = vis2


func _write_xf_to_buf(buf: PackedFloat32Array, idx: int, xf: Transform3D) -> void:
	var o: int = idx * 12
	buf[o + 0] = xf.basis.x.x
	buf[o + 1] = xf.basis.y.x
	buf[o + 2] = xf.basis.z.x
	buf[o + 3] = xf.origin.x
	buf[o + 4] = xf.basis.x.y
	buf[o + 5] = xf.basis.y.y
	buf[o + 6] = xf.basis.z.y
	buf[o + 7] = xf.origin.y
	buf[o + 8] = xf.basis.x.z
	buf[o + 9] = xf.basis.y.z
	buf[o + 10] = xf.basis.z.z
	buf[o + 11] = xf.origin.z


func _step_toroidal_grid(cur_gx: int, cur_gz: int, prev_cell: Vector2i, grid_n: int, step_m: float, is_far: bool, space_state: PhysicsDirectSpaceState3D) -> Vector2i:
	var cache := _far_cell_cache if is_far else _cell_cache
	if cache.size() > MAX_CACHE_ENTRIES:
		cache.clear()
	var half_g: int = grid_n / 2
	var min_gx: int = cur_gx - half_g
	var max_gx: int = cur_gx + half_g - 1
	var min_gz: int = cur_gz - half_g
	var max_gz: int = cur_gz + half_g - 1
	var step_dx: int = cur_gx - prev_cell.x
	var step_dz: int = cur_gz - prev_cell.y
	if prev_cell.x == 999999 or absi(step_dx) >= grid_n or absi(step_dz) >= grid_n:
		for gz in range(min_gz, max_gz + 1):
			for gx in range(min_gx, max_gx + 1):
				_update_toroidal_slot(gx, gz, grid_n, step_m, is_far, space_state)
	else:
		if step_dx > 0:
			for gx in range(max_gx - step_dx + 1, max_gx + 1):
				for gz in range(min_gz, max_gz + 1):
					_update_toroidal_slot(gx, gz, grid_n, step_m, is_far, space_state)
		elif step_dx < 0:
			for gx in range(min_gx, min_gx - step_dx):
				for gz in range(min_gz, max_gz + 1):
					_update_toroidal_slot(gx, gz, grid_n, step_m, is_far, space_state)
		if step_dz > 0:
			for gz in range(max_gz - step_dz + 1, max_gz + 1):
				for gx in range(min_gx, max_gx + 1):
					_update_toroidal_slot(gx, gz, grid_n, step_m, is_far, space_state)
		elif step_dz < 0:
			for gz in range(min_gz, min_gz - step_dz):
				for gx in range(min_gx, max_gx + 1):
					_update_toroidal_slot(gx, gz, grid_n, step_m, is_far, space_state)
	return Vector2i(cur_gx, cur_gz)


func _update_toroidal_slot(gx: int, gz: int, grid_n: int, step_m: float, is_far: bool, space_state: PhysicsDirectSpaceState3D) -> void:
	var sx: int = posmod(gx, grid_n)
	var sz: int = posmod(gz, grid_n)
	var slot_idx: int = sz * grid_n + sx
	var key := Vector2i(gx, gz)
	var cache := _far_cell_cache if is_far else _cell_cache
	var xf_var: Variant
	if cache.has(key):
		xf_var = cache[key]
	else:
		xf_var = _sample_world_cell(gx, gz, step_m, is_far, space_state)
		cache[key] = xf_var

	if is_far:
		if xf_var == null:
			_far_slot_valid[slot_idx] = 0
			_far_slot_xfs[slot_idx] = HIDDEN_XF
			_set_slot_active(slot_idx, false, true)
		else:
			var fxf: Transform3D = xf_var as Transform3D
			_far_slot_valid[slot_idx] = 1
			_far_slot_positions[slot_idx] = fxf.origin
			_far_slot_xfs[slot_idx] = fxf
			_set_slot_active(slot_idx, true, true)
	else:
		if xf_var == null:
			_slot_valid[slot_idx] = 0
			_slot_xfs[slot_idx] = HIDDEN_XF
			_set_slot_active(slot_idx, false, false)
		else:
			var xf: Transform3D = xf_var as Transform3D
			_slot_valid[slot_idx] = 1
			_slot_positions[slot_idx] = xf.origin
			_slot_xfs[slot_idx] = xf
			_set_slot_active(slot_idx, true, false)


func _cell_hash(gx: int, gz: int, salt: int) -> float:
	var n: int = (gx * 73856093) ^ (gz * 19349663) ^ (salt * 83492791)
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0


func _sample_world_cell(gx: int, gz: int, step_m: float, is_far: bool, space_state: PhysicsDirectSpaceState3D) -> Variant:
	# Bounded blue-noise-like jitter keeps tufts evenly distributed without overlapping neighbors
	var jitter_frac: float = 0.40 if is_far else 0.44
	var jx: float = (_cell_hash(gx, gz, 1) - 0.5) * step_m * jitter_frac
	var jz: float = (_cell_hash(gx, gz, 2) - 0.5) * step_m * jitter_frac
	var wx: float = (float(gx) + 0.5) * step_m + jx
	var wz: float = (float(gz) + 0.5) * step_m + jz

	# Sparse winter taiga sedge clumping filter (~65% fewer blades -> big mobile FPS gain)
	if _clumping > 0.0 and _noise != null:
		var nv: float = _noise.get_noise_2d(wx, wz) * 0.5 + 0.5
		var density: float = smoothstep(0.32, 0.68, nv) * (0.28 if is_far else 0.42)
		if _cell_hash(gx, gz, 3) > density:
			return null

	# Painted dirt path exclusion
	if _path_mask_img != null and _path_avoid_threshold > 0.001:
		var u: float = (wx - _world_min.x) * _world_inv.x
		var v: float = (wz - _world_min.y) * _world_inv.y
		if u >= 0.0 and u <= 1.0 and v >= 0.0 and v <= 1.0:
			var px: int = clampi(floori(u * float(_path_mask_img.get_width())), 0, _path_mask_img.get_width() - 1)
			var py: int = clampi(floori(v * float(_path_mask_img.get_height())), 0, _path_mask_img.get_height() - 1)
			if _path_mask_img.get_pixel(px, py).r >= _path_avoid_threshold:
				return null

	var q := PhysicsRayQueryParameters3D.create(Vector3(wx, RAY_HEIGHT, wz), Vector3(wx, -RAY_DEPTH, wz), 1)
	q.collide_with_areas = false
	var hit := space_state.intersect_ray(q)
	if hit.is_empty():
		return null

	var col_node := hit.get("collider") as Node
	if col_node == null:
		return null
	var p_col := col_node.get_parent()
	if not (col_node.name.begins_with("Chunk_") or (p_col != null and p_col.name.begins_with("Chunk_"))):
		return null

	var pos: Vector3 = hit["position"]
	if pos.y <= _water_level + _min_height_above_water:
		return null

	var nrm: Vector3 = hit["normal"]
	if nrm.y < _max_slope_cos:
		return null

	for b in _obstacle_boxes:
		if b.has_point(pos):
			return null

	var s: float = lerpf(_min_scale, _max_scale, _cell_hash(gx, gz, 4))
	var yaw: float = _cell_hash(gx, gz, 5) * TAU
	var up: Vector3 = Vector3.UP.lerp(nrm, 0.35).normalized()
	var align := Basis(Quaternion(Vector3.UP, up))
	var scale_v := Vector3(s * 1.70, s * 1.15, s * 1.70) if is_far else Vector3(s, s, s)
	var basis := align * Basis(Vector3.UP, yaw) * Basis.from_scale(scale_v)
	return Transform3D(basis, pos)
