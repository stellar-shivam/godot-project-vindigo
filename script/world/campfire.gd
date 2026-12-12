@tool
extends Node3D
## Low-overhead cozy campfire warm source & burning hazard.
## Combines hearth stones + charred logs into 1 draw call, uses an unshadowed OmniLight3D
## (auto-culled beyond 28m) and a procedural additive flame/ember quad shader.

const FLAME_SHADER_PATH := "res://shaders/campfire_flame.gdshader"
const BASE_SHADER_PATH := "res://shaders/vindigo_max.gdshader"
const UV_STONE_DARK := Rect2(160.5 / 256.0, 0.5 / 128.0, 15.0 / 256.0, 31.0 / 128.0)
const UV_STONE_LIGHT := Rect2(176.5 / 256.0, 0.5 / 128.0, 15.0 / 256.0, 31.0 / 128.0)
const UV_CHARRED_LOG := Rect2(192.5 / 256.0, 0.5 / 128.0, 31.0 / 256.0, 31.0 / 128.0)

@export var lit: bool = true:
	set(val):
		lit = val
		_sync_lit_state()

@export var warm_radius: float = 8.0
@export var burn_radius: float = 1.15
@export var warmth_strength: float = 1.0
@export var snap_to_ground_on_ready: bool = true
@export var bake_visuals: bool = false:
	set(val):
		bake_visuals = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			bake_into_scene(get_tree().edited_scene_root)
			notify_property_list_changed()

var _flame_mesh: MeshInstance3D = null
var _light: OmniLight3D = null
var _cam: Camera3D = null
var _time_mgr: Node = null
var _flicker_accum: float = 0.0
var _phase: float = 0.0
var _current_flicker: float = 1.0
var _melt_radius: float = 3.4
var _last_pushed_melt: float = -1.0

# ---------------------------------------------------------------------------
# Minecraft-style Campfire Workstation (4 Cooking Slots + 1 Center Fuel Slot)
# ---------------------------------------------------------------------------
const COOK_DURATION := 7.0
const MAX_FUEL_TIME := 360.0
const STICK_FUEL_ADD := 45.0

enum SlotItem { EMPTY = 0, RAW_FRUIT = 1, COOKED_FRUIT = 2, RAW_FISH = 3, COOKED_FISH = 4 }

var fuel_time: float = 240.0
var cook_slots: Array = [
	{"type": SlotItem.EMPTY, "prog": 0.0},
	{"type": SlotItem.EMPTY, "prog": 0.0},
	{"type": SlotItem.EMPTY, "prog": 0.0},
	{"type": SlotItem.EMPTY, "prog": 0.0},
]
var _slot_meshes: Array[MeshInstance3D] = []
var _slot_mats: Array[StandardMaterial3D] = []
var _fuel_mesh: MeshInstance3D = null


func _ready() -> void:
	add_to_group("warm_source")
	add_to_group("campfire_workstation")
	_setup_workstation_visuals()
	if Engine.is_editor_hint():
		_bind_baked_children()
		return
	_time_mgr = get_node_or_null("../TimeManager")
	if _time_mgr == null:
		_time_mgr = get_node_or_null("/root/Main/TimeManager")
	if get_node_or_null("CampfireBase") != null:
		_bind_baked_children()
		_sync_lit_state()
		return
	if snap_to_ground_on_ready:
		_snap_to_floor()
	_build_visuals()
	_sync_lit_state()


func _setup_workstation_visuals() -> void:
	if not _slot_meshes.is_empty():
		return
	var offsets := [
		Vector3(0.0, 0.26, -0.28), # North
		Vector3(0.0, 0.26, 0.28),  # South
		Vector3(0.28, 0.26, 0.0),  # East
		Vector3(-0.28, 0.26, 0.0), # West
	]
	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 0.075
	sphere_mesh.height = 0.15
	sphere_mesh.radial_segments = 6
	sphere_mesh.rings = 4

	for i in 4:
		var mi := MeshInstance3D.new()
		mi.name = "SlotMesh_%d" % i
		mi.mesh = sphere_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.position = offsets[i]
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
		mat.albedo_color = Color(0.96, 0.44, 0.18) # Raw orange fruit
		mi.material_override = mat
		mi.visible = false
		add_child(mi)
		_slot_meshes.append(mi)
		_slot_mats.append(mat)

	# Center fuel stick visual
	_fuel_mesh = MeshInstance3D.new()
	_fuel_mesh.name = "CampfireFuelStick"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.035
	cyl.bottom_radius = 0.035
	cyl.height = 0.38
	cyl.radial_segments = 5
	_fuel_mesh.mesh = cyl
	_fuel_mesh.position = Vector3(0.0, 0.11, 0.0)
	_fuel_mesh.rotation_degrees = Vector3(90.0, 35.0, 0.0)
	_fuel_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fuel_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	fmat.albedo_color = Color(0.26, 0.17, 0.10) # Charred wood
	_fuel_mesh.material_override = fmat
	_fuel_mesh.visible = (fuel_time > 0.0)
	add_child(_fuel_mesh)


