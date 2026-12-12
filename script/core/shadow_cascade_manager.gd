extends Node
class_name ShadowCascadeManager
## 2-level cascaded SubViewport shadow system optimized for GLES3 TBDR mobile GPUs (PowerVR GE8320).
## Renders near (10 Hz) and far (1.5 Hz) orthographic cascades on separate staggered frames using an
## ultra-lightweight unshaded RG16 depth-pack material over static/environment occluders only.

const SHADOW_CASTER_LAYER_BIT: int = 1 << 19
const SHADOW_FAR_TERRAIN_LAYER_BIT: int = 1 << 18
const SHADOW_EXCLUDED_MAIN_MASK: int = SHADOW_CASTER_LAYER_BIT | SHADOW_FAR_TERRAIN_LAYER_BIT
const DEPTH_PACK_SHADER: Shader = preload("res://shaders/shadow_depth_pack.gdshader")

@export var enabled: bool = true
@export_range(8.0, 32.0, 1.0) var near_ortho_size: float = 16.0
@export_range(40.0, 140.0, 2.0) var far_ortho_size: float = 104.0
@export_enum("256", "512", "1024") var near_resolution: int = 512
@export_enum("256", "512", "1024") var far_resolution: int = 512
@export_range(1.0, 30.0, 0.5) var near_update_hz: float = 10.0
@export_range(0.5, 10.0, 0.25) var far_update_hz: float = 1.5
@export_range(0.25, 10.0, 0.25) var sun_angle_threshold_deg: float = 1.25
@export_range(40.0, 200.0, 5.0) var shadow_depth_span: float = 120.0
@export var include_terrain_casters: bool = true
@export var pcf_2tap: bool = true

var _near_vp: SubViewport = null
var _far_vp: SubViewport = null
var _near_cam: Camera3D = null
var _far_cam: Camera3D = null
var _shadow_env: Environment = null
var _depth_pack_mat: ShaderMaterial = null
var _proxy_holder: Node3D = null

var _near_accum: float = 0.0
var _far_accum: float = 0.0
var _near_force: bool = true
var _far_force: bool = true
var _last_sun_dir := Vector3(0.0, 1.0, 0.0)
var _last_active_strength: float = -1.0
var _last_params := Vector4(-1.0, -1.0, -1.0, -1.0)
var _cached_main_cam: Camera3D = null
var _proxies_built: bool = false
var _last_was_near: bool = false

var near_update_count: int = 0
var far_update_count: int = 0
var proxy_draw_count: int = 0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	_setup_resources()
	_setup_cascades()
	_ensure_proxy_holder()
	_push_static_textures()


func _ensure_proxy_holder() -> void:
	if _depth_pack_mat == null:
		_setup_resources()
	if _proxy_holder == null or not is_instance_valid(_proxy_holder):
		_proxy_holder = Node3D.new()
		_proxy_holder.name = "ShadowCascadeProxies"
		add_child(_proxy_holder)


func _setup_resources() -> void:
	_shadow_env = Environment.new()
	_shadow_env.background_mode = Environment.BG_COLOR
	_shadow_env.background_color = Color(1.0, 1.0, 1.0, 1.0)
	_shadow_env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	_shadow_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_shadow_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_shadow_env.fog_enabled = false
	_shadow_env.glow_enabled = false

	_depth_pack_mat = ShaderMaterial.new()
	_depth_pack_mat.shader = DEPTH_PACK_SHADER
	_depth_pack_mat.set_shader_parameter("depth_near", 1.0)
	_depth_pack_mat.set_shader_parameter("depth_inv_span", 1.0 / maxf(shadow_depth_span, 10.0))


func _create_cascade_vp(vp_name: String, res: int, ortho_size: float, cam_cull_mask: int) -> Dictionary:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.size = Vector2i(res, res)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.transparent_bg = false
	vp.use_hdr_2d = false
	vp.audio_listener_enable_2d = false
	vp.audio_listener_enable_3d = false
	vp.positional_shadow_atlas_size = 0
	add_child(vp)

	var cam := Camera3D.new()
	cam.name = vp_name + "Cam"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = ortho_size
	cam.near = 1.0
	cam.far = 1.0 + shadow_depth_span
	cam.cull_mask = cam_cull_mask
	cam.environment = _shadow_env
	vp.add_child(cam)
	cam.make_current()
	return {"vp": vp, "cam": cam}


