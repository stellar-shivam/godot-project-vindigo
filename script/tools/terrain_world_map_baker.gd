@tool
class_name TerrainWorldMapBaker
extends Node3D
## Bakes a 4-channel top-down world map (RGBA8) covering terrain_parent chunks:
##   R = Painted / Path3D dirt trail core (with organic ragged borders & root/house soil)
##   G = Worn trampled verge / shoulder transition around paths & props
##   B = Baked multi-scale soil & pebble micro-grain
##   A = Proximity AO (trees, canopies, grass pockets, flowers, stones, bushes, house & valleys)
##
## Samples in 1 texture fetch inside shaders/terrain.gdshader for zero runtime overhead.

const TREE_TAG := &"chunk_tree"
const GRASS_TAG := &"chunk_grass"

@export_category("Dirt Path & Foliage")
@export_file("*.png") var path_mask_path: String = "res://texture/terrain_path_mask.png"
@export_range(0.8, 12.0, 0.1) var path_width_m: float = 3.2
@export_range(0.2, 5.0, 0.1) var path_feather_m: float = 1.5
@export_range(0.0, 1.0, 0.05) var path_edge_breakup: float = 0.42
@export_range(0.0, 0.45, 0.05) var path_width_organic_wobble: float = 0.18
@export_range(0.1, 0.9, 0.05) var path_prune_threshold: float = 0.34
@export_range(0.2, 0.95, 0.05) var inner_prop_prune_threshold: float = 0.60
@export var auto_prune_grass_on_stamp: bool = true
@export var prune_flowers_on_path: bool = false
@export var prune_props_on_path: bool = false

@export var create_starter_path: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_create_starter_path_node()
		create_starter_path = false

@export var stamp_path3d_to_mask: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_stamp_child_paths_and_bake(auto_prune_grass_on_stamp)
		stamp_path3d_to_mask = false

@export var prune_foliage_on_path_now: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			var removed := prune_foliage_on_path()
			if removed > 0:
				_run_bake()
		prune_foliage_on_path_now = false

@export var clear_painted_path: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_clear_path_mask_and_rebake()
		clear_painted_path = false

@export_category("Scene & Output")
@export var terrain_parent: Node3D
@export var chunk_prefix: String = "Chunk_"
@export_file("*.png") var output_path: String = "res://texture/terrain_world_map.png"
@export_enum("512:512", "1024:1024") var resolution: int = 512
@export var apply_to_terrain_material: bool = true

@export_category("AO Weights")
@export_range(0.0, 1.0) var tree_trunk_ao: float = 0.98
@export_range(0.0, 1.0) var tree_canopy_ao: float = 0.68
@export_range(0.0, 1.0) var stone_ao: float = 0.88
@export_range(0.0, 1.0) var bush_ao: float = 0.78
@export_range(0.0, 1.0) var flower_ao: float = 0.56
@export_range(0.0, 1.0) var house_ao: float = 0.92
@export var include_grass_ao: bool = true
@export_range(0.0, 0.85) var grass_ao_strength: float = 0.56
@export_range(0.0, 0.4) var valley_ao_strength: float = 0.18

@export_category("Obstacles & Seed")
@export var obstacle_groups: PackedStringArray = PackedStringArray(["game_obj"])
@export var obstacle_name_prefixes: PackedStringArray = PackedStringArray(["Platform", "Prop", "House"])
@export var random_seed: int = 1337

@export_category("GI Probe Map")
@export_file("*.png") var gi_output_path: String = "res://texture/terrain_gi_map.png"
@export_enum("128:128", "256:256", "512:512") var gi_resolution: int = 256
@export_range(0.2, 2.5, 0.05) var gi_ground_height_m: float = 0.85
@export_range(3.0, 14.0, 0.25) var gi_upper_height_m: float = 6.5
@export_range(0.2, 1.0, 0.02) var gi_tree_canopy_occlusion: float = 0.68
@export_range(1, 10, 1) var gi_bounce_blur_radius: int = 4
@export var bake_gi_with_world_map: bool = true

@export_category("Reflection Map")
@export_file("*.png") var refl_output_path: String = "res://texture/terrain_refl_map.png"
@export_enum("128:128", "256:256", "512:512") var refl_resolution: int = 512
@export var bake_refl_with_world_map: bool = true

@export_category("Action")
## 1-click full rebuild: regenerates Trees/Props + Snowbank Mounds + Tree Fruits + World AO, GI & Reflections Map!
@export var regenerate_all: bool = false:
	set(val):
		regenerate_all = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			var sroot := get_tree().edited_scene_root
			var tm := sroot.get_node_or_null("TreeManager") if sroot != null else null
			if tm != null and tm.has_method("run_regenerate_all"):
				tm.call("run_regenerate_all")
			else:
				_run_bake(true, true, true)

@export var bake_world_map: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_run_bake(true, bake_gi_with_world_map, bake_refl_with_world_map)
		bake_world_map = false

@export var bake_gi_map_now: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_run_bake(false, true, false)
		bake_gi_map_now = false

@export var bake_refl_map_now: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_run_bake(false, false, true)
		bake_refl_map_now = false

# Editor live-paint state (never serialized)
var _paint_w: int = 1024
var _paint_h: int = 1024
var _paint_min_x: float = -96.0
var _paint_min_z: float = -96.0
var _paint_world_w: float = 256.0
var _paint_world_d: float = 256.0
var _mask_bytes: PackedByteArray = PackedByteArray()
var _live_img: Image = null
var _live_tex: ImageTexture = null
var _live_grit_bytes: PackedByteArray = PackedByteArray()
var _live_edge_noise_bytes: PackedByteArray = PackedByteArray()
var _live_prop_wear_bytes: PackedByteArray = PackedByteArray()
var _paint_session_active: bool = false


# ---------------------------------------------------------------------------
# Public Live-Brush API (used by addons/terrain_path_painter EditorPlugin)
# ---------------------------------------------------------------------------
func begin_paint_session() -> bool:
	var chunks := _collect_chunks()
	if chunks.is_empty():
		return false
	var bounds := _measure_world_bounds(chunks)
	_paint_min_x = bounds.position.x
	_paint_min_z = bounds.position.z
	_paint_world_w = maxf(bounds.size.x, 1.0)
	_paint_world_d = maxf(bounds.size.z, 1.0)
	_paint_w = maxi(resolution, 128)
	_paint_h = _paint_w

	_mask_bytes = _load_or_create_path_mask(_paint_w, _paint_h)

	var abs_world := ProjectSettings.globalize_path(output_path)
	var base_img := Image.new()
	if FileAccess.file_exists(abs_world) and base_img.load(abs_world) == OK:
		if base_img.get_width() != _paint_w or base_img.get_height() != _paint_h:
			base_img.resize(_paint_w, _paint_h, Image.INTERPOLATE_BILINEAR)
		if base_img.get_format() != Image.FORMAT_RGBA8:
			base_img.convert(Image.FORMAT_RGBA8)
	else:
		base_img = Image.create(_paint_w, _paint_h, false, Image.FORMAT_RGBA8)
		base_img.fill(Color(0.0, 0.0, 0.5, 1.0))

	_live_img = base_img
	_ensure_paint_caches()

	_live_tex = ImageTexture.create_from_image(_live_img)
	_bind_material_texture(chunks, _live_tex, Vector2(_paint_min_x, _paint_min_z), Vector2(1.0 / _paint_world_w, 1.0 / _paint_world_d))
	_paint_session_active = true
	return true


