@tool
class_name StickSpawner
extends Node3D

const TAG_META := &"scatter_tag"
const TAG_VALUE := &"spawned_stick"
const FIREFLY_BLOOM_SHADER_PATH := "res://shaders/firefly_bloom.gdshader"

const RAY_HEIGHT := 100.0
const RAY_DEPTH := 100.0
const MAX_OBSTACLE_SIZE := 400.0
const MAX_OBSTACLE_BOXES := 3000

var _busy: bool = false

@export var terrain_parent: Node3D
@export var stick_mesh: Mesh
@export var stick_material: Material
@export var spawn_count: int = 50
@export var pickup_radius: float = 2.5 # Slightly wider for mobile controls

# --- NEW FIREFLY SETTINGS ---
@export_category("Firefly Settings")
@export var firefly_material: Material
@export var firefly_height: float = 1.5
# ----------------------------

@export var generate_sticks: bool = false:
	set(val):
		if val and terrain_parent and stick_mesh:
			_spawn_sticks()
		elif val:
			push_warning("StickSpawner: assign Terrain Parent and Stick Mesh first.")
		generate_sticks = false

@export var clear_sticks: bool = false:
	set(val):
		if val:
			var removed := _remove_all_sticks()
			print("StickSpawner: removed global MultiMeshInstance.")
		clear_sticks = false

@export_category("Placement")
@export var chunk_prefix: String = "Chunk_"
@export_range(0.1, 3.0, 0.01) var min_scale: float = 0.8
@export_range(0.1, 3.0, 0.01) var max_scale: float = 1.2
@export_range(0.0, 89.0) var max_slope_degrees: float = 60.0
@export_range(0.0, 45.0) var max_tilt_degrees: float = 15.0
## Pushes the stick up from the ground. Increase this if sticks are buried!
@export var height_offset: float = 0.1 
@export var random_seed: int = 0
@export var water_level: float = 0.0
@export var min_height_above_water: float = 0.15

@export_category("Obstacle Avoidance")
@export var obstacle_groups: PackedStringArray = PackedStringArray(["game_obj"])
@export var obstacle_name_prefixes: PackedStringArray = PackedStringArray(["Platform", "Prop"])
@export var obstacle_margin: float = 0.5

var _active_sticks: PackedVector3Array = PackedVector3Array()
var _initial_origins: PackedVector3Array = PackedVector3Array()
var _initial_stick_xforms: Array[Transform3D] = []
var _initial_firefly_xforms: Array[Transform3D] = []
var _collected_mask: PackedByteArray = PackedByteArray()
var _mmi: MultiMeshInstance3D = null
var _mmi_firefly: MultiMeshInstance3D = null
var _check_accum: float = 0.0


func _ready() -> void:
	if Engine.is_editor_hint(): return

	# BUGFIX: Rebuild the stick coordinate array at runtime so physics actually works
	_mmi = get_node_or_null("GlobalStickMMI") as MultiMeshInstance3D
	_mmi_firefly = get_node_or_null("GlobalFireflyMMI") as MultiMeshInstance3D
	if _mmi != null:
		_mmi.visibility_range_end = 0.0
		_mmi.visibility_range_end_margin = 0.0
		_mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	if _mmi_firefly != null:
		_mmi_firefly.visibility_range_end = 36.0
		_mmi_firefly.visibility_range_end_margin = 4.0
		_mmi_firefly.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		_mmi_firefly.extra_cull_margin = maxf(_mmi_firefly.extra_cull_margin, 1.0)
		if _mmi_firefly.material_override == null or _mmi_firefly.material_override is StandardMaterial3D:
			var ff_mat := _create_firefly_bloom_material()
			if ff_mat != null:
				_mmi_firefly.material_override = ff_mat
		set_firefly_opt_enabled(_firefly_opt_enabled)
	if _mmi and _mmi.multimesh:
		var mm := _mmi.multimesh
		var mm_ff: MultiMesh = _mmi_firefly.multimesh if _mmi_firefly != null else null
		var buf: PackedFloat32Array = mm.buffer
		var count: int = mm.instance_count
		_active_sticks.clear()
		_initial_origins.clear()
		_initial_stick_xforms.clear()
		_initial_firefly_xforms.clear()
		_collected_mask.resize(ceili(float(count) / 8.0))
		_collected_mask.fill(0)

		for i in count:
			var xf: Transform3D = mm.get_instance_transform(i)
			if xf.origin == Vector3.ZERO and buf.size() >= i * 12 + 12:
				xf = _read_xform_from_buffer(buf, i)
			_initial_stick_xforms.append(xf)
			_initial_origins.append(xf.origin)
			_active_sticks.append(xf.origin)
			if xf.origin.y < -5000.0:
				_set_collected_bit(i, true)
			if mm_ff != null and i < mm_ff.instance_count:
				var fxf: Transform3D = mm_ff.get_instance_transform(i)
				if fxf.origin == Vector3.ZERO and mm_ff.buffer.size() >= i * 12 + 12:
					fxf = _read_xform_from_buffer(mm_ff.buffer, i)
				_initial_firefly_xforms.append(fxf)
			else:
				_initial_firefly_xforms.append(Transform3D(Basis(), xf.origin + Vector3(0.0, firefly_height, 0.0)))