func _setup_cascades() -> void:
	var n_dict := _create_cascade_vp("ShadowNearVP", near_resolution, near_ortho_size, SHADOW_CASTER_LAYER_BIT)
	_near_vp = n_dict["vp"] as SubViewport
	_near_cam = n_dict["cam"] as Camera3D

	var f_dict := _create_cascade_vp("ShadowFarVP", far_resolution, far_ortho_size, SHADOW_CASTER_LAYER_BIT | SHADOW_FAR_TERRAIN_LAYER_BIT)
	_far_vp = f_dict["vp"] as SubViewport
	_far_cam = f_dict["cam"] as Camera3D


func _push_static_textures() -> void:
	if _near_vp != null:
		RenderingServer.global_shader_parameter_set("shadow_near_tex", _near_vp.get_texture())
	if _far_vp != null:
		RenderingServer.global_shader_parameter_set("shadow_far_tex", _far_vp.get_texture())
	_push_params(0.0)


func _push_params(active_strength: float) -> void:
	var n_inv: float = (1.0 if pcf_2tap else -1.0) / float(maxi(near_resolution, 64))
	var f_inv: float = 1.0 / float(maxi(far_resolution, 64))
	var max_r: float = far_ortho_size * 0.5
	var p := Vector4(n_inv, f_inv, clampf(active_strength, 0.0, 1.0), max_r)
	if not p.is_equal_approx(_last_params):
		_last_params = p
		RenderingServer.global_shader_parameter_set("shadow_params", p)


func set_pcf_2tap(is_2tap: bool) -> void:
	pcf_2tap = is_2tap
	_push_params(_last_params.z if _last_params.z >= 0.0 else 0.0)


func is_pcf_2tap() -> bool:
	return pcf_2tap


func set_shadows_active(is_on: bool) -> void:
	enabled = is_on
	if not is_on:
		if _near_vp != null:
			_near_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _far_vp != null:
			_far_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_push_params(0.0)
	else:
		_near_force = true
		_far_force = true


func force_refresh_both() -> void:
	_near_force = true
	_far_force = true


func rebuild_proxies(main_root: Node, sub_tree_mmis: Array[Dictionary] = []) -> void:
	if _proxy_holder != null and is_instance_valid(_proxy_holder):
		if _proxy_holder.get_parent() != null:
			_proxy_holder.get_parent().remove_child(_proxy_holder)
		_proxy_holder.free()
		_proxy_holder = null

	_proxy_holder = Node3D.new()
	_proxy_holder.name = "ShadowCascadeProxies"
	_proxy_holder.global_transform = Transform3D.IDENTITY
	add_child(_proxy_holder)
	proxy_draw_count = 0

	if main_root == null:
		return

	# 1. Terrain major batches -> Far Cascade ONLY (eliminates full-terrain vertex load from 10 Hz Near cascade)
	if include_terrain_casters:
		var t_batches := main_root.get_node_or_null("terrain12x12/TerrainVisualBatches")
		if t_batches != null:
			for ch in t_batches.get_children():
				if ch is MeshInstance3D:
					_add_mesh_proxy(ch as MeshInstance3D, SHADOW_FAR_TERRAIN_LAYER_BIT)

	# 2. Tree & large boulder/stone MultiMesh batches (prefer LOD2/LOD1 for shadow proxies; tighten cell size via fallback or skip low clutter)
	var added_from_subtrees := 0
	var lod_by_pos: Dictionary = {}
	for item in sub_tree_mmis:
		var mmi := item.get("mmi") as MultiMeshInstance3D
		if mmi == null or not is_instance_valid(mmi) or mmi.multimesh == null:
			continue
		var mm_mesh := mmi.multimesh.mesh
		if mm_mesh == null:
			continue
		var rpath := mm_mesh.resource_path.to_lower()
		if rpath.contains("bush") or rpath.contains("flower"):
			continue
		if not bool(item.get("can_shadow", false)):
			var mb := mm_mesh.get_aabb()
			if mb.size.y < 0.75:
				continue
		var lod_lv := int(item.get("lod_level", 0))
		var bkey := "%s_%d" % [str(mmi.position), mmi.multimesh.instance_count]
		if not lod_by_pos.has(bkey) or lod_lv > int((lod_by_pos[bkey] as Dictionary)["lod"]):
			lod_by_pos[bkey] = {"mmi": mmi, "lod": lod_lv}

	for entry_v in lod_by_pos.values():
		var entry := entry_v as Dictionary
		_add_mmi_proxy(entry["mmi"] as MultiMeshInstance3D)
		added_from_subtrees += 1

	if added_from_subtrees == 0:
		_build_chunk_tree_proxies(main_root)

	# 3. Buildings & landmark structures
	var house := main_root.get_node_or_null("House") as MeshInstance3D
	if house != null:
		_add_mesh_proxy(house)
		var door_mi := house.get_node_or_null("CottageDoor/MeshInstance3D") as MeshInstance3D
		if door_mi != null:
			_add_mesh_proxy(door_mi)
		var win_mi := house.get_node_or_null("CottageWindow/MeshInstance3D") as MeshInstance3D
		if win_mi != null:
			_add_mesh_proxy(win_mi)

	var lnav := main_root.find_child("LandmarkNavigation", true, false)
	if lnav != null:
		var wood_batch := lnav.get_node_or_null("LandmarksWoodBatch") as MeshInstance3D
		if wood_batch != null:
			_add_mesh_proxy(wood_batch)

	var cf_base := main_root.get_node_or_null("Campfire/CampfireBase") as MultiMeshInstance3D
	if cf_base != null:
		_add_mmi_proxy(cf_base)

	_proxies_built = true
	_near_force = true
	_far_force = true


