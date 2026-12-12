extends Node
class_name DynamicLightMap
## Toroidal & FOV-aware 64x64 real-time top-down HDR probe map (global_dyn_light_map).
## Supports 3 runtime-selectable modes within the same 64x64 RGBA8 budget:
##   0 = CLASSIC_32M: Original 32x32m (0.5m/texel) toroidal clipmap.
##   1 = CASCADED_64: 4 nested toroidal 32x32 quadrants packed into 64x64:
##       Q0=12x12m (0.375m), Q1=32x32m (1m), Q2=80x80m (+20m forward, 2.5m), Q3=176x176m (5.5m).
##   2 = POLAR_64: North-locked 64x64 (angle x r^2) out to ±88m with FOV-first lazy column updates.
## Channels: RGB = sqrt(hdr / 3.0) dynamic lights + bounce GI | A = dual-lobe tree/boulder/canopy AO.

enum DynLightMode {
	CLASSIC_32M = 0,
	CASCADED_64 = 1,
	POLAR_64 = 2,
}

const UPDATE_RATE_HZ: float = 10.0
const CLASSIC_RANGE: float = 32.0
const POLAR_R_MAX: float = 88.0
const POLAR_SNAP_M: float = 2.0
const POLAR_FOV_HALF_RAD: float = 1.12
const POLAR_OFF_FOV_BUDGET: int = 12
const TREE_GRID_CELL: float = 8.0

const CASCADE_SPECS: Array[Dictionary] = [
	{"span": 12.0, "fwd": 0.0, "param": "global_dyn_light_bounds", "qx": 0, "qz": 0},
	{"span": 32.0, "fwd": 0.0, "param": "global_dyn_light_c1", "qx": 1, "qz": 0},
	{"span": 80.0, "fwd": 0.0, "param": "global_dyn_light_c2", "qx": 0, "qz": 1},
	{"span": 176.0, "fwd": 0.0, "param": "global_dyn_light_c3", "qx": 1, "qz": 1},
]

var dyn_mode: int = DynLightMode.CASCADED_64
var map_size: int = 64
var total_px: int = 64 * 64
var DYN_RANGE: float = 176.0
var dynamic_gi_enabled: bool = true
var dynamic_gi_strength: float = 1.0
var dynamic_ao_strength: float = 1.0

var _world_min: Vector2 = Vector2(-88.0, -88.0)
var _world_size: Vector2 = Vector2(CLASSIC_RANGE, CLASSIC_RANGE)
var _inv_size: Vector2 = Vector2(1.0 / CLASSIC_RANGE, 1.0 / CLASSIC_RANGE)
var _px_per_m: float = float(map_size) / CLASSIC_RANGE
var _m_per_px: float = CLASSIC_RANGE / float(map_size)
var _last_cam_gx: int = 999999
var _last_cam_gz: int = 999999

# Cascade state (4 quadrants when dyn_mode == CASCADED_64)
var _casc_states: Array[Dictionary] = []

# Polar state & LUTs (when dyn_mode == POLAR_64)
var _polar_cx: float = 999999.0
var _polar_cz: float = 999999.0
var _polar_cos: PackedFloat32Array = PackedFloat32Array()
var _polar_sin: PackedFloat32Array = PackedFloat32Array()
var _polar_r: PackedFloat32Array = PackedFloat32Array()
var _polar_col_dirty: PackedByteArray = PackedByteArray()
var _polar_dirty_count: int = 0
var _polar_last_gi_gain: float = 0.0
var _polar_last_sx: float = 0.0
var _polar_last_sz: float = 0.0

var _ao_accum: PackedFloat32Array = PackedFloat32Array()
var _gi_accum: PackedFloat32Array = PackedFloat32Array()
var _light_accum: PackedFloat32Array = PackedFloat32Array()
var _light_touched: PackedByteArray = PackedByteArray()
var _prev_light_indices: PackedInt32Array = PackedInt32Array()
var _cur_light_indices: PackedInt32Array = PackedInt32Array()
var _encode_touched: PackedByteArray = PackedByteArray()
var _encode_indices: PackedInt32Array = PackedInt32Array()
var _pending_touched: PackedByteArray = PackedByteArray()
var _pending_upload_indices: PackedInt32Array = PackedInt32Array()

var _img_bytes: PackedByteArray = PackedByteArray()
var _staging_bytes: PackedByteArray = PackedByteArray()
var _img: Image = null
var _tex: ImageTexture = null

var _tree_ao_pts: PackedVector4Array = PackedVector4Array() # [tx, tz, tr_w, ao_str]
var _canopy_casters: Array[Array] = [] # [cx, cz, cr_w, h_w, can_str]
var _gi_tree_pts: PackedVector4Array = PackedVector4Array() # [tx, tz, gi_r, mat_type]
var _gi_obj_pts: PackedVector4Array = PackedVector4Array()
var _tree_ao_grid: Dictionary = {} # Vector2i(8m cell) -> Array[Array] ([wx, wz, rad, strength])
var _sun_shadow_grid: Dictionary = {} # Vector2i(8m cell) -> Array[Array] ([sx, sz, rad, strength])
var _gi_tree_grid: Dictionary = {} # Vector2i(8m cell) -> Array[Vector4]
var _ao_scanned: bool = false
var _ao_dirty: bool = true
var _gi_dirty: bool = true
var _last_gi_gain: float = -1.0
var _last_gi_shift_x: float = 0.0
var _last_gi_shift_z: float = 0.0
var _last_ao_sh_x: float = 999.0
var _last_ao_sh_z: float = 999.0
var _last_ao_sun_k: float = -1.0
var _has_active_gi: bool = false

var _time_mgr: Node = null
var _accum: float = 0.0
var _cached_cam: Camera3D = null
var _weather_mgr: Node = null
var _stick_spawner: Node = null
var _landmark_nav: Node = null

var _warm_sources: Array[Node] = []
var _peer_players: Array[Node] = []
var _group_scan_accum: float = 1.0
var _first_upload: bool = true
var _last_dyn_active: float = -1.0


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	RenderingServer.global_shader_parameter_set("global_dyn_light_active", 0.0)
	_allocate_buffers()
	_resolve_refs()
	force_update()


func _push_mode_params() -> void:
	var half_px: float = 0.5 / float(maxi(map_size, 2))
	RenderingServer.global_shader_parameter_set(
		"global_dyn_light_params",
		Vector4(float(dyn_mode), half_px, 1.0 / POLAR_R_MAX, 0.0)
	)


func _init_bounds() -> void:
	_push_mode_params()
	_casc_states.clear()
	if dyn_mode == DynLightMode.CLASSIC_32M:
		DYN_RANGE = CLASSIC_RANGE
		_world_size = Vector2(CLASSIC_RANGE, CLASSIC_RANGE)
		_inv_size = Vector2(1.0 / CLASSIC_RANGE, 1.0 / CLASSIC_RANGE)
		_m_per_px = CLASSIC_RANGE / float(map_size)
		_px_per_m = float(map_size) / CLASSIC_RANGE
		_world_min = Vector2(-CLASSIC_RANGE * 0.5, -CLASSIC_RANGE * 0.5)
		RenderingServer.global_shader_parameter_set("global_dyn_light_bounds", Vector4(_world_min.x, _world_min.y, _inv_size.x, _inv_size.y))
	elif dyn_mode == DynLightMode.CASCADED_64:
		var q: int = maxi(map_size / 2, 16)
		DYN_RANGE = 176.0
		_world_size = Vector2(176.0, 176.0)
		_inv_size = Vector2(1.0 / 176.0, 1.0 / 176.0)
		_world_min = Vector2(-88.0, -88.0)
		for k in 4:
			var sp: Dictionary = CASCADE_SPECS[k]
			var span_m: float = float(sp["span"])
			var st := {
				"span": span_m,
				"fwd": float(sp["fwd"]),
				"param": str(sp["param"]),
				"q": q,
				"base_px": k * q * q,
				"qx_off": int(sp["qx"]) * q,
				"qz_off": int(sp["qz"]) * q,
				"m_per_px": span_m / float(q),
				"px_per_m": float(q) / span_m,
				"inv_span": 1.0 / span_m,
				"gx": 999999,
				"gz": 999999,
				"min_gx": 0,
				"max_gx": q - 1,
				"min_gz": 0,
				"max_gz": q - 1,
				"min_wx": -span_m * 0.5,
				"min_wz": -span_m * 0.5,
			}
			_casc_states.append(st)
			RenderingServer.global_shader_parameter_set(st["param"], Vector4(-span_m * 0.5, -span_m * 0.5, st["inv_span"], st["inv_span"]))
	else:
		DYN_RANGE = POLAR_R_MAX * 2.0
		_world_size = Vector2(DYN_RANGE, DYN_RANGE)
		_inv_size = Vector2(1.0 / DYN_RANGE, 1.0 / DYN_RANGE)
		_world_min = Vector2(-POLAR_R_MAX, -POLAR_R_MAX)
		_alloc_polar_luts()
		RenderingServer.global_shader_parameter_set("global_dyn_light_bounds", Vector4(0.0, 0.0, _inv_size.x, _inv_size.y))


