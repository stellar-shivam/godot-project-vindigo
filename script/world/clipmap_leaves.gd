extends Node3D
class_name ClipmapLeaves
## Static world-cell 3D leaf-clump overlay for canopy trees.
## Pre-samples green canopy anchor points once per unique tree mesh at startup,
## bakes static 24x24m spatial MultiMeshInstance3D cells with tight AABBs & range cull,
## letting Godot's hardware frustum + visibility culler & leaves_clipmap.gdshader
## handle fading smoothly with 0.00 ms CPU and 0 buffer uploads when turning/walking.

const CELL_BATCH_M: float = 24.0
const MAX_CLUMPS_PER_TREE: int = 42
const ANCHOR_VOXEL_M: float = 0.70
const LEAF_RANGE_M: float = 22.0
const LEAVES_SHADER := preload("res://shaders/leaves_clipmap.gdshader")

@export var leaf_mesh: Mesh = null

var _mat: ShaderMaterial = null
var _cell_mmis: Array[MultiMeshInstance3D] = []
var _cell_trees: Dictionary = {} # Vector2i -> Array[Dictionary]
var _variant_anchors: Dictionary = {} # mesh_id -> Array[Dictionary]
var _enabled: bool = true
var _total_baked_sprays: int = 0


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	set_process(false)
	global_transform = Transform3D.IDENTITY
	_init_material()


func _init_material() -> void:
	if leaf_mesh == null:
		leaf_mesh = _build_placeholder_leaf_mesh()
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = LEAVES_SHADER
		_mat.set_shader_parameter("leaf_range", LEAF_RANGE_M)


static func _build_placeholder_leaf_mesh() -> ArrayMesh:
	# 10 arched, opaque 2-triangle diamond leaf blades (20 tris total) arranged in a natural 3D spray.
	# Zero ALPHA_SCISSOR / discard so PowerVR GE8320 HSR runs at full speed.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var leaf_specs: Array = [
		# Asymmetric 3D sprig angles (staggered directions + upright/sideways tilts so clumps read as organic 3D foliage, not flat stars)
		{"yaw": 0.20,  "pitch": 0.65, "roll": 0.45,  "len": 0.86, "wid": 0.34, "drop": 0.18},
		{"yaw": 1.15,  "pitch": 1.05, "roll": -0.52, "len": 0.80, "wid": 0.32, "drop": 0.14},
		{"yaw": 1.95,  "pitch": 0.55, "roll": 0.60,  "len": 0.88, "wid": 0.36, "drop": 0.20},
		{"yaw": 2.85,  "pitch": 1.18, "roll": -0.40, "len": 0.78, "wid": 0.31, "drop": 0.12},
		{"yaw": 3.70,  "pitch": 0.72, "roll": 0.50,  "len": 0.84, "wid": 0.34, "drop": 0.16},
		{"yaw": 4.65,  "pitch": 0.48, "roll": -0.58, "len": 0.86, "wid": 0.35, "drop": 0.18},
		{"yaw": 5.45,  "pitch": 1.10, "roll": 0.42,  "len": 0.76, "wid": 0.30, "drop": 0.12},
		{"yaw": 0.75,  "pitch": 1.32, "roll": -0.65, "len": 0.66, "wid": 0.28, "drop": 0.08},
		{"yaw": 2.45,  "pitch": 1.28, "roll": 0.68,  "len": 0.68, "wid": 0.29, "drop": 0.09},
		{"yaw": 4.15,  "pitch": 1.35, "roll": -0.60, "len": 0.65, "wid": 0.28, "drop": 0.08},
	]

	var norm_center := Vector3(0.0, -0.28, 0.0)
	for spec in leaf_specs:
		var yaw: float = float(spec["yaw"])
		var pitch: float = float(spec["pitch"])
		var roll: float = float(spec["roll"])
		var l: float = float(spec["len"])
		var w: float = float(spec["wid"])
		var drop: float = float(spec["drop"])

		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch) * Basis(Vector3.FORWARD, roll)
		# Local leaf points along +Z with width along X
		var p_root := basis * Vector3(0.0, -0.04, 0.03)
		var p_left := basis * Vector3(-w, 0.05, l * 0.46)
		var p_right := basis * Vector3(w, 0.05, l * 0.46)
		var p_tip := basis * Vector3(0.0, -drop, l)

		var n_root := (p_root - norm_center).normalized()
		var n_left := (p_left - norm_center).normalized()
		var n_right := (p_right - norm_center).normalized()
		var n_tip := (p_tip - norm_center).normalized()

		# Tri 1: root -> left -> tip
		st.set_normal(n_root); st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(p_root)
		st.set_normal(n_left); st.set_uv(Vector2(0.0, 0.5)); st.add_vertex(p_left)
		st.set_normal(n_tip);  st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(p_tip)
		# Tri 2: root -> tip -> right
		st.set_normal(n_root);  st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(p_root)
		st.set_normal(n_tip);   st.set_uv(Vector2(0.5, 0.0)); st.add_vertex(p_tip)
		st.set_normal(n_right); st.set_uv(Vector2(1.0, 0.5)); st.add_vertex(p_right)

	return st.commit()


