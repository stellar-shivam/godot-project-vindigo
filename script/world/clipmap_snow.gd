extends Node3D
class_name ClipmapSnow
## Method 2: High-Detail 22m x 22m Camera-Centric Clipmap Snow Drift Grid (1 Draw Call).
## Snaps to a 0.55m world grid centered symmetrically at cam_pos (0 ms CPU on camera turn),
## caches static world height/wave/mask values toroidally across steps, and updates
## the existing GPU vertex buffer in-place via RenderingServer (zero VBO reallocations).
## Shares TerrainBatch's ShaderMaterial RID for zero shader-switch cost on PowerVR GE8320.

const GRID_N: int = 40
const VERTS_N: int = GRID_N + 1
const HALF_G: int = GRID_N / 2
const TOTAL_VERTS: int = VERTS_N * VERTS_N # 1,681 verts (3,200 tris)
const CELL_STEP: float = 0.55              # 22.0m x 22.0m symmetric snow zone (±11.0m radius)
const HEIGHTMAP_PATH := "res://resources/terrain_snow_heightmap.res"
const PATH_MASK_PATH := "res://texture/terrain_path_mask.png"

# Toroidal Snow Footprint Mask (192x192 RGB8 across 12x12m -> 0.0625m/texel crisp boot prints, 110 KB VRAM)
const TRAIL_RES: int = 192
const TRAIL_RANGE: float = 12.0
const TRAIL_CELL_M: float = TRAIL_RANGE / float(TRAIL_RES) # 0.0625m

var _mmi_mesh_inst: MeshInstance3D = null
var _mesh: ArrayMesh = null
var _height_grid: Resource = null
var _path_img: Image = null
var _world_min := Vector2(-160.0, -160.0)
var _world_inv := Vector2(1.0 / 384.0, 1.0 / 384.0)

var _verts: PackedVector3Array = PackedVector3Array()
var _norms: PackedVector3Array = PackedVector3Array()
var _uvs: PackedVector2Array = PackedVector2Array()
var _indices: PackedInt32Array = PackedInt32Array()
var _arrays: Array = []

var _h_buf: PackedFloat32Array = PackedFloat32Array()
var _edge_k_lut: PackedFloat32Array = PackedFloat32Array()
var _tor_wx: PackedInt32Array = PackedInt32Array()
var _tor_wz: PackedInt32Array = PackedInt32Array()
var _tor_base_y: PackedFloat32Array = PackedFloat32Array()
var _tor_lump: PackedFloat32Array = PackedFloat32Array()
var _tor_mask: PackedFloat32Array = PackedFloat32Array()
var _vdata: PackedByteArray = PackedByteArray()
var _mesh_rid: RID = RID()
var _norm_byte_base: int = TOTAL_VERTS * 12
var _inplace_vbo: bool = false

var _last_cell := Vector2i(999999, 999999)
var _cached_cam: Camera3D = null
var _shared_material: Material = null

var _house_pos := Vector3(-22.0, 9.3, -20.0)
var _campfire_pos := Vector3(-18.0, 7.795, -20.5)

var _trail_bytes: PackedByteArray = PackedByteArray()
var _trail_img: Image = null
var _trail_tex: ImageTexture = null
var _trail_dirty: bool = false
var _last_trail_gx: int = 999999
var _last_trail_gz: int = 999999
var _trail_min_x: float = -9.0
var _trail_min_z: float = -9.0