func _add_mesh_proxy(src: MeshInstance3D, layer_bits: int = SHADOW_CASTER_LAYER_BIT) -> void:
	_ensure_proxy_holder()
	if src == null or src.mesh == null or _proxy_holder == null:
		return
	var mi := MeshInstance3D.new()
	mi.name = src.name + "_SProxy"
	mi.mesh = src.mesh
	mi.material_override = _depth_pack_mat
	mi.layers = layer_bits
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visibility_range_end = 0.0
	mi.visibility_range_begin = 0.0
	mi.custom_aabb = src.custom_aabb if src.custom_aabb.size.length_squared() > 0.001 else src.mesh.get_aabb()
	_proxy_holder.add_child(mi)
	if src.is_inside_tree() and mi.is_inside_tree():
		mi.global_transform = src.global_transform
	else:
		mi.transform = src.transform
	proxy_draw_count += 1


func _add_mmi_proxy(src: MultiMeshInstance3D, layer_bits: int = SHADOW_CASTER_LAYER_BIT) -> void:
	_ensure_proxy_holder()
	if src == null or src.multimesh == null or _proxy_holder == null:
		return
	var mmi := MultiMeshInstance3D.new()
	mmi.name = src.name + "_SProxy"
	mmi.multimesh = src.multimesh
	mmi.material_override = _depth_pack_mat
	mmi.layers = layer_bits
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.visibility_range_end = 0.0
	mmi.visibility_range_begin = 0.0
	if src.custom_aabb.size.length_squared() > 0.001:
		mmi.custom_aabb = src.custom_aabb
	elif src.multimesh.custom_aabb.size.length_squared() > 0.001:
		mmi.custom_aabb = src.multimesh.custom_aabb
	_proxy_holder.add_child(mmi)
	if src.is_inside_tree() and mmi.is_inside_tree():
		mmi.global_transform = src.global_transform
	else:
		mmi.transform = src.transform
	proxy_draw_count += 1