func _read_xform_from_buffer(buf: PackedFloat32Array, idx: int) -> Transform3D:
	var b: int = idx * 12
	var bx := Vector3(buf[b + 0], buf[b + 4], buf[b + 8])
	var by := Vector3(buf[b + 1], buf[b + 5], buf[b + 9])
	var bz := Vector3(buf[b + 2], buf[b + 6], buf[b + 10])
	var org := Vector3(buf[b + 3], buf[b + 7], buf[b + 11])
	return Transform3D(Basis(bx, by, bz), org)


func get_active_sticks() -> PackedVector3Array:
	return _active_sticks


func get_collected_mask_bytes() -> PackedByteArray:
	return _collected_mask


func get_stick_total_count() -> int:
	return _active_sticks.size()


func reset_all_world_sticks() -> void:
	_collected_mask.fill(0)
	for i in _active_sticks.size():
		_restore_stick_local(i)
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_host() and not multiplayer.get_peers().is_empty():
		_rpc_apply_sticks_snapshot.rpc(_collected_mask, _active_sticks.size())


var _firefly_opt_enabled: bool = true
var _firefly_oct_mesh: ArrayMesh = null
var _firefly_quad_mesh: QuadMesh = null


func _get_firefly_oct_mesh() -> ArrayMesh:
	if _firefly_oct_mesh != null:
		return _firefly_oct_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r: float = 0.125
	for i in 8:
		var a0: float = float(i) * TAU / 8.0
		var a1: float = float(i + 1) * TAU / 8.0
		var p0 := Vector3(cos(a0) * r, sin(a0) * r, 0.0)
		var p1 := Vector3(cos(a1) * r, sin(a1) * r, 0.0)
		st.set_uv(Vector2(0.5, 0.5))
		st.add_vertex(Vector3.ZERO)
		st.set_uv(Vector2(0.5 + cos(a0) * 0.5, 0.5 + sin(a0) * 0.5))
		st.add_vertex(p0)
		st.set_uv(Vector2(0.5 + cos(a1) * 0.5, 0.5 + sin(a1) * 0.5))
		st.add_vertex(p1)
	_firefly_oct_mesh = st.commit()
	return _firefly_oct_mesh


func _get_firefly_quad_mesh() -> QuadMesh:
	if _firefly_quad_mesh == null:
		_firefly_quad_mesh = QuadMesh.new()
		_firefly_quad_mesh.size = Vector2(0.25, 0.25)
	return _firefly_quad_mesh


func set_firefly_opt_enabled(enable: bool) -> void:
	_firefly_opt_enabled = enable
	if _mmi_firefly != null and is_instance_valid(_mmi_firefly):
		if _mmi_firefly.multimesh != null:
			_mmi_firefly.multimesh.mesh = _get_firefly_oct_mesh() if enable else _get_firefly_quad_mesh()
		var sm := _mmi_firefly.material_override as ShaderMaterial
		if sm != null:
			sm.set_shader_parameter("firefly_opt_mode", 1.0 if enable else 0.0)