func _alloc_polar_luts() -> void:
	_polar_cos.resize(map_size)
	_polar_sin.resize(map_size)
	_polar_r.resize(map_size)
	_polar_col_dirty.resize(map_size)
	_polar_col_dirty.fill(1)
	_polar_dirty_count = map_size
	var inv_n: float = 1.0 / float(map_size)
	for i in map_size:
		var theta: float = (((float(i) + 0.5) * inv_n) - 0.5) * TAU
		_polar_cos[i] = cos(theta)
		_polar_sin[i] = sin(theta)
		var t: float = (float(i) + 0.5) * inv_n
		_polar_r[i] = POLAR_R_MAX * t * t


func _allocate_buffers() -> void:
	if dyn_mode == DynLightMode.CASCADED_64 and (map_size % 2 != 0):
		map_size = maxi(32, (map_size / 2) * 2)
	total_px = map_size * map_size
	_init_bounds()
	_ao_accum.resize(total_px)
	_ao_accum.fill(1.0)
	_gi_accum.resize(total_px * 3)
	_gi_accum.fill(0.0)
	_light_accum.resize(total_px * 3)
	_light_accum.fill(0.0)
	_light_touched.resize(total_px)
	_light_touched.fill(0)
	_encode_touched.resize(total_px)
	_encode_touched.fill(0)
	_pending_touched.resize(total_px)
	_pending_touched.fill(0)
	_prev_light_indices.clear()
	_cur_light_indices.clear()
	_encode_indices.clear()
	_pending_upload_indices.clear()

	_img_bytes.resize(total_px * 4)
	for i in total_px:
		var b: int = i * 4
		_img_bytes[b] = 0
		_img_bytes[b + 1] = 0
		_img_bytes[b + 2] = 0
		_img_bytes[b + 3] = 255
	_staging_bytes = _img_bytes.duplicate()

	_img = Image.create_from_data(map_size, map_size, false, Image.FORMAT_RGBA8, _img_bytes)
	_tex = ImageTexture.create_from_image(_img)
	RenderingServer.global_shader_parameter_set("global_dyn_light_map", _tex)
	_last_cam_gx = 999999
	_last_cam_gz = 999999
	_polar_cx = 999999.0
	_polar_cz = 999999.0
	_first_upload = true
	_ao_dirty = true
	_gi_dirty = true
	_last_gi_gain = -1.0


func _resolve_refs() -> void:
	if _weather_mgr == null or not is_instance_valid(_weather_mgr):
		_weather_mgr = get_node_or_null("../WeatherManager")
	if _stick_spawner == null or not is_instance_valid(_stick_spawner):
		_stick_spawner = get_node_or_null("../StickSpawner")
	if _landmark_nav == null or not is_instance_valid(_landmark_nav):
		_landmark_nav = get_node_or_null("../LandmarkNavigation")
	if _time_mgr == null or not is_instance_valid(_time_mgr):
		_time_mgr = get_node_or_null("../TimeManager")
	if _cached_cam == null or not is_instance_valid(_cached_cam):
		var vp := get_viewport()
		_cached_cam = vp.get_camera_3d() if vp != null else null


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _tex == null:
		return
	_accum += delta
	if _accum < 1.0 / UPDATE_RATE_HZ:
		return
	var elapsed := _accum
	_accum = 0.0
	_group_scan_accum += elapsed
	force_update()


func _mark_encode(idx: int) -> void:
	if _encode_touched[idx] == 0:
		_encode_touched[idx] = 1
		_encode_indices.append(idx)


func _compute_strip_rects(step_dx: int, step_dz: int, min_gx: int, max_gx: int, min_gz: int, max_gz: int) -> Array[Vector4i]:
	var rects: Array[Vector4i] = []
	var rem_x0: int = min_gx
	var rem_x1: int = max_gx
	if step_dx > 0:
		var ax0: int = max_gx - step_dx + 1
		rects.append(Vector4i(ax0, max_gx, min_gz, max_gz))
		rem_x1 = ax0 - 1
	elif step_dx < 0:
		var bx1: int = min_gx - step_dx - 1
		rects.append(Vector4i(min_gx, bx1, min_gz, max_gz))
		rem_x0 = bx1 + 1
	if rem_x0 <= rem_x1:
		if step_dz > 0:
			rects.append(Vector4i(rem_x0, rem_x1, max_gz - step_dz + 1, max_gz))
		elif step_dz < 0:
			rects.append(Vector4i(rem_x0, rem_x1, min_gz, min_gz - step_dz - 1))
	return rects


func _collect_active_lights(t_sec: float, night: float, rain: float, has_cam: bool, cam_pos: Vector3) -> Array[Array]:
	var out: Array[Array] = []
	var need_rescan: bool = _group_scan_accum >= 2.0
	if not need_rescan:
		for ws in _warm_sources:
			if not is_instance_valid(ws):
				need_rescan = true
				break
	if not need_rescan:
		for pp in _peer_players:
			if not is_instance_valid(pp):
				need_rescan = true
				break
	if need_rescan or (_warm_sources.is_empty() and _peer_players.is_empty()):
		_group_scan_accum = 0.0
		_warm_sources.clear()
		for ws in get_tree().get_nodes_in_group("warm_source"):
			if ws is Node3D:
				_warm_sources.append(ws)
		_peer_players.clear()
		for pp in get_tree().get_nodes_in_group("player"):
			if is_instance_valid(pp) and (pp is Node3D) and not pp.is_in_group("local_player"):
				_peer_players.append(pp)

	for src in _warm_sources:
		if not is_instance_valid(src) or not (src is Node3D):
			continue
		if "lit" in src and not bool(src.get("lit")):
			continue
		var wp: Vector3 = (src as Node3D).global_position
		var flick: float = 1.0
		if src.has_method("get_flicker_factor"):
			flick = float(src.call("get_flicker_factor"))
		else:
			flick = 0.88 + 0.12 * sin(t_sec * 11.3) * sin(t_sec * 17.7 + 0.7)
		var night_boost := lerpf(1.0, 1.55, night)
		var cf_str: float = 0.92 * flick * night_boost
		var cf_radius: float = lerpf(14.0, 18.0, night)
		out.append([wp.x, wp.z, cf_radius, 1.00 * cf_str, 0.50 * cf_str, 0.16 * cf_str])

	if _landmark_nav != null and _landmark_nav.has_method("get_lantern_positions"):
		var lan_k: float = lerpf(0.28, 1.00, night)
		var lanterns: PackedVector3Array = _landmark_nav.call("get_lantern_positions")
		for lp in lanterns:
			var lan_flick: float = 0.85 + 0.15 * sin(t_sec * 9.7 + lp.x * 3.1) * sin(t_sec * 15.3 + lp.z * 2.7)
			var l_str: float = 1.05 * lan_flick * lan_k
			out.append([lp.x, lp.z, 10.5, 1.00 * l_str, 0.54 * l_str, 0.17 * l_str])

	for pnode in _peer_players:
		if not is_instance_valid(pnode) or not (pnode is Node3D):
			continue
		if pnode.is_in_group("local_player"):
			continue
		if pnode.has_method("is_remote_flashlight_on") and bool(pnode.call("is_remote_flashlight_on")):
			var aim_pos: Vector3 = pnode.call("get_aim_world_pos") if pnode.has_method("get_aim_world_pos") else (pnode as Node3D).global_position
			var aim_dir: Vector3 = pnode.call("get_aim_world_dir") if pnode.has_method("get_aim_world_dir") else Vector3(0.0, 0.0, -1.0)
			var fl_k: float = lerpf(0.25, 0.85, night)
			var mid_p := aim_pos + aim_dir * 3.6
			var far_p := aim_pos + aim_dir * 7.6
			out.append([mid_p.x, mid_p.z, 3.8, 0.96 * fl_k, 0.90 * fl_k, 0.72 * fl_k])
			out.append([far_p.x, far_p.z, 5.2, 0.56 * fl_k, 0.52 * fl_k, 0.42 * fl_k])

	var max_stick_r2: float = 8464.0 if dyn_mode != DynLightMode.CLASSIC_32M else 2916.0
	if _stick_spawner != null and _stick_spawner.has_method("get_active_sticks"):
		var stick_k: float = lerpf(0.16, 1.0, night)
		var sticks: PackedVector3Array = _stick_spawner.call("get_active_sticks")
		for sp in sticks:
			if sp.y < -5000.0:
				continue
			if has_cam:
				var cdx: float = sp.x - cam_pos.x
				var cdz: float = sp.z - cam_pos.z
				if cdx * cdx + cdz * cdz > max_stick_r2:
					continue
			var phase: float = sp.x * 1.37 + sp.z * 2.13
			var pulse: float = 0.72 + 0.28 * sin(t_sec * 2.4 + phase)
			var s_str: float = 0.62 * pulse * stick_k
			out.append([sp.x, sp.z, 5.4, 0.86 * s_str, 0.98 * s_str, 0.30 * s_str])

	if has_cam and _weather_mgr != null and bool(_weather_mgr.get("motes_enabled")) and night > 0.22 and rain < 0.44:
		var ff_night: float = clampf((night - 0.22) / 0.45, 0.0, 1.0) * (1.0 - clampf((rain - 0.05) / 0.37, 0.0, 1.0))
		if ff_night > 0.02 and _weather_mgr.has_method("get_mote_seeds"):
			var seeds: PackedColorArray = _weather_mgr.call("get_mote_seeds")
			var cloud_uv: Vector2 = _weather_mgr.call("get_cloud_uv") if _weather_mgr.has_method("get_cloud_uv") else Vector2.ZERO
			var wdir: Vector2 = _weather_mgr.call("get_wind_dir") if _weather_mgr.has_method("get_wind_dir") else Vector2(0.86, 0.51)
			var vol_r: float = 13.0
			var vol_h: float = 5.5
			var span_xz: float = vol_r * 2.0
			var drift_scale: float = lerpf(10.0, 3.6, night)
			var drift_bx: float = cloud_uv.x * drift_scale if cloud_uv.length_squared() > 0.0 else wdir.x * (float(_weather_mgr.get("wind_strength")) * 0.5)
			var drift_bz: float = cloud_uv.y * drift_scale if cloud_uv.length_squared() > 0.0 else wdir.y * (float(_weather_mgr.get("wind_strength")) * 0.5)

			for sd in seeds:
				var s0: float = sd.r
				var s1: float = sd.g
				var s2: float = sd.b
				var s3: float = sd.a
				var ff_wave: float = sin(t_sec * (1.1 + s3 * 0.9) + s1 * 47.0) * 0.5 + 0.5
				var ff_p: float = ff_wave * ff_wave
				var night_vis: float = 0.14 + 0.86 * (ff_p * ff_p)
				if night_vis < 0.26:
					continue
				var wander_spd: float = lerpf(0.65, 1.15, s3)
				var wx: float = s0 * span_xz + drift_bx + sin(t_sec * 0.55 * wander_spd + s1 * 19.0) * 1.1
				var wz: float = s2 * span_xz + drift_bz + cos(t_sec * 0.48 * wander_spd + s0 * 23.0) * 1.1
				var rel_x: float = fposmod(wx - cam_pos.x + vol_r, span_xz) - vol_r
				var rel_z: float = fposmod(wz - cam_pos.z + vol_r, span_xz) - vol_r
				var rel_y: float = lerpf(-1.4, vol_h - 1.4, s1) + sin(t_sec * (0.8 + s3 * 0.6) + s2 * 15.0) * 0.45
				var dist: float = sqrt(rel_x * rel_x + rel_y * rel_y + rel_z * rel_z)
				if dist >= vol_r:
					continue
				var near_fade: float = smoothstep(0.9, 2.2, dist)
				var far_fade: float = 1.0 - smoothstep(vol_r * 0.55, vol_r, dist)
				var h_fade: float = clampf(1.15 - maxf(rel_y, 0.0) * 0.16, 0.40, 1.0)
				var m_str: float = 0.46 * night_vis * ff_night * near_fade * far_fade * h_fade
				if m_str <= 0.04:
					continue
				out.append([cam_pos.x + rel_x, cam_pos.z + rel_z, 3.6, lerpf(0.76, 1.00, s3) * m_str, lerpf(1.00, 0.86, s3) * m_str, lerpf(0.28, 0.30, s3) * m_str])
	return out