func _bind_baked_children() -> void:
	_flame_mesh = get_node_or_null("CampfireFlames") as MeshInstance3D
	_light = get_node_or_null("CampfireLight") as OmniLight3D
	var base_mi := get_node_or_null("CampfireBase") as MeshInstance3D
	if base_mi != null and base_mi.material_override != null and _time_mgr != null and _time_mgr.has_method("register_unified_material"):
		_time_mgr.call("register_unified_material", base_mi.material_override)


func bake_into_scene(owner_root: Node = null) -> void:
	for cname in ["CampfireBase", "CampfireFlames", "CampfireLight"]:
		var old := get_node_or_null(cname)
		if old != null:
			remove_child(old)
			old.free()
	if snap_to_ground_on_ready and is_inside_tree():
		_snap_to_floor()
	_build_visuals()
	_sync_lit_state()
	if owner_root != null:
		for child in get_children():
			child.owner = owner_root


func _snap_to_floor() -> void:
	if get_world_3d() == null:
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var origin := global_position
	var q := PhysicsRayQueryParameters3D.create(origin + Vector3(0.0, 4.0, 0.0), origin + Vector3(0.0, -8.0, 0.0))
	q.collide_with_areas = false
	q.collide_with_bodies = true
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		if absf(hp.y - origin.y) < 3.5:
			global_position.y = hp.y


func _build_visuals() -> void:
	# Single combined ArrayMesh for 6 hearth stones + 3 firewood logs (1 draw call, zero shadows)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in 6:
		var ang := TAU * float(i) / 6.0 + 0.18
		var pos := Vector3(cos(ang) * 0.56, 0.06, sin(ang) * 0.56)
		var uv_rect := UV_STONE_DARK if (i % 2 == 0) else UV_STONE_LIGHT
		_add_box(st, Transform3D(Basis(Vector3.UP, ang), pos), Vector3(0.26, 0.16, 0.20), uv_rect)

	for j in 3:
		var ang_l := TAU * float(j) / 3.0 + 0.4
		var b := Basis(Vector3.UP, ang_l) * Basis(Vector3.RIGHT, 0.36)
		_add_box(st, Transform3D(b, Vector3(cos(ang_l) * 0.16, 0.14, sin(ang_l) * 0.16)), Vector3(0.11, 0.11, 0.72), UV_CHARRED_LOG)

	st.index()
	var base_mesh := st.commit()
	var base_mat := ShaderMaterial.new()
	var base_sh := load(BASE_SHADER_PATH) as Shader
	if base_sh != null:
		base_mat.shader = base_sh
	base_mat.set_shader_parameter("saturation_day", 1.02)
	base_mat.set_shader_parameter("saturation_night", 0.58)
	base_mat.set_shader_parameter("sky_fill", 0.50)
	base_mat.set_shader_parameter("shade_floor", 0.18)
	base_mat.set_shader_parameter("under_mildew_strength", 1.0)
	base_mat.set_shader_parameter("enable_blaze", true)
	base_mat.set_shader_parameter("enable_wet_film", false)
	base_mat.set_shader_parameter("wet_top_darken", 0.38)
	base_mat.set_shader_parameter("wet_side_darken", 0.38)
	if _time_mgr != null and _time_mgr.has_method("register_unified_material"):
		_time_mgr.call("register_unified_material", base_mat)

	var base_mi := MeshInstance3D.new()
	base_mi.name = "CampfireBase"
	base_mi.mesh = base_mesh
	base_mi.material_override = base_mat
	base_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	base_mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(base_mi)

	# Crossed quad mesh for volumetric additive flames & rising embers (1 draw call)
	var fst := SurfaceTool.new()
	fst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var rot := Basis(Vector3.UP, float(k) * PI / 3.0)
		_add_flame_quad(fst, rot, 0.72, 0.88)
	fst.index()

	var flame_mesh := fst.commit()
	var flame_shader := load(FLAME_SHADER_PATH) as Shader
	var fmat := ShaderMaterial.new()
	if flame_shader != null:
		fmat.shader = flame_shader

	_flame_mesh = MeshInstance3D.new()
	_flame_mesh.name = "CampfireFlames"
	_flame_mesh.mesh = flame_mesh
	_flame_mesh.material_override = fmat
	_flame_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_flame_mesh.position = Vector3(0.0, 0.06, 0.0)
	add_child(_flame_mesh)

	_light = OmniLight3D.new()
	_light.name = "CampfireLight"
	_light.position = Vector3(0.0, 0.58, 0.0)
	_light.light_color = Color(1.0, 0.56, 0.22)
	_light.light_energy = 1.65
	_light.omni_range = 7.5
	_light.omni_attenuation = 1.35
	_light.shadow_enabled = false
	add_child(_light)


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
	var uv_bl := Vector2(u0, v1)
	var uv_br := Vector2(u1, v1)
	var uv_tr := Vector2(u1, v0)
	var uv_tl := Vector2(u0, v0)
	var face_uvs := [uv_bl, uv_br, uv_tr, uv_bl, uv_tr, uv_tl]
	for f in faces:
		var n: Vector3 = (xform.basis * (f[4] as Vector3)).normalized()
		var v0p: Vector3 = xform * pts[f[0]]
		var v1p: Vector3 = xform * pts[f[1]]
		var v2p: Vector3 = xform * pts[f[2]]
		var v3p: Vector3 = xform * pts[f[3]]
		var verts := [v0p, v1p, v2p, v0p, v2p, v3p]
		for vi in 6:
			st.set_normal(n)
			st.set_uv(face_uvs[vi])
			st.add_vertex(verts[vi])