func _build_chunk_tree_proxies(main_root: Node) -> void:
	var terrain_root := main_root.get_node_or_null("terrain12x12")
	if terrain_root == null:
		return
	var tree_mgr := main_root.get_node_or_null("TreeManager")
	var bush_mat: Variant = tree_mgr.get("bush_material_res") if tree_mgr != null else null
	var flower_mat: Variant = tree_mgr.get("flower_material_res") if tree_mgr != null else null

	# Cache extracted vertex+index arrays per unique Mesh RID so each variant unpacks once
	var mesh_cache: Dictionary = {} # mesh_id -> {"verts": PackedVector3Array, "indices": PackedInt32Array, "aabb": AABB}
	const CELL_SIZE := 24.0
	var cells: Dictionary = {} # "cx_cz" -> {"box": AABB, "items": Array[Dictionary]}

	for chunk in terrain_root.get_children():
		for ch in chunk.get_children():
			if not (ch is MultiMeshInstance3D):
				continue
			var mmi := ch as MultiMeshInstance3D
			if not mmi.name.begins_with("ChunkTree_"):
				continue
			var mm := mmi.multimesh
			if mm == null or mm.mesh == null:
				continue
			if (bush_mat != null and mmi.material_override == bush_mat) or (flower_mat != null and mmi.material_override == flower_mat):
				continue
			var rpath := mm.mesh.resource_path.to_lower()
			if rpath.contains("bush") or rpath.contains("flower"):
				continue
			var is_stone := rpath.contains("stone") or rpath.contains("rock")
			if mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not is_stone:
				continue
			var count: int = mm.instance_count if mm.visible_instance_count < 0 else mini(mm.instance_count, mm.visible_instance_count)
			if count <= 0:
				continue

			var mid := mm.mesh.get_instance_id()
			if not mesh_cache.has(mid):
				var v_list := PackedVector3Array()
				var i_list := PackedInt32Array()
				for s in mm.mesh.get_surface_count():
					var arrs := mm.mesh.surface_get_arrays(s)
					if arrs.is_empty():
						continue
					var sv: Variant = arrs[Mesh.ARRAY_VERTEX]
					if not (sv is PackedVector3Array):
						continue
					var sverts := sv as PackedVector3Array
					var base_v := v_list.size()
					v_list.append_array(sverts)
					var si: Variant = arrs[Mesh.ARRAY_INDEX]
					if si is PackedInt32Array and not (si as PackedInt32Array).is_empty():
						var sind := si as PackedInt32Array
						for idx_v in sind:
							i_list.append(base_v + idx_v)
					else:
						for vi in sverts.size():
							i_list.append(base_v + vi)
				var ma := mm.mesh.get_aabb()
				if ma.size.length_squared() < 0.0001:
					ma = AABB(Vector3(-1.5, 0.0, -1.5), Vector3(3.0, 8.0, 3.0))
				mesh_cache[mid] = {"verts": v_list, "indices": i_list, "aabb": ma}

			var mdata: Dictionary = mesh_cache[mid]
			var mesh_aabb: AABB = mdata["aabb"]
			var src_xf := mmi.global_transform
			for i in count:
				var xf := src_xf * mm.get_instance_transform(i)
				var cx := floori(xf.origin.x / CELL_SIZE)
				var cz := floori(xf.origin.z / CELL_SIZE)
				var ckey := "%d_%d" % [cx, cz]
				var ibox := xf * mesh_aabb
				var cell: Dictionary
				if cells.has(ckey):
					cell = cells[ckey]
					cell["box"] = (cell["box"] as AABB).merge(ibox)
				else:
					cell = {"box": ibox, "items": []}
					cells[ckey] = cell
				(cell["items"] as Array).append({"xf": xf, "mdata": mdata})

	# Bake 1 position-only ArrayMesh per 48x48m cell (reduces Far cascade tree draws from ~120 to ~9-12)
	for cell in cells.values():
		var items: Array = cell["items"]
		if items.is_empty():
			continue
		var box: AABB = cell["box"]
		var origin := box.get_center()
		var out_verts := PackedVector3Array()
		var out_inds := PackedInt32Array()
		for item in items:
			var lxf: Transform3D = item["xf"]
			lxf.origin -= origin
			var md: Dictionary = item["mdata"]
			var sv: PackedVector3Array = md["verts"]
			var si: PackedInt32Array = md["indices"]
			var vbase := out_verts.size()
			var sv_n := sv.size()
			out_verts.resize(vbase + sv_n)
			for k in sv_n:
				out_verts[vbase + k] = lxf * sv[k]
			var ibase := out_inds.size()
			var si_n := si.size()
			out_inds.resize(ibase + si_n)
			for k in si_n:
				out_inds[ibase + k] = vbase + si[k]
		if out_verts.is_empty() or out_inds.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = out_verts
		arr[Mesh.ARRAY_INDEX] = out_inds
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

		var p_mi := MeshInstance3D.new()
		p_mi.mesh = am
		p_mi.material_override = _depth_pack_mat
		p_mi.layers = SHADOW_CASTER_LAYER_BIT
		p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		p_mi.visibility_range_begin = 0.0
		p_mi.visibility_range_end = 0.0
		p_mi.custom_aabb = AABB(box.position - origin, box.size)
		_proxy_holder.add_child(p_mi)
		p_mi.position = origin
		proxy_draw_count += 1


func _sync_main_camera_mask() -> Camera3D:
	if _cached_main_cam == null or not is_instance_valid(_cached_main_cam):
		var vp := get_viewport()
		_cached_main_cam = vp.get_camera_3d() if vp != null else null
	if _cached_main_cam != null and (_cached_main_cam.cull_mask & SHADOW_EXCLUDED_MAIN_MASK) != 0:
		_cached_main_cam.cull_mask &= ~SHADOW_EXCLUDED_MAIN_MASK
	return _cached_main_cam


