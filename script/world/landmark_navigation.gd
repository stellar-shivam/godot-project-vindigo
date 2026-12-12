@tool
extends Node3D
class_name LandmarkNavigation
## Diegetic world navigation & horror atmosphere landmarks (zero HUD clutter, ~3 draw calls total):
##   - 3 weathered wooden fingerpost signposts pointing at true landmark azimuths (with chalk Label3Ds)
##   - Trail-edge pale chalk-blaze cedar stakes catching moonlight & flashlight sweeps
##   - Abandoned Cabin porch entry arch, walkable step ramp & flickering amber oil lantern
##   - Rotted lakeside wooden cove dock extending into South Lake with mooring post oil lantern
##   - Rising campfire smoke plume visible above the pine canopy

const WOOD_SHADER := preload("res://shaders/vindigo_max.gdshader")
const LANTERN_SHADER := preload("res://shaders/lantern_glow.gdshader")
const SMOKE_SHADER := preload("res://shaders/campfire_smoke.gdshader")

# Master Atlas (256x128) UV regions: Top band y=0..31 patterns + Bottom band y=96..127 solid swatches
const UV_PLANK_DOCK_A := Rect2(96.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_PLANK_SIGN := Rect2(104.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_PLANK_DOCK_B := Rect2(112.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_PLANK_PORCH := Rect2(120.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_PLANK_WIDE := Rect2(96.5 / 256.0, 0.5 / 128.0, 23.0 / 256.0, 31.0 / 128.0)

const UV_WOOD_ROT := Rect2(128.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_WOOD_DOCK_WET := Rect2(136.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_WOOD_POST := Rect2(144.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)
const UV_WOOD_TIMBER_DARK := Rect2(152.5 / 256.0, 0.5 / 128.0, 7.0 / 256.0, 31.0 / 128.0)

const UV_STONE_BRACE := Rect2(160.5 / 256.0, 0.5 / 128.0, 15.0 / 256.0, 31.0 / 128.0)
const UV_BLAZE_SIGN := Rect2(224.5 / 256.0, 0.5 / 128.0, 15.0 / 256.0, 31.0 / 128.0)
const UV_BLAZE_STAKE := Rect2(240.5 / 256.0, 0.5 / 128.0, 15.0 / 256.0, 31.0 / 128.0)

const UV_IRON_SIGN := Rect2(52.0 / 256.0, 100.0 / 128.0, 0.0, 0.0) # row 0 col 6
const UV_IRON_FIXTURE := Rect2(60.0 / 256.0, 100.0 / 128.0, 0.0, 0.0) # row 0 col 7

@export var baked_lantern_positions: PackedVector3Array = PackedVector3Array()
@export var bake_landmarks: bool = false:
	set(val):
		bake_landmarks = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			bake_into_scene(get_tree().edited_scene_root)
			notify_property_list_changed()

var _lantern_positions: PackedVector3Array = PackedVector3Array()
var _smoke_mesh: MeshInstance3D = null
var _campfire: Node3D = null
var _weather_mgr: Node = null
var _time_mgr: Node = null
var _cam: Camera3D = null
var _local_player: Node3D = null
var _player_scan_accum: float = 1.0
var _sign_labels: Array[Dictionary] = []
var _label_accum: float = 0.0


func _ready() -> void:
	add_to_group("landmark_navigation")
	if Engine.is_editor_hint():
		return
	if get_node_or_null("LandmarksWoodBatch") != null:
		_bind_baked_children()
		return
	call_deferred("_build_all")


func _bind_baked_children() -> void:
	var parent_node := get_parent()
	_campfire = parent_node.get_node_or_null("Campfire") as Node3D if parent_node != null else null
	_weather_mgr = parent_node.get_node_or_null("WeatherManager") if parent_node != null else null
	_time_mgr = parent_node.get_node_or_null("TimeManager") if parent_node != null else null
	_lantern_positions = baked_lantern_positions.duplicate()
	_smoke_mesh = get_node_or_null("CampfireSmokePlume") as MeshInstance3D
	var wood_mi := get_node_or_null("LandmarksWoodBatch") as MeshInstance3D
	if wood_mi != null and wood_mi.material_override != null and _time_mgr != null and _time_mgr.has_method("register_unified_material"):
		_time_mgr.call("register_unified_material", wood_mi.material_override)
	_sign_labels.clear()
	var labels_root := get_node_or_null("SignpostLabels")
	if labels_root != null:
		for child in labels_root.get_children():
			if child is Label3D:
				var lbl := child as Label3D
				_sign_labels.append({"label": lbl, "world_pos": lbl.global_position})


func bake_into_scene(owner_root: Node = null) -> void:
	for cname in ["LandmarksWoodBatch", "LandmarkLanternCores", "LandmarkColliders", "SignpostLabels", "CampfireSmokePlume"]:
		var old := get_node_or_null(cname)
		if old != null:
			remove_child(old)
			old.free()
	_build_all()
	baked_lantern_positions = _lantern_positions.duplicate()
	if owner_root != null:
		for child in get_children():
			_set_owner_recursive(child, owner_root)


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	node.owner = owner_root
	for ch in node.get_children():
		_set_owner_recursive(ch, owner_root)


func get_lantern_positions() -> PackedVector3Array:
	return _lantern_positions


func _build_all() -> void:
	var w3d := get_world_3d()
	if w3d == null:
		return
	var ss := w3d.direct_space_state
	if ss == null:
		return

	_lantern_positions.clear()
	_sign_labels.clear()

	var wood_st := SurfaceTool.new()
	wood_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var lantern_st := SurfaceTool.new()
	lantern_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var col_body := StaticBody3D.new()
	col_body.name = "LandmarkColliders"
	col_body.collision_layer = 1
	col_body.collision_mask = 0
	add_child(col_body)

	var labels_root := Node3D.new()
	labels_root.name = "SignpostLabels"
	add_child(labels_root)

	var parent_node := get_parent()
	_campfire = parent_node.get_node_or_null("Campfire") as Node3D if parent_node != null else null
	_weather_mgr = parent_node.get_node_or_null("WeatherManager") if parent_node != null else null
	_time_mgr = parent_node.get_node_or_null("TimeManager") if parent_node != null else null
	var house := parent_node.get_node_or_null("House") as Node3D if parent_node != null else null
	var baker := parent_node.get_node_or_null("TerrainWorldMapBaker") as Node3D if parent_node != null else null

	var cabin_target := Vector2(-22.0, -20.0)
	var dock_target := Vector2(10.0, 85.4)

	# 1. Cabin Porch Entry Arch, Step Ramp & Porch Oil Lantern
	var house_pos := house.global_position if house != null else Vector3(-22.0, 9.0, -23.0)
	_build_cabin_porch(wood_st, lantern_st, col_body, ss, house_pos)

	# 2. Rotted South Lake Cove Dock & Mooring Post Oil Lantern
	_build_lake_dock(wood_st, lantern_st, col_body, ss)

	# 3. Signposts + Trail-Edge Chalk-Blaze Stakes along LakeTrailPath & DirtTrailPath
	var lake_path_node := baker.get_node_or_null("LakeTrailPath") as Path3D if baker != null else null
	var dirt_path_node := baker.get_node_or_null("DirtTrailPath") as Path3D if baker != null else null

	# 3a. Spawn Clearing Junction Signpost (clearly framed in initial view & clear of HUD)
	var spawn_sign_xz := Vector2(0.35, -4.75)
	var spawn_sign_y := _ground_y(ss, spawn_sign_xz.x, spawn_sign_xz.y, 4.0)
	_build_signpost(
		wood_st, col_body, labels_root,
		Vector3(spawn_sign_xz.x, spawn_sign_y, spawn_sign_xz.y),
		[
			{"text": "CABIN & CAMP", "dir": cabin_target - spawn_sign_xz, "height": 1.66},
			{"text": "LAKE DOCK", "dir": Vector2(10.2, 13.8) - spawn_sign_xz, "height": 1.34},
		]
	)

	var mid_sign_s: float = -100.0
	if lake_path_node != null and lake_path_node.curve != null and lake_path_node.curve.get_baked_length() > 10.0:
		var lc := lake_path_node.curve
		var l_xf := lake_path_node.global_transform
		var total_l := lc.get_baked_length()

		# 3b. Mid-Trail Fork Signpost
		mid_sign_s = total_l * 0.46
		var mid_info := _sample_curve_frame(lc, l_xf, mid_sign_s)
		var mid_p: Vector3 = mid_info["pos"]
		var mid_fwd: Vector3 = mid_info["fwd"]
		var mid_right: Vector3 = mid_info["right"]
		var mid_xz := Vector2(mid_p.x + mid_right.x * 2.15, mid_p.z + mid_right.z * 2.15)
		var mid_y := _ground_y(ss, mid_xz.x, mid_xz.y, mid_p.y)
		if mid_y > 0.15:
			_build_signpost(
				wood_st, col_body, labels_root,
				Vector3(mid_xz.x, mid_y, mid_xz.y),
				[
					{"text": "LAKE DOCK", "dir": Vector2(mid_fwd.x, mid_fwd.z), "height": 1.66},
					{"text": "CAMP & CABIN", "dir": Vector2(-mid_fwd.x, -mid_fwd.z), "height": 1.34},
				]
			)

		# 3c. Lake Trailhead Signpost overlooking Cove Dock (placed inland-East at -right)
		var cove_s := maxf(total_l - 7.8, total_l * 0.78)
		var cove_info := _sample_curve_frame(lc, l_xf, cove_s)
		var cove_p: Vector3 = cove_info["pos"]
		var cove_fwd: Vector3 = cove_info["fwd"]
		var cove_right: Vector3 = cove_info["right"]
		var cove_xz := Vector2(cove_p.x - cove_right.x * 2.10, cove_p.z - cove_right.z * 2.10)
		var cove_y := _ground_y(ss, cove_xz.x, cove_xz.y, cove_p.y)
		if cove_y > 0.25:
			_build_signpost(
				wood_st, col_body, labels_root,
				Vector3(cove_xz.x, cove_y, cove_xz.y),
				[
					{"text": "LAKE PIER", "dir": dock_target - cove_xz, "height": 1.66},
					{"text": "WOODS TRAIL", "dir": Vector2(-cove_fwd.x, -cove_fwd.z), "height": 1.34},
				]
			)

		# 3d. Trail-Edge Pale Chalk-Blaze Stakes along LakeTrailPath
		var s := 7.8
		var stake_idx := 0
		while s < total_l - 10.5:
			if absf(s - mid_sign_s) > 4.6:
				var f := _sample_curve_frame(lc, l_xf, s)
				var sp: Vector3 = f["pos"]
				var sr: Vector3 = f["right"]
				var side := 1.0 if (stake_idx % 2 == 0) else -1.0
				var sx := sp.x + sr.x * (side * 2.04)
				var sz := sp.z + sr.z * (side * 2.04)
				var sy := _ground_y(ss, sx, sz, sp.y)
				if sy > 0.14:
					_build_trail_stake(wood_st, Vector3(sx, sy, sz), Vector2(sp.x - sx, sp.z - sz), stake_idx)
				stake_idx += 1
			s += 7.6

	# 3e. Trail-Edge Stakes along DirtTrailPath toward Cabin
	if dirt_path_node != null and dirt_path_node.curve != null:
		var dc := dirt_path_node.curve
		var d_xf := dirt_path_node.global_transform
		var dl := dc.get_baked_length()
		var ds := 6.0
		var d_idx := 0
		while ds < dl - 3.5:
			var f2 := _sample_curve_frame(dc, d_xf, ds)
			var dp: Vector3 = f2["pos"]
			var dr: Vector3 = f2["right"]
			var side2 := -1.0 if (d_idx % 2 == 0) else 1.0
			var sx2 := dp.x + dr.x * (side2 * 2.10)
			var sz2 := dp.z + dr.z * (side2 * 2.10)
			var sy2 := _ground_y(ss, sx2, sz2, dp.y)
			if sy2 > 0.2:
				_build_trail_stake(wood_st, Vector3(sx2, sy2, sz2), Vector2(dp.x - sx2, dp.z - sz2), d_idx + 17)
			d_idx += 1
			ds += 6.2

	# 4. Commit batched Wood + Chalk + Iron ArrayMesh (1 draw call via MMI3D)
	wood_st.index()
	var wood_mesh := wood_st.commit()
	var wood_mat := ShaderMaterial.new()
	wood_mat.shader = WOOD_SHADER
	wood_mat.set_shader_parameter("saturation_day", 1.02)
	wood_mat.set_shader_parameter("saturation_night", 0.58)
	wood_mat.set_shader_parameter("sky_fill", 0.50)
	wood_mat.set_shader_parameter("shade_floor", 0.18)
	wood_mat.set_shader_parameter("under_mildew_strength", 1.0)
	wood_mat.set_shader_parameter("enable_blaze", true)
	wood_mat.set_shader_parameter("enable_wet_film", false)
	wood_mat.set_shader_parameter("wet_top_darken", 0.38)
	wood_mat.set_shader_parameter("wet_side_darken", 0.38)
	if _time_mgr != null and _time_mgr.has_method("register_unified_material"):
		_time_mgr.call("register_unified_material", wood_mat)
	var wood_mi := MeshInstance3D.new()
	wood_mi.name = "LandmarksWoodBatch"
	wood_mi.mesh = wood_mesh
	wood_mi.material_override = wood_mat
	wood_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wood_mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(wood_mi)

	# 5. Commit batched Oil Lantern Cores (1 draw call, zero dynamic GPU lights)
	lantern_st.index()
	var lantern_mesh := lantern_st.commit()
	var lantern_mat := ShaderMaterial.new()
	lantern_mat.shader = LANTERN_SHADER
	var lantern_mi := MeshInstance3D.new()
	lantern_mi.name = "LandmarkLanternCores"
	lantern_mi.mesh = lantern_mesh
	lantern_mi.material_override = lantern_mat
	lantern_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lantern_mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(lantern_mi)

	# 6. Build Rising Campfire Smoke Column (1 draw call)
	_build_campfire_smoke()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_label_accum += delta
	if _label_accum < 0.22:
		return
	_label_accum = 0.0

	if _smoke_mesh != null:
		var fire_lit: bool = true
		if _campfire != null and "lit" in _campfire:
			fire_lit = bool(_campfire.get("lit"))
		if _smoke_mesh.visible != fire_lit:
			_smoke_mesh.visible = fire_lit

	if _sign_labels.is_empty():
		return
	if _cam == null or not is_instance_valid(_cam):
		var vp := get_viewport()
		_cam = vp.get_camera_3d() if vp != null else null

	var night: float = 0.0
	if _weather_mgr != null:
		night = clampf(float(_weather_mgr.get("night_factor")), 0.0, 1.0)

	var flash_on := false
	var flash_origin := Vector3.ZERO
	var flash_dir := Vector3(0.0, 0.0, -1.0)
	_player_scan_accum += 0.22
	if _local_player == null or not is_instance_valid(_local_player) or _player_scan_accum >= 0.75:
		_player_scan_accum = 0.0
		var local_players := get_tree().get_nodes_in_group("local_player")
		if local_players.is_empty():
			local_players = get_tree().get_nodes_in_group("player")
		_local_player = (local_players[0] as Node3D) if not local_players.is_empty() else null
	if _local_player != null and "spot_light" in _local_player:
		var sl := _local_player.get("spot_light") as SpotLight3D
		if sl != null and sl.visible and sl.light_energy > 0.05:
			flash_on = true
			flash_origin = sl.global_position
			flash_dir = -sl.global_transform.basis.z

	var base_gain := lerpf(0.95, 0.20, night)
	var cam_p := _cam.global_position if _cam != null else Vector3.ZERO

	for item in _sign_labels:
		var lbl := item["label"] as Label3D
		if lbl == null:
			continue
		var wp: Vector3 = item["world_pos"]
		var d_cam := cam_p.distance_to(wp) if _cam != null else 0.0
		if d_cam >= 25.5:
			if lbl.visible:
				lbl.visible = false
			continue
		if not lbl.visible:
			lbl.visible = true

		var flash_boost: float = 0.0
		if flash_on:
			var to_lbl := wp - flash_origin
			var dist := to_lbl.length()
			if dist > 0.1 and dist < 24.0:
				var cos_a := (to_lbl / dist).dot(flash_dir)
				if cos_a > 0.72:
					var cone := clampf((cos_a - 0.72) / 0.24, 0.0, 1.0)
					var att := clampf(1.0 - dist / 24.0, 0.0, 1.0)
					flash_boost = cone * att * 0.80

		var dist_fade := 1.0 - clampf((d_cam - 15.0) / 10.0, 0.0, 1.0)
		var g := clampf((base_gain + flash_boost) * dist_fade, 0.06, 1.0)
		var fg_c := Color(0.76 * g, 0.72 * g, 0.61 * g)
		var ol_c := Color(0.08 * g, 0.06 * g, 0.04 * g)
		if _time_mgr != null and _time_mgr.has_method("compute_fog_at"):
			var fog_res: Color = _time_mgr.call("compute_fog_at", wp, cam_p)
			var fc := Color(fog_res.r, fog_res.g, fog_res.b)
			var fa := fog_res.a
			fg_c = fg_c.lerp(fc, fa)
			ol_c = ol_c.lerp(fc, fa * 0.85)
		lbl.modulate = Color(fg_c.r, fg_c.g, fg_c.b, clampf(dist_fade, 0.0, 1.0))
		lbl.outline_modulate = Color(ol_c.r, ol_c.g, ol_c.b, clampf(dist_fade, 0.0, 1.0))


# ---------------------------------------------------------------------------
# Structure Builders
# ---------------------------------------------------------------------------
func _build_signpost(wood_st: SurfaceTool, col_body: StaticBody3D, labels_root: Node3D, base_pos: Vector3, boards: Array) -> void:
	var seed_v: float = base_pos.x * 13.7 + base_pos.z * 7.3
	var lean_x: float = sin(seed_v * 1.9) * 0.055
	var lean_z: float = cos(seed_v * 2.7) * 0.065
	var post_basis := Basis(Vector3.RIGHT, lean_x) * Basis(Vector3.FORWARD, lean_z)
	var post_xf := Transform3D(post_basis, base_pos)

	# Anchored base plinth + crooked weathered vertical post (-0.30..+1.88m)
	_add_box(wood_st, Transform3D(Basis(Vector3.UP, sin(seed_v) * 0.18), base_pos + Vector3(0.0, 0.04, 0.0)), Vector3(0.32, 0.24, 0.32), UV_STONE_BRACE)
	_add_box(wood_st, post_xf * Transform3D(Basis(), Vector3(0.0, 0.79, 0.0)), Vector3(0.11, 2.18, 0.11), UV_WOOD_POST)
	# Worn chalk top collar + chipped cap catching flashlights
	_add_box(wood_st, post_xf * Transform3D(Basis(), Vector3(0.0, 1.80, 0.0)), Vector3(0.122, 0.11, 0.122), UV_BLAZE_SIGN)
	_add_box(wood_st, post_xf * Transform3D(Basis(Vector3.FORWARD, 0.07), Vector3(0.0, 1.89, 0.0)), Vector3(0.135, 0.042, 0.125), UV_WOOD_POST)

	# Post collider
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.12
	cyl.height = 2.0
	cs.shape = cyl
	cs.position = base_pos + Vector3(0.0, 0.95, 0.0)
	col_body.add_child(cs)

	# Crooked, split, dusty arrow planks aligned to true horizontal azimuths
	for b_idx in boards.size():
		var b_info: Dictionary = boards[b_idx]
		var txt := str(b_info["text"])
		var dir2 := (b_info["dir"] as Vector2)
		if dir2.length_squared() < 0.001:
			dir2 = Vector2(0.0, -1.0)
		dir2 = dir2.normalized()
		var h_y := float(b_info["height"])
		var theta := atan2(-dir2.y, dir2.x)
		var board_seed := seed_v + float(b_idx) * 4.3
		var yaw_jit := sin(board_seed * 2.1) * 0.045
		var roll_jit := -0.055 + sin(board_seed * 3.7) * 0.075
		var rot := (post_basis * Basis(Vector3.UP, theta + yaw_jit) * Basis(Vector3.RIGHT, sin(board_seed) * 0.03) * Basis(Vector3.BACK, roll_jit)).orthonormalized()
		var b_xf := Transform3D(rot, post_xf * Vector3(0.0, h_y, 0.0))

		# Rusted iron strap around post + main pointed arrow board + dark weather notch
		_add_box(wood_st, b_xf * Transform3D(Basis(), Vector3(-0.02, 0.0, 0.0)), Vector3(0.14, 0.195, 0.068), UV_IRON_SIGN)
		_add_arrow_plank(wood_st, b_xf, UV_PLANK_SIGN, UV_BLAZE_SIGN)
		var notch_x: float = 0.42 + sin(board_seed * 5.1) * 0.24
		var notch_y: float = 0.088 if (b_idx % 2 == 0) else -0.088
		_add_box(wood_st, b_xf * Transform3D(Basis(Vector3.BACK, 0.16), Vector3(notch_x, notch_y, 0.0)), Vector3(0.14, 0.036, 0.050), UV_WOOD_ROT)

		# Double-sided chalk Label3Ds following the crooked board basis
		var world_lbl_pos := b_xf * Vector3(0.48, 0.0, 0.0)
		for side in [1.0, -1.0]:
			var lbl := Label3D.new()
			lbl.text = txt
			lbl.pixel_size = 0.0031
			lbl.font_size = 24
			lbl.outline_size = 5
			lbl.shaded = false
			lbl.no_depth_test = false
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lbl.modulate = Color(0.76, 0.72, 0.61, 1.0)
			lbl.outline_modulate = Color(0.08, 0.06, 0.04, 1.0)
			lbl.position = b_xf * Vector3(0.48, 0.0, 0.026 * side)
			lbl.basis = (b_xf.basis if side > 0.0 else (b_xf.basis * Basis(Vector3.UP, PI))).orthonormalized()
			labels_root.add_child(lbl)
			_sign_labels.append({"label": lbl, "world_pos": world_lbl_pos})


func _build_trail_stake(wood_st: SurfaceTool, base_pos: Vector3, to_trail_xz: Vector2, seed_idx: int) -> void:
	var tilt_x := sin(float(seed_idx) * 2.17) * 0.075
	var tilt_z := cos(float(seed_idx) * 3.13) * 0.075
	var yaw := atan2(-to_trail_xz.y, to_trail_xz.x) if to_trail_xz.length_squared() > 0.001 else float(seed_idx)
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt_x) * Basis(Vector3.FORWARD, tilt_z)
	var xf := Transform3D(b, base_pos)

	# Buried base so angled ground never exposes air under stake
	_add_box(wood_st, xf * Transform3D(Basis(), Vector3(0.0, 0.26, 0.0)), Vector3(0.082, 1.02, 0.082), UV_WOOD_TIMBER_DARK)
	# Pale mineral chalk blaze band near top (0.50..0.71m above ground)
	_add_box(wood_st, xf * Transform3D(Basis(), Vector3(0.0, 0.59, 0.0)), Vector3(0.092, 0.21, 0.092), UV_BLAZE_STAKE)
	# Small top bevel nub
	_add_box(wood_st, xf * Transform3D(Basis(), Vector3(0.0, 0.74, 0.0)), Vector3(0.074, 0.07, 0.074), UV_WOOD_TIMBER_DARK)


func _build_cabin_porch(wood_st: SurfaceTool, lantern_st: SurfaceTool, col_body: StaticBody3D, ss: PhysicsDirectSpaceState3D, house_pos: Vector3) -> void:
	# House is (7.8, 1.0, 12.4) centered at (-22, 9, -23) -> South lip at Z = -16.8, Top Y = 9.5
	var cx := house_pos.x
	var deck_top_y := house_pos.y + 0.5
	var deck_south_z := house_pos.z + 6.2
	var ramp_foot_z := deck_south_z + 2.75

	var gy_l := _ground_y(ss, cx - 1.32, ramp_foot_z, deck_top_y - 0.90)
	var gy_c := _ground_y(ss, cx, ramp_foot_z, deck_top_y - 1.30)
	var gy_r := _ground_y(ss, cx + 1.32, ramp_foot_z, deck_top_y - 1.70)
	var max_foot_y := maxf(gy_l, maxf(gy_c, gy_r)) + 0.05
	var min_foot_y := minf(gy_l, minf(gy_c, gy_r)) - 0.35

	# Sloping Step Ramp sitting cleanly above the cross-sloped hill, plus buried timber crib & bottom apron steps
	var p_start := Vector3(cx, max_foot_y, ramp_foot_z)
	var p_end := Vector3(cx, deck_top_y, deck_south_z)
	var delta_v := p_end - p_start
	var ramp_len := delta_v.length()
	var ramp_pitch := atan2(delta_v.y, -delta_v.z) # pitch around +X lifts -Z end upward
	var ramp_b := Basis(Vector3.RIGHT, ramp_pitch)
	var ramp_mid := (p_start + p_end) * 0.5

	# Main plank bed + deep supporting crib beams underneath so lower edge never floats above east slope
	_add_box(wood_st, Transform3D(ramp_b, ramp_mid + Vector3(0.0, -0.09, 0.0)), Vector3(2.55, 0.18, ramp_len + 0.18), UV_PLANK_PORCH)
	_add_box(wood_st, Transform3D(ramp_b, ramp_mid + Vector3(-1.26, -0.02, 0.0)), Vector3(0.14, 0.24, ramp_len + 0.22), UV_WOOD_TIMBER_DARK)
	_add_box(wood_st, Transform3D(ramp_b, ramp_mid + Vector3(1.26, -0.02, 0.0)), Vector3(0.14, 0.24, ramp_len + 0.22), UV_WOOD_TIMBER_DARK)
	var crib_h := maxf(max_foot_y - min_foot_y, 0.4)
	_add_box(wood_st, Transform3D(Basis(), Vector3(cx, min_foot_y + crib_h * 0.5, ramp_foot_z - 0.25)), Vector3(2.42, crib_h, 0.65), UV_WOOD_TIMBER_DARK)

	# 2 Wide entry steps bridging from ground dirt up to max_foot_y
	var lower_top := lerpf(gy_c - 0.04, max_foot_y, 0.42)
	var mid_top := lerpf(gy_c - 0.04, max_foot_y, 0.72)
	var skirt_h1 := mid_top - min_foot_y
	_add_box(wood_st, Transform3D(Basis(), Vector3(cx, min_foot_y + skirt_h1 * 0.5, ramp_foot_z + 0.34)), Vector3(2.56, skirt_h1, 0.58), UV_PLANK_PORCH)
	var skirt_h2 := lower_top - min_foot_y
	_add_box(wood_st, Transform3D(Basis(), Vector3(cx, min_foot_y + skirt_h2 * 0.5, ramp_foot_z + 0.84)), Vector3(2.56, skirt_h2, 0.56), UV_WOOD_TIMBER_DARK)

	# 5 Low wooden traction cleats spaced along ramp surface
	for i in range(1, 6):
		var t := float(i) / 6.0
		var cp := p_start.lerp(p_end, t)
		_add_box(wood_st, Transform3D(ramp_b, cp + Vector3(0.0, 0.015, 0.0)), Vector3(2.38, 0.032, 0.11), UV_WOOD_TIMBER_DARK)

	# Single continuous walkable ramp collider from approach dirt (Z=ramp_foot_z+1.1) up to deck top
	var col_start := Vector3(cx, gy_c - 0.08, ramp_foot_z + 1.12)
	var col_delta := p_end - col_start
	var col_len := col_delta.length()
	var col_pitch := atan2(col_delta.y, -col_delta.z)
	var col_mid := (col_start + p_end) * 0.5
	var r_cs := CollisionShape3D.new()
	var r_box := BoxShape3D.new()
	r_box.size = Vector3(2.65, 0.24, col_len + 0.24)
	r_cs.shape = r_box
	r_cs.position = col_mid + Vector3(0.0, -0.12, 0.0)
	r_cs.rotation = Vector3(col_pitch, 0.0, 0.0)
	col_body.add_child(r_cs)

	# Abandoned Cabin Porch Entry Arch framing the top of the ramp (Z = deck_south_z - 0.12)
	var arch_z := deck_south_z - 0.12
	var post_h := 2.75
	for sx in [-1.42, 1.42]:
		var p_pos := Vector3(cx + sx, deck_top_y + post_h * 0.5, arch_z)
		_add_box(wood_st, Transform3D(Basis(), p_pos), Vector3(0.16, post_h, 0.16), UV_WOOD_TIMBER_DARK)
		# Small corner knee brace
		var sign_x := -signf(sx)
		var br_b := Basis(Vector3.FORWARD, sign_x * 0.78)
		_add_box(wood_st, Transform3D(br_b, Vector3(cx + sx + sign_x * 0.24, deck_top_y + post_h - 0.34, arch_z)), Vector3(0.56, 0.09, 0.09), UV_WOOD_TIMBER_DARK)
		# Post collider
		var pcs := CollisionShape3D.new()
		var pbox := BoxShape3D.new()
		pbox.size = Vector3(0.20, post_h, 0.20)
		pcs.shape = pbox
		pcs.position = p_pos
		col_body.add_child(pcs)

	# Heavy weathered crossbeam lintel + pitched roof eave cap (plenty of 2.6m headroom)
	_add_box(wood_st, Transform3D(Basis(), Vector3(cx, deck_top_y + post_h, arch_z)), Vector3(3.38, 0.20, 0.22), UV_WOOD_TIMBER_DARK)
	_add_box(wood_st, Transform3D(Basis(), Vector3(cx, deck_top_y + post_h + 0.16, arch_z + 0.04)), Vector3(3.56, 0.10, 0.58), UV_PLANK_PORCH)

	# Hanging Wrought-Iron Hook + Porch Oil Lantern on east arch post
	var lan_x := cx + 1.42
	var lan_hook_y := deck_top_y + 2.22
	var lan_z := arch_z + 0.44
	_add_box(wood_st, Transform3D(Basis(), Vector3(lan_x, lan_hook_y, arch_z + 0.25)), Vector3(0.05, 0.05, 0.48), UV_IRON_FIXTURE)
	_add_lantern_fixture(wood_st, lantern_st, Vector3(lan_x, lan_hook_y - 0.30, lan_z))
	_lantern_positions.append(Vector3(lan_x, lan_hook_y - 0.30, lan_z))


func _build_lake_dock(wood_st: SurfaceTool, lantern_st: SurfaceTool, col_body: StaticBody3D, ss: PhysicsDirectSpaceState3D) -> void:
	# Cove shoreline around Z = 85.4: water=0m at X=12.0, dry land=0.80m at X=13.35, deep lake=2.3m at X=8.0
	var dock_z := 85.4
	var dock_w := 2.40
	var deck_top_y := 0.56
	var tip_x := 7.45
	var knee_x := 12.40
	var shore_x := 13.55

	# 1. Shore Transition Apron sloping smoothly from sandy cove path down to flat pier deck
	var shore_gy := _ground_y(ss, shore_x, dock_z, 0.90) - 0.02
	var apron_start := Vector3(shore_x, maxf(shore_gy, deck_top_y + 0.04), dock_z)
	var apron_end := Vector3(knee_x, deck_top_y, dock_z)
	var up_slope := apron_start - apron_end
	var apron_len := up_slope.length()
	var apron_roll := atan2(up_slope.y, up_slope.x) # rotation around +Z (BACK) lifts +X onto shore
	var apron_b := Basis(Vector3.BACK, apron_roll)
	var apron_mid := (apron_start + apron_end) * 0.5
	_add_box(wood_st, Transform3D(apron_b, apron_mid + Vector3(0.0, -0.07, 0.0)), Vector3(apron_len + 0.22, 0.14, dock_w), UV_PLANK_WIDE)
	_add_box(wood_st, Transform3D(Basis(), Vector3(shore_x + 0.04, apron_start.y - 0.14, dock_z)), Vector3(0.24, 0.28, dock_w + 0.06), UV_WOOD_DOCK_WET)

	var a_cs := CollisionShape3D.new()
	var a_box := BoxShape3D.new()
	a_box.size = Vector3(apron_len + 0.24, 0.20, dock_w)
	a_cs.shape = a_box
	a_cs.position = apron_mid + Vector3(0.0, -0.10, 0.0)
	a_cs.rotation = Vector3(0.0, 0.0, apron_roll)
	col_body.add_child(a_cs)

	# 2. Horizontal Weathered Pier Planks (X = 7.45 .. 12.40) + Substructure Stringers
	var pier_len := knee_x - tip_x
	var pier_cx := (tip_x + knee_x) * 0.5
	for sz_off in [-0.88, 0.88]:
		_add_box(wood_st, Transform3D(Basis(), Vector3(pier_cx, deck_top_y - 0.13, dock_z + sz_off)), Vector3(pier_len, 0.14, 0.14), UV_WOOD_DOCK_WET)

	var plank_uvs := [UV_PLANK_DOCK_A, UV_PLANK_SIGN, UV_PLANK_DOCK_B, UV_PLANK_SIGN]
	var num_planks := 14
	var step_x := pier_len / float(num_planks)
	for i in num_planks:
		var px := tip_x + (float(i) + 0.5) * step_x
		var jitter_rot := sin(float(i) * 2.41) * 0.022
		var jitter_y := cos(float(i) * 3.17) * 0.008
		var jitter_w := dock_w + sin(float(i) * 1.9) * 0.06
		var p_uv: Rect2 = plank_uvs[(i * 3) % plank_uvs.size()]
		var pb := Basis(Vector3.UP, jitter_rot) * Basis(Vector3.RIGHT, sin(float(i) * 1.7) * 0.015)
		_add_box(wood_st, Transform3D(pb, Vector3(px, deck_top_y - 0.03 + jitter_y, dock_z)), Vector3(step_x * 0.86, 0.06, jitter_w), p_uv)

	var p_cs := CollisionShape3D.new()
	var p_box := BoxShape3D.new()
	p_box.size = Vector3(pier_len, 0.24, dock_w)
	p_cs.shape = p_box
	p_cs.position = Vector3(pier_cx, deck_top_y - 0.12, dock_z)
	col_body.add_child(p_cs)

	# 3. 6 Submerged Cedar Pilings anchoring pier into lakebed (y = -2.85m up to deck/bollards)
	var pilings := [
		Vector3(7.65, 2.02, dock_z - 1.02),  # NW tall mooring lantern post
		Vector3(7.65, 1.18, dock_z + 1.02),  # SW low bollard
		Vector3(9.95, 0.96, dock_z - 1.02),
		Vector3(9.95, 0.72, dock_z + 1.02),
		Vector3(12.20, 0.86, dock_z - 1.02),
		Vector3(12.20, 0.86, dock_z + 1.02),
	]
	for idx in pilings.size():
		var pp: Vector3 = pilings[idx]
		var bot_y := -2.85
		var h := pp.y - bot_y
		var center_y := (pp.y + bot_y) * 0.5
		_add_box(wood_st, Transform3D(Basis(), Vector3(pp.x, center_y, pp.z)), Vector3(0.18, h, 0.18), UV_WOOD_DOCK_WET)
		if pp.y > deck_top_y + 0.12:
			var b_cs := CollisionShape3D.new()
			var b_cyl := CylinderShape3D.new()
			b_cyl.radius = 0.12
			b_cyl.height = pp.y - deck_top_y + 0.1
			b_cs.shape = b_cyl
			b_cs.position = Vector3(pp.x, (pp.y + deck_top_y) * 0.5, pp.z)
			col_body.add_child(b_cs)

	# 4. Iron Bracket & Glowing Oil Lantern on NW Tall Mooring Post
	var l_post: Vector3 = pilings[0]
	_add_box(wood_st, Transform3D(Basis(), Vector3(l_post.x + 0.18, l_post.y - 0.10, l_post.z)), Vector3(0.42, 0.05, 0.05), UV_IRON_FIXTURE)
	var lan_pos := Vector3(l_post.x + 0.34, l_post.y - 0.40, l_post.z)
	_add_lantern_fixture(wood_st, lantern_st, lan_pos)
	_lantern_positions.append(lan_pos)


func _add_lantern_fixture(wood_st: SurfaceTool, lantern_st: SurfaceTool, center: Vector3) -> void:
	# Short suspension wire, lantern cap, base tray
	_add_box(wood_st, Transform3D(Basis(), center + Vector3(0.0, 0.22, 0.0)), Vector3(0.025, 0.18, 0.025), UV_IRON_FIXTURE)
	_add_box(wood_st, Transform3D(Basis(), center + Vector3(0.0, 0.12, 0.0)), Vector3(0.19, 0.04, 0.19), UV_IRON_FIXTURE)
	_add_box(wood_st, Transform3D(Basis(), center + Vector3(0.0, -0.12, 0.0)), Vector3(0.17, 0.04, 0.17), UV_IRON_FIXTURE)
	for cx_off in [-0.075, 0.075]:
		for cz_off in [-0.075, 0.075]:
			_add_box(wood_st, Transform3D(Basis(), center + Vector3(cx_off, 0.0, cz_off)), Vector3(0.018, 0.22, 0.018), UV_IRON_FIXTURE)

	# Warm glowing glass chamber
	_add_octa_globe(lantern_st, center, Vector3(0.088, 0.115, 0.088))


func _build_campfire_smoke() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var height := 84.0
	var half_w := 1.85
	var segs := 28

	for plane_idx in 3:
		var rot := Basis(Vector3.UP, float(plane_idx) * PI / 3.0)
		var n := (rot * Vector3(0.0, 0.0, 1.0)).normalized()
		for i in segs:
			var t0 := float(i) / float(segs)
			var t1 := float(i + 1) / float(segs)
			var y0 := t0 * height
			var y1 := t1 * height
			var v0 := 1.0 - t0
			var v1 := 1.0 - t1
			var bl := rot * Vector3(-half_w, y0, 0.0)
			var br := rot * Vector3(half_w, y0, 0.0)
			var tr := rot * Vector3(half_w, y1, 0.0)
			var tl := rot * Vector3(-half_w, y1, 0.0)
			var pts := [bl, br, tr, bl, tr, tl]
			var uvs := [
				Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1),
				Vector2(0.0, v0), Vector2(1.0, v1), Vector2(0.0, v1),
			]
			for k in 6:
				st.set_normal(n)
				st.set_uv(uvs[k])
				st.add_vertex(pts[k])

	st.index()
	var smoke_mesh := st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = SMOKE_SHADER
	_smoke_mesh = MeshInstance3D.new()
	_smoke_mesh.name = "CampfireSmokePlume"
	_smoke_mesh.mesh = smoke_mesh
	_smoke_mesh.extra_cull_margin = 4.0
	_smoke_mesh.material_override = mat
	_smoke_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_smoke_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_smoke_mesh.visibility_range_end = 175.0
	if _campfire != null:
		_smoke_mesh.position = _campfire.global_position + Vector3(0.0, 0.72, 0.0)
	else:
		_smoke_mesh.position = Vector3(-18.0, 8.634, -20.5)
	add_child(_smoke_mesh)


# ---------------------------------------------------------------------------
# Mesh Geometry Primitives
# ---------------------------------------------------------------------------
func _add_arrow_plank(st: SurfaceTool, xf: Transform3D, wood_uv: Rect2, blaze_uv: Rect2) -> void:
	# Pointed arrow plank from X = -0.14 (butt) to X = +1.00 (shoulder) -> X = +1.15 (point)
	var hh := 0.095
	var hd := 0.022
	var b_pts := [
		Vector3(-0.14, -hh, -hd), Vector3(1.00, -hh, -hd), Vector3(1.00, hh, -hd), Vector3(-0.14, hh, -hd),
		Vector3(-0.14, -hh, hd), Vector3(1.00, -hh, hd), Vector3(1.00, hh, hd), Vector3(-0.14, hh, hd),
	]
	var faces := [
		[0, 1, 2, 3, Vector3(0, 0, -1)],
		[5, 4, 7, 6, Vector3(0, 0, 1)],
		[4, 0, 3, 7, Vector3(-1, 0, 0)],
		[3, 2, 6, 7, Vector3(0, 1, 0)],
		[4, 5, 1, 0, Vector3(0, -1, 0)],
	]
	var u0 := wood_uv.position.x
	var v0 := wood_uv.position.y
	var u1 := u0 + wood_uv.size.x
	var v1 := v0 + wood_uv.size.y
	var face_uvs := [Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0), Vector2(u0, v1), Vector2(u1, v0), Vector2(u0, v0)]
	for f in faces:
		var n: Vector3 = (xf.basis * (f[4] as Vector3)).normalized()
		var p0: Vector3 = xf * b_pts[f[0]]
		var p1: Vector3 = xf * b_pts[f[1]]
		var p2: Vector3 = xf * b_pts[f[2]]
		var p3: Vector3 = xf * b_pts[f[3]]
		var verts := [p0, p1, p2, p0, p2, p3]
		for vi in 6:
			st.set_normal(n)
			st.set_uv(face_uvs[vi])
			st.add_vertex(verts[vi])

	# Wedge arrowhead from X = 1.00 -> 1.15 with chalk-highlighted tip
	var tip_f := Vector3(1.15, 0.0, hd)
	var tip_b := Vector3(1.15, 0.0, -hd)
	var s_bf := Vector3(1.00, -hh, hd)
	var s_tf := Vector3(1.00, hh, hd)
	var s_bb := Vector3(1.00, -hh, -hd)
	var s_tb := Vector3(1.00, hh, -hd)

	_emit_tri(st, xf, s_bf, s_tf, tip_f, Vector3(0, 0, 1), blaze_uv)
	_emit_tri(st, xf, s_tb, s_bb, tip_b, Vector3(0, 0, -1), blaze_uv)
	_emit_quad(st, xf, s_tf, s_tb, tip_b, tip_f, Vector3(0.55, 0.83, 0.0).normalized(), blaze_uv)
	_emit_quad(st, xf, s_bb, s_bf, tip_f, tip_b, Vector3(0.55, -0.83, 0.0).normalized(), blaze_uv)


func _add_box(st: SurfaceTool, xform: Transform3D, size: Vector3, uv_rect: Rect2) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var pts := [
		Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz),
		Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
	]
	var faces := [
		[0, 1, 2, 3, Vector3(0, 0, -1)],
		[5, 4, 7, 6, Vector3(0, 0, 1)],
		[4, 0, 3, 7, Vector3(-1, 0, 0)],
		[1, 5, 6, 2, Vector3(1, 0, 0)],
		[3, 2, 6, 7, Vector3(0, 1, 0)],
		[4, 5, 1, 0, Vector3(0, -1, 0)],
	]
	var u0 := uv_rect.position.x
	var v0 := uv_rect.position.y
	var u1 := u0 + uv_rect.size.x
	var v1 := v0 + uv_rect.size.y
	var face_uvs := [Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0), Vector2(u0, v1), Vector2(u1, v0), Vector2(u0, v0)]
	for f in faces:
		var n: Vector3 = (xform.basis * (f[4] as Vector3)).normalized()
		var p0: Vector3 = xform * pts[f[0]]
		var p1: Vector3 = xform * pts[f[1]]
		var p2: Vector3 = xform * pts[f[2]]
		var p3: Vector3 = xform * pts[f[3]]
		var verts := [p0, p1, p2, p0, p2, p3]
		for vi in 6:
			st.set_normal(n)
			st.set_uv(face_uvs[vi])
			st.add_vertex(verts[vi])


func _add_octa_globe(st: SurfaceTool, c: Vector3, r: Vector3) -> void:
	var top := c + Vector3(0.0, r.y, 0.0)
	var bot := c + Vector3(0.0, -r.y, 0.0)
	var ring := [
		c + Vector3(r.x, 0.0, 0.0),
		c + Vector3(0.0, 0.0, r.z),
		c + Vector3(-r.x, 0.0, 0.0),
		c + Vector3(0.0, 0.0, -r.z),
	]
	for i in 4:
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		var n_up := (a - c + b - c + Vector3(0.0, r.y, 0.0)).normalized()
		for v in [a, b, top]:
			st.set_normal(n_up)
			st.add_vertex(v)
		var n_dn := (a - c + b - c + Vector3(0.0, -r.y, 0.0)).normalized()
		for v in [b, a, bot]:
			st.set_normal(n_dn)
			st.add_vertex(v)


func _emit_tri(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, local_n: Vector3, uv_rect: Rect2) -> void:
	var n := (xf.basis * local_n).normalized()
	var u0 := uv_rect.position.x
	var v0 := uv_rect.position.y
	var u1 := u0 + uv_rect.size.x
	var v1 := v0 + uv_rect.size.y
	var uvs := [Vector2(u0, v1), Vector2(u1, (v0 + v1) * 0.5), Vector2(u0, v0)]
	var pts := [xf * a, xf * b, xf * c]
	for i in 3:
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])


