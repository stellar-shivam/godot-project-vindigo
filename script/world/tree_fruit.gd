@tool
class_name TreeFruit
extends MultiMeshInstance3D
## Extreme Mobile-Optimized Pooled Tree Fruit System (Single Draw Call MMI3D).
## Fruits are baked in the Editor (zero runtime generation / zero raycasts on mobile)
## and use vindigo_max.gdshader INSTANCE_CUSTOM palette UV snapping.

enum FruitState { HANGING = 0, FALLING = 1, ON_GROUND = 2, COLLECTED = 3 }

const DEFAULT_MAX_FRUITS := 96
const GRAVITY := 14.0
const PALETTE_SWATCHES: Array[Color] = [
	Color(0.3281, 0.9062, 1.0, 0.0), # Coral Red (84, 116)
	Color(0.8281, 0.2812, 1.0, 0.0), # Crimson Apple (212, 36)
	Color(0.7656, 0.2812, 1.0, 0.0), # Tangerine (196, 36)
	Color(0.0156, 0.9062, 1.0, 0.0), # Goldenberry (4, 116)
]

const COLLECTABLE_MAT_PATH := "res://shaders/mat_collectable.tres"

@export var base_mesh: Mesh = null
@export var food_value: float = 30.0
@export var baked_ground_ys: PackedFloat32Array = PackedFloat32Array()

@export_category("Editor Placement")
@export_range(8, 256, 1) var max_fruits: int = DEFAULT_MAX_FRUITS
@export_range(0.18, 0.65, 0.02) var fruit_radius: float = 0.34
@export var bake_from_trees: bool = false:
	set(val):
		bake_from_trees = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			populate_from_trees(get_tree().edited_scene_root)
			notify_property_list_changed()
@export var bake_child_markers: bool = false:
	set(val):
		bake_child_markers = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			populate_from_markers(get_tree().edited_scene_root)
			notify_property_list_changed()
@export var create_sample_markers: bool = false:
	set(val):
		create_sample_markers = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			_create_editor_markers(get_tree().edited_scene_root)
			notify_property_list_changed()
@export var clear_fruits: bool = false:
	set(val):
		clear_fruits = false
		if val and Engine.is_editor_hint():
			multimesh = null
			baked_ground_ys = PackedFloat32Array()
			notify_property_list_changed()

var _states: PackedInt32Array = PackedInt32Array()
var _positions: PackedVector3Array = PackedVector3Array()
var _velocities: PackedVector3Array = PackedVector3Array()
var _ground_ys: PackedFloat32Array = PackedFloat32Array()
var _initial_transforms: Array[Transform3D] = []
var _falling_count: int = 0


func _ready() -> void:
	add_to_group("fruit")
	set_process(false)
	if material_override == null:
		material_override = load(COLLECTABLE_MAT_PATH) as Material
	
	# Disable distance culling on the global MultiMeshInstance3D so fruits remain visible at point-blank range
	# without disappearing under canopies, preserving the 1-draw-call optimization budget (96 low-poly spheres).
	visibility_range_end = 0.0
	visibility_range_end_margin = 0.0
	visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

	if Engine.is_editor_hint():
		return
	var pins := get_node_or_null("ManualFruitPins")
	if pins != null and pins is Node3D:
		(pins as Node3D).visible = false
	_load_from_baked_multimesh()


func _load_from_baked_multimesh() -> void:
	if multimesh == null or multimesh.instance_count <= 0:
		return
	var mm := multimesh
	var count := mm.instance_count
	var buf := mm.buffer
	var stride := 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
	_states.resize(count)
	_positions.resize(count)
	_velocities.resize(count)
	_ground_ys.resize(count)
	_initial_transforms.clear()
	_falling_count = 0

	var root_xf := global_transform
	for i in count:
		var inst_xf := _read_mm_transform(mm, buf, stride, i)
		_initial_transforms.append(inst_xf)
		var world_pos := root_xf * inst_xf.origin
		_states[i] = FruitState.HANGING
		_positions[i] = world_pos
		_velocities[i] = Vector3.ZERO
		_ground_ys[i] = float(baked_ground_ys[i]) if i < baked_ground_ys.size() else (world_pos.y - 4.0)