func end_paint_session(save_to_disk: bool = true) -> void:
	if not _paint_session_active:
		return
	if save_to_disk:
		flush_path_mask_and_world_map()
	var chunks := _collect_chunks()
	var disk_tex: Texture2D = ResourceLoader.load(output_path, "Texture2D", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	if disk_tex != null:
		_bind_material_texture(chunks, disk_tex, Vector2(_paint_min_x, _paint_min_z), Vector2(1.0 / _paint_world_w, 1.0 / _paint_world_d))
	_paint_session_active = false


func snapshot_mask_bytes() -> PackedByteArray:
	if _mask_bytes.size() != _paint_w * _paint_h:
		_mask_bytes = _load_or_create_path_mask(_paint_w, _paint_h)
	return _mask_bytes.duplicate()


func restore_mask_bytes(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	var was_active: bool = _paint_session_active
	if not was_active:
		if not begin_paint_session():
			return
	if bytes.size() != _paint_w * _paint_h:
		return
	_mask_bytes = bytes.duplicate()
	_refresh_live_rect(0, 0, _paint_w - 1, _paint_h - 1)
	if was_active:
		flush_path_mask_and_world_map()
	else:
		end_paint_session(true)


func apply_paint_dab(world_pos: Vector3, radius_m: float, strength: float, softness: float, erase: bool) -> void:
	if not _paint_session_active:
		if not begin_paint_session():
			return
	var rect := _stamp_dab_pixels(world_pos, radius_m, strength, softness, erase)
	if rect.z >= rect.x and rect.w >= rect.y:
		_refresh_live_rect(rect.x, rect.y, rect.z, rect.w)


func apply_paint_stroke_segment(from_pos: Vector3, to_pos: Vector3, radius_m: float, strength: float, softness: float, erase: bool, spacing_m: float = 0.5) -> void:
	if not _paint_session_active:
		if not begin_paint_session():
			return
	var dist_xz: float = Vector2(to_pos.x - from_pos.x, to_pos.z - from_pos.z).length()
	var steps: int = clampi(ceili(dist_xz / maxf(spacing_m, 0.15)), 1, 32)
	var ux0: int = _paint_w
	var uy0: int = _paint_h
	var ux1: int = -1
	var uy1: int = -1
	for i in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var p: Vector3 = from_pos.lerp(to_pos, t)
		var r := _stamp_dab_pixels(p, radius_m, strength, softness, erase)
		if r.z >= r.x and r.w >= r.y:
			ux0 = mini(ux0, r.x)
			uy0 = mini(uy0, r.y)
			ux1 = maxi(ux1, r.z)
			uy1 = maxi(uy1, r.w)
	if ux1 >= ux0 and uy1 >= uy0:
		_refresh_live_rect(ux0, uy0, ux1, uy1)


func _stamp_dab_pixels(world_pos: Vector3, radius_m: float, strength: float, softness: float, erase: bool) -> Vector4i:
	var inv_sx: float = float(_paint_w) / _paint_world_w
	var inv_sz: float = float(_paint_h) / _paint_world_d
	var avg_s: float = (inv_sx + inv_sz) * 0.5
	var u: float = (world_pos.x - _paint_min_x) * inv_sx - 0.5
	var v: float = (world_pos.z - _paint_min_z) * inv_sz - 0.5
	var rp: float = maxf(radius_m * avg_s, 1.0)
	var rp2: float = rp * rp
	var inv_rp: float = 1.0 / rp
	var soft: float = clampf(softness, 0.05, 0.98)

	var x0: int = maxi(0, floori(u - rp))
	var x1: int = mini(_paint_w - 1, ceili(u + rp))
	var y0: int = maxi(0, floori(v - rp))
	var y1: int = mini(_paint_h - 1, ceili(v + rp))
	if x1 < x0 or y1 < y0:
		return Vector4i(0, 0, -1, -1)

	var s_amt: float = clampf(strength, 0.02, 1.0)
	for py in range(y0, y1 + 1):
		var dy: float = float(py) - v
		var dy2: float = dy * dy
		var row: int = py * _paint_w
		for px in range(x0, x1 + 1):
			var dx: float = float(px) - u
			var d2: float = dx * dx + dy2
			if d2 >= rp2:
				continue
			var r_norm: float = sqrt(d2) * inv_rp
			var fall: float = 1.0 - smoothstep(1.0 - soft, 1.0, r_norm)
			var delta: float = fall * s_amt * 0.72
			var idx: int = row + px
			var cur: float = float(_mask_bytes[idx]) / 255.0
			var nxt: float = maxf(0.0, cur - delta) if erase else clampf(cur + delta * (1.0 - cur * 0.35), 0.0, 1.0)
			_mask_bytes[idx] = clampi(int(nxt * 255.0 + 0.5), 0, 255)

	return Vector4i(x0, y0, x1, y1)


func flush_path_mask_and_world_map() -> void:
	if _mask_bytes.size() == _paint_w * _paint_h:
		_save_path_mask(_mask_bytes, _paint_w, _paint_h)
	if _live_img != null:
		var abs_out: String = ProjectSettings.globalize_path(output_path)
		var err: int = _live_img.save_png(abs_out)
		if err != OK:
			push_warning("TerrainWorldMapBaker: could not save %s (err=%d)" % [output_path, err])
		else:
			_reimport_output_file(output_path)
			var chunks := _collect_chunks()
			var disk_tex: Texture2D = ResourceLoader.load(output_path, "Texture2D", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
			if disk_tex != null:
				_bind_material_texture(chunks, disk_tex, Vector2(_paint_min_x, _paint_min_z), Vector2(1.0 / _paint_world_w, 1.0 / _paint_world_d))
	_mark_scene_dirty()


func _ensure_paint_caches() -> void:
	var n: int = _paint_w * _paint_h
	if _live_grit_bytes.size() == n and _live_edge_noise_bytes.size() == n:
		return
	_live_grit_bytes.resize(n)
	_live_edge_noise_bytes.resize(n)
	_live_prop_wear_bytes.resize(n)

	var fbm_tuft := _build_noise(128.0 / _paint_world_w, random_seed + 202)
	var fbm_micro := _build_noise(256.0 / _paint_world_w, random_seed + 303)
	var inv_sx: float = float(_paint_w) / _paint_world_w
	var inv_sz: float = float(_paint_h) / _paint_world_d
	var raw: PackedByteArray = _live_img.get_data()

	for py in _paint_h:
		var wz: float = _paint_min_z + (float(py) + 0.5) / inv_sz
		var row: int = py * _paint_w
		for px in _paint_w:
			var wx: float = _paint_min_x + (float(px) + 0.5) / inv_sx
			var idx: int = row + px
			var n2: float = fbm_tuft.get_noise_2d(wx, wz) * 0.5 + 0.5
			var n3: float = fbm_micro.get_noise_2d(wx, wz) * 0.5 + 0.5
			var peb: float = fposmod(sin(float(px) * 19.73 + float(py) * 43.17) * 9143.3, 1.0)
			var grit: float = clampf(0.42 * n2 + 0.34 * n3 + 0.24 * peb, 0.0, 1.0)
			var edge_n: float = clampf(0.65 * n2 + 0.35 * n3, 0.0, 1.0)
			_live_grit_bytes[idx] = clampi(int(grit * 255.0 + 0.5), 0, 255)
			_live_edge_noise_bytes[idx] = clampi(int(edge_n * 255.0 + 0.5), 0, 255)
			var mask_cur: float = float(_mask_bytes[idx]) / 255.0
			var raw_g: float = float(raw[idx * 4 + 1]) / 255.0
			_live_prop_wear_bytes[idx] = 0 if mask_cur > 0.05 else clampi(int(raw_g * 255.0 + 0.5), 0, 255)


func _refresh_live_rect(x0: int, y0: int, x1: int, y1: int) -> void:
	if _live_img == null:
		return
	var data: PackedByteArray = _live_img.get_data()
	for py in range(y0, y1 + 1):
		var row: int = py * _paint_w
		for px in range(x0, x1 + 1):
			var idx: int = row + px
			var pm: float = float(_mask_bytes[idx]) / 255.0
			var edge_n: float = float(_live_edge_noise_bytes[idx]) / 255.0
			var p_mod: float = clampf(pm + (edge_n - 0.5) * path_edge_breakup * smoothstep(0.02, 0.45, pm) * (1.0 - smoothstep(0.55, 0.96, pm)), 0.0, 1.0)
			var dirt_core: float = smoothstep(0.32, 0.74, p_mod)
			var prop_w: float = float(_live_prop_wear_bytes[idx]) / 255.0
			var verge: float = clampf(maxf(smoothstep(0.06, 0.44, p_mod) * (1.0 - dirt_core * 0.65), prop_w), 0.0, 1.0)
			var b: int = idx * 4
			data[b] = clampi(int(dirt_core * 255.0 + 0.5), 0, 255)
			data[b + 1] = clampi(int(verge * 255.0 + 0.5), 0, 255)
			data[b + 2] = _live_grit_bytes[idx]
	_live_img.set_data(_paint_w, _paint_h, false, Image.FORMAT_RGBA8, data)
	if _live_tex != null:
		_live_tex.update(_live_img)


# ---------------------------------------------------------------------------
# Starter Path3D & Stamping & Foliage Pruning
# ---------------------------------------------------------------------------
func _create_starter_path_node() -> void:
	var existing := get_node_or_null("DirtTrailPath")
	if existing != null and existing is Path3D:
		_select_node_in_editor(existing)
		return
	var path := Path3D.new()
	path.name = "DirtTrailPath"
	var curve := Curve3D.new()

	var start_xz := Vector2(-1.0, -2.5)
	var mid1_xz := Vector2(-6.5, -7.8)
	var mid2_xz := Vector2(-12.5, -13.0)
	var mid3_xz := Vector2(-17.2, -15.4)
	var end_xz := Vector2(-22.0, -15.6)
	var house_node := get_parent().get_node_or_null("House") as Node3D if get_parent() else null
	if house_node != null:
		var hp := house_node.global_position
		end_xz = Vector2(hp.x, hp.z + 7.4)

	var pts: Array[Vector2] = [start_xz, mid1_xz, mid2_xz, mid3_xz, end_xz]
	var wps: Array[Vector3] = []
	for p in pts:
		var py: float = _raycast_ground_y(p.x, p.y)
		wps.append(Vector3(p.x, py + 0.15, p.y) - global_position)
	for i in wps.size():
		var in_t := Vector3.ZERO
		var out_t := Vector3.ZERO
		if i > 0 and i < wps.size() - 1:
			var tan_v: Vector3 = (wps[i + 1] - wps[i - 1]) * 0.22
			in_t = -tan_v
			out_t = tan_v
		curve.add_point(wps[i], in_t, out_t)

	curve.bake_interval = 0.5
	path.curve = curve
	add_child(path)
	var root := _scene_root()
	if root:
		path.owner = root
	_mark_scene_dirty()
	_select_node_in_editor(path)
	print("TerrainWorldMapBaker: created 'DirtTrailPath' (Path3D). Adjust points in 3D or use the Paint brush, then stamp/bake!")


func _stamp_child_paths_and_bake(do_prune_grass: bool, clear_mask_first: bool = false) -> void:
	var chunks := _collect_chunks()
	if chunks.is_empty():
		push_warning("TerrainWorldMapBaker: no '%s*' chunks found." % chunk_prefix)
		return
	var w: int = maxi(resolution, 128)
	var h: int = w
	var bounds := _measure_world_bounds(chunks)
	var min_x: float = bounds.position.x
	var min_z: float = bounds.position.z
	var world_w: float = maxf(bounds.size.x, 1.0)
	var world_d: float = maxf(bounds.size.z, 1.0)

	var paths := _collect_path3d_nodes()
	if paths.is_empty():
		push_warning("TerrainWorldMapBaker: no Path3D children found. Click 'Create Starter Path' or paint directly with the 3D brush!")
		return

	var mask := PackedByteArray()
	if clear_mask_first:
		mask.resize(w * h)
		mask.fill(0)
	else:
		mask = _load_or_create_path_mask(w, h)
	var inv_sx: float = float(w) / world_w
	var inv_sz: float = float(h) / world_d
	var base_half_w: float = path_width_m * 0.5
	var feather: float = maxf(path_feather_m, 0.15)
	var wobble_amp: float = clampf(path_width_organic_wobble, 0.0, 0.45)

	for pnode in paths:
		var c := pnode.curve
		if c == null or c.get_point_count() < 2:
			continue
		var length: float = c.get_baked_length()
		var step: float = 0.20
		var d: float = 0.0
		var p_xf := pnode.global_transform
		var is_secondary_footpath: bool = "lake" in pnode.name.to_lower()
		var trail_scale: float = 0.90 if is_secondary_footpath else 1.0
		while d <= length + 0.01:
			var sp := p_xf * c.sample_baked(minf(d, length))
			var organic := 1.0 + wobble_amp * (0.62 * sin(d * 0.41 + sp.x * 0.23) + 0.38 * cos(d * 0.89 - sp.z * 0.19))
			# Slightly widen natural clearing forks & shoreline approaches
			var end_flare := 1.0 + 0.18 * (1.0 - smoothstep(0.0, 5.5, minf(d, length - d)))
			var half_w: float = maxf(0.85, base_half_w * trail_scale * organic * end_flare)
			var total_r: float = half_w + feather
			_stamp_path_mask_disk(mask, w, h, min_x, min_z, inv_sx, inv_sz, sp.x, sp.z, half_w, total_r)
			d += step

	_save_path_mask(mask, w, h)
	if do_prune_grass:
		prune_foliage_on_path()
	_run_bake()


func rebuild_all_paths_and_bake(clear_mask: bool = true, clear_inner_props: bool = true, clear_flowers: bool = true) -> int:
	var prev_props: bool = prune_props_on_path
	var prev_flowers: bool = prune_flowers_on_path
	prune_props_on_path = clear_inner_props
	prune_flowers_on_path = clear_flowers
	_stamp_child_paths_and_bake(true, clear_mask)
	prune_props_on_path = prev_props
	prune_flowers_on_path = prev_flowers
	return _collect_path3d_nodes().size()


func _collect_foliage_mmis(chunks: Array[MeshInstance3D]) -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	var fb: Node = get_parent().get_node_or_null("FoliageBatches") if get_parent() != null else null
	if fb == null:
		var sr := _scene_root()
		if sr != null:
			fb = sr.get_node_or_null("FoliageBatches")
	if fb != null:
		for child in fb.get_children():
			if child is MultiMeshInstance3D:
				out.append(child as MultiMeshInstance3D)
	for chunk in chunks:
		for child in chunk.get_children():
			if child is MultiMeshInstance3D:
				out.append(child as MultiMeshInstance3D)
	return out


func _recompute_mmi_custom_aabb(mmi: MultiMeshInstance3D) -> void:
	var mm := mmi.multimesh
	if mm == null or mm.mesh == null or mm.instance_count <= 0:
		mmi.custom_aabb = AABB()
		return
	var mesh_aabb := mm.mesh.get_aabb()
	var mm_buf := mm.buffer
	var mm_stride := _mm_stride(mm, mm_buf)
	var combined := AABB()
	var has := false
	for i in mm.instance_count:
		var xf := _mm_get_transform(mm, mm_buf, mm_stride, i)
		var ib := xf * mesh_aabb
		if not has:
			combined = ib
			has = true
		else:
			combined = combined.merge(ib)
	mmi.custom_aabb = combined.grow(1.5) if has else AABB()


func prune_foliage_on_path() -> int:
	var chunks := _collect_chunks()
	if chunks.is_empty():
		return 0
	var bounds := _measure_world_bounds(chunks)
	var min_x: float = bounds.position.x
	var min_z: float = bounds.position.z
	var world_w: float = maxf(bounds.size.x, 1.0)
	var world_d: float = maxf(bounds.size.z, 1.0)

	var abs_mask: String = ProjectSettings.globalize_path(path_mask_path)
	if not FileAccess.file_exists(abs_mask):
		push_warning("TerrainWorldMapBaker: no path mask saved yet at %s." % path_mask_path)
		return 0
	var mask_img := Image.new()
	if mask_img.load(abs_mask) != OK:
		return 0
	var mw: int = mask_img.get_width()
	var mh: int = mask_img.get_height()
	var removed_total: int = 0

	for mmi in _collect_foliage_mmis(chunks):
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null or mm.instance_count <= 0:
			continue
		var raw_tag: Variant = mmi.get_meta(&"scatter_tag", &"")
		var scatter_tag: StringName = raw_tag if raw_tag is StringName else StringName(str(raw_tag))
		var is_grass: bool = (scatter_tag == GRASS_TAG or mmi.name.begins_with("ChunkGrass") or mmi.name.begins_with("MacroGrass"))
		var is_tree: bool = (scatter_tag == TREE_TAG or mmi.name.begins_with("ChunkTree_") or mmi.name.begins_with("MacroTree_"))
		if not is_grass and not is_tree:
			continue

		var should_prune: bool = false
		var item_thresh: float = path_prune_threshold
		if is_grass:
			should_prune = true
		else:
			var mp := mm.mesh.resource_path.to_lower()
			var aabb := mm.mesh.get_aabb()
			var is_flower: bool = ("flower" in mp or aabb.size.y < 0.35)
			should_prune = prune_flowers_on_path if is_flower else prune_props_on_path
			if not is_flower:
				item_thresh = inner_prop_prune_threshold
		if not should_prune:
			continue

		var mmi_xf := mmi.global_transform
		var mm_buf := mm.buffer
		var mm_stride := _mm_stride(mm, mm_buf)
		var kept_idx: Array[int] = []
		for idx in mm.instance_count:
			var lt := _mm_get_transform(mm, mm_buf, mm_stride, idx)
			var wp := mmi_xf * lt.origin
			var u: float = (wp.x - min_x) / world_w
			var v: float = (wp.z - min_z) / world_d
			var mv: float = 0.0
			if u >= 0.0 and u <= 1.0 and v >= 0.0 and v <= 1.0:
				var px: int = clampi(floori(u * float(mw)), 0, mw - 1)
				var py: int = clampi(floori(v * float(mh)), 0, mh - 1)
				mv = mask_img.get_pixel(px, py).r
			if mv < item_thresh:
				kept_idx.append(idx)

		var removed_here: int = mm.instance_count - kept_idx.size()
		if removed_here > 0:
			removed_total += removed_here
			if kept_idx.is_empty():
				var p_node := mmi.get_parent()
				if p_node:
					p_node.remove_child(mmi)
				mmi.queue_free()
			else:
				var new_mm := MultiMesh.new()
				new_mm.mesh = mm.mesh
				new_mm.transform_format = mm.transform_format
				new_mm.use_colors = mm.use_colors
				new_mm.use_custom_data = mm.use_custom_data
				new_mm.instance_count = kept_idx.size()

				var stride_out: int = mm_stride if mm_stride > 0 else (12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0))
				var new_buf := PackedFloat32Array()
				new_buf.resize(kept_idx.size() * stride_out)
				if mm_stride >= 12 and mm_buf.size() >= mm.instance_count * mm_stride:
					for ki in kept_idx.size():
						var src_o: int = kept_idx[ki] * mm_stride
						var dst_o: int = ki * mm_stride
						for k in mm_stride:
							new_buf[dst_o + k] = mm_buf[src_o + k]
				else:
					for ki in kept_idx.size():
						var xf_k: Transform3D = _mm_get_transform(mm, mm_buf, mm_stride, kept_idx[ki])
						var dst_o: int = ki * stride_out
						new_buf[dst_o + 0] = xf_k.basis.x.x
						new_buf[dst_o + 1] = xf_k.basis.y.x
						new_buf[dst_o + 2] = xf_k.basis.z.x
						new_buf[dst_o + 3] = xf_k.origin.x
						new_buf[dst_o + 4] = xf_k.basis.x.y
						new_buf[dst_o + 5] = xf_k.basis.y.y
						new_buf[dst_o + 6] = xf_k.basis.z.y
						new_buf[dst_o + 7] = xf_k.origin.y
						new_buf[dst_o + 8] = xf_k.basis.x.z
						new_buf[dst_o + 9] = xf_k.basis.y.z
						new_buf[dst_o + 10] = xf_k.basis.z.z
						new_buf[dst_o + 11] = xf_k.origin.z
						var cur_o: int = dst_o + 12
						if mm.use_colors:
							var col_k: Color = mm.get_instance_color(kept_idx[ki])
							new_buf[cur_o] = col_k.r; new_buf[cur_o + 1] = col_k.g; new_buf[cur_o + 2] = col_k.b; new_buf[cur_o + 3] = col_k.a
							cur_o += 4
						if mm.use_custom_data:
							var cd_k: Color = mm.get_instance_custom_data(kept_idx[ki])
							new_buf[cur_o] = cd_k.r; new_buf[cur_o + 1] = cd_k.g; new_buf[cur_o + 2] = cd_k.b; new_buf[cur_o + 3] = cd_k.a
				new_mm.buffer = new_buf

				mmi.multimesh = new_mm
				if mmi.name.begins_with("Macro"):
					_recompute_mmi_custom_aabb(mmi)

	if removed_total > 0:
		_mark_scene_dirty()
	print("TerrainWorldMapBaker: pruned %d foliage instances on painted dirt path." % removed_total)
	return removed_total


func _clear_path_mask_and_rebake() -> void:
	var w: int = maxi(resolution, 128)
	var blank := PackedByteArray()
	blank.resize(w * w)
	blank.fill(0)
	_save_path_mask(blank, w, w)
	_mask_bytes = blank
	_run_bake()


# ---------------------------------------------------------------------------
# Full World Map & 2-Height GI Probe Bake
# ---------------------------------------------------------------------------
func _run_bake(save_world_map: bool = true, save_gi_map: bool = bake_gi_with_world_map, save_refl_map: bool = bake_refl_with_world_map) -> void:
	if terrain_parent == null:
		push_warning("TerrainWorldMapBaker: assign Terrain Parent first.")
		return

	var chunks := _collect_chunks()
	if chunks.is_empty():
		push_warning("TerrainWorldMapBaker: no '%s*' chunks found." % chunk_prefix)
		return

	var w: int = maxi(resolution, 128)
	var h: int = w
	var total_px: int = w * h

	var bounds := _measure_world_bounds(chunks)
	var min_x: float = bounds.position.x
	var min_z: float = bounds.position.z
	var world_w: float = maxf(bounds.size.x, 1.0)
	var world_d: float = maxf(bounds.size.z, 1.0)
	var inv_sx: float = float(w) / world_w
	var inv_sz: float = float(h) / world_d
	var avg_inv_s: float = (inv_sx + inv_sz) * 0.5

	print("TerrainWorldMapBaker: baking %dx%d across X=[%.1f, %.1f] Z=[%.1f, %.1f]..." % [
		w, h, min_x, min_x + world_w, min_z, min_z + world_d])

	var height_grid := PackedFloat32Array()
	height_grid.resize(total_px)
	height_grid.fill(NAN)

	var dummy_s := PackedFloat32Array()
	dummy_s.resize(total_px)
	dummy_s.fill(0.0)

	for chunk in chunks:
		if chunk.mesh == null:
			continue
		var faces := chunk.mesh.get_faces()
		var xf := chunk.global_transform
		var i := 0
		while i + 2 < faces.size():
			var p0 := xf * faces[i]
			var p1 := xf * faces[i + 1]
			var p2 := xf * faces[i + 2]
			i += 3
			_rasterize_triangle(height_grid, dummy_s, w, h, min_x, min_z, inv_sx, inv_sz, p0, p1, p2, 0.0)

	_fill_height_nans(height_grid, dummy_s, w, h)

	var h_blur := _box_blur(_box_blur(height_grid, w, h, 16), w, h, 16)
	var ao_valley := PackedFloat32Array()
	ao_valley.resize(total_px)
	for i in total_px:
		var conc := maxf(0.0, h_blur[i] - height_grid[i])
		ao_valley[i] = 1.0 - clampf(conc * 0.08, 0.0, valley_ao_strength)
	ao_valley = _box_blur(ao_valley, w, h, 6)

	var ao_static := PackedFloat32Array()
	ao_static.resize(total_px)
	ao_static.fill(1.0)

	var canopy_ao := PackedFloat32Array()
	canopy_ao.resize(total_px)
	canopy_ao.fill(1.0)

	var prop_wear := PackedFloat32Array()
	prop_wear.resize(total_px)
	prop_wear.fill(0.0)

	var grass_density := PackedFloat32Array()
	grass_density.resize(total_px)
	grass_density.fill(0.0)

	var gi_trees: Array[Dictionary] = []
	var gi_small_props: Array[Dictionary] = []
	var gi_grass_pts := PackedVector3Array()

	var need_gi_or_refl: bool = save_gi_map or save_refl_map
	var pal_img: Image = _load_palette_image() if need_gi_or_refl else null
	var variant_cache := {}
	var tree_count := 0
	var grass_count := 0

	for mmi in _collect_foliage_mmis(chunks):
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null or mm.instance_count <= 0:
			continue

		var raw_tag: Variant = mmi.get_meta(&"scatter_tag", &"")
		var scatter_tag: StringName = raw_tag if raw_tag is StringName else StringName(str(raw_tag))
		var is_grass: bool = (scatter_tag == GRASS_TAG or mmi.name.begins_with("ChunkGrass") or mmi.name.begins_with("MacroGrass"))
		var is_tree: bool = (scatter_tag == TREE_TAG or mmi.name.begins_with("ChunkTree_") or mmi.name.begins_with("MacroTree_"))
		if not is_grass and not is_tree:
			continue

		var mmi_xf := mmi.global_transform
		var mm_buf := mm.buffer
		var mm_stride := _mm_stride(mm, mm_buf)
		if is_grass:
			if (include_grass_ao and save_world_map) or save_refl_map:
				for idx in mm.instance_count:
					var mw := mmi_xf * _mm_get_transform(mm, mm_buf, mm_stride, idx)
					var sc := mw.basis.x.length()
					if include_grass_ao and save_world_map:
						_stamp_radial(grass_density, w, h, min_x, min_z, inv_sx, inv_sz, avg_inv_s,
							mw.origin.x, mw.origin.z, 1.45 * sc, 2.6, 2.0, 2)
					if save_refl_map:
						gi_grass_pts.append(Vector3(mw.origin.x, mw.origin.y + 0.65 * mw.basis.y.length(), mw.origin.z))
					grass_count += 1
			continue

		var mesh_res := mm.mesh
		var cache_key := mesh_res.resource_path if mesh_res.resource_path != "" else str(mesh_res.get_instance_id())
		if not variant_cache.has(cache_key):
			variant_cache[cache_key] = _analyze_variant(mesh_res, pal_img)
		var prof: Dictionary = variant_cache[cache_key]
		var kind: String = prof["kind"]

		for idx in mm.instance_count:
			var mw := mmi_xf * _mm_get_transform(mm, mm_buf, mm_stride, idx)
			var sc := mw.basis.x.length()
			var sc_y := mw.basis.y.length()
			if kind == "tree":
				var t_pos := mw * Vector3(float(prof["tcx"]), 0.0, float(prof["tcz"]))
				var c_pos := mw * Vector3(float(prof["ccx"]), 0.0, float(prof["ccz"]))
				if save_world_map:
					_stamp_radial(ao_static, w, h, min_x, min_z, inv_sx, inv_sz, avg_inv_s,
						t_pos.x, t_pos.z, float(prof["tr"]) * sc * 2.40, tree_trunk_ao, 2.0, 0)
					_stamp_radial(prop_wear, w, h, min_x, min_z, inv_sx, inv_sz, avg_inv_s,
						t_pos.x, t_pos.z, float(prof["tr"]) * sc * 1.9, 0.42, 1.8, 1)
					_stamp_radial(canopy_ao, w, h, min_x, min_z, inv_sx, inv_sz, avg_inv_s,
						c_pos.x, c_pos.z, float(prof["cr"]) * sc * 1.65, tree_canopy_ao, 1.85, 0)
				if need_gi_or_refl:
					gi_trees.append({
						"tx": t_pos.x, "tz": t_pos.z, "tr": float(prof["tr"]) * sc,
						"cx": c_pos.x, "cz": c_pos.z, "cr": float(prof["cr"]) * sc,
						"by": mw.origin.y + float(prof["can_y0"]) * sc_y,
						"ty": mw.origin.y + float(prof["can_y1"]) * sc_y,
						"oy": mw.origin.y,
						"can_col": prof.get("can_col", Color(0.08, 0.20, 0.05)),
						"tr_col": prof.get("tr_col", Color(0.09, 0.055, 0.03)),
					})
			elif kind == "stone" or kind == "bush" or kind == "flower":
				var is_bush: bool = (kind == "bush")
				var is_flower: bool = (kind == "flower")
				if save_world_map:
					var ao_d: float = flower_ao if is_flower else (bush_ao if is_bush else stone_ao)
					var dr_d: float = 0.16 if is_flower else (0.28 if is_bush else 0.30)
					var fall: float = (0.40 if is_flower else (0.90 if is_bush else 0.65)) * maxf(0.7, sc)
					var dfall: float = (0.40 if is_flower else (0.78 if is_bush else 0.64)) * maxf(0.7, sc)
					_stamp_sdf_kernel(ao_static, prop_wear, w, h, min_x, min_z, inv_sx, inv_sz,
						mw, prof, ao_d, dr_d, fall, dfall)
				if need_gi_or_refl and not is_flower:
					gi_small_props.append({
						"x": mw.origin.x, "z": mw.origin.z,
						"r": float(prof.get("rad", 1.2)) * sc,
						"oy": mw.origin.y + float(prof.get("ymin", 0.0)) * sc_y,
						"ty": mw.origin.y + float(prof.get("ymax", 1.2)) * sc_y,
						"is_bush": is_bush,
						"col": prof.get("col", Color(0.10, 0.22, 0.06) if is_bush else Color(0.14, 0.14, 0.15)),
					})
			else:
				if save_world_map:
					_stamp_radial(ao_static, w, h, min_x, min_z, inv_sx, inv_sz, avg_inv_s,
						mw.origin.x, mw.origin.z, 0.45 * sc, flower_ao * 0.6, 1.6, 0)
			tree_count += 1

	var obs_boxes := _collect_obstacle_world_boxes()
	if save_world_map:
		for ob in obs_boxes:
			_stamp_oriented_box(ao_static, prop_wear, w, h, min_x, min_z, inv_sx, inv_sz,
				ob["xform"], ob["half_extents"], house_ao, 0.56, 2.4, 1.6)

		if include_grass_ao and grass_count > 0:
			grass_density = _box_blur(grass_density, w, h, 4)

	var path_mask := _load_or_create_path_mask(w, h)
	if save_world_map:
		var fbm_tuft := _build_noise(128.0 / world_w, random_seed + 202)
		var fbm_micro := _build_noise(256.0 / world_w, random_seed + 303)

		var rgba := PackedByteArray()
		rgba.resize(total_px * 4)
		var min_ao: float = 18.0 / 255.0

		for py in h:
			var wz := min_z + (float(py) + 0.5) / inv_sz
			var row := py * w
			for px in w:
				var wx := min_x + (float(px) + 0.5) / inv_sx
				var idx := row + px

				var gd := grass_density[idx]
				var ao_g := 1.0 - grass_ao_strength * (1.0 - exp(-0.92 * gd))

				var n2 := fbm_tuft.get_noise_2d(wx, wz) * 0.5 + 0.5
				var n3 := fbm_micro.get_noise_2d(wx, wz) * 0.5 + 0.5
				var edge_n := clampf(0.65 * n2 + 0.35 * n3, 0.0, 1.0)
				var peb := fposmod(sin(float(px) * 19.73 + float(py) * 43.17) * 9143.3, 1.0)
				var grit := clampf(0.42 * n2 + 0.34 * n3 + 0.24 * peb, 0.0, 1.0)

				var pm := float(path_mask[idx]) / 255.0
				var macro_wear := fbm_tuft.get_noise_2d(wx * 0.42 + 17.3, wz * 0.42 - 9.1) * 0.5 + 0.5
				var micro_crack := fbm_micro.get_noise_2d(wx * 1.15 - 5.4, wz * 1.15 + 12.8) * 0.5 + 0.5
				var patch_break := clampf(macro_wear * 0.65 + micro_crack * 0.35, 0.0, 1.0)
				var center_gap := smoothstep(0.26, 0.72, patch_break + pm * 0.32 - 0.14)
				var p_mod := clampf(pm * lerpf(0.42, 1.0, center_gap) + (edge_n - 0.5) * path_edge_breakup * smoothstep(0.02, 0.45, pm) * (1.0 - smoothstep(0.68, 0.98, pm)), 0.0, 1.0)
				var dirt_core := smoothstep(0.36, 0.80, p_mod)
				var verge := clampf(maxf(maxf(smoothstep(0.08, 0.48, p_mod) * (1.0 - dirt_core * 0.55), pm * 0.45 * (1.0 - dirt_core)), prop_wear[idx]), 0.0, 1.0)

				var can := maxf(canopy_ao[idx], 0.28)
				var ao := clampf(ao_static[idx] * can * ao_g * ao_valley[idx], min_ao, 1.0)

				var h1: float = fposmod(sin(float(px) * 12.9898 + float(py) * 78.233) * 43758.5453, 1.0)
				var h2: float = fposmod(sin(float(px + 19) * 39.3468 + float(py + 31) * 11.135) * 24634.6345, 1.0)
				var td: float = (h1 + h2 - 1.0) * 0.75

				var b := idx * 4
				rgba[b] = clampi(int(dirt_core * 255.0 + td + 0.5), 0, 255)
				rgba[b + 1] = clampi(int(verge * 255.0 + td + 0.5), 0, 255)
				rgba[b + 2] = clampi(int(grit * 255.0 + td + 0.5), 0, 255)
				rgba[b + 3] = clampi(int(ao * 255.0 + td + 0.5), int(min_ao * 255.0), 255)

		var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, rgba)
		var abs_out := ProjectSettings.globalize_path(output_path)
		var err := img.save_png(abs_out)
		if err != OK:
			push_error("TerrainWorldMapBaker: failed to save %s (err=%d)" % [output_path, err])
			return

		print("TerrainWorldMapBaker: saved %s (%d props, %d grass tufts, %d static boxes)." % [
			output_path, tree_count, grass_count, obs_boxes.size()])

		_reimport_output_file(output_path)

		# Reset live paint caches so next stroke rebuilds grit/prop wear from the new bake
		_paint_w = w
		_paint_h = h
		_paint_min_x = min_x
		_paint_min_z = min_z
		_paint_world_w = world_w
		_paint_world_d = world_d
		_mask_bytes = path_mask
		_live_img = img
		_live_tex = null
		_live_grit_bytes.clear()
		_live_edge_noise_bytes.clear()
		_live_prop_wear_bytes.clear()
		_paint_session_active = false

		if apply_to_terrain_material:
			_apply_to_material(chunks, Vector2(min_x, min_z), Vector2(1.0 / world_w, 1.0 / world_d))

	if save_gi_map:
		_bake_gi_probe_map(height_grid, prop_wear, path_mask, w, h,
			min_x, min_z, world_w, world_d, gi_trees, gi_small_props, obs_boxes)

	if save_refl_map:
		_bake_reflection_map(height_grid, path_mask, w, h,
			min_x, min_z, world_w, world_d, gi_trees, gi_small_props, obs_boxes, gi_grass_pts, pal_img)

	_mark_scene_dirty()


# ---------------------------------------------------------------------------
# Path Mask Helpers
# ---------------------------------------------------------------------------
func _load_or_create_path_mask(w: int, h: int) -> PackedByteArray:
	var abs_mask := ProjectSettings.globalize_path(path_mask_path)
	var img := Image.new()
	if FileAccess.file_exists(abs_mask) and img.load(abs_mask) == OK:
		if img.get_width() != w or img.get_height() != h:
			img.resize(w, h, Image.INTERPOLATE_BILINEAR)
		if img.get_format() != Image.FORMAT_L8:
			img.convert(Image.FORMAT_L8)
		return img.get_data()
	var out := PackedByteArray()
	out.resize(w * h)
	out.fill(0)
	return out


func _save_path_mask(bytes: PackedByteArray, w: int, h: int) -> void:
	var img := Image.create_from_data(w, h, false, Image.FORMAT_L8, bytes)
	var abs_mask := ProjectSettings.globalize_path(path_mask_path)
	var err := img.save_png(abs_mask)
	if err != OK:
		push_warning("TerrainWorldMapBaker: failed saving %s (err=%d)" % [path_mask_path, err])


func _stamp_path_mask_disk(mask: PackedByteArray, w: int, h: int, min_x: float, min_z: float,
		inv_sx: float, inv_sz: float, wx: float, wz: float, inner_r: float, outer_r: float) -> void:
	var avg_s: float = (inv_sx + inv_sz) * 0.5
	var u: float = (wx - min_x) * inv_sx - 0.5
	var v: float = (wz - min_z) * inv_sz - 0.5
	var rp: float = outer_r * avg_s
	var rp2: float = rp * rp
	var ri: float = inner_r * avg_s
	var x0: int = maxi(0, floori(u - rp))
	var x1: int = mini(w - 1, ceili(u + rp))
	var y0: int = maxi(0, floori(v - rp))
	var y1: int = mini(h - 1, ceili(v + rp))
	var span: float = maxf(rp - ri, 0.001)
	for py in range(y0, y1 + 1):
		var dy: float = float(py) - v
		var dy2: float = dy * dy
		var row: int = py * w
		for px in range(x0, x1 + 1):
			var dx: float = float(px) - u
			var d2: float = dx * dx + dy2
			if d2 >= rp2:
				continue
			var d: float = sqrt(d2)
			var val: float = 1.0 if d <= ri else (1.0 - smoothstep(ri, ri + span, d))
			var iv: int = clampi(int(val * 255.0 + 0.5), 0, 255)
			var idx: int = row + px
			if iv > mask[idx]:
				mask[idx] = iv


func _collect_path3d_nodes() -> Array[Path3D]:
	var out: Array[Path3D] = []
	for child in get_children():
		if child is Path3D:
			out.append(child as Path3D)
	return out


func _raycast_ground_y(wx: float, wz: float) -> float:
	if not is_inside_tree():
		return global_position.y
	var ss := get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	for _attempt in 8:
		var q := PhysicsRayQueryParameters3D.create(Vector3(wx, 120.0, wz), Vector3(wx, -80.0, wz))
		q.collide_with_areas = false
		q.collide_with_bodies = true
		q.exclude = exclude
		var hit := ss.intersect_ray(q)
		if hit.is_empty():
			break
		var col := hit.get("collider") as Node
		if _is_terrain_node(col):
			var pos: Vector3 = hit["position"]
			return pos.y
		var rid_val: Variant = hit.get("rid")
		if rid_val is RID:
			exclude.append(rid_val as RID)
		else:
			break
	return global_position.y


func _is_terrain_node(n: Node) -> bool:
	var cur := n
	while cur != null:
		if cur.name.begins_with(chunk_prefix):
			return true
		if cur == terrain_parent:
			return false
		cur = cur.get_parent()
	return false


func _reimport_output_file(res_path: String) -> void:
	if Engine.is_editor_hint() and Engine.has_singleton("EditorInterface"):
		var ei: Object = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("get_resource_filesystem"):
			var efs: Object = ei.call("get_resource_filesystem")
			if efs:
				if efs.has_method("update_file"):
					efs.call("update_file", res_path)
				if efs.has_method("reimport_files"):
					efs.call("reimport_files", PackedStringArray([res_path]))
				elif efs.has_method("scan"):
					efs.call("scan")


func _mark_scene_dirty() -> void:
	if Engine.is_editor_hint() and Engine.has_singleton("EditorInterface"):
		var ei: Object = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("mark_scene_as_unsaved"):
			ei.call("mark_scene_as_unsaved")


func _select_node_in_editor(n: Node) -> void:
	if Engine.is_editor_hint() and Engine.has_singleton("EditorInterface"):
		var ei: Object = Engine.get_singleton("EditorInterface")
		if ei and ei.has_method("get_selection"):
			var sel: Object = ei.call("get_selection")
			if sel:
				sel.call("clear")
				sel.call("add_node", n)


func _mm_stride(mm: MultiMesh, buf: PackedFloat32Array) -> int:
	if mm == null or mm.instance_count <= 0 or buf.is_empty():
		return 0
	if mm.transform_format != MultiMesh.TRANSFORM_3D:
		return 0
	var expected: int = 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
	if buf.size() == mm.instance_count * expected:
		return expected
	return 0


func _mm_get_transform(mm: MultiMesh, buf: PackedFloat32Array, stride: int, idx: int) -> Transform3D:
	var t := mm.get_instance_transform(idx)
	if t != Transform3D.IDENTITY or stride < 12:
		return t
	var o: int = idx * stride
	if o + 11 >= buf.size():
		return t
	return Transform3D(
		Basis(
			Vector3(buf[o], buf[o + 4], buf[o + 8]),
			Vector3(buf[o + 1], buf[o + 5], buf[o + 9]),
			Vector3(buf[o + 2], buf[o + 6], buf[o + 10])
		),
		Vector3(buf[o + 3], buf[o + 7], buf[o + 11])
	)


func _scene_root() -> Node:
	if not is_inside_tree():
		return null
	if Engine.is_editor_hint():
		return get_tree().edited_scene_root
	var cs := get_tree().current_scene
	return cs if cs != null else get_parent()


# ---------------------------------------------------------------------------
# Internal Baker Helpers
# ---------------------------------------------------------------------------
func _build_noise(freq: float, seed_val: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
	n.seed = seed_val
	n.frequency = freq
	return n


func _collect_chunks() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if terrain_parent == null and get_parent() != null:
		terrain_parent = get_parent().get_node_or_null("terrain12x12") as Node3D
	if terrain_parent:
		for child in terrain_parent.get_children():
			if child is MeshInstance3D and child.name.begins_with(chunk_prefix):
				out.append(child)
	return out


func _measure_world_bounds(chunks: Array[MeshInstance3D]) -> AABB:
	var b := AABB()
	var has := false
	for chunk in chunks:
		var cb := chunk.global_transform * chunk.get_aabb()
		if not has:
			b = cb
			has = true
		else:
			b = b.merge(cb)
	return b


func _rasterize_triangle(h_grid: PackedFloat32Array, s_grid: PackedFloat32Array,
		w: int, h: int, min_x: float, min_z: float, inv_sx: float, inv_sz: float,
		p0: Vector3, p1: Vector3, p2: Vector3, slope_deg: float) -> void:
	var u0 := (p0.x - min_x) * inv_sx - 0.5
	var v0 := (p0.z - min_z) * inv_sz - 0.5
	var u1 := (p1.x - min_x) * inv_sx - 0.5
	var v1 := (p1.z - min_z) * inv_sz - 0.5
	var u2 := (p2.x - min_x) * inv_sx - 0.5
	var v2 := (p2.z - min_z) * inv_sz - 0.5
	var denom := (v1 - v2) * (u0 - u2) + (u2 - u1) * (v0 - v2)
	if absf(denom) < 1e-6:
		return
	var inv_d := 1.0 / denom
	var x0 := maxi(0, floori(minf(u0, minf(u1, u2))))
	var x1 := mini(w - 1, ceili(maxf(u0, maxf(u1, u2))))
	var y0 := maxi(0, floori(minf(v0, minf(v1, v2))))
	var y1 := mini(h - 1, ceili(maxf(v0, maxf(v1, v2))))
	for py in range(y0, y1 + 1):
		var dy := float(py) - v2
		var row := py * w
		var a0 := (u2 - u1) * dy * inv_d
		var b0 := (v1 - v2) * inv_d
		var a1 := (u0 - u2) * dy * inv_d
		var b1 := (v2 - v0) * inv_d
		for px in range(x0, x1 + 1):
			var dx := float(px) - u2
			var w0 := b0 * dx + a0
			if w0 < -0.025:
				continue
			var w1 := b1 * dx + a1
			if w1 < -0.025:
				continue
			var w2 := 1.0 - w0 - w1
			if w2 < -0.025:
				continue
			var idx := row + px
			h_grid[idx] = w0 * p0.y + w1 * p1.y + w2 * p2.y
			s_grid[idx] = slope_deg


func _fill_height_nans(h_grid: PackedFloat32Array, s_grid: PackedFloat32Array, w: int, h: int) -> void:
	for _pass in 4:
		for py in h:
			var row := py * w
			for px in w:
				var idx := row + px
				if is_nan(h_grid[idx]):
					var neighbors := PackedInt32Array([
						idx - 1 if px > 0 else -1,
						idx + 1 if px < w - 1 else -1,
						idx - w if py > 0 else -1,
						idx + w if py < h - 1 else -1,
					])
					for nidx in neighbors:
						if nidx >= 0 and not is_nan(h_grid[nidx]):
							h_grid[idx] = h_grid[nidx]
							s_grid[idx] = s_grid[nidx]
							break
	for i in h_grid.size():
		if is_nan(h_grid[i]):
			h_grid[i] = 0.0


func _box_blur(arr: PackedFloat32Array, w: int, h: int, radius: int) -> PackedFloat32Array:
	var k := 2 * radius + 1
	var inv_k := 1.0 / float(k)
	var tmp := PackedFloat32Array()
	tmp.resize(w * h)
	var out := PackedFloat32Array()
	out.resize(w * h)

	for y in h:
		var off := y * w
		var s: float = arr[off] * float(radius)
		for r in mini(w, radius + 1):
			s += arr[off + r]
		if radius + 1 > w:
			s += arr[off + w - 1] * float(radius + 1 - w)
		for x in w:
			tmp[off + x] = s * inv_k
			var xr := mini(x + radius + 1, w - 1)
			var xl := maxi(x - radius, 0)
			s += arr[off + xr] - arr[off + xl]

	for x in w:
		var s: float = tmp[x] * float(radius)
		for r in mini(h, radius + 1):
			s += tmp[r * w + x]
		if radius + 1 > h:
			s += tmp[(h - 1) * w + x] * float(radius + 1 - h)
		for y in h:
			out[y * w + x] = s * inv_k
			var yr := mini(y + radius + 1, h - 1)
			var yl := maxi(y - radius, 0)
			s += tmp[yr * w + x] - tmp[yl * w + x]

	return out


func _analyze_variant(mesh: Mesh, pal_img: Image = null) -> Dictionary:
	var p := mesh.resource_path.to_lower()
	var aabb := mesh.get_aabb()
	var faces := mesh.get_faces()
	var ymin := aabb.position.y
	var ymax := aabb.end.y

	if "flower" in p or aabb.size.y < 0.35:
		var fd := _build_mesh_sdf_kernel(faces, -1.0, 56, 0.65, "flower")
		fd["ymin"] = ymin
		fd["ymax"] = ymax
		fd["rad"] = maxf(aabb.size.x, aabb.size.z) * 0.5
		if pal_img != null:
			var fc := _analyze_mesh_palette_colors(mesh, ymin, ymax, ymin, false, pal_img)
			fd["col"] = fc.get("col", Color(0.16, 0.24, 0.08))
		return fd

	if "stone" in p or "rock" in p or "bush" in p or aabb.size.y < 4.5:
		var is_bush := "bush" in p
		var sd := _build_mesh_sdf_kernel(faces, 1.8 if is_bush else -1.0, 48, 1.40 if is_bush else 1.25, "bush" if is_bush else "stone")
		sd["ymin"] = ymin
		sd["ymax"] = ymax
		sd["rad"] = maxf(aabb.size.x, aabb.size.z) * 0.5
		if pal_img != null:
			var sc_cols := _analyze_mesh_palette_colors(mesh, ymin, ymax, ymin, false, pal_img)
			sd["col"] = sc_cols.get("col", Color(0.10, 0.22, 0.06) if is_bush else Color(0.14, 0.14, 0.15))
		return sd

	var trunk_pts: Array[Vector2] = []
	var canopy_pts: Array[Vector2] = []
	var trunk_sum := Vector2.ZERO
	var canopy_sum := Vector2.ZERO
	var canopy_cut := ymin + (ymax - ymin) * 0.30

	for v in faces:
		var xz := Vector2(v.x, v.z)
		if v.y <= ymin + 1.4:
			trunk_pts.append(xz)
			trunk_sum += xz
		if v.y >= canopy_cut:
			canopy_pts.append(xz)
			canopy_sum += xz

	var t_cent := trunk_sum / float(maxi(trunk_pts.size(), 1))
	var tr_arr := PackedFloat32Array()
	for pt in trunk_pts:
		tr_arr.append(pt.distance_to(t_cent))
	tr_arr.sort()
	var tr := tr_arr[int(0.90 * float(maxi(tr_arr.size() - 1, 0)))] if tr_arr.size() > 0 else 0.9

	var c_cent := canopy_sum / float(maxi(canopy_pts.size(), 1))
	var cr_arr := PackedFloat32Array()
	for pt in canopy_pts:
		cr_arr.append(pt.distance_to(c_cent))
	cr_arr.sort()
	var cr := cr_arr[int(0.92 * float(maxi(cr_arr.size() - 1, 0)))] if cr_arr.size() > 0 else 2.5

	var res := {
		"kind": "tree",
		"tcx": t_cent.x, "tcz": t_cent.y, "tr": maxf(tr, 0.7),
		"ccx": c_cent.x, "ccz": c_cent.y, "cr": maxf(cr, 1.8),
		"can_y0": canopy_cut, "can_y1": ymax,
	}
	if pal_img != null:
		var tc := _analyze_mesh_palette_colors(mesh, ymin, ymax, canopy_cut, true, pal_img)
		res["can_col"] = tc.get("can_col", Color(0.08, 0.20, 0.05))
		res["tr_col"] = tc.get("tr_col", Color(0.09, 0.055, 0.03))
	return res


func _build_mesh_sdf_kernel(faces: PackedVector3Array, max_y: float, res: int, pad: float, kind: String) -> Dictionary:
	var ymin := INF
	for v in faces:
		ymin = minf(ymin, v.y)
	var cutoff := ymin + max_y if max_y > 0.0 else INF

	var minx := INF
	var maxx := -INF
	var minz := INF
	var maxz := -INF
	var has := false
	for v in faces:
		if v.y <= cutoff:
			minx = minf(minx, v.x); maxx = maxf(maxx, v.x)
			minz = minf(minz, v.z); maxz = maxf(maxz, v.z)
			has = true
	if not has:
		return {"kind": "flower"}
	minx -= pad; maxx += pad; minz -= pad; maxz += pad

	var dx_g := (maxx - minx) / float(res - 1)
	var dz_g := (maxz - minz) / float(res - 1)
	var d2 := PackedFloat32Array()
	d2.resize(res * res)
	d2.fill(1e9)

	var i := 0
	while i + 2 < faces.size():
		var va := faces[i]; var vb := faces[i + 1]; var vc := faces[i + 2]
		i += 3
		if va.y > cutoff and vb.y > cutoff and vc.y > cutoff:
			continue
		var ax := va.x; var az := va.z
		var bx := vb.x; var bz := vb.z
		var cx := vc.x; var cz := vc.z
		var denom := (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)
		var px0 := maxi(0, int((minf(ax, minf(bx, cx)) - pad - minx) / dx_g))
		var px1 := mini(res - 1, int((maxf(ax, maxf(bx, cx)) + pad - minx) / dx_g) + 1)
		var pz0 := maxi(0, int((minf(az, minf(bz, cz)) - pad - minz) / dz_g))
		var pz1 := mini(res - 1, int((maxf(az, maxf(bz, cz)) + pad - minz) / dz_g) + 1)
		for iz in range(pz0, pz1 + 1):
			var pz := minz + float(iz) * dz_g
			var row := iz * res
			for ix in range(px0, px1 + 1):
				var px := minx + float(ix) * dx_g
				var idx := row + ix
				if absf(denom) > 1e-6:
					var w0 := ((bz - cz) * (px - cx) + (cx - bx) * (pz - cz)) / denom
					var w1 := ((cz - az) * (px - cx) + (ax - cx) * (pz - cz)) / denom
					var w2 := 1.0 - w0 - w1
					if w0 >= 0.0 and w1 >= 0.0 and w2 >= 0.0:
						d2[idx] = 0.0
						continue
				var md := minf(
					_point_seg_dist2(px, pz, ax, az, bx, bz),
					minf(_point_seg_dist2(px, pz, bx, bz, cx, cz), _point_seg_dist2(px, pz, cx, cz, ax, az))
				)
				if md < d2[idx]:
					d2[idx] = md

	var dist := PackedFloat32Array()
	dist.resize(res * res)
	for j in dist.size():
		dist[j] = sqrt(d2[j])

	return {
		"kind": kind, "dist": dist, "res": res,
		"minx": minx, "maxx": maxx, "minz": minz, "maxz": maxz,
	}


func _point_seg_dist2(px: float, pz: float, ax: float, az: float, bx: float, bz: float) -> float:
	var ex := bx - ax
	var ez := bz - az
	var el2 := ex * ex + ez * ez
	if el2 < 1e-8:
		var dx0 := px - ax
		var dz0 := pz - az
		return dx0 * dx0 + dz0 * dz0
	var t := clampf(((px - ax) * ex + (pz - az) * ez) / el2, 0.0, 1.0)
	var dx := px - (ax + t * ex)
	var dz := pz - (az + t * ez)
	return dx * dx + dz * dz


func _stamp_radial(target: PackedFloat32Array, w: int, h: int,
		min_x: float, min_z: float, inv_sx: float, inv_sz: float, avg_inv_s: float,
		wx: float, wz: float, radius: float, depth: float, power: float, mode: int) -> void:
	if radius <= 0.01:
		return
	var u := (wx - min_x) * inv_sx - 0.5
	var v := (wz - min_z) * inv_sz - 0.5
	var rp := radius * avg_inv_s
	var rp2 := rp * rp
	var inv_rp := 1.0 / rp
	var x0 := maxi(0, floori(u - rp))
	var x1 := mini(w - 1, ceili(u + rp))
	var y0 := maxi(0, floori(v - rp))
	var y1 := mini(h - 1, ceili(v + rp))
	for py in range(y0, y1 + 1):
		var dy := float(py) - v
		var dy2 := dy * dy
		var row := py * w
		for px in range(x0, x1 + 1):
			var dx := float(px) - u
			var d2 := dx * dx + dy2
			if d2 >= rp2:
				continue
			var t := 1.0 - sqrt(d2) * inv_rp
			var wt := t * t if power == 2.0 else pow(t, power)
			var idx := row + px
			if mode == 0:
				target[idx] *= (1.0 - depth * wt)
			elif mode == 1:
				var dv := depth * wt
				if dv > target[idx]:
					target[idx] = dv
			else:
				target[idx] += depth * wt


func _stamp_sdf_kernel(ao_target: PackedFloat32Array, dirt_target: PackedFloat32Array,
		w: int, h: int, min_x: float, min_z: float, inv_sx: float, inv_sz: float,
		mw: Transform3D, kernel: Dictionary, ao_depth: float, dirt_depth: float,
		ao_falloff_m: float, dirt_falloff_m: float) -> void:
	var dist: PackedFloat32Array = kernel["dist"]
	var res: int = kernel["res"]
	var k_minx: float = kernel["minx"]
	var k_maxx: float = kernel["maxx"]
	var k_minz: float = kernel["minz"]
	var k_maxz: float = kernel["maxz"]

	var corners := [
		mw * Vector3(k_minx, 0.0, k_minz),
		mw * Vector3(k_maxx, 0.0, k_minz),
		mw * Vector3(k_minx, 0.0, k_maxz),
		mw * Vector3(k_maxx, 0.0, k_maxz),
	]
	var wx0 := INF; var wx1 := -INF
	var wz0 := INF; var wz1 := -INF
	for c in corners:
		wx0 = minf(wx0, c.x); wx1 = maxf(wx1, c.x)
		wz0 = minf(wz0, c.z); wz1 = maxf(wz1, c.z)

	var x0 := maxi(0, floori((wx0 - min_x) * inv_sx - 0.5))
	var x1 := mini(w - 1, ceili((wx1 - min_x) * inv_sx - 0.5))
	var y0 := maxi(0, floori((wz0 - min_z) * inv_sz - 0.5))
	var y1 := mini(h - 1, ceili((wz1 - min_z) * inv_sz - 0.5))
	if x1 < x0 or y1 < y0:
		return

	var a00 := mw.basis.x.x; var a01 := mw.basis.z.x
	var a10 := mw.basis.x.z; var a11 := mw.basis.z.z
	var det := a00 * a11 - a01 * a10
	if absf(det) < 1e-8:
		return
	var inv_det := 1.0 / det
	var ia00 := a11 * inv_det; var ia01 := -a01 * inv_det
	var ia10 := -a10 * inv_det; var ia11 := a00 * inv_det
	var ox := mw.origin.x; var oz := mw.origin.z
	var sx := mw.basis.x.length()
	var inv_span_x := float(res - 1) / (k_maxx - k_minx)
	var inv_span_z := float(res - 1) / (k_maxz - k_minz)
	var inv_ao := 1.0 / ao_falloff_m
	var inv_dr := 1.0 / dirt_falloff_m

	for py in range(y0, y1 + 1):
		var wz := min_z + (float(py) + 0.5) / inv_sz
		var dz := wz - oz
		var row := py * w
		for px in range(x0, x1 + 1):
			var wx := min_x + (float(px) + 0.5) / inv_sx
			var dx := wx - ox
			var lx := ia00 * dx + ia01 * dz
			var lz := ia10 * dx + ia11 * dz
			var fx := (lx - k_minx) * inv_span_x
			var fz := (lz - k_minz) * inv_span_z
			if fx < 0.0 or fx >= float(res) - 1.001 or fz < 0.0 or fz >= float(res) - 1.001:
				continue
			var ix := int(fx); var iz := int(fz)
			var tx := fx - float(ix); var tz := fz - float(iz)
			var kidx := iz * res + ix
			var d_local := (
				dist[kidx] * (1.0 - tx) * (1.0 - tz) +
				dist[kidx + 1] * tx * (1.0 - tz) +
				dist[kidx + res] * (1.0 - tx) * tz +
				dist[kidx + res + 1] * tx * tz
			) * sx
			var idx := row + px
			var t_ao := 1.0 - d_local * inv_ao
			if t_ao > 0.0:
				var st := t_ao * t_ao * (3.0 - 2.0 * t_ao)
				ao_target[idx] *= (1.0 - ao_depth * pow(st, 1.35))
			var t_dr := 1.0 - d_local * inv_dr
			if t_dr > 0.0:
				var sd := t_dr * t_dr * (3.0 - 2.0 * t_dr)
				var dv := dirt_depth * sd
				if dv > dirt_target[idx]:
					dirt_target[idx] = dv


func _collect_obstacle_world_boxes() -> Array[Dictionary]:
	var boxes: Array[Dictionary] = []
	var root := _scene_root()
	if root:
		_scan_obstacles(root, root, boxes)
	return boxes


func _scan_obstacles(node: Node, root: Node, out: Array[Dictionary]) -> void:
	if node == self or node == terrain_parent:
		return
	if terrain_parent != null and node.is_ancestor_of(terrain_parent) and node != root:
		return
	if node != root and _is_obstacle_node(node):
		_gather_mesh_boxes(node, out)
		return
	for child in node.get_children():
		if not _is_non_obstacle_mmi(child):
			_scan_obstacles(child, root, out)


func _is_obstacle_node(n: Node) -> bool:
	for g in obstacle_groups:
		if g != "" and n.is_in_group(g):
			return true
	for p in obstacle_name_prefixes:
		if p != "" and n.name.begins_with(p):
			return true
	return false


func _is_non_obstacle_mmi(node: Node) -> bool:
	if not (node is MultiMeshInstance3D):
		return false
	var tag: Variant = node.get_meta(&"scatter_tag", &"")
	if tag == &"chunk_tree" or tag == &"chunk_grass" or tag == &"spawned_stick":
		return true
	var n: String = node.name
	return n.begins_with("MacroGrass_") or n.begins_with("SubGrass_") or n.begins_with("MacroTree_") or n.begins_with("SubTree_") or n.begins_with("ChunkTree_") or n.begins_with("ChunkGrass") or n.begins_with("GlobalStickMMI") or n.begins_with("GlobalFireflyMMI") or n.begins_with("_Weather") or n.begins_with("BirdFlock")


func _gather_mesh_boxes(node: Node, out: Array[Dictionary]) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		var gi := node as GeometryInstance3D
		var aabb := gi.get_aabb()
		if aabb.size == Vector3.ZERO and node is MultiMeshInstance3D:
			var mmi_box := node as MultiMeshInstance3D
			if mmi_box.custom_aabb.size != Vector3.ZERO:
				aabb = mmi_box.custom_aabb
			elif mmi_box.multimesh != null:
				aabb = mmi_box.multimesh.custom_aabb
				if aabb.size == Vector3.ZERO and mmi_box.multimesh.instance_count == 1 and mmi_box.multimesh.mesh != null:
					aabb = mmi_box.multimesh.mesh.get_aabb()
		if aabb.size.x > 0.05 and aabb.size.z > 0.05 and aabb.size.x < 200.0 and aabb.size.z < 200.0:
			var center_local := aabb.get_center()
			var xf := gi.global_transform
			xf.origin = xf * center_local
			var half_w := Vector2(
				xf.basis.x.length() * aabb.size.x * 0.5,
				xf.basis.z.length() * aabb.size.z * 0.5
			)
			var half_y := xf.basis.y.length() * aabb.size.y * 0.5
			var top_srgb := Color(0.76, 0.67, 0.50)
			var side_srgb := Color(0.54, 0.47, 0.39)
			var mat: Material = null
			if node is MeshInstance3D:
				var mi := node as MeshInstance3D
				mat = mi.material_override if mi.material_override != null else mi.get_active_material(0)
			else:
				var mmi := node as MultiMeshInstance3D
				if mmi.material_override != null:
					mat = mmi.material_override
				elif mmi.multimesh != null and mmi.multimesh.mesh != null and mmi.multimesh.mesh.get_surface_count() > 0:
					mat = mmi.multimesh.mesh.surface_get_material(0)
			if mat is ShaderMaterial:
				var sm := mat as ShaderMaterial
				var top_v: Variant = sm.get_shader_parameter("top_color")
				if top_v is Color:
					top_srgb = top_v as Color
				elif top_v is Vector3:
					var tv := top_v as Vector3
					top_srgb = Color(tv.x, tv.y, tv.z)
				var side_v: Variant = sm.get_shader_parameter("side_color")
				if side_v is Color:
					side_srgb = side_v as Color
				elif side_v is Vector3:
					var sv := side_v as Vector3
					side_srgb = Color(sv.x, sv.y, sv.z)
			var col_lin := side_srgb.srgb_to_linear() * 0.70 + top_srgb.srgb_to_linear() * 0.30
			out.append({
				"xform": xf,
				"half_extents": half_w,
				"y_min": xf.origin.y - half_y,
				"y_max": xf.origin.y + half_y,
				"col": col_lin,
			})
	for child in node.get_children():
		if not _is_non_obstacle_mmi(child):
			_gather_mesh_boxes(child, out)


func _stamp_oriented_box(ao_target: PackedFloat32Array, dirt_target: PackedFloat32Array,
		w: int, h: int, min_x: float, min_z: float, inv_sx: float, inv_sz: float,
		xf: Transform3D, half_ext: Vector2, ao_depth: float, dirt_depth: float,
		ao_fall_m: float, dirt_fall_m: float) -> void:
	var pad := maxf(ao_fall_m, dirt_fall_m) + 1.0
	var dir_x := Vector2(xf.basis.x.x, xf.basis.x.z).normalized()
	if dir_x.length_squared() < 0.01:
		dir_x = Vector2(1.0, 0.0)
	var dir_z := Vector2(xf.basis.z.x, xf.basis.z.z).normalized()
	if dir_z.length_squared() < 0.01:
		dir_z = Vector2(0.0, 1.0)
	var reach := absf(dir_x.x) * (half_ext.x + pad) + absf(dir_z.x) * (half_ext.y + pad)
	var reach_z := absf(dir_x.y) * (half_ext.x + pad) + absf(dir_z.y) * (half_ext.y + pad)

	var x0 := maxi(0, floori((xf.origin.x - reach - min_x) * inv_sx))
	var x1 := mini(w - 1, ceili((xf.origin.x + reach - min_x) * inv_sx))
	var y0 := maxi(0, floori((xf.origin.z - reach_z - min_z) * inv_sz))
	var y1 := mini(h - 1, ceili((xf.origin.z + reach_z - min_z) * inv_sz))
	for py in range(y0, y1 + 1):
		var wz := min_z + (float(py) + 0.5) / inv_sz
		var row := py * w
		for px in range(x0, x1 + 1):
			var wx := min_x + (float(px) + 0.5) / inv_sx
			var rel := Vector2(wx - xf.origin.x, wz - xf.origin.z)
			var dx := maxf(absf(rel.dot(dir_x)) - half_ext.x, 0.0)
			var dz := maxf(absf(rel.dot(dir_z)) - half_ext.y, 0.0)
			var d := sqrt(dx * dx + dz * dz)
			var idx := row + px
			if d < ao_fall_m:
				var t := 1.0 - d / ao_fall_m
				ao_target[idx] *= (1.0 - ao_depth * pow(t, 1.6))
			if d < dirt_fall_m:
				var dv := dirt_depth * pow(1.0 - d / dirt_fall_m, 1.25)
				if dv > dirt_target[idx]:
					dirt_target[idx] = dv


func _bind_material_texture(chunks: Array[MeshInstance3D], tex: Texture2D, wmin: Vector2, winv: Vector2) -> void:
	var seen_mats := {}
	for chunk in chunks:
		var mat := chunk.material_override
		if mat == null and chunk.mesh != null:
			mat = chunk.get_active_material(0)
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			var mid: int = sm.get_instance_id()
			if seen_mats.has(mid):
				continue
			seen_mats[mid] = true
			if tex != null:
				sm.set_shader_parameter("world_map", tex)
			sm.set_shader_parameter("world_map_min", wmin)
			sm.set_shader_parameter("world_map_inv_size", winv)


func _apply_to_material(chunks: Array[MeshInstance3D], wmin: Vector2, winv: Vector2) -> void:
	var tex: Texture2D = ResourceLoader.load(output_path, "Texture2D", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	_bind_material_texture(chunks, tex, wmin, winv)
	var seen_mats := {}
	for chunk in chunks:
		var mat := chunk.material_override
		if mat == null and chunk.mesh != null:
			mat = chunk.get_active_material(0)
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			var mid: int = sm.get_instance_id()
			if seen_mats.has(mid):
				continue
			seen_mats[mid] = true
			var defaults := {
				"ao_strength": 0.92,
				"ao_emission_weight": 0.88,
				"ao_shadow_tint": Vector3(0.16, 0.24, 0.28),
				"dirt_path_strength": 1.0,
				"dirt_tint": Color(0.42, 0.29, 0.17, 1.0),
				"verge_wear_strength": 0.78,
				"verge_tint": Color(0.25, 0.26, 0.13, 1.0),
				"dirt_grain_contrast": 0.42,
			}
			for kv in defaults:
				var cur: Variant = sm.get_shader_parameter(kv)
				var def_val: Variant = defaults[kv]
				if cur == null or (def_val is float and (cur is float or cur is int) and is_zero_approx(float(cur))):
					sm.set_shader_parameter(kv, def_val)


# ---------------------------------------------------------------------------
# 2-Height 2D-Matrix Baked GI Probe Map (RGBA8, zero-overhead vertex GI)
#   R = Ground sky visibility (terrain + gi_ground_height_m)
#   G = Upper canopy sky visibility (terrain + gi_upper_height_m)
#   B = Diffused bounce warmth (0=lush grass green .. 1=sunlit dirt/wood/rock)
#   A = Multi-bounce indirect sunlight intensity (clearings vs deep groves)
# ---------------------------------------------------------------------------
func _bake_gi_probe_map(height_src: PackedFloat32Array, _prop_wear_unused: PackedFloat32Array, path_mask: PackedByteArray,
		src_w: int, src_h: int, min_x: float, min_z: float, world_w: float, world_d: float,
		gi_trees: Array[Dictionary], gi_small_props: Array[Dictionary], obs_boxes: Array[Dictionary]) -> void:
	var gw: int = maxi(gi_resolution, 64)
	var gh: int = gw
	var gtot: int = gw * gh
	var inv_gx: float = float(gw) / world_w
	var inv_gz: float = float(gh) / world_d
	var cell_m_x: float = world_w / float(gw)
	var cell_m_z: float = world_d / float(gh)

	# 1. Downsample terrain heightfield & painted path mask to probe grid
	var gi_h := PackedFloat32Array()
	gi_h.resize(gtot)
	var gi_warmth := PackedFloat32Array()
	gi_warmth.resize(gtot)
	gi_warmth.fill(0.14) # Base meadow grass bounce warmth

	for py in gh:
		var sy: int = clampi(int((float(py) + 0.5) * float(src_h) / float(gh)), 0, src_h - 1)
		var grow: int = py * gw
		var srow: int = sy * src_w
		for px in gw:
			var sx: int = clampi(int((float(px) + 0.5) * float(src_w) / float(gw)), 0, src_w - 1)
			var gidx: int = grow + px
			var sidx: int = srow + sx
			gi_h[gidx] = height_src[sidx]
			var pm: float = float(path_mask[sidx]) / 255.0
			if pm > 0.01:
				var d_core: float = smoothstep(0.28, 0.72, pm)
				var v_wear: float = smoothstep(0.04, 0.45, pm) * 0.48
				gi_warmth[gidx] = clampf(0.14 + d_core * 0.80 + v_wear * (1.0 - d_core), 0.0, 1.0)

	# 2. Terrain hill/valley horizon sky visibility at both probe heights
	var vis_g := PackedFloat32Array()
	vis_g.resize(gtot)
	var vis_u := PackedFloat32Array()
	vis_u.resize(gtot)

	var dir_x := PackedFloat32Array([1.0, 0.7071, 0.0, -0.7071, -1.0, -0.7071, 0.0, 0.7071])
	var dir_z := PackedFloat32Array([0.0, 0.7071, 1.0, 0.7071, 0.0, -0.7071, -1.0, -0.7071])
	var ring_m := PackedFloat32Array([4.0, 11.0, 22.0])

	for py in gh:
		var grow: int = py * gw
		for px in gw:
			var idx: int = grow + px
			var h0: float = gi_h[idx]
			var py_g: float = h0 + gi_ground_height_m
			var py_u: float = h0 + gi_upper_height_m
			var sum_vg: float = 0.0
			var sum_vu: float = 0.0

			for d in 8:
				var dx: float = dir_x[d]
				var dz: float = dir_z[d]
				var max_sg: float = 0.0
				var max_su: float = 0.0
				for ri in 3:
					var dist_m: float = ring_m[ri]
					var sx: int = clampi(int(roundf(float(px) + dx * dist_m * inv_gx)), 0, gw - 1)
					var sz: int = clampi(int(roundf(float(py) + dz * dist_m * inv_gz)), 0, gh - 1)
					var nh: float = gi_h[sz * gw + sx]
					var dh_g: float = nh - py_g
					if dh_g > 0.05:
						var sg: float = dh_g / sqrt(dist_m * dist_m + dh_g * dh_g)
						if sg > max_sg:
							max_sg = sg
					var dh_u: float = nh - py_u
					if dh_u > 0.05:
						var su: float = dh_u / sqrt(dist_m * dist_m + dh_u * dh_u)
						if su > max_su:
							max_su = su
				sum_vg += (1.0 - max_sg * max_sg * 0.78)
				sum_vu += (1.0 - max_su * max_su * 0.78)

			vis_g[idx] = clampf(sum_vg * 0.125, 0.18, 1.0)
			vis_u[idx] = clampf(sum_vu * 0.125, 0.25, 1.0)

	# 3. 3D Tree Canopy & Trunk Occlusion at both ground (+0.85m) and upper (+6.5m) heights
	var occ_scale: float = clampf(gi_tree_canopy_occlusion, 0.15, 0.95)
	for tr in gi_trees:
		var cx: float = float(tr["cx"])
		var cz: float = float(tr["cz"])
		var cr: float = maxf(float(tr["cr"]), 1.2)
		var can_bot: float = float(tr["by"])
		var can_top: float = float(tr["ty"])
		var can_mid: float = (can_bot + can_top) * 0.5
		var can_span: float = maxf(can_top - can_bot, 0.8)
		var r_inf: float = cr * 2.15 + 2.4
		var r_inf2: float = r_inf * r_inf

		var x0: int = maxi(0, floori((cx - r_inf - min_x) * inv_gx))
		var x1: int = mini(gw - 1, ceili((cx - min_x + r_inf) * inv_gx))
		var y0: int = maxi(0, floori((cz - r_inf - min_z) * inv_gz))
		var y1: int = mini(gh - 1, ceili((cz - min_z + r_inf) * inv_gz))
		var cr2: float = cr * cr

		for py in range(y0, y1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var dz: float = wz - cz
			var dz2: float = dz * dz
			var grow: int = py * gw
			for px in range(x0, x1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var dx: float = wx - cx
				var d2: float = dx * dx + dz2
				if d2 >= r_inf2:
					continue
				var dist: float = sqrt(d2)
				var radial: float = 1.0 - smoothstep(cr * 1.15, r_inf, dist)
				var idx: int = grow + px
				var gh_probe: float = gi_h[idx]

				var py_g: float = gh_probe + gi_ground_height_m
				var dh_top_g: float = can_top - py_g
				if dh_top_g > 0.25:
					var above_g: float = clampf(dh_top_g / can_span, 0.0, 1.0)
					var dy_g: float = maxf((can_bot + can_span * 0.22) - py_g, 0.8) * 0.52
					var w_g: float = cr2 / (d2 + dy_g * dy_g + cr2)
					vis_g[idx] *= (1.0 - clampf(w_g * radial * above_g * (occ_scale * 0.82), 0.0, 0.68))

				var py_u: float = gh_probe + gi_upper_height_m
				var dh_top_u: float = can_top - py_u
				if dh_top_u > 0.30:
					var above_u: float = clampf(dh_top_u / can_span, 0.0, 1.0)
					var dy_u: float = maxf((can_bot + can_span * 0.55) - py_u, 1.0) * 0.60
					var w_u: float = cr2 / (d2 + dy_u * dy_u + cr2)
					vis_u[idx] *= (1.0 - clampf(w_u * radial * above_u * (occ_scale * 0.72), 0.0, 0.58))

		# Trunk soil wear & close-in root shading at ground probe height
		var tx: float = float(tr["tx"])
		var tz: float = float(tr["tz"])
		var trad: float = maxf(float(tr["tr"]), 0.6)
		var t_inf: float = trad * 2.5 + 1.2
		var t_inf2: float = t_inf * t_inf
		var tx0: int = maxi(0, floori((tx - t_inf - min_x) * inv_gx))
		var tx1: int = mini(gw - 1, ceili((tx - min_x + t_inf) * inv_gx))
		var ty0: int = maxi(0, floori((tz - t_inf - min_z) * inv_gz))
		var ty1: int = mini(gh - 1, ceili((tz - min_z + t_inf) * inv_gz))
		for py in range(ty0, ty1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var dz: float = wz - tz
			var dz2: float = dz * dz
			var grow: int = py * gw
			for px in range(tx0, tx1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var dx: float = wx - tx
				var d2: float = dx * dx + dz2
				if d2 >= t_inf2:
					continue
				var t_fall: float = 1.0 - sqrt(d2) / t_inf
				var idx: int = grow + px
				vis_g[idx] *= (1.0 - t_fall * t_fall * 0.42)
				if gi_warmth[idx] < 0.45:
					gi_warmth[idx] = maxf(gi_warmth[idx], 0.14 + t_fall * 0.34)

	# 4. Bushes & Stones local horizon occlusion + mineral soil warmth
	for pr in gi_small_props:
		var ox: float = float(pr["x"])
		var oz: float = float(pr["z"])
		var rad: float = maxf(float(pr["r"]), 0.6)
		var is_bush: bool = bool(pr["is_bush"])
		var r_inf: float = rad * (1.75 if is_bush else 1.65) + 1.0
		var r_inf2: float = r_inf * r_inf
		var x0: int = maxi(0, floori((ox - r_inf - min_x) * inv_gx))
		var x1: int = mini(gw - 1, ceili((ox - min_x + r_inf) * inv_gx))
		var y0: int = maxi(0, floori((oz - r_inf - min_z) * inv_gz))
		var y1: int = mini(gh - 1, ceili((oz - min_z + r_inf) * inv_gz))
		var occ_p: float = 0.34 if is_bush else 0.24
		var p_top: float = float(pr["ty"])

		for py in range(y0, y1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var dz: float = wz - oz
			var dz2: float = dz * dz
			var grow: int = py * gw
			for px in range(x0, x1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var dx: float = wx - ox
				var d2: float = dx * dx + dz2
				if d2 >= r_inf2:
					continue
				var t_fall: float = 1.0 - sqrt(d2) / r_inf
				var idx: int = grow + px
				var py_g: float = gi_h[idx] + gi_ground_height_m
				if p_top + 0.5 > py_g:
					vis_g[idx] *= (1.0 - t_fall * t_fall * occ_p)
				if not is_bush:
					gi_warmth[idx] = maxf(gi_warmth[idx], 0.14 + t_fall * 0.38)

	# 5. Oriented Buildings / House Platform occlusion & warm wood deck bounce
	for ob in obs_boxes:
		var xf: Transform3D = ob["xform"]
		var he: Vector2 = ob["half_extents"]
		var by_top: float = float(ob.get("y_max", xf.origin.y + 0.5))
		var pad: float = 4.0
		var ob_dir_x := Vector2(xf.basis.x.x, xf.basis.x.z).normalized()
		if ob_dir_x.length_squared() < 0.01:
			ob_dir_x = Vector2(1.0, 0.0)
		var ob_dir_z := Vector2(xf.basis.z.x, xf.basis.z.z).normalized()
		if ob_dir_z.length_squared() < 0.01:
			ob_dir_z = Vector2(0.0, 1.0)
		var rx: float = absf(ob_dir_x.x) * (he.x + pad) + absf(ob_dir_z.x) * (he.y + pad)
		var rz: float = absf(ob_dir_x.y) * (he.x + pad) + absf(ob_dir_z.y) * (he.y + pad)
		var x0: int = maxi(0, floori((xf.origin.x - rx - min_x) * inv_gx))
		var x1: int = mini(gw - 1, ceili((xf.origin.x + rx - min_x) * inv_gx))
		var y0: int = maxi(0, floori((xf.origin.z - rz - min_z) * inv_gz))
		var y1: int = mini(gh - 1, ceili((xf.origin.z + rz - min_z) * inv_gz))

		for py in range(y0, y1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var grow: int = py * gw
			for px in range(x0, x1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var rel := Vector2(wx - xf.origin.x, wz - xf.origin.z)
				var ddx: float = maxf(absf(rel.dot(ob_dir_x)) - he.x, 0.0)
				var ddz: float = maxf(absf(rel.dot(ob_dir_z)) - he.y, 0.0)
				var d: float = sqrt(ddx * ddx + ddz * ddz)
				if d < pad:
					var idx: int = grow + px
					var w_b: float = 1.0 - smoothstep(0.0, pad, d)
					gi_warmth[idx] = maxf(gi_warmth[idx], 0.14 + w_b * 0.68)
					if d > 0.01:
						# Adjacent ground next to cabin walls loses low-angle sky
						var wall_h: float = maxf(by_top - gi_h[idx], 0.0)
						var edge_occ: float = (1.0 - smoothstep(0.0, 3.2, d)) * clampf(wall_h * 0.35, 0.15, 0.48)
						vis_g[idx] *= (1.0 - edge_occ)

	# Slight 1m spatial smoothing on sky visibility so 1m grid blends seamlessly with bilinear sampling
	vis_g = _box_blur(vis_g, gw, gh, 1)
	vis_u = _box_blur(vis_u, gw, gh, 1)

	# 6. Multi-bounce indirect light diffusion (sunlit surfaces radiate bounce ~4-6m outward)
	var bounce_src := PackedFloat32Array()
	bounce_src.resize(gtot)
	var warmth_src := PackedFloat32Array()
	warmth_src.resize(gtot)
	for i in gtot:
		var e: float = clampf(vis_g[i] * 0.80 + vis_u[i] * 0.20, 0.06, 1.0)
		var eb: float = pow(e, 1.35)
		bounce_src[i] = eb
		warmth_src[i] = gi_warmth[i] * eb

	var br: int = clampi(gi_bounce_blur_radius, 1, 10)
	var bounce_diff := _box_blur(_box_blur(bounce_src, gw, gh, br), gw, gh, br)
	var warmth_diff := _box_blur(_box_blur(warmth_src, gw, gh, br), gw, gh, br)

	var gi_rgba := PackedByteArray()
	gi_rgba.resize(gtot * 4)
	for py in gh:
		var grow: int = py * gw
		for px in gw:
			var idx: int = grow + px
			var vg: float = clampf(vis_g[idx], 0.08, 1.0)
			var vu: float = clampf(maxf(vis_u[idx], vg), 0.14, 1.0)
			var bd: float = maxf(bounce_diff[idx], 0.04)
			var warmth: float = clampf(warmth_diff[idx] / bd, 0.0, 1.0)
			var indirect: float = clampf((bounce_src[idx] * 0.35 + bd * 0.65) * 1.06, 0.08, 1.0)

			var h1: float = fposmod(sin(float(px) * 12.9898 + float(py) * 78.233) * 43758.5453, 1.0)
			var h2: float = fposmod(sin(float(px + 19) * 39.3468 + float(py + 31) * 11.135) * 24634.6345, 1.0)
			var td: float = (h1 + h2 - 1.0) * 0.75

			var b: int = idx * 4
			gi_rgba[b] = clampi(int(vg * 255.0 + td + 0.5), 15, 255)
			gi_rgba[b + 1] = clampi(int(vu * 255.0 + td + 0.5), 30, 255)
			gi_rgba[b + 2] = clampi(int(warmth * 255.0 + td + 0.5), 0, 255)
			gi_rgba[b + 3] = clampi(int(indirect * 255.0 + td + 0.5), 15, 255)

	var gi_img := Image.create_from_data(gw, gh, false, Image.FORMAT_RGBA8, gi_rgba)
	var abs_gi: String = ProjectSettings.globalize_path(gi_output_path)
	var gi_err: int = gi_img.save_png(abs_gi)
	if gi_err != OK:
		push_error("TerrainWorldMapBaker: failed to save GI probe map %s (err=%d)" % [gi_output_path, gi_err])
		return

	print("TerrainWorldMapBaker: saved %dx%d 2-height GI probe map -> %s (%d trees, %d props, %d boxes)." % [
		gw, gh, gi_output_path, gi_trees.size(), gi_small_props.size(), obs_boxes.size()])

	_reimport_output_file(gi_output_path)

	var gi_bounds := Vector4(min_x, min_z, 1.0 / world_w, 1.0 / world_d)
	if ProjectSettings.has_setting("shader_globals/global_gi_bounds"):
		RenderingServer.global_shader_parameter_set("global_gi_bounds", gi_bounds)
	var gi_tex: Texture2D = null
	if ResourceLoader.exists(gi_output_path):
		gi_tex = ResourceLoader.load(gi_output_path, "Texture2D", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	if gi_tex == null:
		gi_tex = ImageTexture.create_from_image(gi_img)
	if ProjectSettings.has_setting("shader_globals/global_gi_map"):
		RenderingServer.global_shader_parameter_set("global_gi_map", gi_tex)

	if Engine.is_editor_hint() and ProjectSettings.has_setting("shader_globals/global_gi_bounds"):
		var cur_cfg: Variant = ProjectSettings.get_setting("shader_globals/global_gi_bounds")
		if cur_cfg is Dictionary:
			var cur_val: Variant = cur_cfg.get("value", Vector4.ZERO)
			if not (cur_val is Vector4 and (cur_val as Vector4).is_equal_approx(gi_bounds)):
				ProjectSettings.set_setting("shader_globals/global_gi_bounds", {"type": "vec4", "value": gi_bounds})
				ProjectSettings.save()


func _load_palette_image() -> Image:
	var abs_pal: String = ProjectSettings.globalize_path("res://texture/models_color-pallete-real.png")
	var img := Image.new()
	if FileAccess.file_exists(abs_pal) and img.load(abs_pal) == OK:
		if img.is_compressed():
			img.decompress()
		return img
	return null


func _sample_palette_linear(pal_img: Image, uv: Vector2) -> Color:
	if pal_img == null or pal_img.is_empty():
		return Color(0.08, 0.20, 0.05)
	var pw: int = pal_img.get_width()
	var ph: int = pal_img.get_height()
	var u: float = uv.x if (uv.x >= 0.0 and uv.x <= 1.0) else fposmod(uv.x, 1.0)
	var v: float = uv.y if (uv.y >= 0.0 and uv.y <= 1.0) else fposmod(uv.y, 1.0)
	var px: int = clampi(int(u * float(pw) - 0.001), 0, pw - 1)
	var py: int = clampi(int(v * float(ph) - 0.001), 0, ph - 1)
	return pal_img.get_pixel(px, py).srgb_to_linear()


func _analyze_mesh_palette_colors(mesh: Mesh, ymin: float, _ymax: float,
		canopy_cut: float, is_tree: bool, pal_img: Image) -> Dictionary:
	var tr_r := 0.0
	var tr_g := 0.0
	var tr_b := 0.0
	var tr_n := 0
	var can_r := 0.0
	var can_g := 0.0
	var can_b := 0.0
	var can_n := 0
	var grn_r := 0.0
	var grn_g := 0.0
	var grn_b := 0.0
	var grn_n := 0
	var all_r := 0.0
	var all_g := 0.0
	var all_b := 0.0
	var all_n := 0

	if mesh != null and pal_img != null and not pal_img.is_empty():
		for s in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(s)
			if arrays.is_empty() or arrays.size() <= Mesh.ARRAY_TEX_UV:
				continue
			var verts_v: Variant = arrays[Mesh.ARRAY_VERTEX]
			var uvs_v: Variant = arrays[Mesh.ARRAY_TEX_UV]
			if not (verts_v is PackedVector3Array and uvs_v is PackedVector2Array):
				continue
			var verts := verts_v as PackedVector3Array
			var uvs := uvs_v as PackedVector2Array
			var count: int = mini(verts.size(), uvs.size())
			var step: int = maxi(1, count / 512)
			var idx := 0
			while idx < count:
				var v := verts[idx]
				var c := _sample_palette_linear(pal_img, uvs[idx])
				all_r += c.r; all_g += c.g; all_b += c.b; all_n += 1
				if is_tree:
					if v.y <= ymin + 1.4:
						tr_r += c.r; tr_g += c.g; tr_b += c.b; tr_n += 1
					elif v.y >= canopy_cut:
						can_r += c.r; can_g += c.g; can_b += c.b; can_n += 1
					if c.g > c.r * 1.04:
						grn_r += c.r; grn_g += c.g; grn_b += c.b; grn_n += 1
				idx += step

	var fallback_all := Color(all_r / float(all_n), all_g / float(all_n), all_b / float(all_n)) if all_n > 0 else Color(0.10, 0.22, 0.06)
	var tr_col := Color(tr_r / float(tr_n), tr_g / float(tr_n), tr_b / float(tr_n)) if tr_n > 0 else Color(0.09, 0.055, 0.03)
	var can_col: Color
	if is_tree and grn_n > 0:
		# Prefer pure needle/foliage greens so inner branch bark never tints canopy green toward brown
		can_col = Color(grn_r / float(grn_n), grn_g / float(grn_n), grn_b / float(grn_n))
	elif can_n > 0:
		can_col = Color(can_r / float(can_n), can_g / float(can_n), can_b / float(can_n))
	else:
		can_col = fallback_all
	return {
		"col": fallback_all,
		"can_col": can_col,
		"tr_col": tr_col,
	}


func _sample_height_bilinear(grid: PackedFloat32Array, w: int, h: int, fx: float, fy: float) -> float:
	var cx: float = clampf(fx, 0.0, float(w - 1))
	var cy: float = clampf(fy, 0.0, float(h - 1))
	var x0: int = floori(cx)
	var y0: int = floori(cy)
	var x1: int = mini(x0 + 1, w - 1)
	var y1: int = mini(y0 + 1, h - 1)
	var tx: float = cx - float(x0)
	var ty: float = cy - float(y0)
	var a: float = lerpf(grid[y0 * w + x0], grid[y0 * w + x1], tx)
	var b: float = lerpf(grid[y1 * w + x0], grid[y1 * w + x1], tx)
	return lerpf(a, b, ty)


func _sample_mask_bilinear(mask: PackedByteArray, w: int, h: int, fx: float, fy: float) -> float:
	if mask.size() < w * h:
		return 0.0
	var cx: float = clampf(fx, 0.0, float(w - 1))
	var cy: float = clampf(fy, 0.0, float(h - 1))
	var x0: int = floori(cx)
	var y0: int = floori(cy)
	var x1: int = mini(x0 + 1, w - 1)
	var y1: int = mini(y0 + 1, h - 1)
	var tx: float = cx - float(x0)
	var ty: float = cy - float(y0)
	var a: float = lerpf(float(mask[y0 * w + x0]), float(mask[y0 * w + x1]), tx)
	var b: float = lerpf(float(mask[y1 * w + x0]), float(mask[y1 * w + x1]), tx)
	return lerpf(a, b, ty) / 255.0


# Bakes zero-perf top-down albedo + height reflection proxy (terrain_refl_map.png) for water & puddles.
func _bake_reflection_map(height_grid: PackedFloat32Array, path_mask: PackedByteArray,
		src_w: int, src_h: int, min_x: float, min_z: float, world_w: float, world_d: float,
		gi_trees: Array[Dictionary], gi_small_props: Array[Dictionary],
		obs_boxes: Array[Dictionary], gi_grass_pts: PackedVector3Array = PackedVector3Array(), pal_img: Image = null) -> void:
	var rw: int = clampi(refl_resolution, 64, 512)
	var rh: int = rw
	var rtot: int = rw * rh
	var cell_m_x: float = world_w / float(rw)
	var cell_m_z: float = world_d / float(rh)
	var inv_rx: float = float(rw) / world_w
	var inv_rz: float = float(rh) / world_d
	var pal: Image = pal_img if pal_img != null else _load_palette_image()

	var grass_lin: Color = _sample_palette_linear(pal, Vector2(0.2813, 0.5)) if pal != null else Color(0.72, 0.78, 0.88)
	var grass_tuft_lin := Color(minf(grass_lin.r * 1.05, 1.0), minf(grass_lin.g * 1.05, 1.0), minf(grass_lin.b * 1.08, 1.0))
	var verge_lin: Color = Color(0.46, 0.52, 0.60).srgb_to_linear()
	var dirt_lin: Color = Color(0.24, 0.22, 0.21).srgb_to_linear()

	var top_y := PackedFloat32Array()
	top_y.resize(rtot)
	top_y.fill(-8.0)

	var rr := PackedFloat32Array()
	rr.resize(rtot)
	var rg := PackedFloat32Array()
	rg.resize(rtot)
	var rb := PackedFloat32Array()
	rb.resize(rtot)

	# 1. Dry terrain & riverbanks above water plane (submerged riverbed stays empty at top_y=-8.0)
	var sx_scale: float = float(src_w) / world_w
	var sz_scale: float = float(src_h) / world_d
	for py in rh:
		var wz: float = min_z + (float(py) + 0.5) * cell_m_z
		var fy: float = (wz - min_z) * sz_scale - 0.5
		var row: int = py * rw
		for px in rw:
			var wx: float = min_x + (float(px) + 0.5) * cell_m_x
			var fx: float = (wx - min_x) * sx_scale - 0.5
			var th: float = _sample_height_bilinear(height_grid, src_w, src_h, fx, fy)
			if th <= 0.12:
				continue
			var pm: float = _sample_mask_bilinear(path_mask, src_w, src_h, fx, fy)
			var dirt_f: float = smoothstep(0.32, 0.74, pm)
			var verge_f: float = smoothstep(0.06, 0.44, pm) * (1.0 - dirt_f * 0.65)
			var tc := grass_lin.lerp(verge_lin, verge_f * 0.85).lerp(dirt_lin, dirt_f * 0.90) * 0.78
			var idx: int = row + px
			top_y[idx] = th
			rr[idx] = tc.r
			rg[idx] = tc.g
			rb[idx] = tc.b

	# 1b. Grass tufts along riverbanks, clearings & trail verges (gives shore & puddle grass reflections)
	for gp in gi_grass_pts:
		var gpx: int = clampi(int((gp.x - min_x) * inv_rx), 0, rw - 1)
		var gpy: int = clampi(int((gp.z - min_z) * inv_rz), 0, rh - 1)
		var idx: int = gpy * rw + gpx
		if gp.y > top_y[idx]:
			top_y[idx] = gp.y
			rr[idx] = grass_tuft_lin.r
			rg[idx] = grass_tuft_lin.g
			rb[idx] = grass_tuft_lin.b

	# 2. Bushes & Stones with rounded dome height profile
	for pr in gi_small_props:
		var ox: float = float(pr["x"])
		var oz: float = float(pr["z"])
		var rad: float = maxf(float(pr.get("r", 1.0)), cell_m_x * 0.75)
		var oy: float = float(pr.get("oy", 0.0))
		var ty: float = maxf(float(pr.get("ty", oy + 1.2)), oy + 0.4)
		var col: Color = pr.get("col", Color(0.10, 0.22, 0.06))
		var rad2: float = rad * rad
		var x0: int = maxi(0, floori((ox - rad - min_x) * inv_rx))
		var x1: int = mini(rw - 1, ceili((ox + rad - min_x) * inv_rx))
		var y0: int = maxi(0, floori((oz - rad - min_z) * inv_rz))
		var y1: int = mini(rh - 1, ceili((oz + rad - min_z) * inv_rz))
		for py in range(y0, y1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var dz: float = wz - oz
			var dz2: float = dz * dz
			var row: int = py * rw
			for px in range(x0, x1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var dx: float = wx - ox
				var d2: float = dx * dx + dz2
				if d2 > rad2:
					continue
				var u: float = sqrt(d2) / rad
				var dome: float = sqrt(maxf(0.0, 1.0 - u * u))
				var p_top: float = oy + (ty - oy) * (0.35 + 0.65 * dome)
				var idx: int = row + px
				if p_top > top_y[idx]:
					var shade: float = lerpf(0.76, 1.05, dome)
					top_y[idx] = p_top
					rr[idx] = col.r * shade
					rg[idx] = col.g * shade
					rb[idx] = col.b * shade

	# 3. Oriented Buildings / House & Deck
	for ob in obs_boxes:
		var xf: Transform3D = ob["xform"]
		var he: Vector2 = ob["half_extents"]
		var by_top: float = float(ob.get("y_max", xf.origin.y + 0.5))
		var ob_col: Color = ob.get("col", Color(0.32, 0.25, 0.17))
		var ob_dir_x := Vector2(xf.basis.x.x, xf.basis.x.z).normalized()
		if ob_dir_x.length_squared() < 0.01:
			ob_dir_x = Vector2(1.0, 0.0)
		var ob_dir_z := Vector2(xf.basis.z.x, xf.basis.z.z).normalized()
		if ob_dir_z.length_squared() < 0.01:
			ob_dir_z = Vector2(0.0, 1.0)
		var pad := 0.35
		var reach_x: float = absf(ob_dir_x.x) * (he.x + pad) + absf(ob_dir_z.x) * (he.y + pad)
		var reach_z: float = absf(ob_dir_x.y) * (he.x + pad) + absf(ob_dir_z.y) * (he.y + pad)
		var x0: int = maxi(0, floori((xf.origin.x - reach_x - min_x) * inv_rx))
		var x1: int = mini(rw - 1, ceili((xf.origin.x + reach_x - min_x) * inv_rx))
		var y0: int = maxi(0, floori((xf.origin.z - reach_z - min_z) * inv_rz))
		var y1: int = mini(rh - 1, ceili((xf.origin.z + reach_z - min_z) * inv_rz))
		for py in range(y0, y1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var row: int = py * rw
			for px in range(x0, x1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var rel := Vector2(wx - xf.origin.x, wz - xf.origin.z)
				var ddx: float = maxf(absf(rel.dot(ob_dir_x)) - he.x, 0.0)
				var ddz: float = maxf(absf(rel.dot(ob_dir_z)) - he.y, 0.0)
				if ddx <= 0.15 and ddz <= 0.15:
					var idx: int = row + px
					if by_top > top_y[idx]:
						top_y[idx] = by_top
						rr[idx] = ob_col.r
						rg[idx] = ob_col.g
						rb[idx] = ob_col.b

	# 4. Trees: lower trunk column + tapered pine/dome canopy profile
	for tr in gi_trees:
		var oy: float = float(tr.get("oy", 0.0))
		var by: float = float(tr["by"])
		var ty: float = float(tr["ty"])
		var can_col: Color = tr.get("can_col", Color(0.08, 0.20, 0.05))
		var tr_col: Color = tr.get("tr_col", Color(0.09, 0.055, 0.03))

		# Trunk footprint
		var tx: float = float(tr["tx"])
		var tz: float = float(tr["tz"])
		var r_trunk: float = maxf(float(tr["tr"]) * 0.85, cell_m_x * 0.55)
		var rt2: float = r_trunk * r_trunk
		var tr_top: float = lerpf(oy, by, 0.95) + 0.4
		var tx0: int = maxi(0, floori((tx - r_trunk - min_x) * inv_rx))
		var tx1: int = mini(rw - 1, ceili((tx + r_trunk - min_x) * inv_rx))
		var ty0: int = maxi(0, floori((tz - r_trunk - min_z) * inv_rz))
		var ty1: int = mini(rh - 1, ceili((tz + r_trunk - min_z) * inv_rz))
		for py in range(ty0, ty1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var dz: float = wz - tz
			var dz2: float = dz * dz
			var row: int = py * rw
			for px in range(tx0, tx1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var dx: float = wx - tx
				if dx * dx + dz2 <= rt2:
					var idx: int = row + px
					if tr_top > top_y[idx]:
						top_y[idx] = tr_top
						rr[idx] = tr_col.r
						rg[idx] = tr_col.g
						rb[idx] = tr_col.b

		# Tapered canopy crown
		var cx: float = float(tr["cx"])
		var cz: float = float(tr["cz"])
		var cr: float = maxf(float(tr["cr"]), cell_m_x * 1.15)
		var cr2: float = cr * cr
		var x0: int = maxi(0, floori((cx - cr - min_x) * inv_rx))
		var x1: int = mini(rw - 1, ceili((cx + cr - min_x) * inv_rx))
		var y0: int = maxi(0, floori((cz - cr - min_z) * inv_rz))
		var y1: int = mini(rh - 1, ceili((cz + cr - min_z) * inv_rz))
		for py in range(y0, y1 + 1):
			var wz: float = min_z + (float(py) + 0.5) * cell_m_z
			var dz: float = wz - cz
			var dz2: float = dz * dz
			var row: int = py * rw
			for px in range(x0, x1 + 1):
				var wx: float = min_x + (float(px) + 0.5) * cell_m_x
				var dx: float = wx - cx
				var d2: float = dx * dx + dz2
				if d2 > cr2:
					continue
				var u: float = clampf(sqrt(d2) / cr, 0.0, 1.0)
				var tiers: float = 0.86 + 0.14 * sin(u * 13.0)
				var cone_h: float = clampf(pow(maxf(0.0, 1.0 - u), 1.45) * tiers, 0.0, 1.0)
				var skirt_y: float = lerpf(oy + 0.20, by, 0.45)
				var c_top: float = lerpf(skirt_y, ty, cone_h)
				var idx: int = row + px
				if c_top > top_y[idx]:
					var shade: float = lerpf(0.72, 1.48, cone_h)
					top_y[idx] = c_top
					rr[idx] = minf(can_col.r * shade, 1.0)
					rg[idx] = minf(can_col.g * shade, 1.0)
					rb[idx] = minf(can_col.b * shade, 1.0)

	# 5. 2-pass RGB color dilation into empty water pixels (top_y remains -8.0 -> A=0) to prevent dark edge halos
	var has_col := PackedByteArray()
	has_col.resize(rtot)
	for i in rtot:
		has_col[i] = 1 if top_y[i] > -7.5 else 0

	for _pass in 2:
		var next_r := rr.duplicate()
		var next_g := rg.duplicate()
		var next_b := rb.duplicate()
		var next_has := has_col.duplicate()
		for py in rh:
			var row: int = py * rw
			for px in rw:
				var idx: int = row + px
				if has_col[idx] != 0:
					continue
				var sr := 0.0
				var sg := 0.0
				var sb := 0.0
				var n_cnt := 0
				if px > 0 and has_col[idx - 1] != 0:
					sr += rr[idx - 1]; sg += rg[idx - 1]; sb += rb[idx - 1]; n_cnt += 1
				if px + 1 < rw and has_col[idx + 1] != 0:
					sr += rr[idx + 1]; sg += rg[idx + 1]; sb += rb[idx + 1]; n_cnt += 1
				if py > 0 and has_col[idx - rw] != 0:
					sr += rr[idx - rw]; sg += rg[idx - rw]; sb += rb[idx - rw]; n_cnt += 1
				if py + 1 < rh and has_col[idx + rw] != 0:
					sr += rr[idx + rw]; sg += rg[idx + rw]; sb += rb[idx + rw]; n_cnt += 1
				if n_cnt > 0:
					var inv_n: float = 1.0 / float(n_cnt)
					next_r[idx] = sr * inv_n
					next_g[idx] = sg * inv_n
					next_b[idx] = sb * inv_n
					next_has[idx] = 1
		rr = next_r
		rg = next_g
		rb = next_b
		has_col = next_has

	# 6. Encode sqrt(linear RGB) + normalized top height [-8..+40m] into RGBA8
	var refl_rgba := PackedByteArray()
	refl_rgba.resize(rtot * 4)
	for py in rh:
		var row: int = py * rw
		for px in rw:
			var idx: int = row + px
			var h1: float = fposmod(sin(float(px) * 12.9898 + float(py) * 78.233) * 43758.5453, 1.0)
			var h2: float = fposmod(sin(float(px + 19) * 39.3468 + float(py + 31) * 11.135) * 24634.6345, 1.0)
			var td: float = (h1 + h2 - 1.0) * 0.75

			var r_s: float = sqrt(clampf(rr[idx], 0.0, 1.0))
			var g_s: float = sqrt(clampf(rg[idx], 0.0, 1.0))
			var b_s: float = sqrt(clampf(rb[idx], 0.0, 1.0))
			var ty_val: float = top_y[idx]
			var a_byte: int = 0
			if ty_val > -7.5:
				a_byte = clampi(int(clampf((ty_val + 8.0) / 48.0, 0.0, 1.0) * 255.0 + 0.5), 1, 255)

			var b: int = idx * 4
			refl_rgba[b] = clampi(int(r_s * 255.0 + td + 0.5), 0, 255)
			refl_rgba[b + 1] = clampi(int(g_s * 255.0 + td + 0.5), 0, 255)
			refl_rgba[b + 2] = clampi(int(b_s * 255.0 + td + 0.5), 0, 255)
			refl_rgba[b + 3] = a_byte

	var refl_img := Image.create_from_data(rw, rh, false, Image.FORMAT_RGBA8, refl_rgba)
	var abs_refl: String = ProjectSettings.globalize_path(refl_output_path)
	var refl_err: int = refl_img.save_png(abs_refl)
	if refl_err != OK:
		push_error("TerrainWorldMapBaker: failed to save reflection map %s (err=%d)" % [refl_output_path, refl_err])
		return

	print("TerrainWorldMapBaker: saved %dx%d reflection proxy map -> %s (%d trees, %d props, %d boxes)." % [
		rw, rh, refl_output_path, gi_trees.size(), gi_small_props.size(), obs_boxes.size()])

	_reimport_output_file(refl_output_path)

	var refl_tex: Texture2D = null
	if ResourceLoader.exists(refl_output_path):
		refl_tex = ResourceLoader.load(refl_output_path, "Texture2D", ResourceLoader.CACHE_MODE_REPLACE) as Texture2D
	if refl_tex == null:
		refl_tex = ImageTexture.create_from_image(refl_img)
	if ProjectSettings.has_setting("shader_globals/global_refl_map"):
		RenderingServer.global_shader_parameter_set("global_refl_map", refl_tex)