func _stamp_ao_gi_region(
	base_px: int, grid_w: int, m_per_px: float, px_per_m: float, span_m: float,
	cam_gx: int, cam_gz: int, _min_gx: int, _max_gx: int, _min_gz: int, _max_gz: int,
	ao_rects: Array[Vector4i], gi_rects: Array[Vector4i],
	gi_gain: float, shift_x: float, shift_z: float
) -> void:
	var win_cx: float = float(cam_gx) * m_per_px
	var win_cz: float = float(cam_gz) * m_per_px

	if not ao_rects.is_empty():
		for r in ao_rects:
			_clear_ao_rect(base_px, grid_w, r.x, r.y, r.z, r.w)
		var half_ao: float = span_m * 0.5 + 7.5
		var gx_a0: int = floori((win_cx - half_ao) / TREE_GRID_CELL)
		var gx_a1: int = floori((win_cx + half_ao) / TREE_GRID_CELL)
		var gz_a0: int = floori((win_cz - half_ao) / TREE_GRID_CELL)
		var gz_a1: int = floori((win_cz + half_ao) / TREE_GRID_CELL)
		var sun_sh_active: bool = _last_ao_sun_k > 0.03
		for ggz in range(gz_a0, gz_a1 + 1):
			for ggx in range(gx_a0, gx_a1 + 1):
				var key := Vector2i(ggx, ggz)
				var cell_pts: Variant = _tree_ao_grid.get(key)
				if cell_pts is Array:
					for pt in (cell_pts as Array):
						for r in ao_rects:
							_stamp_ao_toroidal(base_px, grid_w, m_per_px, px_per_m, pt[0], pt[1], pt[2], pt[3], r.x, r.y, r.z, r.w)
				if sun_sh_active:
					var sh_pts: Variant = _sun_shadow_grid.get(key)
					if sh_pts is Array:
						for sp in (sh_pts as Array):
							var s_str: float = float(sp[3]) * _last_ao_sun_k
							for r in ao_rects:
								_stamp_ao_toroidal(base_px, grid_w, m_per_px, px_per_m, sp[0], sp[1], sp[2], s_str, r.x, r.y, r.z, r.w)

	if not gi_rects.is_empty():
		for r in gi_rects:
			_clear_gi_rect(base_px, grid_w, r.x, r.y, r.z, r.w)
		if gi_gain > 0.01:
			var half_gi: float = span_m * 0.5 + 7.5
			var gx_g0: int = floori((win_cx - half_gi) / TREE_GRID_CELL)
			var gx_g1: int = floori((win_cx + half_gi) / TREE_GRID_CELL)
			var gz_g0: int = floori((win_cz - half_gi) / TREE_GRID_CELL)
			var gz_g1: int = floori((win_cz + half_gi) / TREE_GRID_CELL)
			for ggz in range(gz_g0, gz_g1 + 1):
				for ggx in range(gx_g0, gx_g1 + 1):
					var cell_gi: Variant = _gi_tree_grid.get(Vector2i(ggx, ggz))
					if cell_gi is Array:
						for gt in (cell_gi as Array):
							var gc: Vector3 = _get_gi_rgb(gt.w, gi_gain)
							for r in gi_rects:
								_stamp_gi_toroidal(base_px, grid_w, m_per_px, px_per_m, gt.x + shift_x, gt.y + shift_z, gt.z, gc.x, gc.y, gc.z, r.x, r.y, r.z, r.w)
			for go in _gi_obj_pts:
				if absf(go.x - win_cx) <= half_gi and absf(go.y - win_cz) <= half_gi:
					for r in gi_rects:
						_stamp_gi_toroidal(base_px, grid_w, m_per_px, px_per_m, go.x + shift_x * 1.35, go.y + shift_z * 1.35, go.z, 0.42 * gi_gain, 0.26 * gi_gain, 0.13 * gi_gain, r.x, r.y, r.z, r.w)


func force_update() -> void:
	if _tex == null:
		return
	_resolve_refs()

	var has_cam: bool = _cached_cam != null and is_instance_valid(_cached_cam)
	var cam_pos: Vector3 = _cached_cam.global_position if has_cam else Vector3.ZERO
	var cam_fwd: Vector3 = -_cached_cam.global_transform.basis.z if has_cam else Vector3(0.0, 0.0, -1.0)
	var fwd_2d := Vector2(cam_fwd.x, cam_fwd.z)
	if fwd_2d.length_squared() > 0.0001:
		fwd_2d = fwd_2d.normalized()
	else:
		fwd_2d = Vector2(0.0, -1.0)

	var rtx_on: bool = true
	var night: float = 0.0
	var rain: float = 0.0
	var overcast: float = 0.0
	if _weather_mgr != null:
		rtx_on = bool(_weather_mgr.get("rtx_features_enabled"))
		night = clampf(float(_weather_mgr.get("night_factor")), 0.0, 1.0)
		rain = clampf(float(_weather_mgr.get("rain_intensity")), 0.0, 1.0)
		if "overcast" in _weather_mgr:
			overcast = clampf(float(_weather_mgr.get("overcast")), 0.0, 1.0)

	if not _ao_scanned:
		_scan_ao_sources()

	# Evaluate sun GI + directional canopy shadow parameters
	var gi_gain: float = 0.0
	var shift_x: float = 0.0
	var shift_z: float = 0.0
	var ao_sh_x: float = 0.0
	var ao_sh_z: float = 0.0
	var ao_sun_k: float = 0.0
	var sun_v4: Variant = _time_mgr.get("_last_g_sun") if _time_mgr != null else null
	var sun_c4: Variant = _time_mgr.get("_last_g_sun_col") if _time_mgr != null else null
	var sun_dir_v: Vector4 = sun_v4 if sun_v4 is Vector4 else Vector4(0.4, 0.8, 0.4, 1.0)
	var sun_c_v: Vector4 = sun_c4 if sun_c4 is Vector4 else Vector4(1.0, 0.9, 0.7, 1.0)
	var sun_glow: float = clampf(sun_dir_v.w, 0.0, 1.0)
	var sun_energy: float = maxf(sun_c_v.w, 0.0)
	if rtx_on:
		var sun_y: float = maxf(sun_dir_v.y, 0.28)
		var h_len: float = sqrt(sun_dir_v.x * sun_dir_v.x + sun_dir_v.z * sun_dir_v.z)
		var proj_scale: float = (minf(h_len / sun_y, 1.85) / h_len) if h_len > 0.001 else 0.0
		ao_sh_x = -sun_dir_v.x * proj_scale * 0.52
		ao_sh_z = -sun_dir_v.z * proj_scale * 0.52
		ao_sun_k = clampf(sun_glow * (1.0 - overcast * 0.62) * (0.60 + 0.40 * clampf(sun_energy, 0.0, 1.0)), 0.0, 1.0)
		if dynamic_gi_enabled and sun_glow > 0.04 and sun_energy > 0.05:
			gi_gain = clampf(sun_energy * sun_glow * (1.0 - overcast * 0.65), 0.0, 1.35) * 0.72 * dynamic_gi_strength
			shift_x = -sun_dir_v.x * 1.35
			shift_z = -sun_dir_v.z * 1.35

	var sun_sh_dir_changed: bool = absf(ao_sh_x - _last_ao_sh_x) > 0.05 or absf(ao_sh_z - _last_ao_sh_z) > 0.05
	if sun_sh_dir_changed or absf(ao_sun_k - _last_ao_sun_k) > 0.06:
		if sun_sh_dir_changed or _sun_shadow_grid.is_empty():
			_rebuild_sun_shadow_grid(ao_sh_x, ao_sh_z)
		_last_ao_sh_x = ao_sh_x
		_last_ao_sh_z = ao_sh_z
		_last_ao_sun_k = ao_sun_k
		_ao_dirty = true

	var gi_params_changed: bool = absf(gi_gain - _last_gi_gain) > 0.03 \
		or (gi_gain > 0.01 and (absf(shift_x - _last_gi_shift_x) > 0.18 or absf(shift_z - _last_gi_shift_z) > 0.18))

	# Clear previously written light cells before mode pass
	for idx in _prev_light_indices:
		var lo: int = idx * 3
		_light_accum[lo] = 0.0
		_light_accum[lo + 1] = 0.0
		_light_accum[lo + 2] = 0.0
		_light_touched[idx] = 0
		_mark_encode(idx)
	_cur_light_indices.clear()

	var t_sec: float = Time.get_ticks_msec() * 0.001
	var frame_lights: Array[Array] = _collect_active_lights(t_sec, night, rain, has_cam, cam_pos) if rtx_on else []

	if dyn_mode == DynLightMode.CLASSIC_32M:
		_step_classic_mode(cam_pos, gi_gain, shift_x, shift_z, gi_params_changed, frame_lights, rtx_on)
	elif dyn_mode == DynLightMode.CASCADED_64:
		_step_cascaded_mode(cam_pos, fwd_2d, gi_gain, shift_x, shift_z, gi_params_changed, frame_lights, rtx_on)
	else:
		_step_polar_mode(cam_pos, fwd_2d, gi_gain, shift_x, shift_z, gi_params_changed, frame_lights, rtx_on)

	_has_active_gi = rtx_on and dynamic_gi_enabled and gi_gain > 0.01 \
		and (not _gi_tree_pts.is_empty() or not _gi_obj_pts.is_empty())

	var active_val: float = 1.0 if (rtx_on and (not _cur_light_indices.is_empty() or _has_active_gi)) else 0.0
	if not is_equal_approx(_last_dyn_active, active_val):
		_last_dyn_active = active_val
		RenderingServer.global_shader_parameter_set("global_dyn_light_active", active_val)