func tick_shadows(delta: float, sun_dir: Vector3, day_shadow_strength: float, cam_override: Camera3D = null) -> void:
	var cam := cam_override if cam_override != null else _sync_main_camera_mask()
	if cam != null and (cam.cull_mask & SHADOW_EXCLUDED_MAIN_MASK) != 0:
		cam.cull_mask &= ~SHADOW_EXCLUDED_MAIN_MASK
	if not enabled or day_shadow_strength <= 0.005 or not _proxies_built or cam == null:
		_push_params(0.0)
		return

	var ldir: Vector3 = sun_dir.normalized() if sun_dir.length_squared() > 0.0001 else Vector3(0.4, 0.8, 0.4).normalized()
	var dot_sun: float = clampf(_last_sun_dir.dot(ldir), -1.0, 1.0)
	if acos(dot_sun) >= deg_to_rad(sun_angle_threshold_deg):
		_near_force = true
		_far_force = true

	var near_interval: float = 1.0 / maxf(near_update_hz, 0.5)
	var far_interval: float = 1.0 / maxf(far_update_hz, 0.25)
	_near_accum += delta
	_far_accum += delta

	var near_due: bool = _near_force or (_near_accum >= near_interval)
	var far_due: bool = _far_force or (_far_accum >= far_interval)

	# Focus cascades ahead of main camera (keeping player/near zone sharp + full 52m outer coverage)
	var cam_fwd: Vector3 = -cam.global_basis.z
	var focus_near: Vector3 = cam.global_position + cam_fwd * (near_ortho_size * 0.28)
	var focus_far: Vector3 = cam.global_position + Vector3(cam_fwd.x, 0.0, cam_fwd.z).normalized() * 8.0 if Vector2(cam_fwd.x, cam_fwd.z).length_squared() > 0.01 else cam.global_position

	# Strict single-cascade-per-frame staggering with fair alternation (zero same-frame spikes, zero starvation)
	var run_near: bool = false
	var run_far: bool = false
	if near_due and far_due:
		run_near = not _last_was_near
		run_far = _last_was_near
	elif near_due:
		run_near = true
	elif far_due:
		run_far = true

	if run_near:
		_update_cascade(true, ldir, focus_near)
		_near_accum = 0.0
		_near_force = false
		_last_was_near = true
		_last_sun_dir = ldir
	elif run_far:
		_update_cascade(false, ldir, focus_far)
		_far_accum = 0.0
		_far_force = false
		_last_was_near = false
		_last_sun_dir = ldir

	# Only enable shadow sampling after both SubViewports have rendered at least once
	if near_update_count > 0 and far_update_count > 0:
		_push_params(day_shadow_strength)
	else:
		_push_params(0.0)


func _update_cascade(is_near: bool, ldir: Vector3, focus_pos: Vector3) -> void:
	var vp: SubViewport = _near_vp if is_near else _far_vp
	var cam: Camera3D = _near_cam if is_near else _far_cam
	if vp == null or cam == null:
		return

	var ortho_size: float = near_ortho_size if is_near else far_ortho_size
	var res: int = near_resolution if is_near else far_resolution
	cam.size = ortho_size
	cam.near = 1.0
	cam.far = 1.0 + shadow_depth_span

	# Align orthographic camera +Z to sun direction (camera looks along -Z into the scene)
	var ref_up := Vector3.UP if absf(ldir.y) < 0.98 else Vector3.FORWARD
	var right: Vector3 = ref_up.cross(ldir).normalized()
	var up: Vector3 = ldir.cross(right).normalized()
	var light_basis := Basis(right, up, ldir)

	# Texel-snap X/Y in light space so static shadows never swim between ticks
	var texel_size: float = ortho_size / float(maxi(res, 1))
	var ls_x: float = floorf(right.dot(focus_pos) / texel_size) * texel_size
	var ls_y: float = floorf(up.dot(focus_pos) / texel_size) * texel_size
	var ls_z: float = floorf(ldir.dot(focus_pos) / 0.25) * 0.25

	var snapped_center: Vector3 = right * ls_x + up * ls_y + ldir * ls_z
	var cam_origin: Vector3 = snapped_center + ldir * (shadow_depth_span * 0.5)
	cam.global_transform = Transform3D(light_basis, cam_origin)

	var cam_proj: Projection = cam.get_camera_projection()
	var vp_mat: Projection = cam_proj * Projection(cam.global_transform.affine_inverse())

	if is_near:
		RenderingServer.global_shader_parameter_set("shadow_near_vp", vp_mat)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		near_update_count += 1
	else:
		RenderingServer.global_shader_parameter_set("shadow_far_vp", vp_mat)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		far_update_count += 1