func _add_flame_quad(st: SurfaceTool, rot: Basis, w: float, h: float) -> void:
	var hw := w * 0.5
	var p0 := rot * Vector3(-hw, 0.0, 0.0)
	var p1 := rot * Vector3(hw, 0.0, 0.0)
	var p2 := rot * Vector3(hw, h, 0.0)
	var p3 := rot * Vector3(-hw, h, 0.0)
	var n := (rot * Vector3(0.0, 0.0, 1.0)).normalized()
	var verts := [p0, p1, p2, p0, p2, p3]
	var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 1), Vector2(1, 0), Vector2(0, 0)]
	for i in 6:
		st.set_normal(n)
		st.set_uv(uvs[i])
		st.add_vertex(verts[i])


func _sync_lit_state() -> void:
	if _flame_mesh != null:
		_flame_mesh.visible = lit
	if _light != null:
		_light.visible = lit
	if not Engine.is_editor_hint() and is_inside_tree():
		_melt_radius = lerpf(2.8, 3.8, clampf(fuel_time / MAX_FUEL_TIME, 0.0, 1.0)) if (lit and fuel_time > 0.0) else 0.45
		_push_melt_uniform(true)


func _push_melt_uniform(force: bool = false) -> void:
	if not force and absf(_melt_radius - _last_pushed_melt) <= 0.03:
		return
	_last_pushed_melt = _melt_radius
	RenderingServer.global_shader_parameter_set("global_campfire_melt", Vector4(global_position.x, global_position.y, global_position.z, _melt_radius))


func send_network_snapshot_to(peer_id: int) -> void:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_host():
		_rpc_set_lit.rpc_id(peer_id, lit)
		_rpc_sync_campfire_full_state.rpc_id(peer_id, lit, fuel_time, cook_slots)


func set_lit_network(is_lit: bool) -> void:
	lit = is_lit
	sync_workstation_network()


func sync_workstation_network() -> void:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_host() and not multiplayer.get_peers().is_empty():
		_rpc_sync_campfire_full_state.rpc(lit, fuel_time, cook_slots)


@rpc("authority", "reliable", "call_remote")
func _rpc_set_lit(is_lit: bool) -> void:
	lit = is_lit
	_sync_lit_state()