func set_leaves_enabled(enable: bool) -> void:
	_enabled = enable
	visible = enable
	for cmmi in _cell_mmis:
		if is_instance_valid(cmmi):
			cmmi.visible = enable


func is_leaves_enabled() -> bool:
	return _enabled


func get_leaves_material() -> ShaderMaterial:
	return _mat


func rebuild_from_world(parent_node: Node, sub_tree_mmis: Array[Dictionary]) -> void:
	_init_material()
	for cmmi in _cell_mmis:
		if is_instance_valid(cmmi):
			cmmi.queue_free()
	_cell_mmis.clear()
	_cell_trees.clear()
	_total_baked_sprays = 0

	var seen_mmis: Dictionary = {}
	for item in sub_tree_mmis:
		if int(item.get("lod_level", -1)) != 0:
			continue
		var mmi := item.get("mmi") as MultiMeshInstance3D
		if mmi != null and is_instance_valid(mmi):
			seen_mmis[mmi.get_instance_id()] = true
			_register_tree_mmi(mmi)

	var tr := parent_node.get_node_or_null("terrain12x12") if parent_node != null else null
	if tr != null:
		for chunk in tr.get_children():
			for ch in chunk.get_children():
				if ch is MultiMeshInstance3D and ch.name.begins_with("ChunkTree_"):
					if ch.name.ends_with("_LOD1") or ch.name.ends_with("_LOD2"):
						continue
					if seen_mmis.has(ch.get_instance_id()):
						continue
					_register_tree_mmi(ch as MultiMeshInstance3D)

	_bake_static_cells()
	_cell_trees.clear()
	set_leaves_enabled(_enabled)


func _register_tree_mmi(mmi: MultiMeshInstance3D) -> void:
	if mmi == null or not is_instance_valid(mmi) or mmi.multimesh == null or mmi.multimesh.mesh == null:
		return
	var mesh := mmi.multimesh.mesh
	var anchors := _get_or_extract_anchors(mesh)
	if anchors.is_empty():
		return
	var g_xf := mmi.global_transform
	var mm := mmi.multimesh
	var count: int = mm.instance_count if mm.visible_instance_count < 0 else mini(mm.instance_count, mm.visible_instance_count)
	for i in count:
		var wxf := g_xf * mm.get_instance_transform(i)
		var cell := Vector2i(floori(wxf.origin.x / CELL_BATCH_M), floori(wxf.origin.z / CELL_BATCH_M))
		if not _cell_trees.has(cell):
			_cell_trees[cell] = []
		(_cell_trees[cell] as Array).append({
			"xf": wxf,
			"anchors": anchors,
		})