func _create_firefly_bloom_material() -> Material:
	if firefly_material != null and not (firefly_material is StandardMaterial3D):
		return firefly_material
	var sh := load(FIREFLY_BLOOM_SHADER_PATH) as Shader
	if sh == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.render_priority = 1
	mat.set_shader_parameter("firefly_opt_mode", 1.0 if _firefly_opt_enabled else 0.0)
	return mat


func _physics_process(_delta: float) -> void:
	# Autopickup removed per user request: collection is now strictly manual via E / UI action button.
	pass


## Manual pickup: returns the index of the nearest active ground stick within search radius, or -1.
func find_nearest_stick(pos: Vector3, radius: float = 2.6) -> int:
	if _active_sticks.is_empty():
		return -1
	var r2: float = radius * radius
	var best_idx: int = -1
	var best_d2: float = r2
	for i in _active_sticks.size():
		var stick_pos: Vector3 = _active_sticks[i]
		if stick_pos.y <= -5000.0:
			continue
		if absf(pos.y - stick_pos.y) >= 2.5:
			continue
		var dx: float = pos.x - stick_pos.x
		var dz: float = pos.z - stick_pos.z
		var d2: float = dx * dx + dz * dz
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return best_idx


func get_stick_position(idx: int) -> Vector3:
	if idx >= 0 and idx < _active_sticks.size():
		return _active_sticks[idx]
	return Vector3(0.0, -9999.0, 0.0)


## Manually collects a stick by index, hiding the MMI instance and synchronizing network RPC if host.
func collect_stick_by_index(idx: int, player_node: Node) -> bool:
	if idx < 0 or idx >= _active_sticks.size():
		return false
	var stick_pos: Vector3 = _active_sticks[idx]
	if stick_pos.y <= -5000.0:
		return false
	_hide_stick_local(idx)
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_host() and not multiplayer.get_peers().is_empty():
		var collector_id: int = int(player_node.call("get_peer_id")) if player_node != null and player_node.has_method("get_peer_id") else 1
		_rpc_stick_collected.rpc(idx, collector_id)
	return true


func _set_collected_bit(idx: int, collected: bool) -> void:
	var byte_idx := idx >> 3
	if byte_idx < 0 or byte_idx >= _collected_mask.size():
		return
	var bit := 1 << (idx & 7)
	if collected:
		_collected_mask[byte_idx] = _collected_mask[byte_idx] | bit
	else:
		_collected_mask[byte_idx] = _collected_mask[byte_idx] & (~bit)


func _is_collected_bit(mask: PackedByteArray, idx: int) -> bool:
	var byte_idx := idx >> 3
	if byte_idx < 0 or byte_idx >= mask.size():
		return false
	return (mask[byte_idx] & (1 << (idx & 7))) != 0


func _hide_stick_local(idx: int) -> void:
	if idx < 0 or idx >= _active_sticks.size():
		return
	_set_collected_bit(idx, true)
	_active_sticks[idx].y = -9999.0
	var hidden_transform := Transform3D(Basis(), Vector3(0.0, -9999.0, 0.0))
	if _mmi != null and _mmi.multimesh != null and idx < _mmi.multimesh.instance_count:
		_mmi.multimesh.set_instance_transform(idx, hidden_transform)
	if _mmi_firefly != null and _mmi_firefly.multimesh != null and idx < _mmi_firefly.multimesh.instance_count:
		_mmi_firefly.multimesh.set_instance_transform(idx, hidden_transform)


func _restore_stick_local(idx: int) -> void:
	if idx < 0 or idx >= _active_sticks.size():
		return
	_set_collected_bit(idx, false)
	if idx < _initial_origins.size():
		_active_sticks[idx] = _initial_origins[idx]
	if _mmi != null and _mmi.multimesh != null and idx < _mmi.multimesh.instance_count and idx < _initial_stick_xforms.size():
		_mmi.multimesh.set_instance_transform(idx, _initial_stick_xforms[idx])
	if _mmi_firefly != null and _mmi_firefly.multimesh != null and idx < _mmi_firefly.multimesh.instance_count and idx < _initial_firefly_xforms.size():
		_mmi_firefly.multimesh.set_instance_transform(idx, _initial_firefly_xforms[idx])