@rpc("authority", "reliable", "call_remote")
func _rpc_sync_campfire_full_state(p_lit: bool, p_fuel: float, p_slots_data: Array) -> void:
	lit = p_lit
	fuel_time = p_fuel
	for i in mini(4, p_slots_data.size()):
		var d: Dictionary = p_slots_data[i]
		cook_slots[i]["type"] = int(d.get("type", 0))
		cook_slots[i]["prog"] = float(d.get("prog", 0.0))
		if i < _slot_meshes.size():
			var st: int = int(cook_slots[i]["type"])
			_slot_meshes[i].visible = (st != SlotItem.EMPTY)
			if st == SlotItem.COOKED_FRUIT:
				_slot_mats[i].albedo_color = Color(0.72, 0.42, 0.16)
			elif st == SlotItem.RAW_FRUIT:
				_slot_mats[i].albedo_color = Color(0.96, 0.44, 0.18)
	if _fuel_mesh != null:
		_fuel_mesh.visible = (fuel_time > 0.0)
	_sync_lit_state()


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	# Workstation fuel tick & cooking loop
	if lit and fuel_time > 0.0:
		fuel_time = maxf(0.0, fuel_time - delta)
		if fuel_time <= 0.0:
			lit = false
		else:
			for i in 4:
				var slot: Dictionary = cook_slots[i]
				var stype := int(slot.get("type", 0))
				if stype == SlotItem.RAW_FRUIT or stype == SlotItem.RAW_FISH:
					var p := float(slot.get("prog", 0.0)) + delta / COOK_DURATION
					if p >= 1.0:
						slot["type"] = SlotItem.COOKED_FRUIT if stype == SlotItem.RAW_FRUIT else SlotItem.COOKED_FISH
						slot["prog"] = 1.0
						if i < _slot_mats.size():
							_slot_mats[i].albedo_color = Color(0.72, 0.42, 0.16) if stype == SlotItem.RAW_FRUIT else Color(0.78, 0.48, 0.18)
						sync_workstation_network()
					else:
						slot["prog"] = p
						if i < _slot_meshes.size():
							var s := 1.0 + sin(p * TAU * 3.0) * 0.08
							_slot_meshes[i].scale = Vector3(s, s, s)

	if _fuel_mesh != null:
		_fuel_mesh.visible = (fuel_time > 0.0)

	var target_melt: float = lerpf(2.8, 3.8, clampf(fuel_time / MAX_FUEL_TIME, 0.0, 1.0)) if (lit and fuel_time > 0.0) else 0.45
	var melt_speed: float = 0.65 if target_melt > _melt_radius else 0.14
	_melt_radius = move_toward(_melt_radius, target_melt, delta * melt_speed)
	_push_melt_uniform(false)

	if not lit or _light == null:
		return

	_flicker_accum += delta
	if _flicker_accum < 0.05: # 20 Hz lightweight light flicker
		return
	_phase += _flicker_accum
	_flicker_accum = 0.0

	if _time_mgr != null and is_instance_valid(_time_mgr) and _time_mgr.has_method("get_graphics_preset") and int(_time_mgr.call("get_graphics_preset")) == 0:
		if _light.visible:
			_light.visible = false
		return

	if _cam == null or not is_instance_valid(_cam):
		_cam = get_viewport().get_camera_3d() if get_viewport() else null
	if _cam != null:
		var d2 := _cam.global_position.distance_squared_to(global_position)
		if d2 > 484.0: # Beyond 22m: skip OmniLight evaluation completely (DynLightMap covers warm glow)
			if _light.visible:
				_light.visible = false
			return
		elif not _light.visible:
			_light.visible = true

	var f := 0.86 + 0.14 * sin(_phase * 11.3) * sin(_phase * 17.7 + 0.7)
	_current_flicker = f
	var night: float = float(_time_mgr.get("_s_night")) if (_time_mgr != null and "_s_night" in _time_mgr) else 0.0
	_light.light_energy = (1.65 + night * 0.85) * f
	_light.omni_range = lerpf(8.0, 11.0, night)
	_light.omni_attenuation = lerpf(1.30, 1.15, night)


func try_add_fruit(player_node: Node) -> bool:
	return try_add_food(player_node)


