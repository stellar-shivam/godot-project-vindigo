@tool
class_name ChunkGrassSpawner
extends Node3D
## One MultiMeshInstance3D of grass per terrain chunk, parented to the chunk for frustum culling.
## Run "Generate All Chunks" from the scene that contains BOTH the terrain and your houses.

const TAG_META := &"scatter_tag"
const TAG_VALUE := &"chunk_grass"

const RAY_HEIGHT := 100.0
const RAY_DEPTH := 100.0
const ATTEMPTS_PER_BLADE := 4 # chunk boxes overlap, so many rays land on a neighbour and are skipped
const MAX_OBSTACLE_SIZE := 400.0
const MAX_OBSTACLE_BOXES := 3000 # safety cap on how many obstacle boxes are collected

var _busy: bool = false

@export var terrain_parent: Node3D

@export_category("LOD Meshes")
## LOD 0 (Close-up, high detail)
@export var grass_mesh: Mesh
## LOD 1 (Medium distance)
@export var grass_mesh_lod1: Mesh
## LOD 2 (Far distance)
@export var grass_mesh_lod2: Mesh

@export_category("LOD Distances")
## Distance where LOD 0 transitions to LOD 1 (per batch).
@export var lod1_distance: float = 16.0
## Distance where LOD 1 transitions to LOD 2 (per batch).
@export var lod2_distance: float = 36.0
## Transition fade margin.
@export var lod_margin: float = 2.0

@export_category("General Settings")
@export var grass_material: Material
@export var instances_per_chunk: int = 300

@export var generate_all_chunks: bool = false:
	set(val):
		if val and terrain_parent and grass_mesh:
			_spawn_on_all_chunks()
		elif val:
			push_warning("ChunkGrassSpawner: assign Terrain Parent and Grass Mesh first.")
		generate_all_chunks = false

@export var clear_all_grass: bool = false:
	set(val):
		if val and terrain_parent:
			var removed := _remove_all_grass()
			print("ChunkGrassSpawner: removed %d grass MultiMeshes." % removed)
		clear_all_grass = false

@export_category("Placement")
@export var chunk_prefix: String = "Chunk_"
@export_range(0.1, 1.0) var chunk_fill_ratio: float = 0.98
@export_range(0.1, 3.0, 0.01) var min_scale: float = 2.0
@export_range(0.1, 3.0, 0.01) var max_scale: float = 2.5
@export_range(0.0, 89.0) var max_slope_degrees: float = 60.0
## 0 = even coverage, 1 = strong grass patches and bald spots.
@export_range(0.0, 1.0) var clumping: float = 0.786
## Rough size of a patch in metres.
@export var clump_size: float = 4.5
## 0 = a new random result every time. Any other number gives a repeatable result.
@export var random_seed: int = 0
## Global water plane Y height and dry margin so grass never spawns submerged.
@export var water_level: float = 0.0
@export var min_height_above_water: float = 0.15

@export_category("Obstacle Avoidance")
@export var obstacle_groups: PackedStringArray = PackedStringArray(["game_obj"])
@export var obstacle_name_prefixes: PackedStringArray = PackedStringArray(["Platform", "Prop"])
## Grass-free border around obstacles in metres.
@export var obstacle_margin: float = 0.5
## Optional painted dirt path mask (res://texture/terrain_path_mask.png). Leaves trails bare when regenerating grass.
@export_file("*.png") var path_mask_path: String = "res://texture/terrain_path_mask.png"
## Skip planting grass where painted path mask >= this value (0 = ignore path mask).
@export_range(0.0, 1.0, 0.05) var path_avoid_threshold: float = 0.28

@export_category("Culling")
## Keep this at or just above your maximum fog end (44 m by day with the time manager).
## The grass shader already shrinks blades to nothing before the fog end.
@export var visibility_range_end: float = 48.0
@export var visibility_range_margin: float = 4.0
## Dithered fade-out. Prettier but slower, and not supported on every renderer.
@export var fade_at_distance: bool = false


func _spawn_on_all_chunks() -> void:
	if _busy:
		push_warning("ChunkGrassSpawner: already generating, please wait.")
		return
	_busy = true
	await _do_spawn()
	_busy = false