@rpc("authority", "reliable", "call_remote")
func _rpc_stick_collected(stick_idx: int, collector_id: int) -> void:
	_hide_stick_local(stick_idx)
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null:
		return
	if collector_id == int(net_mgr.call("get_local_peer_id")):
		var lp: Node = net_mgr.call("get_local_player")
		if lp != null and lp.has_method("collect_stick"):
			lp.call("collect_stick")
	else:
		var p_map: Dictionary = net_mgr.get("player_nodes")
		var raw: Variant = p_map.get(collector_id, null)
		if raw != null and is_instance_valid(raw):
			var puppet := raw as Node
			if puppet != null and puppet.has_method("collect_stick"):
				puppet.call("collect_stick")


@rpc("authority", "reliable", "call_remote")
func _rpc_apply_sticks_snapshot(mask_bytes: PackedByteArray, total_count: int) -> void:
	var n := mini(_active_sticks.size(), total_count)
	for i in n:
		if _is_collected_bit(mask_bytes, i):
			_hide_stick_local(i)
		else:
			_restore_stick_local(i)

func _spawn_sticks() -> void:
	if _busy: return
	_busy = true
	await _do_spawn()
	_busy = false

func _do_spawn() -> void:
	if not is_inside_tree(): return
	var chunks := _collect_chunks()
	if chunks.is_empty(): return
	_remove_all_sticks()

	var rng := RandomNumberGenerator.new()
	if random_seed != 0: rng.seed = random_seed
	else: rng.randomize()

	var obstacle_boxes := _collect_obstacle_boxes()
	var global_aabb := AABB()
	for i in chunks.size():
		var chunk_aabb = chunks[i].get_aabb()
		if chunk_aabb.size.x > 0.01 and chunk_aabb.size.z > 0.01:
			var world_aabb = chunks[i].global_transform * chunk_aabb
			if i == 0: global_aabb = world_aabb
			else: global_aabb = global_aabb.merge(world_aabb)
	if global_aabb.size.length() == 0.0:
		global_aabb = AABB(Vector3(-50.0, -10.0, -50.0), Vector3(100.0, 20.0, 100.0))

	var scene_root := _scene_root()
	var space_state := get_world_3d().direct_space_state
	var placed_count := 0
	var max_attempts := spawn_count * 15
	var attempts := 0
	
	var world_transforms: Array[Transform3D] = []

	while placed_count < spawn_count and attempts < max_attempts:
		attempts += 1
		if attempts % 50 == 0:
			await get_tree().process_frame
			if not is_inside_tree(): return
			space_state = get_world_3d().direct_space_state

		var rx := rng.randf_range(global_aabb.position.x, global_aabb.end.x)
		var rz := rng.randf_range(global_aabb.position.z, global_aabb.end.z)
		
		var ray_top := global_aabb.end.y + RAY_HEIGHT
		var ray_len := global_aabb.size.y + RAY_HEIGHT + RAY_DEPTH
		var ray_from := Vector3(rx, ray_top, rz)
		var ray_to := ray_from + Vector3.DOWN * ray_len

		var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to)
		query.collide_with_areas = false
		query.collide_with_bodies = true
		var hit := space_state.intersect_ray(query)
		if hit.is_empty(): continue

		var collider := hit["collider"] as Node
		if _is_obstacle_collider(collider, scene_root): continue
		if not _is_terrain_collider(collider): continue

		var pos: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		if rad_to_deg(acos(clampf(normal.dot(Vector3.UP), -1.0, 1.0))) > max_slope_degrees: continue
		if pos.y <= water_level + min_height_above_water: continue
		if _inside_any_box(pos, obstacle_boxes): continue
		
		var s := rng.randf_range(min_scale, max_scale)
		var random_y_rot := rng.randf_range(0.0, TAU)
		var align_basis := Basis()
		var y_axis = normal.normalized()
		var x_axis = y_axis.cross(Vector3.FORWARD).normalized()
		if x_axis.length_squared() < 0.001:
			x_axis = y_axis.cross(Vector3.RIGHT).normalized()
		var z_axis = x_axis.cross(y_axis).normalized()
		align_basis = Basis(x_axis, y_axis, z_axis)
		
		var final_basis = align_basis.rotated(Vector3.UP, random_y_rot)
		if max_tilt_degrees > 0.0:
			var tilt_x = deg_to_rad(rng.randf_range(-max_tilt_degrees, max_tilt_degrees))
			var tilt_z = deg_to_rad(rng.randf_range(-max_tilt_degrees, max_tilt_degrees))
			final_basis = final_basis.rotated(final_basis.x.normalized(), tilt_x)
			final_basis = final_basis.rotated(final_basis.z.normalized(), tilt_z)
			
		final_basis = final_basis.scaled(Vector3(s, s, s))
		
		# BUGFIX: Push the stick origin up off the ground geometry so it's not buried
		var final_pos = pos + (Vector3.UP * height_offset * s)
		
		world_transforms.append(Transform3D(final_basis, final_pos))
		placed_count += 1

	if world_transforms.is_empty(): return
	
	# --- STICK MULTIMESH ---
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GlobalStickMMI"
	mmi.set_meta(TAG_META, TAG_VALUE)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if stick_material: mmi.material_override = stick_material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = stick_mesh
	mm.instance_count = world_transforms.size()
	
	# --- FIREFLY MULTIMESH ---
	var mmi_firefly := MultiMeshInstance3D.new()
	mmi_firefly.name = "GlobalFireflyMMI"
	mmi_firefly.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	
	var mm_firefly := MultiMesh.new()
	mm_firefly.transform_format = MultiMesh.TRANSFORM_3D
	
	mm_firefly.mesh = _get_firefly_oct_mesh() if _firefly_opt_enabled else _get_firefly_quad_mesh()
	
	mmi_firefly.extra_cull_margin = 1.0
	var ff_mat := _create_firefly_bloom_material()
	if ff_mat != null:
		mmi_firefly.material_override = ff_mat
		
	mm_firefly.instance_count = world_transforms.size()
	
	_active_sticks.clear()
	for i in world_transforms.size():
		mm.set_instance_transform(i, world_transforms[i])
		
		# Place firefly directly above the stick
		var firefly_pos = world_transforms[i].origin + Vector3(0, firefly_height, 0)
		mm_firefly.set_instance_transform(i, Transform3D(Basis(), firefly_pos))
		
		_active_sticks.append(world_transforms[i].origin)
		
	mmi.multimesh = mm
	add_child(mmi)
	_set_owner(mmi)
	
	mmi_firefly.multimesh = mm_firefly
	add_child(mmi_firefly)
	_set_owner(mmi_firefly)
	
	print("StickSpawner: Successfully generated %d sticks and fireflies." % placed_count)