func setup(terrain_mat: Material, house_node: Node3D = null, campfire_node: Node3D = null) -> void:
	_shared_material = terrain_mat
	if house_node != null:
		_house_pos = house_node.global_position
	if campfire_node != null:
		_campfire_pos = campfire_node.global_position
	if _mmi_mesh_inst != null and _shared_material != null:
		_mmi_mesh_inst.material_override = _shared_material


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 4
	global_transform = Transform3D.IDENTITY

	if ResourceLoader.exists(HEIGHTMAP_PATH):
		_height_grid = ResourceLoader.load(HEIGHTMAP_PATH)
	if ResourceLoader.exists(PATH_MASK_PATH):
		var tex := load(PATH_MASK_PATH) as Texture2D
		if tex != null:
			_path_img = tex.get_image()
			if _path_img != null and _path_img.is_compressed():
				_path_img.decompress()
	if _height_grid != null:
		var bmin: Variant = _height_grid.get("bounds_min")
		var bsz: Variant = _height_grid.get("bounds_size")
		if bmin is Vector2 and bsz is Vector2:
			_world_min = bmin as Vector2
			_world_inv = Vector2(1.0 / maxf((bsz as Vector2).x, 1.0), 1.0 / maxf((bsz as Vector2).y, 1.0))

	var p := get_parent()
	if p != null:
		var hn := p.get_node_or_null("House") as Node3D
		if hn != null:
			_house_pos = hn.global_position
		var fn := p.get_node_or_null("Campfire") as Node3D
		if fn != null:
			_campfire_pos = fn.global_position

	_init_buffers()
	call_deferred("_force_refresh")


func _init_buffers() -> void:
	_verts.resize(TOTAL_VERTS)
	_norms.resize(TOTAL_VERTS)
	_uvs.resize(TOTAL_VERTS)
	_h_buf.resize(TOTAL_VERTS)
	_edge_k_lut.resize(TOTAL_VERTS)
	_tor_wx.resize(TOTAL_VERTS); _tor_wx.fill(-999999)
	_tor_wz.resize(TOTAL_VERTS); _tor_wz.fill(-999999)
	_tor_base_y.resize(TOTAL_VERTS)
	_tor_lump.resize(TOTAL_VERTS)
	_tor_mask.resize(TOTAL_VERTS)
	_indices.resize(GRID_N * GRID_N * 6)

	var half_span: float = float(GRID_N) * CELL_STEP * 0.5
	for iz in VERTS_N:
		for ix in VERTS_N:
			var idx: int = iz * VERTS_N + ix
			var lx: float = -half_span + float(ix) * CELL_STEP
			var lz: float = -half_span + float(iz) * CELL_STEP
			_verts[idx] = Vector3(lx, 0.0, lz)
			_norms[idx] = Vector3.UP
			_uvs[idx] = Vector2(float(ix) / float(GRID_N), float(iz) / float(GRID_N))
			var rad: float = sqrt(lx * lx + lz * lz)
			_edge_k_lut[idx] = 1.0 - smoothstep(7.2, 10.2, rad)

	# Verified Godot 4 CW upward-facing winding: (c - a).cross(b - a).y > 0
	var ii: int = 0
	for iz in GRID_N:
		for ix in GRID_N:
			var i00: int = iz * VERTS_N + ix
			var i10: int = i00 + 1
			var i01: int = i00 + VERTS_N
			var i11: int = i01 + 1
			_indices[ii] = i00; _indices[ii + 1] = i10; _indices[ii + 2] = i11
			_indices[ii + 3] = i00; _indices[ii + 4] = i11; _indices[ii + 5] = i01
			ii += 6

	_arrays.resize(Mesh.ARRAY_MAX)
	_arrays[Mesh.ARRAY_VERTEX] = _verts
	_arrays[Mesh.ARRAY_NORMAL] = _norms
	_arrays[Mesh.ARRAY_TEX_UV] = _uvs
	_arrays[Mesh.ARRAY_INDEX] = _indices

	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	_mesh_rid = _mesh.get_rid()
	var sdata := RenderingServer.mesh_get_surface(_mesh_rid, 0)
	_vdata = sdata.get("vertex_data", PackedByteArray())
	_norm_byte_base = TOTAL_VERTS * 12
	_inplace_vbo = (_vdata.size() == TOTAL_VERTS * 20)

	_mmi_mesh_inst = MeshInstance3D.new()
	_mmi_mesh_inst.name = "ClipmapSnowMesh"
	_mmi_mesh_inst.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_mmi_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi_mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_mmi_mesh_inst.custom_aabb = AABB(Vector3(-12.0, -36.0, -12.0), Vector3(24.0, 72.0, 24.0))
	_mmi_mesh_inst.mesh = _mesh
	if _shared_material != null:
		_mmi_mesh_inst.material_override = _shared_material
	add_child(_mmi_mesh_inst)
	_init_snow_trail()