func _step_classic_mode(
	cam_pos: Vector3, gi_gain: float, shift_x: float, shift_z: float,
	gi_params_changed: bool, frame_lights: Array[Array], rtx_on: bool
) -> void:
	var cam_gx: int = floori(cam_pos.x / _m_per_px)
	var cam_gz: int = floori(cam_pos.z / _m_per_px)
	var half_n: int = map_size / 2
	var min_gx: int = cam_gx - half_n
	var max_gx: int = min_gx + map_size - 1
	var min_gz: int = cam_gz - half_n
	var max_gz: int = min_gz + map_size - 1

	var prev_gx: int = _last_cam_gx
	var prev_gz: int = _last_cam_gz
	var grid_shifted: bool = (cam_gx != prev_gx or cam_gz != prev_gz)
	if grid_shifted:
		_last_cam_gx = cam_gx
		_last_cam_gz = cam_gz
		_world_min = Vector2(float(min_gx) * _m_per_px, float(min_gz) * _m_per_px)
		RenderingServer.global_shader_parameter_set("global_dyn_light_bounds", Vector4(_world_min.x, _world_min.y, _inv_size.x, _inv_size.y))

	if not rtx_on and _prev_light_indices.is_empty() and not _first_upload and not grid_shifted and not _ao_dirty and not _gi_dirty:
		return

	var step_dx: int = cam_gx - prev_gx
	var step_dz: int = cam_gz - prev_gz
	var full_teleport: bool = _first_upload or prev_gx == 999999 or absi(step_dx) >= map_size or absi(step_dz) >= map_size
	var need_full_ao: bool = full_teleport or _ao_dirty
	var need_full_gi: bool = full_teleport or _gi_dirty or gi_params_changed

	_ao_dirty = false
	_gi_dirty = false
	if need_full_gi:
		_last_gi_gain = gi_gain
		_last_gi_shift_x = shift_x
		_last_gi_shift_z = shift_z

	var strip_rects: Array[Vector4i] = _compute_strip_rects(step_dx, step_dz, min_gx, max_gx, min_gz, max_gz) if (not full_teleport and grid_shifted) else ([] as Array[Vector4i])
	var full_rects: Array[Vector4i] = [Vector4i(min_gx, max_gx, min_gz, max_gz)]
	var ao_rects: Array[Vector4i] = full_rects if need_full_ao else strip_rects
	var gi_rects: Array[Vector4i] = full_rects if need_full_gi else strip_rects

	_stamp_ao_gi_region(0, map_size, _m_per_px, _px_per_m, CLASSIC_RANGE, cam_gx, cam_gz, min_gx, max_gx, min_gz, max_gz, ao_rects, gi_rects, gi_gain, shift_x, shift_z)

	for fl in frame_lights:
		_stamp_light_toroidal(0, map_size, _m_per_px, _px_per_m, fl[0], fl[1], fl[2], fl[3], fl[4], fl[5], min_gx, max_gx, min_gz, max_gz)
	_prev_light_indices = _cur_light_indices.duplicate()

	_flush_toroidal_staging_and_upload(0, map_size, 0, 0, min_gx, min_gz, false, true)


func _step_cascaded_mode(
	cam_pos: Vector3, fwd_2d: Vector2, gi_gain: float, shift_x: float, shift_z: float,
	gi_params_changed: bool, frame_lights: Array[Array], rtx_on: bool
) -> void:
	var any_shifted: bool = false
	var q: int = int(_casc_states[0]["q"])
	var half_q: int = q / 2
	var force_ao: bool = _ao_dirty or _first_upload
	var force_gi: bool = _gi_dirty or _first_upload or gi_params_changed

	if force_gi:
		_last_gi_gain = gi_gain
		_last_gi_shift_x = shift_x
		_last_gi_shift_z = shift_z
	_ao_dirty = false
	_gi_dirty = false

	for k in 4:
		var st: Dictionary = _casc_states[k]
		var m_px: float = float(st["m_per_px"])
		var px_m: float = float(st["px_per_m"])
		var fwd_m: float = float(st["fwd"])
		var focus_x: float = cam_pos.x + fwd_2d.x * fwd_m
		var focus_z: float = cam_pos.z + fwd_2d.y * fwd_m
		var cgx: int = floori(focus_x / m_px)
		var cgz: int = floori(focus_z / m_px)
		var prev_gx: int = int(st["gx"])
		var prev_gz: int = int(st["gz"])
		var shifted: bool = (cgx != prev_gx or cgz != prev_gz)
		var min_gx: int = cgx - half_q
		var max_gx: int = min_gx + q - 1
		var min_gz: int = cgz - half_q
		var max_gz: int = min_gz + q - 1

		if shifted:
			any_shifted = true
			st["gx"] = cgx
			st["gz"] = cgz
			st["min_gx"] = min_gx
			st["max_gx"] = max_gx
			st["min_gz"] = min_gz
			st["max_gz"] = max_gz
			st["min_wx"] = float(min_gx) * m_px
			st["min_wz"] = float(min_gz) * m_px
			var inv_s: float = float(st["inv_span"])
			RenderingServer.global_shader_parameter_set(st["param"], Vector4(float(st["min_wx"]), float(st["min_wz"]), inv_s, inv_s))
			if k == 3:
				_world_min = Vector2(float(min_gx) * m_px, float(min_gz) * m_px)

		var step_dx: int = cgx - prev_gx
		var step_dz: int = cgz - prev_gz
		var full_tp: bool = _first_upload or prev_gx == 999999 or absi(step_dx) >= q or absi(step_dz) >= q
		var strip: Array[Vector4i] = _compute_strip_rects(step_dx, step_dz, min_gx, max_gx, min_gz, max_gz) if (not full_tp and shifted) else ([] as Array[Vector4i])
		var full_r: Array[Vector4i] = [Vector4i(min_gx, max_gx, min_gz, max_gz)]
		var ao_r: Array[Vector4i] = full_r if (full_tp or force_ao) else strip
		var gi_r: Array[Vector4i] = full_r if (full_tp or force_gi) else strip

		var base_px: int = int(st["base_px"])
		_stamp_ao_gi_region(base_px, q, m_px, px_m, float(st["span"]), cgx, cgz, min_gx, max_gx, min_gz, max_gz, ao_r, gi_r, gi_gain, shift_x, shift_z)

		for fl in frame_lights:
			_stamp_light_toroidal(base_px, q, m_px, px_m, fl[0], fl[1], fl[2], fl[3], fl[4], fl[5], min_gx, max_gx, min_gz, max_gz)

		st["shifted"] = shifted

	if not rtx_on and _prev_light_indices.is_empty() and not _first_upload and not any_shifted and not force_ao and not force_gi:
		return

	_prev_light_indices = _cur_light_indices.duplicate()

	# Linearize shifted quadrants directly so hardware bilinear filters without quadrant seams
	var dirty_upload: bool = _first_upload
	var min_mods_x: PackedInt32Array = PackedInt32Array()
	var min_mods_z: PackedInt32Array = PackedInt32Array()
	min_mods_x.resize(4)
	min_mods_z.resize(4)
	for k in 4:
		var st: Dictionary = _casc_states[k]
		min_mods_x[k] = posmod(int(st["min_gx"]), q)
		min_mods_z[k] = posmod(int(st["min_gz"]), q)
		if bool(st["shifted"]) or _first_upload:
			var base_px: int = int(st["base_px"])
			var qx_off: int = int(st["qx_off"])
			var qz_off: int = int(st["qz_off"])
			var min_gx: int = int(st["min_gx"])
			var min_gz: int = int(st["min_gz"])
			for lz in q:
				var tz_row: int = posmod(min_gz + lz, q) * q
				var img_row: int = (qz_off + lz) * map_size + qx_off
				for lx in q:
					var idx: int = base_px + tz_row + posmod(min_gx + lx, q)
					var dst_px: int = img_row + lx
					if _write_encoded_pixel(idx, dst_px):
						dirty_upload = true

	var q_px: int = q * q
	if not _encode_indices.is_empty():
		for idx in _encode_indices:
			_encode_touched[idx] = 0
			var k: int = clampi(idx / q_px, 0, 3)
			var st: Dictionary = _casc_states[k]
			if bool(st["shifted"]) or _first_upload:
				continue
			var loc: int = idx - int(st["base_px"])
			var tx: int = loc % q
			var tz: int = loc / q
			var lx: int = (tx - min_mods_x[k] + q) % q
			var lz: int = (tz - min_mods_z[k] + q) % q
			var dst_px: int = (int(st["qz_off"]) + lz) * map_size + int(st["qx_off"]) + lx
			if _write_encoded_pixel(idx, dst_px):
				dirty_upload = true
		_encode_indices.clear()

	if dirty_upload:
		_commit_staging_upload()