## Runs in slices: one chunk per frame, so the editor never freezes.
func _do_spawn() -> void:
	if not is_inside_tree():
		return

	var chunks := _collect_chunks()
	if chunks.is_empty():
		push_warning("ChunkGrassSpawner: no MeshInstance3D named '%s*' found under Terrain Parent." % chunk_prefix)
		return

	_remove_all_grass()

	var rng := RandomNumberGenerator.new()
	if random_seed != 0:
		rng.seed = random_seed
	else:
		rng.randomize()

	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = rng.randi()
	noise.frequency = 1.0 / maxf(clump_size, 0.5)

	print("ChunkGrassSpawner: scanning scene for obstacles...")
	var obstacle_boxes := _collect_obstacle_boxes()
	var path_mask_img := _load_path_mask_image()
	var world_bounds := _measure_world_bounds(chunks)
	var path_min := Vector2(world_bounds.position.x, world_bounds.position.z)
	var path_inv := Vector2(1.0 / maxf(world_bounds.size.x, 1.0), 1.0 / maxf(world_bounds.size.z, 1.0))
	print("ChunkGrassSpawner: found %d obstacle boxes. Starting %d chunks." % [obstacle_boxes.size(), chunks.size()])
	var scene_root := _scene_root()
	var space_state := get_world_3d().direct_space_state

	var total := 0
	var mmi_count := 0

	var chunk_index := 0
	for chunk in chunks:
		chunk_index += 1
		await get_tree().process_frame
		if not is_inside_tree():
			return
		if not is_instance_valid(chunk):
			continue
		space_state = get_world_3d().direct_space_state
		print("ChunkGrassSpawner: chunk %d / %d" % [chunk_index, chunks.size()])
		var aabb := chunk.get_aabb()
		if aabb.size.x < 0.01 or aabb.size.z < 0.01:
			aabb = AABB(Vector3(-8.0, -1.0, -8.0), Vector3(16.0, 2.0, 16.0))
		var center := aabb.get_center()
		var half := Vector2(aabb.size.x, aabb.size.z) * 0.5 * chunk_fill_ratio
		var ray_top: float = aabb.end.y + RAY_HEIGHT
		var ray_len: float = aabb.size.y + RAY_HEIGHT + RAY_DEPTH

		var world_transforms: Array[Transform3D] = []
		for _a in instances_per_chunk * ATTEMPTS_PER_BLADE:
			if world_transforms.size() >= instances_per_chunk:
				break

			var lx := center.x + rng.randf_range(-half.x, half.x)
			var lz := center.z + rng.randf_range(-half.y, half.y)
			var ray_from := chunk.to_global(Vector3(lx, ray_top, lz))
			var ray_to := ray_from + Vector3.DOWN * ray_len

			var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to)
			query.collide_with_areas = false
			query.collide_with_bodies = true
			var hit := space_state.intersect_ray(query)
			if hit.is_empty():
				continue

			var collider := hit["collider"] as Node
			if _is_obstacle_collider(collider, scene_root):
				continue
			# Only plant on this chunk's own ground. A neighbour's ground is planted by the neighbour,
			# so overlapping chunk boxes never produce doubled-up grass.
			if not _belongs_to_chunk(collider, chunk):
				continue

			var pos: Vector3 = hit["position"]
			var normal: Vector3 = hit["normal"]
			if rad_to_deg(acos(clampf(normal.dot(Vector3.UP), -1.0, 1.0))) > max_slope_degrees:
				continue
			if pos.y <= water_level + min_height_above_water:
				continue
			if _inside_any_box(pos, obstacle_boxes):
				continue
			if _is_on_painted_path(pos, path_mask_img, path_min, path_inv):
				continue

			if clumping > 0.0:
				var n := noise.get_noise_2d(pos.x, pos.z) * 0.5 + 0.5
				if rng.randf() > lerpf(1.0, smoothstep(0.25, 0.75, n), clumping):
					continue

			var s := rng.randf_range(minf(min_scale, max_scale), maxf(min_scale, max_scale))
			var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(s, s, s))
			world_transforms.append(Transform3D(b, pos))

		if world_transforms.is_empty():
			continue

		# LOD 0:
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "ChunkGrass"
		mmi.set_meta(TAG_META, TAG_VALUE)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if grass_material:
			mmi.material_override = grass_material

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = grass_mesh
		mm.instance_count = world_transforms.size()
		var to_chunk := chunk.global_transform.affine_inverse()
		for i in world_transforms.size():
			mm.set_instance_transform(i, to_chunk * world_transforms[i])
		mmi.multimesh = mm

		mmi.visibility_range_begin = 0.0
		if grass_mesh_lod1 != null:
			mmi.visibility_range_end = lod1_distance
			mmi.visibility_range_end_margin = lod_margin
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		elif grass_mesh_lod2 != null:
			mmi.visibility_range_end = lod2_distance
			mmi.visibility_range_end_margin = lod_margin
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		else:
			mmi.visibility_range_end = visibility_range_end
			mmi.visibility_range_end_margin = visibility_range_margin
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if fade_at_distance else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

		mmi.add_to_group("chunk_mmi")
		chunk.add_child(mmi)
		_set_owner(mmi)

		# LOD 1 (if assigned):
		if grass_mesh_lod1 != null:
			var mmi1 := MultiMeshInstance3D.new()
			mmi1.name = "ChunkGrass_LOD1"
			mmi1.set_meta(TAG_META, TAG_VALUE)
			mmi1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi1.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			if grass_material:
				mmi1.material_override = grass_material

			var mm1 := MultiMesh.new()
			mm1.transform_format = MultiMesh.TRANSFORM_3D
			mm1.mesh = grass_mesh_lod1
			mm1.instance_count = world_transforms.size()
			for i in world_transforms.size():
				mm1.set_instance_transform(i, to_chunk * world_transforms[i])
			mmi1.multimesh = mm1

			mmi1.visibility_range_begin = lod1_distance
			mmi1.visibility_range_begin_margin = lod_margin
			mmi1.visibility_range_end = lod2_distance if grass_mesh_lod2 != null else visibility_range_end
			mmi1.visibility_range_end_margin = lod_margin if grass_mesh_lod2 != null else visibility_range_margin
			mmi1.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

			mmi1.add_to_group("chunk_mmi")
			chunk.add_child(mmi1)
			_set_owner(mmi1)

		# LOD 2 (if assigned):
		if grass_mesh_lod2 != null:
			var mmi2 := MultiMeshInstance3D.new()
			mmi2.name = "ChunkGrass_LOD2"
			mmi2.set_meta(TAG_META, TAG_VALUE)
			mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi2.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			if grass_material:
				mmi2.material_override = grass_material

			var mm2 := MultiMesh.new()
			mm2.transform_format = MultiMesh.TRANSFORM_3D
			mm2.mesh = grass_mesh_lod2
			mm2.instance_count = world_transforms.size()
			for i in world_transforms.size():
				mm2.set_instance_transform(i, to_chunk * world_transforms[i])
			mmi2.multimesh = mm2

			mmi2.visibility_range_begin = lod2_distance if grass_mesh_lod1 != null else lod1_distance
			mmi2.visibility_range_begin_margin = lod_margin
			mmi2.visibility_range_end = visibility_range_end
			mmi2.visibility_range_end_margin = visibility_range_margin
			mmi2.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

			mmi2.add_to_group("chunk_mmi")
			chunk.add_child(mmi2)
			_set_owner(mmi2)

		total += world_transforms.size()
		mmi_count += 1

	print("ChunkGrassSpawner: placed %d blades in %d chunks (%d chunks scanned)." % [total, mmi_count, chunks.size()])
	if total == 0:
		push_warning("ChunkGrassSpawner: 0 blades placed. Do the chunks have collision (StaticBody3D)? Is Chunk Prefix correct?")