func _init_snow_trail() -> void:
	var tot: int = TRAIL_RES * TRAIL_RES * 3
	_trail_bytes.resize(tot)
	var i := 0
	while i < tot:
		_trail_bytes[i] = 128
		_trail_bytes[i + 1] = 128
		_trail_bytes[i + 2] = 0
		i += 3
	_trail_img = Image.create_from_data(TRAIL_RES, TRAIL_RES, false, Image.FORMAT_RGB8, _trail_bytes)
	_trail_tex = ImageTexture.create_from_image(_trail_img)
	RenderingServer.global_shader_parameter_set("global_snow_trail_map", _trail_tex)
	RenderingServer.global_shader_parameter_set("global_snow_trail_bounds", Vector4(_trail_min_x, _trail_min_z, 1.0 / TRAIL_RANGE, 1.0 / TRAIL_RANGE))


func _force_refresh() -> void:
	_last_cell = Vector2i(999999, 999999)
	_last_trail_gx = 999999
	_last_trail_gz = 999999
	_process(0.0)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _mmi_mesh_inst == null or _height_grid == null:
		return
	if _cached_cam == null or not is_instance_valid(_cached_cam):
		var vp := get_viewport()
		_cached_cam = vp.get_camera_3d() if vp != null else null
	if _cached_cam == null:
		return

	var cam_pos := _cached_cam.global_position
	var gx: int = roundi(cam_pos.x / CELL_STEP)
	var gz: int = roundi(cam_pos.z / CELL_STEP)
	var cur_cell := Vector2i(gx, gz)
	if cur_cell != _last_cell:
		_last_cell = cur_cell
		var center_x: float = float(gx) * CELL_STEP
		var center_z: float = float(gz) * CELL_STEP
		_mmi_mesh_inst.position = Vector3(center_x, 0.0, center_z)
		_rebuild_grid(gx, gz)

	_scroll_snow_trail(cam_pos)
	if _trail_dirty and _trail_img != null and _trail_tex != null:
		_trail_dirty = false
		_trail_img.set_data(TRAIL_RES, TRAIL_RES, false, Image.FORMAT_RGB8, _trail_bytes)
		_trail_tex.update(_trail_img)


func _scroll_snow_trail(cam_pos: Vector3) -> void:
	if _trail_bytes.is_empty():
		return
	var cur_gx: int = floori(cam_pos.x / TRAIL_CELL_M)
	var cur_gz: int = floori(cam_pos.z / TRAIL_CELL_M)
	if cur_gx == _last_trail_gx and cur_gz == _last_trail_gz:
		return

	var half_n: int = TRAIL_RES / 2
	var min_gx: int = cur_gx - half_n
	var max_gx: int = min_gx + TRAIL_RES - 1
	var min_gz: int = cur_gz - half_n
	var max_gz: int = min_gz + TRAIL_RES - 1

	_trail_min_x = float(min_gx) * TRAIL_CELL_M
	_trail_min_z = float(min_gz) * TRAIL_CELL_M
	RenderingServer.global_shader_parameter_set("global_snow_trail_bounds", Vector4(_trail_min_x, _trail_min_z, 1.0 / TRAIL_RANGE, 1.0 / TRAIL_RANGE))

	var step_dx: int = cur_gx - _last_trail_gx
	var step_dz: int = cur_gz - _last_trail_gz
	if _last_trail_gx == 999999 or absi(step_dx) >= TRAIL_RES or absi(step_dz) >= TRAIL_RES:
		var tot: int = TRAIL_RES * TRAIL_RES * 3
		var idx := 0
		while idx < tot:
			_trail_bytes[idx] = 128
			_trail_bytes[idx + 1] = 128
			_trail_bytes[idx + 2] = 0
			idx += 3
	else:
		if step_dx > 0:
			for ix in range(max_gx - step_dx + 1, max_gx + 1):
				_clear_trail_col(posmod(ix, TRAIL_RES))
		elif step_dx < 0:
			for ix in range(min_gx, min_gx - step_dx):
				_clear_trail_col(posmod(ix, TRAIL_RES))
		if step_dz > 0:
			for iz in range(max_gz - step_dz + 1, max_gz + 1):
				_clear_trail_row(posmod(iz, TRAIL_RES))
		elif step_dz < 0:
			for iz in range(min_gz, min_gz - step_dz):
				_clear_trail_row(posmod(iz, TRAIL_RES))

	_last_trail_gx = cur_gx
	_last_trail_gz = cur_gz
	_trail_dirty = true