func _remove_all_sticks() -> int:
	var removed := 0
	for child in get_children():
		if child is MultiMeshInstance3D and (child.name == "GlobalStickMMI" or child.name == "GlobalFireflyMMI"):
			child.free()
			removed += 1
	_active_sticks.clear()
	return removed

func _collect_chunks() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if terrain_parent: _gather_chunks(terrain_parent, out)
	return out

func _gather_chunks(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and child.name.begins_with(chunk_prefix):
			out.append(child)
		elif child is Node3D: _gather_chunks(child, out)

func _is_obstacle_node(n: Node) -> bool:
	for g in obstacle_groups:
		if g != "" and n.is_in_group(g): return true
	for p in obstacle_name_prefixes:
		if p != "" and n.name.begins_with(p): return true
	return false

func _is_obstacle_collider(collider: Node, stop_at: Node) -> bool:
	var n: Node = collider
	while n != null and n != stop_at and n != terrain_parent:
		if _is_obstacle_node(n): return true
		n = n.get_parent()
	return false

func _is_terrain_collider(collider: Node) -> bool:
	var n: Node = collider
	while n != null:
		if n.name.begins_with(chunk_prefix): return true
		if n == terrain_parent: break
		n = n.get_parent()
	return false

func _collect_obstacle_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	var root := _scene_root()
	if root: _scan_for_obstacles(root, root, boxes)
	return boxes

func _is_terrain_related(node: Node) -> bool:
	if terrain_parent == null: return false
	return node == terrain_parent or node.is_ancestor_of(terrain_parent) or node.name.begins_with(chunk_prefix)

func _scan_for_obstacles(node: Node, root: Node, boxes: Array[AABB]) -> void:
	if node == self or boxes.size() >= MAX_OBSTACLE_BOXES: return
	if node != terrain_parent and node.name.begins_with(chunk_prefix): return
	if node != root and not _is_terrain_related(node) and _is_obstacle_node(node):
		_gather_boxes(node, boxes)
		return
	for child in node.get_children():
		if _is_non_obstacle_mmi(child):
			continue
		_scan_for_obstacles(child, root, boxes)

func _simple_shape_aabb(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		var sz := (shape as BoxShape3D).size
		return AABB(-sz * 0.5, sz)
	if shape is SphereShape3D:
		var r := (shape as SphereShape3D).radius
		return AABB(Vector3(-r, -r, -r), Vector3(r * 2.0, r * 2.0, r * 2.0))
	if shape is CapsuleShape3D:
		var c := shape as CapsuleShape3D
		return AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius), Vector3(c.radius * 2.0, c.height, c.radius * 2.0))
	if shape is CylinderShape3D:
		var cy := shape as CylinderShape3D
		return AABB(Vector3(-cy.radius, -cy.height * 0.5, -cy.radius), Vector3(cy.radius * 2.0, cy.height, cy.radius * 2.0))
	return AABB()