func _get_or_extract_anchors(mesh: Mesh) -> Array[Dictionary]:
	var mid := mesh.get_instance_id()
	if _variant_anchors.has(mid):
		return _variant_anchors[mid] as Array[Dictionary]

	var out: Array[Dictionary] = []
	if mesh.get_surface_count() <= 0:
		_variant_anchors[mid] = out
		return out
	var aabb := mesh.get_aabb()
	if aabb.size.y < 3.8 or aabb.size.x < 1.0:
		_variant_anchors[mid] = out
		return out

	var arr := mesh.surface_get_arrays(0)
	if arr.size() <= Mesh.ARRAY_INDEX:
		_variant_anchors[mid] = out
		return out
	var vs := arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var ns := arr[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var uvs := arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var idx := arr[Mesh.ARRAY_INDEX] as PackedInt32Array
	if vs.is_empty() or uvs.size() != vs.size() or idx.size() < 3:
		_variant_anchors[mid] = out
		return out

	var voxel_map: Dictionary = {}
	var min_fy := INF
	var max_fy := -INF
	var candidates: Array[Dictionary] = []

	for t in range(0, idx.size(), 3):
		var i0 := idx[t]
		var i1 := idx[t + 1]
		var i2 := idx[t + 2]
		var uv := (uvs[i0] + uvs[i1] + uvs[i2]) / 3.0
		# Master palette: foliage swatches reside on left strips (u < 0.30)
		if uv.x >= 0.30:
			continue
		var p0 := vs[i0]
		var p1 := vs[i1]
		var p2 := vs[i2]
		var center := (p0 + p1 + p2) / 3.0
		if center.y < aabb.position.y + aabb.size.y * 0.25:
			continue
		var fnrm := (p1 - p0).cross(p2 - p0)
		if fnrm.length_squared() < 0.00001:
			continue
		fnrm = fnrm.normalized()
		if ns.size() == vs.size():
			var vn := (ns[i0] + ns[i1] + ns[i2]).normalized()
			if vn.length_squared() > 0.5 and fnrm.dot(vn) < 0.0:
				fnrm = -fnrm
		var vkey := Vector3i(floori(center.x / ANCHOR_VOXEL_M), floori(center.y / ANCHOR_VOXEL_M), floori(center.z / ANCHOR_VOXEL_M))
		if voxel_map.has(vkey):
			continue
		voxel_map[vkey] = true
		min_fy = minf(min_fy, center.y)
		max_fy = maxf(max_fy, center.y)
		candidates.append({
			"pos": center + fnrm * 0.14,
			"nrm": fnrm,
			"uv": uv,
		})

	if candidates.is_empty():
		_variant_anchors[mid] = out
		return out

	var span_y := maxf(max_fy - min_fy, 0.5)
	var step: int = maxi(1, candidates.size() / MAX_CLUMPS_PER_TREE)
	var idx_pick := 0
	while idx_pick < candidates.size() and out.size() < MAX_CLUMPS_PER_TREE:
		var c: Dictionary = candidates[idx_pick]
		var cp: Vector3 = c["pos"]
		c["h_norm"] = clampf((cp.y - min_fy) / span_y, 0.0, 1.0)
		out.append(c)
		idx_pick += step

	_variant_anchors[mid] = out
	return out


func _bake_static_cells() -> void:
	for cell in _cell_trees.keys():
		var trees := _cell_trees[cell] as Array
		var spray_cnt := 0
		var min_p := Vector3(INF, INF, INF)
		var max_p := Vector3(-INF, -INF, -INF)
		for t in trees:
			var wxf: Transform3D = t["xf"]
			var anchors := t["anchors"] as Array[Dictionary]
			for anch in anchors:
				var w_pos := wxf * (anch["pos"] as Vector3)
				min_p = min_p.min(w_pos)
				max_p = max_p.max(w_pos)
				spray_cnt += 1
		if spray_cnt <= 0:
			continue

		var cell_center := (min_p + max_p) * 0.5
		var buf := PackedFloat32Array()
		buf.resize(spray_cnt * 16)
		var idx := 0
		for t in trees:
			var wxf: Transform3D = t["xf"]
			var basis_rot := wxf.basis.orthonormalized()
			var anchors := t["anchors"] as Array[Dictionary]
			for a_idx in anchors.size():
				var anch: Dictionary = anchors[a_idx]
				var lp: Vector3 = anch["pos"]
				var loc_pos := (wxf * lp) - cell_center
				var w_nrm := (basis_rot * (anch["nrm"] as Vector3)).normalized()
				var up_ref := Vector3.UP if absf(w_nrm.y) < 0.92 else Vector3.FORWARD
				var tangent := up_ref.cross(w_nrm).normalized()
				var bitangent := tangent.cross(w_nrm).normalized()
				var yaw_rnd := fmod(absf(lp.x * 3.7 + lp.z * 5.3 + float(a_idx) * 1.9), TAU)
				var scl := 1.12 + 0.44 * fmod(absf(lp.y * 2.1 + lp.x * 4.3), 1.0)
				var clump_basis := Basis(tangent, w_nrm, bitangent) * Basis(Vector3.UP, yaw_rnd) * Basis.from_scale(Vector3(scl, scl, scl))

				var uv: Vector2 = anch["uv"]
				var h_norm: float = float(anch["h_norm"])
				var g_tree: float = clampf(lp.y / 6.0, 0.0, 1.0)
				var o := idx * 16
				buf[o + 0] = clump_basis.x.x
				buf[o + 1] = clump_basis.y.x
				buf[o + 2] = clump_basis.z.x
				buf[o + 3] = loc_pos.x
				buf[o + 4] = clump_basis.x.y
				buf[o + 5] = clump_basis.y.y
				buf[o + 6] = clump_basis.z.y
				buf[o + 7] = loc_pos.y
				buf[o + 8] = clump_basis.x.z
				buf[o + 9] = clump_basis.y.z
				buf[o + 10] = clump_basis.z.z
				buf[o + 11] = loc_pos.z
				buf[o + 12] = uv.x
				buf[o + 13] = uv.y
				buf[o + 14] = h_norm
				buf[o + 15] = g_tree
				idx += 1

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.use_custom_data = true
		mm.mesh = leaf_mesh
		mm.instance_count = spray_cnt
		mm.buffer = buf

		var cmmi := MultiMeshInstance3D.new()
		cmmi.name = "ClipmapLeavesCell_%d_%d" % [cell.x, cell.y]
		cmmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		cmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cmmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		cmmi.material_override = _mat
		cmmi.multimesh = mm
		cmmi.position = cell_center
		cmmi.custom_aabb = AABB((min_p - cell_center) - Vector3(2.5, 2.5, 2.5), (max_p - min_p) + Vector3(5.0, 5.0, 5.0))
		cmmi.visibility_range_end = LEAF_RANGE_M + 22.0
		cmmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		cmmi.visible = _enabled
		add_child(cmmi)
		_cell_mmis.append(cmmi)
		_total_baked_sprays += spray_cnt


func force_update(_force_pack: bool = true) -> void:
	# Static spatial batches require zero runtime repacking
	pass