func _step_polar_mode(
	cam_pos: Vector3, fwd_2d: Vector2, gi_gain: float, shift_x: float, shift_z: float,
	gi_params_changed: bool, frame_lights: Array[Array], rtx_on: bool
) -> void:
	var cx: float = roundf(cam_pos.x / POLAR_SNAP_M) * POLAR_SNAP_M
	var cz: float = roundf(cam_pos.z / POLAR_SNAP_M) * POLAR_SNAP_M
	var shifted: bool = (not is_equal_approx(cx, _polar_cx)) or (not is_equal_approx(cz, _polar_cz))
	if shifted:
		_polar_cx = cx
		_polar_cz = cz
		_world_min = Vector2(cx - POLAR_R_MAX, cz - POLAR_R_MAX)
		RenderingServer.global_shader_parameter_set("global_dyn_light_bounds", Vector4(cx, cz, _inv_size.x, _inv_size.y))

	if shifted or _first_upload or _ao_dirty or _gi_dirty or gi_params_changed:
		_polar_col_dirty.fill(1)
		_polar_dirty_count = map_size
		_polar_last_gi_gain = gi_gain
		_polar_last_sx = shift_x
		_polar_last_sz = shift_z
		_last_gi_gain = gi_gain
		_last_gi_shift_x = shift_x
		_last_gi_shift_z = shift_z
		_ao_dirty = false
		_gi_dirty = false

	if _polar_dirty_count > 0:
		var fwd_ang: float = atan2(fwd_2d.y, fwd_2d.x)
		var inv_n: float = 1.0 / float(map_size)
		var off_fov_cols: Array[Array] = []
		for ix in map_size:
			if _polar_col_dirty[ix] == 0:
				continue
			var col_ang: float = (((float(ix) + 0.5) * inv_n) - 0.5) * TAU
			var da: float = absf(wrapf(col_ang - fwd_ang, -PI, PI))
			if da <= POLAR_FOV_HALF_RAD or _first_upload:
				_raster_polar_column(ix, cx, cz, _polar_last_gi_gain, _polar_last_sx, _polar_last_sz)
				_polar_col_dirty[ix] = 0
				_polar_dirty_count -= 1
			else:
				off_fov_cols.append([da, ix])
		if not off_fov_cols.is_empty():
			off_fov_cols.sort_custom(func(a, b): return a[0] < b[0])
			var cnt: int = mini(POLAR_OFF_FOV_BUDGET, off_fov_cols.size())
			for j in cnt:
				var col_idx: int = int(off_fov_cols[j][1])
				_raster_polar_column(col_idx, cx, cz, _polar_last_gi_gain, _polar_last_sx, _polar_last_sz)
				_polar_col_dirty[col_idx] = 0
				_polar_dirty_count -= 1

	for fl in frame_lights:
		_stamp_light_polar(cx, cz, fl[0], fl[1], fl[2], fl[3], fl[4], fl[5])
	_prev_light_indices = _cur_light_indices.duplicate()

	if not rtx_on and _prev_light_indices.is_empty() and not _first_upload and not shifted and _encode_indices.is_empty():
		return

	var dirty_upload: bool = _first_upload
	if not _encode_indices.is_empty():
		for idx in _encode_indices:
			_encode_touched[idx] = 0
			if _write_encoded_pixel(idx, idx):
				dirty_upload = true
		_encode_indices.clear()

	if dirty_upload:
		_commit_staging_upload()


func _collect_ray_grid_cells(cx: float, cz: float, ux: float, uz: float, max_d: float) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var seen: Dictionary = {}
	var step_m: float = 6.5
	var n_steps: int = ceili(max_d / step_m) + 1
	var px: float = -uz
	var pz: float = ux
	for s in n_steps:
		var d: float = float(s) * step_m
		var wx: float = cx + ux * d
		var wz: float = cz + uz * d
		for off_side in [0.0, -5.5, 5.5]:
			var gk := Vector2i(floori((wx + px * off_side) / TREE_GRID_CELL), floori((wz + pz * off_side) / TREE_GRID_CELL))
			if not seen.has(gk):
				seen[gk] = true
				cells.append(gk)
	return cells


func _stamp_polar_ao_disc(n: int, ix: int, cx: float, cz: float, ux: float, uz: float, wx: float, wz: float, rad: float, base_s: float) -> void:
	var dx: float = wx - cx
	var dz: float = wz - cz
	var proj: float = dx * ux + dz * uz
	var min_rad: float = maxf(0.45, maxf(proj, 0.0) * 0.045)
	var eff_rad: float = maxf(rad, min_rad)
	if proj < -eff_rad or proj > POLAR_R_MAX + eff_rad:
		return
	var r2_rad: float = eff_rad * eff_rad
	var perp2: float = dx * dx + dz * dz - proj * proj
	if perp2 >= r2_rad:
		return
	var area_scale: float = (rad / eff_rad) * (rad / eff_rad) if rad < min_rad else 1.0
	var eff_s: float = clampf(base_s * area_scale, 0.0, 0.95)
	if eff_s <= 0.01:
		return
	var chord: float = sqrt(r2_rad - perp2)
	var iz0: int = clampi(floori(sqrt(maxf(0.0, proj - chord) / POLAR_R_MAX) * float(n)) - 1, 0, n - 1)
	var iz1: int = clampi(ceili(sqrt(minf(POLAR_R_MAX, proj + chord) / POLAR_R_MAX) * float(n)), 0, n - 1)
	var inv_r2: float = 1.0 / r2_rad
	for iz in range(iz0, iz1 + 1):
		var dr: float = _polar_r[iz] - proj
		var d2: float = perp2 + dr * dr
		if d2 >= r2_rad:
			continue
		var t: float = 1.0 - clampf(d2 * inv_r2, 0.0, 1.0)
		var idx: int = iz * n + ix
		_ao_accum[idx] = maxf(_ao_accum[idx] * (1.0 - eff_s * t * t), 0.18)


func _stamp_polar_gi_disc(n: int, ix: int, cx: float, cz: float, ux: float, uz: float, wx: float, wz: float, rad: float, col: Vector3) -> void:
	var dx: float = wx - cx
	var dz: float = wz - cz
	var proj: float = dx * ux + dz * uz
	if proj < -rad or proj > POLAR_R_MAX + rad:
		return
	var r2_rad: float = rad * rad
	var perp2: float = dx * dx + dz * dz - proj * proj
	if perp2 >= r2_rad:
		return
	var chord: float = sqrt(r2_rad - perp2)
	var iz0: int = clampi(floori(sqrt(maxf(0.0, proj - chord) / POLAR_R_MAX) * float(n)) - 1, 0, n - 1)
	var iz1: int = clampi(ceili(sqrt(minf(POLAR_R_MAX, proj + chord) / POLAR_R_MAX) * float(n)), 0, n - 1)
	var inv_r2: float = 1.0 / r2_rad
	for iz in range(iz0, iz1 + 1):
		var dr: float = _polar_r[iz] - proj
		var d2: float = perp2 + dr * dr
		if d2 >= r2_rad:
			continue
		var t: float = 1.0 - clampf(d2 * inv_r2, 0.0, 1.0)
		var w: float = t * t * (0.92 + 0.08 * t)
		var o: int = (iz * n + ix) * 3
		_gi_accum[o] += col.x * w
		_gi_accum[o + 1] += col.y * w
		_gi_accum[o + 2] += col.z * w