func _gather_boxes(node: Node, boxes: Array[AABB]) -> void:
	if boxes.size() >= MAX_OBSTACLE_BOXES: return
	if _is_non_obstacle_mmi(node): return
	if node.name.begins_with(chunk_prefix): return

	var box := AABB()
	var valid := false
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		var local_box := gi.get_aabb()
		if local_box.size == Vector3.ZERO and node is MultiMeshInstance3D:
			var mmi := node as MultiMeshInstance3D
			if mmi.custom_aabb.size != Vector3.ZERO:
				local_box = mmi.custom_aabb
			elif mmi.multimesh != null:
				local_box = mmi.multimesh.custom_aabb
				if local_box.size == Vector3.ZERO and mmi.multimesh.instance_count == 1 and mmi.multimesh.mesh != null:
					local_box = mmi.multimesh.mesh.get_aabb()
		if local_box.size != Vector3.ZERO:
			box = gi.global_transform * local_box
			valid = true
	elif node is CollisionShape3D:
		var cs := node as CollisionShape3D
		if cs.shape and not cs.disabled:
			var shape_box := _simple_shape_aabb(cs.shape)
			if shape_box.size != Vector3.ZERO:
				box = cs.global_transform * shape_box
				valid = true
	if valid:
		if box.size.x > MAX_OBSTACLE_SIZE or box.size.z > MAX_OBSTACLE_SIZE: pass
		else: boxes.append(box.grow(obstacle_margin))
	for child in node.get_children():
		_gather_boxes(child, boxes)

func _is_non_obstacle_mmi(node: Node) -> bool:
	if not (node is MultiMeshInstance3D):
		return false
	var tag: Variant = node.get_meta(TAG_META, &"")
	if tag == &"chunk_tree" or tag == &"chunk_grass" or tag == &"spawned_stick":
		return true
	var n: String = node.name
	return n.begins_with("MacroGrass_") or n.begins_with("SubGrass_") or n.begins_with("MacroTree_") or n.begins_with("SubTree_") or n.begins_with("ChunkTree_") or n.begins_with("ChunkGrass") or n.begins_with("GlobalStickMMI") or n.begins_with("GlobalFireflyMMI") or n.begins_with("_Weather") or n.begins_with("BirdFlock")

func _inside_any_box(pos: Vector3, boxes: Array[AABB]) -> bool:
	for b in boxes:
		if b.has_point(pos): return true
	return false

func _scene_root() -> Node:
	if not is_inside_tree(): return null
	if Engine.is_editor_hint(): return get_tree().edited_scene_root
	return get_tree().current_scene

func _set_owner(node: Node) -> void:
	if Engine.is_editor_hint():
		var root := get_tree().edited_scene_root
		if root: node.owner = root