func reset_all_fruits() -> void:
	if multimesh == null:
		return
	var root_xf := global_transform
	for i in _states.size():
		_states[i] = FruitState.HANGING
		if i < _initial_transforms.size():
			multimesh.set_instance_transform(i, _initial_transforms[i])
			_positions[i] = root_xf * _initial_transforms[i].origin
		_velocities[i] = Vector3.ZERO
	_falling_count = 0
	set_process(false)


static func _read_mm_transform(mm: MultiMesh, buf: PackedFloat32Array, stride: int, idx: int) -> Transform3D:
	var xf := mm.get_instance_transform(idx)
	if xf == Transform3D.IDENTITY:
		var o := idx * stride
		if buf.size() >= o + 12:
			return Transform3D(
				Basis(
					Vector3(buf[o], buf[o + 4], buf[o + 8]),
					Vector3(buf[o + 1], buf[o + 5], buf[o + 9]),
					Vector3(buf[o + 2], buf[o + 6], buf[o + 10])
				),
				Vector3(buf[o + 3], buf[o + 7], buf[o + 11])
			)
	return xf


static func _world_xf_no_tree(node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur is Node3D:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Editor-only baker helper: builds MultiMesh + baked_ground_ys directly from manual Marker3D pins + tree AABBs
func populate_from_trees(scene_root: Node = null) -> void:
	var root := scene_root
	if root == null and get_tree() != null:
		root = get_tree().edited_scene_root if Engine.is_editor_hint() else get_tree().root
	if root == null:
		return

	var manual_spawns: Array[Dictionary] = _collect_marker_spawns()
	var tree_mmis: Array[MultiMeshInstance3D] = []
	var mesh_anchors: Dictionary = {} # mesh resource_id -> Array[Vector3]
	var candidate_mmis: Array[MultiMeshInstance3D] = []
	var fb := root.find_child("FoliageBatches", true, false)
	if fb != null:
		for child in fb.get_children():
			if child is MultiMeshInstance3D and (child.name.begins_with("MacroTree_") or child.name.begins_with("SubTree_") or child.name.begins_with("ChunkTree_")):
				candidate_mmis.append(child as MultiMeshInstance3D)
	if candidate_mmis.is_empty():
		var terrain := root.find_child("terrain12x12", true, false)
		if terrain != null:
			for chunk in terrain.get_children():
				for ch in chunk.get_children():
					if ch is MultiMeshInstance3D and ch.name.begins_with("ChunkTree_") and not ch.name.ends_with("_LOD1") and not ch.name.ends_with("_LOD2"):
						candidate_mmis.append(ch as MultiMeshInstance3D)
	for mmi in candidate_mmis:
		if mmi.multimesh == null or mmi.multimesh.mesh == null or mmi.multimesh.instance_count <= 0:
			continue
		var t_mesh := mmi.multimesh.mesh
		var mid := t_mesh.get_instance_id()
		if not mesh_anchors.has(mid):
			mesh_anchors[mid] = _extract_canopy_anchors(t_mesh, fruit_radius)
		var anchors: Array = mesh_anchors[mid]
		if anchors.is_empty():
			# Skip dead/bare trunks (e.g. tree05) or small bushes/flowers/stones
			continue
		tree_mmis.append(mmi)

	var house_node := root.find_child("House", true, false) as Node3D
	var house_pos := _world_xf_no_tree(house_node).origin if house_node != null else Vector3(-22.0, 9.0, -23.0)
	var spawns: Array[Dictionary] = []
	spawns.append_array(manual_spawns)
	var remaining_budget := maxi(0, max_fruits - spawns.size())
	if remaining_budget > 0:
		spawns.append_array(_compute_spawns_from_cache(tree_mmis, mesh_anchors, remaining_budget, house_pos))
	_commit_spawns(spawns)


## Extracts real lower-to-mid green canopy triangle anchors in tree-local space so fruits
## physically nestle against actual foliage leaves and never float in empty sky or on dead trunks.
static func _extract_canopy_anchors(t_mesh: Mesh, radius: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if t_mesh == null or t_mesh.get_surface_count() <= 0:
		return out
	var aabb := t_mesh.get_aabb()
	if aabb.size.y < 4.5 or aabb.size.x < 1.0:
		return out

	var arr := t_mesh.surface_get_arrays(0)
	if arr.size() <= Mesh.ARRAY_INDEX:
		return out
	var vs := arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var ns := arr[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var uvs := arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var idx := arr[Mesh.ARRAY_INDEX] as PackedInt32Array
	if vs.is_empty() or uvs.size() != vs.size() or idx.size() < 3:
		return out

	var green_tris: Array[Dictionary] = []
	var min_gy := INF
	var max_gy := -INF
	var min_xz_r := maxf(0.50, aabb.size.x * 0.17)

	for t in range(0, idx.size(), 3):
		var i0 := idx[t]
		var i1 := idx[t + 1]
		var i2 := idx[t + 2]
		var uv := (uvs[i0] + uvs[i1] + uvs[i2]) / 3.0
		# Master palette atlas: green foliage occupies u < 0.30; trunks/bark occupy u >= 0.30
		if uv.x >= 0.30:
			continue
		var cen := (vs[i0] + vs[i1] + vs[i2]) / 3.0
		if Vector2(cen.x, cen.z).length() < min_xz_r:
			continue
		var n := Vector3.UP
		if ns.size() == vs.size():
			n = (ns[i0] + ns[i1] + ns[i2]).normalized()
		else:
			n = (vs[i2] - vs[i0]).cross(vs[i1] - vs[i0]).normalized()
		min_gy = minf(min_gy, cen.y)
		max_gy = maxf(max_gy, cen.y)
		green_tris.append({"cen": cen, "n": n})

	if green_tris.is_empty() or min_gy >= INF:
		return out

	var y_cap := min_gy + maxf(2.4, (max_gy - min_gy) * 0.45)
	for rec in green_tris:
		var cen: Vector3 = rec["cen"]
		var n: Vector3 = rec["n"]
		# Lower canopy rim & underside foliage faces so fruits hang visibly from leaves without clipping through top roof
		if cen.y <= y_cap and n.y <= 0.25 and n.y >= -0.92:
			# Nestle ~58% of sphere into leaf triangle along outward normal (guaranteed attached, zero floating)
			out.append(cen + n * (radius * 0.42))

	if out.is_empty():
		for rec in green_tris:
			var cen2: Vector3 = rec["cen"]
			if cen2.y <= y_cap + 1.2:
				out.append(cen2 + (rec["n"] as Vector3) * (radius * 0.38))
	return out


## Editor-only baker helper: builds MultiMesh strictly from Marker3D pins placed under TreeFruits / ManualFruitPins
func populate_from_markers(scene_root: Node = null) -> void:
	var _root := scene_root
	var spawns := _collect_marker_spawns()
	_commit_spawns(spawns)


func _collect_marker_spawns() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var containers: Array[Node] = [self]
	var pins := get_node_or_null("ManualFruitPins")
	if pins != null:
		containers.append(pins)
	var ss: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if (is_inside_tree() and get_world_3d() != null) else null
	for box in containers:
		for child in box.get_children():
			if child is Marker3D:
				var m := child as Marker3D
				var wp := _world_xf_no_tree(m).origin
				var gy := wp.y - 2.6
				if ss != null:
					var q := PhysicsRayQueryParameters3D.create(wp, wp + Vector3(0.0, -18.0, 0.0))
					q.collide_with_areas = false
					q.collide_with_bodies = true
					q.collision_mask = 1
					var hit := ss.intersect_ray(q)
					if not hit.is_empty():
						gy = (hit["position"] as Vector3).y + 0.18
				var sw_idx: int = int(m.get_meta("swatch_idx", out.size()))
				out.append({
					"pos": wp,
					"ground_y": gy,
					"swatch_idx": sw_idx,
				})
	return out


func _create_editor_markers(owner_root: Node) -> void:
	if owner_root == null:
		return
	var pins := get_node_or_null("ManualFruitPins") as Node3D
	if pins == null:
		pins = Node3D.new()
		pins.name = "ManualFruitPins"
		add_child(pins)
		pins.owner = owner_root
	for ch in pins.get_children():
		ch.queue_free()
	var count := mini(16, _positions.size())
	if count == 0 and multimesh != null and multimesh.instance_count > 0:
		_load_from_baked_multimesh()
		count = mini(16, _positions.size())
	var idx := 0
	for p in _positions:
		if idx >= 16:
			break
		if Vector2(p.x, p.z).length() <= 68.0:
			var mk := Marker3D.new()
			mk.name = "FruitPin_%02d" % (idx + 1)
			mk.position = _world_xf_no_tree(pins).affine_inverse() * p
			mk.set_meta("swatch_idx", idx % PALETTE_SWATCHES.size())
			pins.add_child(mk)
			mk.owner = owner_root
			idx += 1


func _commit_spawns(spawns: Array[Dictionary]) -> void:
	var mesh_res: Mesh = base_mesh
	if mesh_res == null or (mesh_res is SphereMesh and not is_equal_approx((mesh_res as SphereMesh).radius, fruit_radius)):
		var sm := SphereMesh.new()
		sm.radius = fruit_radius
		sm.height = fruit_radius * 2.0
		sm.radial_segments = 8
		sm.rings = 4
		mesh_res = sm
		base_mesh = mesh_res

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh_res
	var count: int = spawns.size()
	mm.instance_count = count

	_states.resize(count)
	_positions.resize(count)
	_velocities.resize(count)
	_ground_ys.resize(count)
	baked_ground_ys.resize(count)
	_falling_count = 0

	var min_b := Vector3(INF, INF, INF)
	var max_b := Vector3(-INF, -INF, -INF)
	var stride: int = 16 # 12 floats Transform3D (3x4 row-major) + 4 floats custom_data
	var out_buf := PackedFloat32Array()
	out_buf.resize(count * stride)

	var self_inv := _world_xf_no_tree(self).affine_inverse()
	for i in count:
		var entry: Dictionary = spawns[i]
		var world_pos: Vector3 = entry["pos"]
		var local_pos: Vector3 = self_inv * world_pos
		var gy: float = float(entry["ground_y"])
		_states[i] = FruitState.HANGING
		_positions[i] = world_pos
		_velocities[i] = Vector3.ZERO
		_ground_ys[i] = gy
		baked_ground_ys[i] = gy

		var sw_idx: int = int(entry.get("swatch_idx", i)) % PALETTE_SWATCHES.size()
		var swatch: Color = PALETTE_SWATCHES[sw_idx]
		var o := i * stride
		out_buf[o + 0] = 1.0; out_buf[o + 1] = 0.0; out_buf[o + 2] = 0.0; out_buf[o + 3] = local_pos.x
		out_buf[o + 4] = 0.0; out_buf[o + 5] = 1.0; out_buf[o + 6] = 0.0; out_buf[o + 7] = local_pos.y
		out_buf[o + 8] = 0.0; out_buf[o + 9] = 0.0; out_buf[o + 10] = 1.0; out_buf[o + 11] = local_pos.z
		out_buf[o + 12] = swatch.r
		out_buf[o + 13] = swatch.g
		out_buf[o + 14] = swatch.b
		out_buf[o + 15] = swatch.a

		min_b = min_b.min(local_pos)
		max_b = max_b.max(local_pos)

	# Assign packed buffer directly so headless CLI baking serializes all transforms & custom_data cleanly
	mm.buffer = out_buf
	multimesh = mm
	material_override = load(COLLECTABLE_MAT_PATH) as Material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	if count > 0 and min_b.x < INF:
		custom_aabb = AABB(min_b, max_b - min_b).grow(3.5)


func _compute_spawns_from_cache(tree_mmis: Array, mesh_anchors: Dictionary, budget: int, house_pos: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if tree_mmis.is_empty() or budget <= 0:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = 445566

	var ss: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if (is_inside_tree() and get_world_3d() != null) else null
	var near_candidates: Array[Dictionary] = []
	var far_candidates: Array[Dictionary] = []

	for mmi_obj in tree_mmis:
		var mmi := mmi_obj as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var mid := mmi.multimesh.mesh.get_instance_id()
		if not mesh_anchors.has(mid):
			continue
		var anchors: Array = mesh_anchors[mid]
		if anchors.is_empty():
			continue
		var mm := mmi.multimesh
		if mm.instance_count <= 0:
			continue
		var is_low_tree: bool = mm.mesh.get_aabb().size.y < 8.5
		var mmi_xf := _world_xf_no_tree(mmi)
		var buf := mm.buffer
		var stride := 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
		for idx in mm.instance_count:
			var tree_xf: Transform3D = mmi_xf * _read_mm_transform(mm, buf, stride, idx)
			var base_p := tree_xf.origin
			if base_p.y < 0.25:
				continue
			if Vector2(base_p.x - house_pos.x, base_p.z - house_pos.z).length() < 8.5:
				continue
			var d_spawn := Vector2(base_p.x, base_p.z).length()
			# Slightly prioritize shorter canopy trees (tree03) near spawn so fruits are low & easy to spot
			var sort_key := d_spawn - (6.0 if is_low_tree else 0.0)
			var rec := {
				"xf": tree_xf,
				"anchors": anchors,
				"dist": d_spawn,
				"sort_key": sort_key,
			}
			if d_spawn >= 6.5 and d_spawn <= 68.0:
				near_candidates.append(rec)
			elif d_spawn > 68.0:
				far_candidates.append(rec)

	near_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["sort_key"]) < float(b["sort_key"])
	)

	var picked: Array[Dictionary] = []
	var near_target := mini(budget, mini(34, near_candidates.size()))
	if near_target > 0:
		var step_n := maxf(1.0, float(near_candidates.size()) / float(near_target))
		var cursor_n := 0.0
		for _k in near_target:
			var c_idx := clampi(int(cursor_n), 0, near_candidates.size() - 1)
			picked.append(near_candidates[c_idx])
			cursor_n += step_n

	var far_need := budget - picked.size()
	if far_need > 0 and not far_candidates.is_empty():
		var step_f := maxf(1.0, float(far_candidates.size()) / float(far_need))
		var cursor_f := 0.0
		for _k in mini(far_need, far_candidates.size()):
			var f_idx := clampi(int(cursor_f), 0, far_candidates.size() - 1)
			picked.append(far_candidates[f_idx])
			cursor_f += step_f

	for item in picked:
		var tree_xf: Transform3D = item["xf"]
		var anchors: Array = item["anchors"]
		var local_pos: Vector3 = anchors[rng.randi_range(0, anchors.size() - 1)]
		var world_pos: Vector3 = tree_xf * local_pos
		var gy: float = tree_xf.origin.y + fruit_radius
		if ss != null:
			var q := PhysicsRayQueryParameters3D.create(world_pos, world_pos + Vector3(0.0, -20.0, 0.0))
			q.collide_with_areas = false
			q.collide_with_bodies = true
			q.collision_mask = 1
			var hit := ss.intersect_ray(q)
			if not hit.is_empty():
				gy = (hit["position"] as Vector3).y + fruit_radius * 0.55
		out.append({
			"pos": world_pos,
			"ground_y": gy,
			"swatch_idx": out.size() % PALETTE_SWATCHES.size(),
		})
	return out


func _process(delta: float) -> void:
	if _falling_count <= 0 or multimesh == null:
		set_process(false)
		return
	var active_falls := 0
	for i in _states.size():
		if _states[i] == FruitState.FALLING:
			var vel := _velocities[i]
			vel.y -= GRAVITY * delta
			var pos := _positions[i] + vel * delta
			var gy := _ground_ys[i]
			if pos.y <= gy:
				pos.y = gy
				vel = Vector3.ZERO
				_states[i] = FruitState.ON_GROUND
			else:
				active_falls += 1
			_velocities[i] = vel
			_positions[i] = pos
			multimesh.set_instance_transform(i, Transform3D(Basis(), pos))
	_falling_count = active_falls
	if _falling_count <= 0:
		set_process(false)


## Analytical pole/tool strike check (zero physics raycasts)
func try_dislodge_along_ray(from_pos: Vector3, ray_dir: Vector3, reach: float = 5.5) -> int:
	if multimesh == null:
		return 0
	var dir := ray_dir.normalized()
	var hit_count := 0
	for i in _states.size():
		if _states[i] != FruitState.HANGING:
			continue
		var rel := _positions[i] - from_pos
		var proj := rel.dot(dir)
		if proj < -0.3 or proj > reach:
			continue
		var perp_sq := (rel - dir * proj).length_squared()
		if perp_sq <= 1.25: # Generous 1.1m canopy hit cylinder for mobile feel
			_states[i] = FruitState.FALLING
			_velocities[i] = Vector3(randf_range(-0.45, 0.45), -0.6, randf_range(-0.45, 0.45))
			_falling_count += 1
			hit_count += 1
	if hit_count > 0:
		set_process(true)
	return hit_count


## Finds nearest ground or low-hanging fruit within radius, or -1.
func find_nearest_ground_fruit(pos: Vector3, radius: float = 2.6) -> int:
	if multimesh == null or _states.is_empty():
		return -1
	var r2 := radius * radius
	var best_idx := -1
	var best_d2 := r2
	for i in _states.size():
		var st := _states[i]
		if st != FruitState.ON_GROUND and st != FruitState.HANGING:
			continue
		var fp := _positions[i]
		if absf(pos.y - fp.y) > 2.8:
			continue
		var d2 := pos.distance_squared_to(fp)
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return best_idx


func get_fruit_position(idx: int) -> Vector3:
	if idx >= 0 and idx < _positions.size():
		return _positions[idx]
	return Vector3(0.0, -9999.0, 0.0)


func get_fruit_swatch(idx: int) -> Vector2:
	if multimesh != null and multimesh.use_custom_data and idx >= 0 and idx < multimesh.instance_count:
		var c := multimesh.get_instance_custom_data(idx)
		return Vector2(c.r, c.g)
	return Vector2(0.8281, 0.2812)


## Manually collects a fruit by index.
func collect_fruit_by_index(idx: int, player_node: Node) -> bool:
	if multimesh == null or idx < 0 or idx >= _states.size():
		return false
	var st := _states[idx]
	if st != FruitState.ON_GROUND and st != FruitState.HANGING:
		return false
	if player_node != null and player_node.has_method("collect_fruit"):
		if not bool(player_node.call("collect_fruit")):
			return false
	_states[idx] = FruitState.COLLECTED
	multimesh.set_instance_transform(idx, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -999.0, 0.0)))
	return true


## Collects ground or low-hanging fruits near player without Area3D overhead (Legacy / helper)
func try_collect_near(player_pos: Vector3, player_node: Node, radius: float = 1.75) -> int:
	if multimesh == null or player_node == null or not player_node.has_method("collect_fruit"):
		return 0
	var r_sq := radius * radius
	var collected := 0
	for i in _states.size():
		var st := _states[i]
		if st == FruitState.ON_GROUND or st == FruitState.HANGING:
			if _positions[i].distance_squared_to(player_pos) <= r_sq:
				if bool(player_node.call("collect_fruit")):
					_states[i] = FruitState.COLLECTED
					multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0.0, -999.0, 0.0)))
					collected += 1
	return collected