func _raster_polar_column(ix: int, cx: float, cz: float, gi_gain: float, sx: float, sz: float) -> void:
	var n: int = map_size
	var ux: float = _polar_cos[ix]
	var uz: float = _polar_sin[ix]
	var ao_s: float = clampf(dynamic_ao_strength, 0.0, 2.0)

	for iz in n:
		var idx: int = iz * n + ix
		var o: int = idx * 3
		_ao_accum[idx] = 1.0
		_gi_accum[o] = 0.0
		_gi_accum[o + 1] = 0.0
		_gi_accum[o + 2] = 0.0
		_mark_encode(idx)

	var ray_cells := _collect_ray_grid_cells(cx, cz, ux, uz, POLAR_R_MAX + 7.5)
	var sun_sh_active: bool = _last_ao_sun_k > 0.03
	for gk in ray_cells:
		var ao_arr: Variant = _tree_ao_grid.get(gk)
		if ao_arr is Array:
			for pt in (ao_arr as Array):
				_stamp_polar_ao_disc(n, ix, cx, cz, ux, uz, float(pt[0]), float(pt[1]), float(pt[2]), clampf(float(pt[3]) * ao_s, 0.0, 0.95))

		if sun_sh_active:
			var sh_arr: Variant = _sun_shadow_grid.get(gk)
			if sh_arr is Array:
				for sp in (sh_arr as Array):
					_stamp_polar_ao_disc(n, ix, cx, cz, ux, uz, float(sp[0]), float(sp[1]), float(sp[2]), clampf(float(sp[3]) * _last_ao_sun_k * ao_s, 0.0, 0.95))

		if gi_gain > 0.01:
			var gi_arr: Variant = _gi_tree_grid.get(gk)
			if gi_arr is Array:
				for gt in (gi_arr as Array):
					var gc: Vector3 = _get_gi_rgb(gt.w, gi_gain)
					_stamp_polar_gi_disc(n, ix, cx, cz, ux, uz, gt.x + sx, gt.y + sz, gt.z, gc)

	if gi_gain > 0.01:
		var house_col := Vector3(0.42, 0.26, 0.13) * gi_gain
		for go in _gi_obj_pts:
			_stamp_polar_gi_disc(n, ix, cx, cz, ux, uz, go.x + sx * 1.35, go.y + sz * 1.35, go.z, house_col)


func _stamp_light_polar(cx: float, cz: float, wx: float, wz: float, radius_m: float, r_col: float, g_col: float, b_col: float) -> void:
	var n: int = map_size
	var dx: float = wx - cx
	var dz: float = wz - cz
	var dist2: float = dx * dx + dz * dz
	var dist: float = sqrt(dist2)
	if dist > POLAR_R_MAX + radius_m:
		return
	var r0: float = maxf(0.0, dist - radius_m)
	var r1: float = minf(POLAR_R_MAX, dist + radius_m)
	var iz0: int = clampi(floori(sqrt(r0 / POLAR_R_MAX) * float(n)) - 1, 0, n - 1)
	var iz1: int = clampi(ceili(sqrt(r1 / POLAR_R_MAX) * float(n)), 0, n - 1)

	var col_start: int = 0
	var col_cnt: int = n
	if dist > radius_m + 0.5:
		var mid_ang: float = atan2(dz, dx)
		var half_ang: float = asin(clampf(radius_m / dist, 0.0, 1.0)) + TAU / float(n)
		var u0: float = ((mid_ang - half_ang) * (1.0 / TAU) + 0.5) * float(n)
		var u1: float = ((mid_ang + half_ang) * (1.0 / TAU) + 0.5) * float(n)
		col_start = floori(u0) - 1
		col_cnt = mini(n, ceili(u1) - col_start + 2)

	var r2_m: float = radius_m * radius_m
	var inv_r2_m: float = 1.0 / r2_m
	for c_off in col_cnt:
		var ix: int = posmod(col_start + c_off, n)
		var ux: float = _polar_cos[ix]
		var uz: float = _polar_sin[ix]
		for iz in range(iz0, iz1 + 1):
			var r_v: float = _polar_r[iz]
			var px_d: float = r_v * ux - dx
			var pz_d: float = r_v * uz - dz
			var d2: float = px_d * px_d + pz_d * pz_d
			if d2 >= r2_m:
				continue
			var t: float = 1.0 - clampf(d2 * inv_r2_m, 0.0, 1.0)
			var w: float = t * t * (0.92 + 0.08 * t)
			var idx: int = iz * n + ix
			var o: int = idx * 3
			_light_accum[o] += r_col * w
			_light_accum[o + 1] += g_col * w
			_light_accum[o + 2] += b_col * w
			if _light_touched[idx] == 0:
				_light_touched[idx] = 1
				_cur_light_indices.append(idx)
			_mark_encode(idx)


func _write_encoded_pixel(src_idx: int, dst_px: int) -> bool:
	var s_o: int = src_idx * 3
	var d_o: int = dst_px * 4
	# Perceptual sqrt(HDR / 3.0) packing: ~10x low-end GI precision + 3.0x fire headroom in RGBA8.
	var hdr_r: float = clampf((_gi_accum[s_o] + _light_accum[s_o]) * 0.33333334, 0.0, 1.0)
	var hdr_g: float = clampf((_gi_accum[s_o + 1] + _light_accum[s_o + 1]) * 0.33333334, 0.0, 1.0)
	var hdr_b: float = clampf((_gi_accum[s_o + 2] + _light_accum[s_o + 2]) * 0.33333334, 0.0, 1.0)
	var nr: int = clampi(int(sqrt(hdr_r) * 255.0 + 0.5), 0, 255)
	var ng: int = clampi(int(sqrt(hdr_g) * 255.0 + 0.5), 0, 255)
	var nb: int = clampi(int(sqrt(hdr_b) * 255.0 + 0.5), 0, 255)
	var na: int = clampi(int(_ao_accum[src_idx] * 255.0 + 0.5), 0, 255)
	_staging_bytes[d_o] = nr
	_staging_bytes[d_o + 1] = ng
	_staging_bytes[d_o + 2] = nb
	_staging_bytes[d_o + 3] = na
	if _pending_touched[dst_px] == 0:
		_pending_touched[dst_px] = 1
		_pending_upload_indices.append(dst_px)
	var cr: int = _img_bytes[d_o]
	var cg: int = _img_bytes[d_o + 1]
	var cb: int = _img_bytes[d_o + 2]
	var ca: int = _img_bytes[d_o + 3]
	return absi(nr - cr) >= 2 or absi(ng - cg) >= 2 or absi(nb - cb) >= 2 or absi(na - ca) >= 2 \
		or (nr == 0) != (cr == 0) or (ng == 0) != (cg == 0) or (nb == 0) != (cb == 0) or (na == 255) != (ca == 255)


func _commit_staging_upload() -> void:
	_first_upload = false
	for dst_px in _pending_upload_indices:
		_pending_touched[dst_px] = 0
		var d_o: int = dst_px * 4
		_img_bytes[d_o] = _staging_bytes[d_o]
		_img_bytes[d_o + 1] = _staging_bytes[d_o + 1]
		_img_bytes[d_o + 2] = _staging_bytes[d_o + 2]
		_img_bytes[d_o + 3] = _staging_bytes[d_o + 3]
	_pending_upload_indices.clear()
	_img.set_data(map_size, map_size, false, Image.FORMAT_RGBA8, _img_bytes)
	_tex.update(_img)


func _flush_toroidal_staging_and_upload(base_px: int, grid_w: int, qx_off: int, qz_off: int, min_gx: int, min_gz: int, linearize: bool, commit_now: bool) -> void:
	var dirty: bool = _first_upload
	if not _encode_indices.is_empty():
		for idx in _encode_indices:
			_encode_touched[idx] = 0
			var dst_px: int = idx
			if linearize:
				var loc: int = idx - base_px
				var lx: int = posmod((loc % grid_w) - posmod(min_gx, grid_w), grid_w)
				var lz: int = posmod((loc / grid_w) - posmod(min_gz, grid_w), grid_w)
				dst_px = (qz_off + lz) * map_size + qx_off + lx
			if _write_encoded_pixel(idx, dst_px):
				dirty = true
		_encode_indices.clear()
	if dirty and commit_now:
		_commit_staging_upload()


func _clear_ao_rect(base_px: int, grid_w: int, gx0: int, gx1: int, gz0: int, gz1: int) -> void:
	for gz in range(gz0, gz1 + 1):
		var tz_row: int = base_px + posmod(gz, grid_w) * grid_w
		for gx in range(gx0, gx1 + 1):
			var idx: int = tz_row + posmod(gx, grid_w)
			_ao_accum[idx] = 1.0
			_mark_encode(idx)


func _clear_gi_rect(base_px: int, grid_w: int, gx0: int, gx1: int, gz0: int, gz1: int) -> void:
	for gz in range(gz0, gz1 + 1):
		var tz_row: int = base_px + posmod(gz, grid_w) * grid_w
		for gx in range(gx0, gx1 + 1):
			var idx: int = tz_row + posmod(gx, grid_w)
			var o: int = idx * 3
			_gi_accum[o] = 0.0
			_gi_accum[o + 1] = 0.0
			_gi_accum[o + 2] = 0.0
			_mark_encode(idx)


