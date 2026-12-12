@tool
class_name SnowbankBaker
extends RefCounted
## Shared Method-3 Baker: Generates snowbank_mound.tres and scatters sculpted 3D
## snowbank mounds around House walls, granite boulders, and pine trunks.
## Called by both cli_bake_snowbank_mounds.gd (CLI) and TreeManager ("Regenerate All").

const MOUND_MESH_PATH := "res://models/game_ready/snowbank_mound.tres"
const HEIGHTMAP_PATH := "res://resources/terrain_snow_heightmap.res"
const MOUND_SHADER_PATH := "res://shaders/snow_mound.gdshader"
const PATH_MASK_PATH := "res://texture/terrain_path_mask.png"


static func build_mounds_in_scene(scene_root: Node, owner_root: Node = null, max_world_mounds: int = 760) -> int:
	if scene_root == null:
		return 0

	var mound_mesh: Mesh = null
	if ResourceLoader.exists(MOUND_MESH_PATH):
		mound_mesh = ResourceLoader.load(MOUND_MESH_PATH) as Mesh
	if mound_mesh == null:
		mound_mesh = build_snowbank_mound_mesh()
		ResourceSaver.save(mound_mesh, MOUND_MESH_PATH)
		mound_mesh = ResourceLoader.load(MOUND_MESH_PATH) as Mesh

	var hg: Resource = ResourceLoader.load(HEIGHTMAP_PATH) if ResourceLoader.exists(HEIGHTMAP_PATH) else null
	if hg == null:
		push_warning("[SnowbankBaker] Missing %s; skipping snowbank mound regeneration." % HEIGHTMAP_PATH)
		return 0

	var path_img: Image = null
	var abs_pm := ProjectSettings.globalize_path(PATH_MASK_PATH)
	if FileAccess.file_exists(abs_pm):
		var im := Image.new()
		if im.load(abs_pm) == OK:
			if im.is_compressed():
				im.decompress()
			path_img = im

	var old := scene_root.get_node_or_null("SnowbankMounds")
	if old != null:
		old.get_parent().remove_child(old)
		old.free()

	var shader := ResourceLoader.load(MOUND_SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("palette_uv", Vector2(0.2813, 0.5))
	mat.set_shader_parameter("cull_distance", 50.0)

	var container := Node3D.new()
	container.name = "SnowbankMounds"
	scene_root.add_child(container)
	if owner_root != null:
		container.owner = owner_root

	var placements: Array[Transform3D] = []
	var house_pos := Vector3(-22.0, 9.3, -20.0)
	var hn := scene_root.get_node_or_null("House") as Node3D
	if hn != null:
		house_pos = hn.position
	var fire_pos := Vector3(-18.0, 7.795, -20.5)
	var fn := scene_root.get_node_or_null("Campfire") as Node3D
	if fn != null:
		fire_pos = fn.position

	# 1. Thick wind-piled snowbanks banked against Cottage exterior walls (leave doorway front clear)
	var cabin_banks := [
		{"off": Vector3(-1.35, 0.0, -3.05), "yaw": 0.05, "scale": Vector3(1.15, 0.95, 0.95)},
		{"off": Vector3(0.05, 0.0, -3.12),  "yaw": -0.04, "scale": Vector3(1.25, 1.05, 1.0)},
		{"off": Vector3(1.40, 0.0, -3.02),  "yaw": 0.08, "scale": Vector3(1.10, 0.92, 0.90)},
		{"off": Vector3(-2.45, 0.0, -1.65), "yaw": PI * 0.5, "scale": Vector3(1.18, 0.98, 0.95)},
		{"off": Vector3(-2.42, 0.0, 0.15),  "yaw": PI * 0.48, "scale": Vector3(1.22, 0.92, 0.90)},
		{"off": Vector3(-2.38, 0.0, 1.90),  "yaw": PI * 0.54, "scale": Vector3(1.05, 0.80, 0.85)},
		{"off": Vector3(2.45, 0.0, -1.55),  "yaw": -PI * 0.5, "scale": Vector3(1.15, 0.90, 0.95)},
		{"off": Vector3(2.42, 0.0, 0.25),   "yaw": -PI * 0.52, "scale": Vector3(1.18, 0.88, 0.90)},
		{"off": Vector3(2.38, 0.0, 2.05),   "yaw": -PI * 0.46, "scale": Vector3(1.02, 0.78, 0.85)},
		{"off": Vector3(1.45, 0.0, 3.35),   "yaw": PI - 0.15, "scale": Vector3(1.05, 0.75, 0.85)},
	]
	for cb in cabin_banks:
		var o: Vector3 = cb["off"]
		var wx: float = house_pos.x + o.x
		var wz: float = house_pos.z + o.z
		var wy: float = float(hg.call("sample_height", wx, wz))
		var b := _aligned_basis(hg, wx, wz, float(cb["yaw"]), cb["scale"] as Vector3)
		placements.append(Transform3D(b, Vector3(wx, wy, wz)))

	# 2. Wind-shadow snowbanks nested at boulders & canopy trees across [-105..145]
	var terrain := scene_root.get_node_or_null("terrain12x12") as Node3D
	var wind_dir := Vector2(0.86, 0.51).normalized()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9091
	var candidates: Array[Transform3D] = []

	if terrain != null:
		for ch in terrain.get_children():
			if not (ch is MeshInstance3D and ch.name.begins_with("Chunk_")):
				continue
			var ch_xf := terrain.transform * (ch as Node3D).transform
			for sub in ch.get_children():
				if not (sub is MultiMeshInstance3D and sub.name.begins_with("ChunkTree_")):
					continue
				if sub.name.ends_with("_LOD1") or sub.name.ends_with("_LOD2"):
					continue
				var mmi := sub as MultiMeshInstance3D
				var mm := mmi.multimesh
				if mm == null or mm.mesh == null:
					continue
				var fname := mm.mesh.resource_path.get_file()
				var is_rock := fname.begins_with("stone")
				var is_tree := (fname == "tree_new.tres" or fname == "tree03.tres" or fname == "tree07.tres" or fname == "tree05.tres")
				if not is_rock and not is_tree:
					continue
				for idx in mm.instance_count:
					var t := ch_xf * mm.get_instance_transform(idx)
					var wx: float = t.origin.x
					var wz: float = t.origin.z
					if wx < -105.0 or wx > 145.0 or wz < -105.0 or wz > 145.0:
						continue
					var sy: float = float(hg.call("sample_height", wx, wz))
					if sy <= 0.65 or float(hg.call("sample_ny", wx, wz)) < 0.72:
						continue
					if Vector2(wx - house_pos.x, wz - house_pos.z).length() < 6.5:
						continue
					if Vector2(wx - fire_pos.x, wz - fire_pos.z).length() < 4.5:
						continue
					if _sample_path(path_img, hg, wx, wz) > 0.22:
						continue
					if is_tree and rng.randf() > 0.55:
						continue
					if is_rock and rng.randf() > 0.72:
						continue
					var push_dist := 0.92 if is_rock else 0.88
					var mx: float = wx + wind_dir.x * push_dist + rng.randf_range(-0.28, 0.28)
					var mz: float = wz + wind_dir.y * push_dist + rng.randf_range(-0.28, 0.28)
					var my: float = float(hg.call("sample_height", mx, mz))
					if my <= 0.55 or float(hg.call("sample_ny", mx, mz)) < 0.72:
						continue
					var s_xy := rng.randf_range(0.95, 1.45) if is_rock else rng.randf_range(1.10, 1.75)
					var s_h := rng.randf_range(0.75, 1.15) if is_rock else rng.randf_range(0.85, 1.28)
					var yaw := atan2(wind_dir.x, wind_dir.y) + rng.randf_range(-0.55, 0.55)
					var bs := _aligned_basis(hg, mx, mz, yaw, Vector3(s_xy, s_h, s_xy * rng.randf_range(0.85, 1.15)))
					candidates.append(Transform3D(bs, Vector3(mx, my, mz)))

	if candidates.size() > max_world_mounds:
		var step := float(candidates.size()) / float(max_world_mounds)
		var f_idx := 0.0
		while int(f_idx) < candidates.size() and placements.size() < max_world_mounds + 12:
			placements.append(candidates[int(f_idx)])
			f_idx += step
	else:
		placements.append_array(candidates)

	var quads := {
		"Snowbanks_SW": [],
		"Snowbanks_SE": [],
		"Snowbanks_NW": [],
		"Snowbanks_NE": [],
	}
	for p in placements:
		var qx := "E" if p.origin.x >= 0.0 else "W"
		var qz := "S" if p.origin.z >= 0.0 else "N"
		(quads["Snowbanks_%s%s" % [qz, qx]] as Array).append(p)

	for qname in quads:
		var arr: Array = quads[qname]
		if arr.is_empty():
			continue
		var mmi := MultiMeshInstance3D.new()
		mmi.name = qname
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mmi.visibility_range_end = 56.0
		mmi.visibility_range_end_margin = 4.0

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.use_custom_data = false
		mm.mesh = mound_mesh
		mm.instance_count = arr.size()

		var aabb := AABB()
		var has_b := false
		for i in arr.size():
			var xf: Transform3D = arr[i]
			mm.set_instance_transform(i, xf)
			var inst_box := xf * mound_mesh.get_aabb()
			aabb = inst_box if not has_b else aabb.merge(inst_box)
			has_b = true
		mmi.multimesh = mm
		mmi.custom_aabb = aabb.grow(1.0)
		container.add_child(mmi)
		if owner_root != null:
			mmi.owner = owner_root

	print("[SnowbankBaker] Placed %d snowbank mounds across %d quadrant batches." % [placements.size(), container.get_child_count()])
	return placements.size()


static func _sample_path(path_img: Image, hg: Resource, wx: float, wz: float) -> float:
	if path_img == null or hg == null:
		return 0.0
	var bmin: Vector2 = hg.get("bounds_min")
	var bsz: Vector2 = hg.get("bounds_size")
	var pw := path_img.get_width()
	var ph := path_img.get_height()
	var px := clampi(floori((wx - bmin.x) / bsz.x * float(pw)), 0, pw - 1)
	var py := clampi(floori((wz - bmin.y) / bsz.y * float(ph)), 0, ph - 1)
	return path_img.get_pixel(px, py).r


static func _aligned_basis(hg: Resource, wx: float, wz: float, yaw: float, scale_v: Vector3) -> Basis:
	const EPS := 0.8
	var dhx := (float(hg.call("sample_height", wx + EPS, wz)) - float(hg.call("sample_height", wx - EPS, wz))) / (2.0 * EPS)
	var dhz := (float(hg.call("sample_height", wx, wz + EPS)) - float(hg.call("sample_height", wx, wz - EPS))) / (2.0 * EPS)
	var slope_n := Vector3(-dhx, 1.0, -dhz).normalized()
	var tilt_n := Vector3.UP.lerp(slope_n, 0.55).normalized()
	return Basis(Quaternion(Vector3.UP, tilt_n)) * Basis(Vector3.UP, yaw) * Basis.from_scale(scale_v)


static func build_snowbank_mound_mesh() -> ArrayMesh:
	const SEGS := 7
	const UV_SNOW := Vector2(0.2813, 0.5)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var top_pt := Vector3(0.0, 0.56, 0.14)
	var mid_pts: Array[Vector3] = []
	var base_pts: Array[Vector3] = []
	for i in SEGS:
		var ang := TAU * float(i) / float(SEGS)
		var sx := cos(ang)
		var sz := sin(ang)
		var r_x := 1.08 + 0.10 * sin(ang * 2.0)
		var r_z := 0.86 if sz >= 0.0 else 1.24
		mid_pts.append(Vector3(sx * r_x * 0.58, 0.34 + 0.04 * cos(ang), sz * r_z * 0.58))
		base_pts.append(Vector3(sx * r_x, -0.22, sz * r_z))

	var norm_origin := Vector3(0.0, -0.35, 0.0)
	var n_top := (top_pt - norm_origin).normalized()
	var n_mid: Array[Vector3] = []
	var n_base: Array[Vector3] = []
	for i in SEGS:
		n_mid.append((mid_pts[i] - norm_origin).normalized())
		n_base.append((base_pts[i] - norm_origin).normalized())

	for i in SEGS:
		var ni := (i + 1) % SEGS
		st.set_normal(n_top);     st.set_uv(UV_SNOW); st.add_vertex(top_pt)
		st.set_normal(n_mid[i]);  st.set_uv(UV_SNOW); st.add_vertex(mid_pts[i])
		st.set_normal(n_mid[ni]); st.set_uv(UV_SNOW); st.add_vertex(mid_pts[ni])

		st.set_normal(n_mid[i]);   st.set_uv(UV_SNOW); st.add_vertex(mid_pts[i])
		st.set_normal(n_base[ni]); st.set_uv(UV_SNOW); st.add_vertex(base_pts[ni])
		st.set_normal(n_mid[ni]);  st.set_uv(UV_SNOW); st.add_vertex(mid_pts[ni])

		st.set_normal(n_mid[i]);   st.set_uv(UV_SNOW); st.add_vertex(mid_pts[i])
		st.set_normal(n_base[i]);  st.set_uv(UV_SNOW); st.add_vertex(base_pts[i])
		st.set_normal(n_base[ni]); st.set_uv(UV_SNOW); st.add_vertex(base_pts[ni])

	st.index()
	return st.commit()