func _clear_trail_col(px: int) -> void:
	for py in TRAIL_RES:
		var b: int = (py * TRAIL_RES + px) * 3
		_trail_bytes[b] = 128
		_trail_bytes[b + 1] = 128
		_trail_bytes[b + 2] = 0


func _clear_trail_row(py: int) -> void:
	var row_base: int = py * TRAIL_RES * 3
	for px in TRAIL_RES:
		var b: int = row_base + px * 3
		_trail_bytes[b] = 128
		_trail_bytes[b + 1] = 128
		_trail_bytes[b + 2] = 0


func stamp_footstep(world_pos: Vector3, fwd_xz: Vector2, is_left: bool, strength: float = 1.0) -> void:
	if _trail_bytes.is_empty():
		return
	if _last_trail_gx == 999999:
		_scroll_snow_trail(world_pos)
	var dir_f: Vector2 = fwd_xz.normalized() if fwd_xz.length_squared() > 0.001 else Vector2(0.0, -1.0)
	var right_v: Vector2 = Vector2(-dir_f.y, dir_f.x)
	var foot_xz: Vector2 = Vector2(world_pos.x, world_pos.z) + right_v * (-0.17 if is_left else 0.17)

	# World bounds check against active toroidal window
	var rel_x: float = foot_xz.x - _trail_min_x
	var rel_z: float = foot_xz.y - _trail_min_z
	if rel_x < 0.45 or rel_x > TRAIL_RANGE - 0.45 or rel_z < 0.45 or rel_z > TRAIL_RANGE - 0.45:
		return

	const BOOT_LEN := 0.27
	const BOOT_WID := 0.15
	const REACH := 0.36
	var gx_c: int = floori(foot_xz.x / TRAIL_CELL_M)
	var gz_c: int = floori(foot_xz.y / TRAIL_CELL_M)
	var rad_cells: int = ceili(REACH / TRAIL_CELL_M) + 1

	for dz in range(-rad_cells, rad_cells + 1):
		var gz: int = gz_c + dz
		var wz: float = (float(gz) + 0.5) * TRAIL_CELL_M
		var off_z: float = wz - foot_xz.y
		var py: int = posmod(gz, TRAIL_RES)
		var row_b: int = py * TRAIL_RES
		for dx in range(-rad_cells, rad_cells + 1):
			var gx: int = gx_c + dx
			var wx: float = (float(gx) + 0.5) * TRAIL_CELL_M
			var off_x: float = wx - foot_xz.x
			var px: int = posmod(gx, TRAIL_RES)

			var along: float = off_x * dir_f.x + off_z * dir_f.y
			var across: float = off_x * right_v.x + off_z * right_v.y
			var nx_f: float = along / BOOT_LEN
			var nz_f: float = across / BOOT_WID
			var d: float = sqrt(nx_f * nx_f + nz_f * nz_f)
			if d >= 1.25:
				continue

			var depth: float = clampf((1.0 - smoothstep(0.45, 0.96, d)) * strength, 0.0, 1.0)
			# Slope normal points inward on sole bowl + slightly outward at compressed rim
			var wall_dir := Vector2(off_x, off_z)
			var wlen := wall_dir.length()
			if wlen > 0.001:
				wall_dir /= wlen
			else:
				wall_dir = Vector2.ZERO
			var slope_s: float = (-0.75 if d < 0.85 else 0.35) * (1.0 - absf(d - 0.85) * 1.4) * strength
			var b: int = (row_b + px) * 3
			var new_d_byte: int = clampi(int(roundf(depth * 255.0)), 0, 255)
			if new_d_byte >= int(_trail_bytes[b + 2]):
				_trail_bytes[b] = clampi(128 + int(roundf(wall_dir.x * slope_s * 127.0)), 0, 255)
				_trail_bytes[b + 1] = clampi(128 + int(roundf(wall_dir.y * slope_s * 127.0)), 0, 255)
				_trail_bytes[b + 2] = maxi(int(_trail_bytes[b + 2]), new_d_byte)
	_trail_dirty = true