func _stamp_ao_toroidal(base_px: int, grid_w: int, m_per_px: float, px_per_m: float, wx: float, wz: float, radius_m: float, strength: float, min_gx: int, max_gx: int, min_gz: int, max_gz: int) -> void:
	# Preserve sub-texel contact/canopy AO energy smoothly in coarse far cascades without snapping
	var min_rad: float = m_per_px * 0.78
	var eff_rad: float = maxf(radius_m, min_rad)
	var area_scale: float = (radius_m / eff_rad) * (radius_m / eff_rad) if radius_m < min_rad else 1.0
	var eff_s: float = clampf(strength * area_scale * dynamic_ao_strength, 0.0, 0.95)
	if eff_s <= 0.01:
		return

	var x0: int = maxi(min_gx, floori((wx - eff_rad) * px_per_m - 0.5))
	var x1: int = mini(max_gx, ceili((wx + eff_rad) * px_per_m - 0.5))
	var z0: int = maxi(min_gz, floori((wz - eff_rad) * px_per_m - 0.5))
	var z1: int = mini(max_gz, ceili((wz + eff_rad) * px_per_m - 0.5))
	if x1 < x0 or z1 < z0:
		return

	var r2_m: float = eff_rad * eff_rad
	var inv_r2_m: float = 1.0 / r2_m
	for gz in range(z0, z1 + 1):
		var pz_m: float = (float(gz) + 0.5) * m_per_px
		var dz: float = pz_m - wz
		var dz2: float = dz * dz
		if dz2 >= r2_m:
			continue
		var tz_row: int = base_px + posmod(gz, grid_w) * grid_w
		for gx in range(x0, x1 + 1):
			var px_m: float = (float(gx) + 0.5) * m_per_px
			var dx: float = px_m - wx
			var d2: float = dx * dx + dz2
			if d2 >= r2_m:
				continue
			var t: float = 1.0 - clampf(d2 * inv_r2_m, 0.0, 1.0)
			var w: float = t * t
			var idx: int = tz_row + posmod(gx, grid_w)
			_ao_accum[idx] = maxf(_ao_accum[idx] * (1.0 - eff_s * w), 0.18)
			_mark_encode(idx)


func _stamp_gi_toroidal(base_px: int, grid_w: int, m_per_px: float, px_per_m: float, wx: float, wz: float, radius_m: float, r_col: float, g_col: float, b_col: float, min_gx: int, max_gx: int, min_gz: int, max_gz: int) -> void:
	var x0: int = maxi(min_gx, floori((wx - radius_m) * px_per_m - 0.5))
	var x1: int = mini(max_gx, ceili((wx + radius_m) * px_per_m - 0.5))
	var z0: int = maxi(min_gz, floori((wz - radius_m) * px_per_m - 0.5))
	var z1: int = mini(max_gz, ceili((wz + radius_m) * px_per_m - 0.5))
	if x1 < x0 or z1 < z0:
		return

	var r2_m: float = radius_m * radius_m
	var inv_r2_m: float = 1.0 / r2_m
	for gz in range(z0, z1 + 1):
		var pz_m: float = (float(gz) + 0.5) * m_per_px
		var dz: float = pz_m - wz
		var dz2: float = dz * dz
		if dz2 >= r2_m:
			continue
		var tz_row: int = base_px + posmod(gz, grid_w) * grid_w
		for gx in range(x0, x1 + 1):
			var px_m: float = (float(gx) + 0.5) * m_per_px
			var dx: float = px_m - wx
			var d2: float = dx * dx + dz2
			if d2 >= r2_m:
				continue
			var u2: float = clampf(d2 * inv_r2_m, 0.0, 1.0)
			var t: float = 1.0 - u2
			var w: float = t * t * (0.92 + 0.08 * t)
			var idx: int = tz_row + posmod(gx, grid_w)
			var o: int = idx * 3
			_gi_accum[o] += r_col * w
			_gi_accum[o + 1] += g_col * w
			_gi_accum[o + 2] += b_col * w
			_mark_encode(idx)


func _stamp_light_toroidal(base_px: int, grid_w: int, m_per_px: float, px_per_m: float, wx: float, wz: float, radius_m: float, r_col: float, g_col: float, b_col: float, min_gx: int, max_gx: int, min_gz: int, max_gz: int) -> void:
	var x0: int = maxi(min_gx, floori((wx - radius_m) * px_per_m - 0.5))
	var x1: int = mini(max_gx, ceili((wx + radius_m) * px_per_m - 0.5))
	var z0: int = maxi(min_gz, floori((wz - radius_m) * px_per_m - 0.5))
	var z1: int = mini(max_gz, ceili((wz + radius_m) * px_per_m - 0.5))
	if x1 < x0 or z1 < z0:
		return

	var r2_m: float = radius_m * radius_m
	var inv_r2_m: float = 1.0 / r2_m
	for gz in range(z0, z1 + 1):
		var pz_m: float = (float(gz) + 0.5) * m_per_px
		var dz: float = pz_m - wz
		var dz2: float = dz * dz
		if dz2 >= r2_m:
			continue
		var tz_row: int = base_px + posmod(gz, grid_w) * grid_w
		for gx in range(x0, x1 + 1):
			var px_m: float = (float(gx) + 0.5) * m_per_px
			var dx: float = px_m - wx
			var d2: float = dx * dx + dz2
			if d2 >= r2_m:
				continue
			var u2: float = clampf(d2 * inv_r2_m, 0.0, 1.0)
			var t: float = 1.0 - u2
			var w: float = t * t * (0.92 + 0.08 * t)
			var idx: int = tz_row + posmod(gx, grid_w)
			var o: int = idx * 3
			_light_accum[o] += r_col * w
			_light_accum[o + 1] += g_col * w
			_light_accum[o + 2] += b_col * w
			if _light_touched[idx] == 0:
				_light_touched[idx] = 1
				_cur_light_indices.append(idx)
			_mark_encode(idx)


func get_light_at(world_xz: Vector2) -> Color:
	if _light_accum.is_empty():
		return Color.BLACK
	var idx: int = -1
	if dyn_mode == DynLightMode.CLASSIC_32M:
		var gx: int = floori(world_xz.x * _px_per_m)
		var gz: int = floori(world_xz.y * _px_per_m)
		idx = posmod(gz, map_size) * map_size + posmod(gx, map_size)
	elif dyn_mode == DynLightMode.CASCADED_64:
		for st in _casc_states:
			var span_m: float = float(st["span"])
			var mw_x: float = float(st["min_wx"])
			var mw_z: float = float(st["min_wz"])
			if world_xz.x >= mw_x and world_xz.x <= mw_x + span_m and world_xz.y >= mw_z and world_xz.y <= mw_z + span_m:
				var q: int = int(st["q"])
				var px_m: float = float(st["px_per_m"])
				idx = int(st["base_px"]) + posmod(floori(world_xz.y * px_m), q) * q + posmod(floori(world_xz.x * px_m), q)
				break
	else:
		var d := world_xz - Vector2(_polar_cx, _polar_cz)
		var r_len: float = d.length()
		if r_len <= POLAR_R_MAX:
			var u_p: float = (atan2(d.y, d.x) / TAU + 0.5) if r_len > 0.001 else 0.5
			var v_p: float = sqrt(clampf(r_len / POLAR_R_MAX, 0.0, 1.0))
			var ix: int = clampi(floori(u_p * float(map_size)), 0, map_size - 1)
			var iz: int = clampi(floori(v_p * float(map_size)), 0, map_size - 1)
			idx = iz * map_size + ix
	if idx < 0 or idx >= total_px:
		return Color(0.0, 0.0, 0.0, 1.0)
	var o: int = idx * 3
	return Color(_gi_accum[o] + _light_accum[o], _gi_accum[o + 1] + _light_accum[o + 1], _gi_accum[o + 2] + _light_accum[o + 2], _ao_accum[idx])


func set_dyn_mode(mode_idx: int) -> void:
	var clamped: int = clampi(mode_idx, 0, 2)
	if clamped == dyn_mode and _tex != null:
		return
	dyn_mode = clamped
	_allocate_buffers()
	force_update()


func get_dyn_mode() -> int:
	return dyn_mode


func set_dynamic_gi_enabled(enabled: bool) -> void:
	if dynamic_gi_enabled == enabled:
		return
	dynamic_gi_enabled = enabled
	_gi_dirty = true
	_first_upload = true
	force_update()


func set_dynamic_gi_strength(val: float) -> void:
	dynamic_gi_strength = clampf(val, 0.0, 3.0)
	_gi_dirty = true
	_first_upload = true
	force_update()


func set_dynamic_ao_strength(val: float) -> void:
	dynamic_ao_strength = clampf(val, 0.0, 2.0)
	_ao_dirty = true
	force_update()


func set_map_size(new_size: int) -> void:
	var clamped: int = clampi(new_size, 32, 256)
	if clamped == map_size and _tex != null:
		return
	map_size = clamped
	_allocate_buffers()
	force_update()


func force_ao_refresh() -> void:
	_ao_scanned = false
	_last_ao_sh_x = 999.0
	_last_ao_sun_k = -1.0
	_ao_dirty = true
	_gi_dirty = true


func _get_gi_rgb(mat_type: float, gi_gain: float) -> Vector3:
	# Snow-taiga radiosity: sunlit bark & stone scatter instead of green foliage bleed
	if mat_type < 0.5:
		return Vector3(0.22, 0.16, 0.11) * gi_gain
	elif mat_type < 1.5:
		return Vector3(0.28, 0.22, 0.14) * gi_gain
	elif mat_type < 2.5:
		return Vector3(0.15, 0.16, 0.19) * gi_gain
	return Vector3(0.14, 0.12, 0.09) * gi_gain