func _emit_quad(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, local_n: Vector3, uv_rect: Rect2) -> void:
	var n := (xf.basis * local_n).normalized()
	var wa := xf * a
	var wb := xf * b
	var wc := xf * c
	var wd := xf * d
	var u0 := uv_rect.position.x
	var v0 := uv_rect.position.y
	var u1 := u0 + uv_rect.size.x
	var v1 := v0 + uv_rect.size.y
	var uvs := [Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0), Vector2(u0, v1), Vector2(u1, v0), Vector2(u0, v0)]
	var pts := [wa, wb, wc, wa, wc, wd]
	for i in 6:
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])


# ---------------------------------------------------------------------------
# Terrain-Only Raycast & Curve Sampling Helpers
# ---------------------------------------------------------------------------
func _sample_curve_frame(c: Curve3D, xf: Transform3D, s: float) -> Dictionary:
	var l := c.get_baked_length()
	var s_clamped := clampf(s, 0.0, l)
	var pos := xf * c.sample_baked(s_clamped)
	var p0 := xf * c.sample_baked(maxf(s_clamped - 1.0, 0.0))
	var p1 := xf * c.sample_baked(minf(s_clamped + 1.0, l))
	var fwd := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z)
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0.0, 0.0, 1.0)
	else:
		fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	return {"pos": pos, "fwd": fwd, "right": right}


func _is_terrain_node(n: Object) -> bool:
	var cur := n as Node
	while cur != null:
		if cur.name.begins_with("Chunk_"):
			return true
		if cur.name.begins_with("House") or cur.name.begins_with("Player") or cur.name == "LandmarkColliders":
			return false
		cur = cur.get_parent()
	return false


func _ground_y(ss: PhysicsDirectSpaceState3D, wx: float, wz: float, fallback_y: float) -> float:
	var excludes: Array[RID] = []
	for _attempt in 5:
		var q := PhysicsRayQueryParameters3D.create(Vector3(wx, 90.0, wz), Vector3(wx, -40.0, wz))
		q.collide_with_areas = false
		q.collide_with_bodies = true
		q.collision_mask = 1
		if not excludes.is_empty():
			q.exclude = excludes
		var hit := ss.intersect_ray(q)
		if hit.is_empty():
			break
		var col: Object = hit.get("collider", null)
		if col != null and _is_terrain_node(col):
			return (hit["position"] as Vector3).y
		var rid_v: Variant = hit.get("rid", RID())
		if rid_v is RID and (rid_v as RID).is_valid():
			excludes.append(rid_v as RID)
		else:
			break
	return fallback_y