func _sample_pm(wx: float, wz: float) -> float:
	if _path_img == null:
		return 0.0
	var pw: int = _path_img.get_width()
	var ph: int = _path_img.get_height()
	var px: int = clampi(floori((wx - _world_min.x) * _world_inv.x * float(pw)), 0, pw - 1)
	var py: int = clampi(floori((wz - _world_min.y) * _world_inv.y * float(ph)), 0, ph - 1)
	return _path_img.get_pixel(px, py).r


func _oct_encode_u32(nx: float, ny: float, nz: float) -> int:
	var inv_l1: float = 1.0 / (absf(nx) + absf(ny) + absf(nz))
	var ox: float = nx * inv_l1
	var oy: float = ny * inv_l1
	if nz < 0.0:
		var sx: float = 1.0 if ox >= 0.0 else -1.0
		var sy: float = 1.0 if oy >= 0.0 else -1.0
		var tx: float = (1.0 - absf(oy)) * sx
		var ty: float = (1.0 - absf(ox)) * sy
		ox = tx
		oy = ty
	var ux: int = clampi(int(roundf((ox * 0.5 + 0.5) * 65535.0)), 0, 65535)
	var uy: int = clampi(int(roundf((oy * 0.5 + 0.5) * 65535.0)), 0, 65535)
	return (uy << 16) | ux