func _grid_insert(grid: Dictionary, wx: float, wz: float, item: Variant) -> void:
	var gkey := Vector2i(floori(wx / TREE_GRID_CELL), floori(wz / TREE_GRID_CELL))
	var arr: Array = grid.get(gkey, [])
	arr.append(item)
	grid[gkey] = arr


func _rebuild_sun_shadow_grid(sh_px: float, sh_pz: float) -> void:
	_sun_shadow_grid.clear()
	for c in _canopy_casters:
		var sx: float = float(c[0]) + sh_px * float(c[3])
		var sz: float = float(c[1]) + sh_pz * float(c[3])
		_grid_insert(_sun_shadow_grid, sx, sz, [sx, sz, float(c[2]) * 1.18, float(c[4])])


func _analyze_ao_mesh(mesh: Mesh, is_dead_hint: bool) -> Dictionary:
	if mesh == null:
		return {"skip": true}
	var path_l: String = mesh.resource_path.to_lower()
	var aabb: AABB = mesh.get_aabb()
	var max_xz: float = maxf(aabb.size.x, aabb.size.z)
	if "flower" in path_l or (aabb.size.y < 0.55 and max_xz < 0.85):
		return {"skip": true}

	var all_verts := PackedVector3Array()
	for s in mesh.get_surface_count():
		var arrs := mesh.surface_get_arrays(s)
		if arrs.size() > Mesh.ARRAY_VERTEX and arrs[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			all_verts.append_array(arrs[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	if all_verts.is_empty():
		return {"skip": true}

	var ymin: float = aabb.position.y
	var ymax: float = aabb.end.y
	var height_m: float = ymax - ymin

	if "stone" in path_l or "rock" in path_l or "bush" in path_l or height_m < 3.5:
		var is_bush: bool = "bush" in path_l
		var xz_pts: Array[Vector2] = []
		var cent := Vector2.ZERO
		for v in all_verts:
			var xz := Vector2(v.x, v.z)
			xz_pts.append(xz)
			cent += xz
		cent /= float(maxi(xz_pts.size(), 1))
		var r_arr := PackedFloat32Array()
		r_arr.resize(xz_pts.size())
		for j in xz_pts.size():
			r_arr[j] = xz_pts[j].distance_to(cent)
		r_arr.sort()
		var r85: float = r_arr[int(0.85 * float(maxi(r_arr.size() - 1, 0)))]
		var rad: float = maxf(r85, max_xz * 0.34)
		if rad < 0.42:
			return {"skip": true}
		return {
			"skip": false,
			"kind": ("bush" if is_bush else "stone"),
			"mat_type": (3.0 if is_bush else 2.0),
			"tcx": cent.x, "tcz": cent.y, "tr": rad * (0.95 if is_bush else 1.12),
			"ccx": cent.x, "ccz": cent.y, "cr": rad * 1.15,
			"h": height_m,
			"ao_str": (0.42 if is_bush else 0.74),
			"can_str": (0.0 if is_bush else (0.48 if height_m >= 1.1 else 0.0)),
		}

	var canopy_cut: float = ymin + height_m * 0.30
	var trunk_pts: Array[Vector2] = []
	var canopy_pts: Array[Vector2] = []
	var t_sum := Vector2.ZERO
	var c_sum := Vector2.ZERO
	for v in all_verts:
		var xz := Vector2(v.x, v.z)
		if v.y <= ymin + 1.4:
			trunk_pts.append(xz)
			t_sum += xz
		if v.y >= canopy_cut:
			canopy_pts.append(xz)
			c_sum += xz

	var t_cent := t_sum / float(maxi(trunk_pts.size(), 1))
	var tr: float = 0.65
	if not trunk_pts.is_empty():
		var tr_arr := PackedFloat32Array()
		tr_arr.resize(trunk_pts.size())
		for j in trunk_pts.size():
			tr_arr[j] = trunk_pts[j].distance_to(t_cent)
		tr_arr.sort()
		tr = tr_arr[int(0.90 * float(maxi(tr_arr.size() - 1, 0)))]
	tr = clampf(tr, 0.32, 2.2)

	var c_cent := c_sum / float(maxi(canopy_pts.size(), 1))
	var cr: float = 2.0
	if not canopy_pts.is_empty():
		var cr_arr := PackedFloat32Array()
		cr_arr.resize(canopy_pts.size())
		for j in canopy_pts.size():
			cr_arr[j] = canopy_pts[j].distance_to(c_cent)
		cr_arr.sort()
		cr = cr_arr[int(0.92 * float(maxi(cr_arr.size() - 1, 0)))]
	cr = clampf(cr, 1.15, 5.2)

	var is_dead: bool = is_dead_hint or ("dead" in path_l) or ("birch" in path_l)
	return {
		"skip": false,
		"kind": "tree",
		"mat_type": (1.0 if is_dead else 0.0),
		"tcx": t_cent.x, "tcz": t_cent.y, "tr": tr,
		"ccx": c_cent.x, "ccz": c_cent.y, "cr": cr,
		"h": height_m,
		"ao_str": 0.78,
		"can_str": (0.20 if cr <= tr * 1.35 else 0.62),
	}


func _scan_ao_sources() -> void:
	_ao_scanned = true
	_tree_ao_pts.clear()
	_canopy_casters.clear()
	_gi_tree_pts.clear()
	_gi_obj_pts.clear()
	_tree_ao_grid.clear()
	_sun_shadow_grid.clear()
	_gi_tree_grid.clear()

	var cs := get_tree().current_scene
	var house := cs.get_node_or_null("House") as Node3D if cs != null else null
	if house != null:
		_gi_obj_pts.append(Vector4(house.global_position.x, house.global_position.z, 6.5, 1.0))

	var terrain: Node = get_node_or_null("../terrain12x12")
	if terrain == null and cs != null:
		terrain = cs.find_child("terrain12x12", true, false)
	if terrain == null:
		return

	var mesh_cache: Dictionary = {}
	for chunk in terrain.get_children():
		for child in chunk.get_children():
			if not (child is MultiMeshInstance3D):
				continue
			var mmi := child as MultiMeshInstance3D
			var mm := mmi.multimesh
			if mm == null or mm.mesh == null or mm.instance_count <= 0:
				continue
			var cname: String = mmi.name
			if not (cname.begins_with("ChunkTree_") and not cname.ends_with("_LOD1") and not cname.ends_with("_LOD2")):
				continue

			var mid: int = mm.mesh.get_instance_id()
			if not mesh_cache.has(mid):
				mesh_cache[mid] = _analyze_ao_mesh(mm.mesh, cname == "ChunkTree_5")
			var prof: Dictionary = mesh_cache[mid]
			if bool(prof.get("skip", true)):
				continue

			var is_tree: bool = (str(prof["kind"]) == "tree")
			var mat_type: float = float(prof["mat_type"])
			var ao_str: float = float(prof["ao_str"])
			var can_str: float = float(prof["can_str"])
			var inst_cnt: int = mm.instance_count if mm.visible_instance_count < 0 else mini(mm.instance_count, mm.visible_instance_count)
			var base_xf: Transform3D = mmi.global_transform
			for i in inst_cnt:
				var xf: Transform3D = base_xf * mm.get_instance_transform(i)
				var sc_xz: float = clampf(sqrt((xf.basis.x.length_squared() + xf.basis.z.length_squared()) * 0.5), 0.45, 2.8)
				var sc_y: float = clampf(xf.basis.y.length(), 0.45, 2.8)
				var t_pos: Vector3 = xf * Vector3(float(prof["tcx"]), 0.0, float(prof["tcz"]))
				var c_pos: Vector3 = xf * Vector3(float(prof["ccx"]), 0.0, float(prof["ccz"]))
				var tr_w: float = clampf(float(prof["tr"]) * sc_xz * 1.48, 0.45, 3.2)
				var cr_w: float = clampf(float(prof["cr"]) * sc_xz * 1.12, 0.70, 6.2)
				var h_w: float = float(prof["h"]) * sc_y

				_tree_ao_pts.append(Vector4(t_pos.x, t_pos.z, tr_w, ao_str))
				_grid_insert(_tree_ao_grid, t_pos.x, t_pos.z, [t_pos.x, t_pos.z, tr_w, ao_str])
				if is_tree and can_str > 0.20:
					_grid_insert(_tree_ao_grid, c_pos.x, c_pos.z, [c_pos.x, c_pos.z, cr_w * 0.88, can_str * 0.52])
				if can_str > 0.10 and h_w >= 1.1:
					_canopy_casters.append([c_pos.x, c_pos.z, cr_w, h_w, can_str])

				var gi_r: float = clampf(maxf(tr_w * 2.5, cr_w * 0.92), 2.0, 5.2) if is_tree else clampf(tr_w * 1.85, 1.6, 3.4)
				var gi_pt := Vector4(t_pos.x, t_pos.z, gi_r, mat_type)
				_gi_tree_pts.append(gi_pt)
				_grid_insert(_gi_tree_grid, t_pos.x, t_pos.z, gi_pt)

	if _last_ao_sh_x < 100.0:
		_rebuild_sun_shadow_grid(_last_ao_sh_x, _last_ao_sh_z)