func get_lod_mesh(lod_level: int) -> Mesh:
	match lod_level:
		0: return grass_mesh
		1: return grass_mesh_lod1
		2: return grass_mesh_lod2
	return null


# ---------------------------------------------------------------------------
# Terrain / obstacle detection (same logic as ChunkTreeSpawner)
# ---------------------------------------------------------------------------
func _collect_chunks() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if terrain_parent:
		_gather_chunks(terrain_parent, out)
	return out


func _gather_chunks(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and child.name.begins_with(chunk_prefix):
			out.append(child)
		elif child is Node3D and not child is MultiMeshInstance3D:
			_gather_chunks(child, out)


func _is_obstacle_node(n: Node) -> bool:
	for g in obstacle_groups:
		if g != "" and n.is_in_group(g):
			return true
	for p in obstacle_name_prefixes:
		if p != "" and n.name.begins_with(p):
			return true
	return false


func _is_obstacle_collider(collider: Node, stop_at: Node) -> bool:
	var n: Node = collider
	while n != null and n != stop_at and n != terrain_parent:
		if _is_obstacle_node(n):
			return true
		n = n.get_parent()
	return false


## True if the collider is part of this exact chunk (its body/shape is a descendant of the chunk).
## Chunk meshes are cut with whole triangles, so their boxes overlap the neighbours' boxes.
## A ray inside the overlap can hit the neighbour's ground: that spot belongs to the neighbour.
func _belongs_to_chunk(collider: Node, chunk: Node) -> bool:
	var n: Node = collider
	while n != null:
		if n == chunk:
			return true
		n = n.get_parent()
	return false


func _is_terrain_collider(collider: Node) -> bool:
	var n: Node = collider
	while n != null:
		if n.name.begins_with(chunk_prefix):
			return true
		if n == terrain_parent:
			break
		n = n.get_parent()
	return false


func _collect_obstacle_boxes() -> Array[AABB]:
	var boxes: Array[AABB] = []
	var root := _scene_root()
	if root:
		_scan_for_obstacles(root, root, boxes)
	return boxes


## True for the terrain itself: chunks, the terrain parent and anything above it.
## These can never be obstacles, and we never look inside them.
func _is_terrain_related(node: Node) -> bool:
	if terrain_parent == null:
		return false
	return node == terrain_parent or node.is_ancestor_of(terrain_parent) or node.name.begins_with(chunk_prefix)


func _scan_for_obstacles(node: Node, root: Node, boxes: Array[AABB]) -> void:
	if node == self or boxes.size() >= MAX_OBSTACLE_BOXES:
		return
	# Never walk into terrain chunks (they hold huge collision meshes).
	if node != terrain_parent and node.name.begins_with(chunk_prefix):
		return
	if node != root and not _is_terrain_related(node) and _is_obstacle_node(node):
		_gather_boxes(node, boxes)
		return
	for child in node.get_children():
		if _is_non_obstacle_mmi(child):
			continue
		_scan_for_obstacles(child, root, boxes)


## Cheap, exact bounds for primitive collision shapes. Trimesh/convex shapes are skipped on purpose:
## building their debug meshes is slow and can crash the editor. The visible meshes cover those.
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
	if boxes.size() >= MAX_OBSTACLE_BOXES:
		return
	if _is_non_obstacle_mmi(node):
		return
	if node.name.begins_with(chunk_prefix):
		return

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
		if box.size.x > MAX_OBSTACLE_SIZE or box.size.z > MAX_OBSTACLE_SIZE:
			push_warning("ChunkGrassSpawner: ignored a huge obstacle box on '%s'." % node.name)
		else:
			boxes.append(box.grow(obstacle_margin))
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
		if b.has_point(pos):
			return true
	return false


func _load_path_mask_image() -> Image:
	if path_avoid_threshold <= 0.001 or path_mask_path == "":
		return null
	var abs_p: String = ProjectSettings.globalize_path(path_mask_path)
	if not FileAccess.file_exists(abs_p):
		return null
	var img := Image.new()
	if img.load(abs_p) != OK:
		return null
	return img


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


func _is_on_painted_path(pos: Vector3, img: Image, wmin: Vector2, winv: Vector2) -> bool:
	if img == null or path_avoid_threshold <= 0.001:
		return false
	var u: float = (pos.x - wmin.x) * winv.x
	var v: float = (pos.z - wmin.y) * winv.y
	if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0:
		return false
	var px: int = clampi(floori(u * float(img.get_width())), 0, img.get_width() - 1)
	var py: int = clampi(floori(v * float(img.get_height())), 0, img.get_height() - 1)
	return img.get_pixel(px, py).r >= path_avoid_threshold


# ---------------------------------------------------------------------------
# Clearing / helpers
# ---------------------------------------------------------------------------
func _is_grass_mmi(node: Node) -> bool:
	if not node is MultiMeshInstance3D:
		return false
	if node.get_meta(TAG_META, "") == TAG_VALUE or node.name.begins_with("ChunkGrass") or node.name.begins_with("MacroGrass"):
		return true
	# Legacy: auto-named MMIs left behind by older versions of this script.
	# Note: this also removes any other un-renamed MultiMeshInstance3D directly under a chunk.
	return node.name.begins_with("@MultiMeshInstance")


func _remove_all_grass() -> int:
	var removed := 0
	for chunk in _collect_chunks():
		for child in chunk.get_children():
			if _is_grass_mmi(child):
				child.free()
				removed += 1
	var fb: Node = get_parent().get_node_or_null("FoliageBatches") if get_parent() != null else null
	if fb == null:
		var sr := _scene_root()
		if sr != null:
			fb = sr.get_node_or_null("FoliageBatches")
	if fb != null:
		for child in fb.get_children():
			if _is_grass_mmi(child):
				child.free()
				removed += 1
	return removed


func _scene_root() -> Node:
	if not is_inside_tree():
		return null
	if Engine.is_editor_hint():
		return get_tree().edited_scene_root
	return get_tree().current_scene


## Owner must be the edited scene root, otherwise the nodes are not saved with the scene.
func _set_owner(node: Node) -> void:
	if Engine.is_editor_hint():
		var root := get_tree().edited_scene_root
		if root:
			node.owner = root