func try_add_food(player_node: Node) -> bool:
	if player_node == null:
		return false
	var has_fish: bool = int(player_node.get("raw_fish_count")) > 0 if "raw_fish_count" in player_node else false
	var has_fruit: bool = int(player_node.get("fruit_count")) > 0 if "fruit_count" in player_node else false
	if not has_fish and not has_fruit:
		return false

	var add_fish := has_fish
	for i in 4:
		var slot: Dictionary = cook_slots[i]
		if int(slot.get("type", 0)) == SlotItem.EMPTY:
			if add_fish:
				slot["type"] = SlotItem.RAW_FISH
				slot["prog"] = 0.0
				player_node.set("raw_fish_count", int(player_node.get("raw_fish_count")) - 1)
				if i < _slot_mats.size():
					_slot_meshes[i].visible = true
					_slot_meshes[i].scale = Vector3.ONE
					_slot_mats[i].albedo_color = Color(0.65, 0.82, 0.96) # Raw silver-blue fish
			else:
				slot["type"] = SlotItem.RAW_FRUIT
				slot["prog"] = 0.0
				player_node.set("fruit_count", int(player_node.get("fruit_count")) - 1)
				if get_tree() != null and get_tree().root != null:
					var hotbar := get_tree().root.find_child("Hotbar", true, false)
					if hotbar != null and hotbar.has_method("refresh_fruit_count"):
						hotbar.call("refresh_fruit_count", int(player_node.get("fruit_count")))
				if i < _slot_mats.size():
					_slot_meshes[i].visible = true
					_slot_meshes[i].scale = Vector3.ONE
					_slot_mats[i].albedo_color = Color(0.96, 0.44, 0.18) # Raw orange fruit
			sync_workstation_network()
			return true
	return false


func try_take_cooked(player_node: Node) -> bool:
	if player_node == null:
		return false
	for i in 4:
		var slot: Dictionary = cook_slots[i]
		var stype := int(slot.get("type", 0))
		if stype == SlotItem.COOKED_FRUIT:
			slot["type"] = SlotItem.EMPTY
			slot["prog"] = 0.0
			if i < _slot_meshes.size():
				_slot_meshes[i].visible = false
			if player_node.has_method("collect_cooked_fruit"):
				player_node.call("collect_cooked_fruit")
			else:
				if player_node.has_method("add_food"):
					player_node.call("add_food", 65.0)
			sync_workstation_network()
			return true
		elif stype == SlotItem.COOKED_FISH:
			slot["type"] = SlotItem.EMPTY
			slot["prog"] = 0.0
			if i < _slot_meshes.size():
				_slot_meshes[i].visible = false
			if player_node.has_method("collect_cooked_fish"):
				player_node.call("collect_cooked_fish")
			else:
				if player_node.has_method("add_food"):
					player_node.call("add_food", 60.0)
			sync_workstation_network()
			return true
	return false


func try_add_stick_fuel(player_node: Node) -> bool:
	if player_node == null or int(player_node.get("collectable1")) <= 0:
		return false
	var cur: int = int(player_node.get("collectable1"))
	if player_node.has_method("set_stick_count"):
		player_node.call("set_stick_count", cur - 1)
	else:
		player_node.set("collectable1", cur - 1)
	fuel_time = minf(fuel_time + STICK_FUEL_ADD, MAX_FUEL_TIME)
	lit = true
	if _fuel_mesh != null:
		_fuel_mesh.visible = true
	sync_workstation_network()
	return true


func get_campfire_status() -> Dictionary:
	var cooked := 0
	var empty := 0
	var raw := 0
	for s in cook_slots:
		match int(s.get("type", 0)):
			SlotItem.EMPTY: empty += 1
			SlotItem.RAW_FRUIT, SlotItem.RAW_FISH: raw += 1
			SlotItem.COOKED_FRUIT, SlotItem.COOKED_FISH: cooked += 1
	return {
		"fuel_time": fuel_time,
		"lit": lit,
		"empty_count": empty,
		"raw_count": raw,
		"cooked_count": cooked,
	}


func get_flicker_factor() -> float:
	if not lit:
		return 0.0
	return _current_flicker


func get_warmth_at(world_pos: Vector3) -> Vector2:
	if not lit:
		return Vector2.ZERO
	var dx := world_pos.x - global_position.x
	var dz := world_pos.z - global_position.z
	var dy := world_pos.y - global_position.y
	if absf(dy) > 3.2:
		return Vector2.ZERO
	var d2 := dx * dx + dz * dz
	var warm_amt := 0.0
	if d2 < warm_radius * warm_radius:
		var d := sqrt(d2)
		warm_amt = (1.0 - smoothstep(1.8, warm_radius, d)) * warmth_strength
	var burn_amt := 0.0
	if d2 < burn_radius * burn_radius and dy > -0.6 and dy < 2.2:
		var d_b := sqrt(d2)
		burn_amt = 1.0 - smoothstep(0.35, burn_radius, d_b)
	return Vector2(warm_amt, burn_amt)