func _rebuild_grid(center_gx: int, center_gz: int) -> void:
	var hg: SnowHeightGrid = _height_grid as SnowHeightGrid
	if hg == null:
		return
	var half_span: float = float(GRID_N) * CELL_STEP * 0.5
	var y_min := INF
	var y_max := -INF

	for iz in VERTS_N:
		var wz_i: int = center_gz - HALF_G + iz
		var t_z: int = posmod(wz_i, VERTS_N)
		var t_row: int = t_z * VERTS_N
		var wz: float = float(wz_i) * CELL_STEP
		var row := iz * VERTS_N
		for ix in VERTS_N:
			var wx_i: int = center_gx - HALF_G + ix
			var t_idx: int = t_row + posmod(wx_i, VERTS_N)
			if _tor_wx[t_idx] != wx_i or _tor_wz[t_idx] != wz_i:
				var wx: float = float(wx_i) * CELL_STEP
				var base_y: float = hg.sample_height(wx, wz)
				var base_ny: float = hg.sample_ny(wx, wz)

				# High-frequency sculpted snow lumps & sastrugi pillows (0.8m - 2.4m scale)
				var w1: float = sin(wx * 1.12 + cos(wz * 0.90) * 1.05) * cos(wz * 1.22 - sin(wx * 0.85) * 0.90)
				var w2: float = sin(wx * 2.40 + wz * 1.70 + 0.7) * 0.45 + cos(wx * 1.85 - wz * 2.60 + 1.4) * 0.35
				var raw: float = clampf((w1 * 0.62 + w2 * 0.38) * 0.5 + 0.5, 0.0, 1.0)
				var lump: float = 0.015 + pow(raw, 1.32) * 0.23

				var water_k: float = smoothstep(0.45, 1.25, base_y)
				var slope_k: float = smoothstep(0.70, 0.86, base_ny)
				var trail_k: float = 1.0 - smoothstep(0.18, 0.48, _sample_pm(wx, wz))
				var hdx: float = maxf(absf(wx - _house_pos.x) - 2.6, 0.0)
				var hdz: float = maxf(absf(wz - (_house_pos.z + 0.35)) - 3.6, 0.0)
				var house_k: float = smoothstep(0.8, 3.0, sqrt(hdx * hdx + hdz * hdz))
				var fire_k: float = smoothstep(2.2, 4.0, Vector2(wx - _campfire_pos.x, wz - _campfire_pos.z).length())

				_tor_wx[t_idx] = wx_i
				_tor_wz[t_idx] = wz_i
				_tor_base_y[t_idx] = base_y
				_tor_lump[t_idx] = lump
				_tor_mask[t_idx] = water_k * slope_k * trail_k * house_k * fire_k

			var idx: int = row + ix
			var mask: float = _tor_mask[t_idx] * _edge_k_lut[idx]
			var wy: float = _tor_base_y[t_idx] + lerpf(-0.08, _tor_lump[t_idx], mask)
			_h_buf[idx] = wy
			if _inplace_vbo:
				_vdata.encode_float(idx * 12 + 4, wy)
			else:
				_verts[idx].y = wy
			y_min = minf(y_min, wy)
			y_max = maxf(y_max, wy)

	var inv_2s: float = 1.0 / (2.0 * CELL_STEP)
	if _inplace_vbo:
		for iz in VERTS_N:
			var z0 := maxi(iz - 1, 0)
			var z1 := mini(iz + 1, GRID_N)
			var row := iz * VERTS_N
			for ix in VERTS_N:
				var x0 := maxi(ix - 1, 0)
				var x1 := mini(ix + 1, GRID_N)
				var dhx: float = (_h_buf[row + x1] - _h_buf[row + x0]) * inv_2s
				var dhz: float = (_h_buf[z1 * VERTS_N + ix] - _h_buf[z0 * VERTS_N + ix]) * inv_2s
				var idx := row + ix
				_vdata.encode_u32(_norm_byte_base + idx * 8, _oct_encode_u32(-dhx, 1.0, -dhz))
		RenderingServer.mesh_surface_update_vertex_region(_mesh_rid, 0, 0, _vdata)
	else:
		for iz in VERTS_N:
			var z0 := maxi(iz - 1, 0)
			var z1 := mini(iz + 1, GRID_N)
			var row := iz * VERTS_N
			for ix in VERTS_N:
				var x0 := maxi(ix - 1, 0)
				var x1 := mini(ix + 1, GRID_N)
				var dhx: float = (_h_buf[row + x1] - _h_buf[row + x0]) * inv_2s
				var dhz: float = (_h_buf[z1 * VERTS_N + ix] - _h_buf[z0 * VERTS_N + ix]) * inv_2s
				_norms[row + ix] = Vector3(-dhx, 1.0, -dhz).normalized()
		_arrays[Mesh.ARRAY_VERTEX] = _verts
		_arrays[Mesh.ARRAY_NORMAL] = _norms
		_mesh.clear_surfaces()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays)

	_mmi_mesh_inst.custom_aabb = AABB(Vector3(-half_span, y_min - 1.0, -half_span), Vector3(half_span * 2.0, (y_max - y_min) + 2.0, half_span * 2.0))
