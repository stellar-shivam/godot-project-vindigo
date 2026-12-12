@tool
class_name ChunkTreeSpawner
extends Node3D
## Scatters trees as one MultiMeshInstance3D per variant, per terrain chunk.
## Each MMI is a child of its chunk, so Godot frustum-culls trees chunk by chunk.
##
## Run "Generate All Chunks" from the scene that contains BOTH the terrain and your houses,
## otherwise the houses are not in the physics world and cannot be avoided.

const SnowbankBakerScript := preload("res://script/world/snowbank_baker.gd")
const TAG_META := &"scatter_tag"
const TAG_VALUE := &"chunk_tree"

const RAY_HEIGHT := 100.0        # ray starts this far above the chunk's top
const RAY_DEPTH := 100.0         # ray continues this far below the chunk's bottom
const ATTEMPTS_PER_TREE := 8     # retries per wanted tree before giving up on a chunk
const MAX_OBSTACLE_SIZE := 400.0 # ignore absurdly large boxes (e.g. infinite planes)
const MAX_OBSTACLE_BOXES := 3000 # safety cap on how many obstacle boxes are collected

var _busy: bool = false

@export_category("Terrain")
@export var terrain_parent: Node3D
## Name prefix of the terrain chunk MeshInstance3D nodes.
@export var chunk_prefix: String = "Chunk_"

@export_category("Variant Meshes (LOD 0, 1, 2)")
@export_group("Variant 1", "mesh_1")
@export var mesh_1: Mesh # LOD 0
@export var mesh_1_lod1: Mesh
@export var mesh_1_lod2: Mesh

@export_group("Variant 2", "mesh_2")
@export var mesh_2: Mesh # LOD 0
@export var mesh_2_lod1: Mesh
@export var mesh_2_lod2: Mesh

@export_group("Variant 3", "mesh_3")
@export var mesh_3: Mesh # LOD 0
@export var mesh_3_lod1: Mesh
@export var mesh_3_lod2: Mesh

@export_group("Variant 4", "mesh_4")
@export var mesh_4: Mesh # LOD 0
@export var mesh_4_lod1: Mesh
@export var mesh_4_lod2: Mesh

@export_group("Variant 5", "mesh_5")
@export var mesh_5: Mesh # LOD 0
@export var mesh_5_lod1: Mesh
@export var mesh_5_lod2: Mesh

@export_group("Variant 6", "mesh_6")
@export var mesh_6: Mesh # LOD 0
@export var mesh_6_lod1: Mesh
@export var mesh_6_lod2: Mesh

@export_group("Variant 7", "mesh_7")
@export var mesh_7: Mesh # LOD 0
@export var mesh_7_lod1: Mesh
@export var mesh_7_lod2: Mesh

@export_group("Variant 8", "mesh_8")
@export var mesh_8: Mesh # LOD 0
@export var mesh_8_lod1: Mesh
@export var mesh_8_lod2: Mesh

@export_group("Variant 9", "mesh_9")
@export var mesh_9: Mesh # LOD 0
@export var mesh_9_lod1: Mesh
@export var mesh_9_lod2: Mesh

@export_group("Variant 10", "mesh_10")
@export var mesh_10: Mesh # LOD 0
@export var mesh_10_lod1: Mesh
@export var mesh_10_lod2: Mesh

@export_group("Variant 11", "mesh_11")
@export var mesh_11: Mesh # LOD 0
@export var mesh_11_lod1: Mesh
@export var mesh_11_lod2: Mesh

@export_group("Variant 12", "mesh_12")
@export var mesh_12: Mesh # LOD 0
@export var mesh_12_lod1: Mesh
@export var mesh_12_lod2: Mesh

@export_group("Variant 13", "mesh_13")
@export var mesh_13: Mesh # LOD 0
@export var mesh_13_lod1: Mesh
@export var mesh_13_lod2: Mesh

@export_group("Variant 14", "mesh_14")
@export var mesh_14: Mesh # LOD 0
@export var mesh_14_lod1: Mesh
@export var mesh_14_lod2: Mesh

@export_group("Variant 15", "mesh_15")
@export var mesh_15: Mesh # LOD 0
@export var mesh_15_lod1: Mesh
@export var mesh_15_lod2: Mesh

@export_group("Variant 16", "mesh_16")
@export var mesh_16: Mesh # LOD 0
@export var mesh_16_lod1: Mesh
@export var mesh_16_lod2: Mesh

@export_category("LOD Distances")
## Distance where LOD 0 transitions to LOD 1 (per batch).
@export var lod1_distance: float = 18.0
## Distance where LOD 1 transitions to LOD 2 (per batch).
@export var lod2_distance: float = 36.0
## Transition fade margin.
@export var lod_margin: float = 2.0

@export_category("Trees Per Chunk")
## Max trees of each variant per chunk.
@export_range(0, 50) var chunk_count_1: int = 5
@export_range(0, 50) var chunk_count_2: int = 10
@export_range(0, 50) var chunk_count_3: int = 13
@export_range(0, 50) var chunk_count_4: int = 2
@export_range(0, 50) var chunk_count_5: int = 3
@export_range(0, 50) var chunk_count_6: int = 1
@export_range(0, 50) var chunk_count_7: int = 14
@export_range(0, 50) var chunk_count_8: int = 1
@export_range(0, 50) var chunk_count_9: int = 0
@export_range(0, 50) var chunk_count_10: int = 0
@export_range(0, 50) var chunk_count_11: int = 0
@export_range(0, 50) var chunk_count_12: int = 0
@export_range(0, 50) var chunk_count_13: int = 0
@export_range(0, 50) var chunk_count_14: int = 0
@export_range(0, 50) var chunk_count_15: int = 0
@export_range(0, 50) var chunk_count_16: int = 0

@export_category("Height Offsets")
## How far each tree is sunk into the ground (scaled with the tree's size).
@export var offset_1: float = 0.18
@export var offset_2: float = 0.18
@export var offset_3: float = 0.18
@export var offset_4: float = 0.18
@export var offset_5: float = 0.18
@export var offset_6: float = 0.18
@export var offset_7: float = 0.18
@export var offset_8: float = 0.18
@export var offset_9: float = 0.18
@export var offset_10: float = 0.18
@export var offset_11: float = 0.18
@export var offset_12: float = 0.18
@export var offset_13: float = 0.18
@export var offset_14: float = 0.18
@export var offset_15: float = 0.18
@export var offset_16: float = 0.18

@export_category("Base Sizes")
## The individual multiplier for the base scale of each specific tree variant.
@export var base_size_1: float = 1.0
@export var base_size_2: float = 1.0
@export var base_size_3: float = 1.0
@export var base_size_4: float = 1.0
@export var base_size_5: float = 1.0
@export var base_size_6: float = 1.0
@export var base_size_7: float = 1.0
@export var base_size_8: float = 1.0
@export var base_size_9: float = 1.0
@export var base_size_10: float = 1.0
@export var base_size_11: float = 1.0
@export var base_size_12: float = 1.0
@export var base_size_13: float = 1.0
@export var base_size_14: float = 1.0
@export var base_size_15: float = 1.0
@export var base_size_16: float = 1.0

@export_category("Cast Shadows")
## Enable shadows per variant. Disable for small grass/rocks to save GPU on mobile.
@export var shadow_1: bool = false
@export var shadow_2: bool = false
@export var shadow_3: bool = false
@export var shadow_4: bool = false
@export var shadow_5: bool = false
@export var shadow_6: bool = false
@export var shadow_7: bool = false
@export var shadow_8: bool = false
@export var shadow_9: bool = false
@export var shadow_10: bool = false
@export var shadow_11: bool = false
@export var shadow_12: bool = false
@export var shadow_13: bool = false
@export var shadow_14: bool = false
@export var shadow_15: bool = false
@export var shadow_16: bool = false

@export_category("Shared Settings")
@export var tree_material_res: Material:
	set(val):
		tree_material_res = val
		_update_materials()
@export var bush_material_res: Material:
	set(val):
		bush_material_res = val
		_update_materials()
@export var flower_material_res: Material:
	set(val):
		flower_material_res = val
		_update_materials()
@export var stone_material_res: Material:
	set(val):
		stone_material_res = val
		_update_materials()

@export_range(0.1, 3.0, 0.01) var min_scale: float = 0.7
@export_range(0.1, 3.0, 0.01) var max_scale: float = 1.8
## Trees are rejected on ground steeper than this.
@export_range(0.0, 89.0) var max_slope_degrees: float = 35.0
## 0 = perfectly upright, 1 = fully follows the ground normal. Small values look natural on hills.
@export_range(0.0, 1.0) var slope_alignment: float = 0.15
## Minimum distance between any two canopy trees (also across chunk borders). 0 = off.
@export var min_tree_spacing: float = 4.5
## Minimum distance between understory props (bushes, flowers, stones). 0 = off.
@export var understory_spacing: float = 1.1
## How much of each chunk is used (keeps trees away from chunk borders).
@export_range(0.1, 1.0) var chunk_fill_ratio: float = 0.9
## 0 = evenly random, 1 = strong groves and clearings.
@export_range(0.0, 1.0) var clustering: float = 0.53
## Rough size of a grove/clearing in metres.
@export var cluster_size: float = 40.0
## Each chunk picks this many canopy tree variants (keeps per-cell draw calls low). 0 = use all.
@export_range(0, 16) var max_variants_per_chunk: int = 2
## Max understory/groundcover variants picked per chunk alongside canopy trees. 0 = use all.
@export_range(0, 16) var max_understory_per_chunk: int = 2
## 0 = a new random result every time. Any other number gives a repeatable result.
@export var random_seed: int = 0
## Global water plane Y height and dry margin so trees never spawn submerged.
@export var water_level: float = 0.0
@export var min_height_above_water: float = 0.20

@export_category("Obstacle Avoidance")
## Any node in one of these groups (or below it) blocks trees.
@export var obstacle_groups: PackedStringArray = PackedStringArray(["game_obj"])
## Any node whose name starts with one of these (or below it) blocks trees.
@export var obstacle_name_prefixes: PackedStringArray = PackedStringArray(["Platform", "Prop"])
## Free space kept around obstacles in metres. Tree crowns are big, so keep this generous.
@export var obstacle_margin: float = 3.0
## Optional painted dirt path mask (res://texture/terrain_path_mask.png). Keeps trails clear when regenerating props.
@export_file("*.png") var path_mask_path: String = "res://texture/terrain_path_mask.png"
## Skip planting props where painted path mask >= this value (0 = ignore path mask).
@export_range(0.0, 1.0, 0.05) var path_avoid_threshold: float = 0.25

@export_category("Culling & Rendering")
## Chunk MMIs are hidden beyond this distance. Keep it above your maximum fog distance.
@export var visibility_range_end: float = 64.0
@export var visibility_range_margin: float = 6.0

@export_category("Actions")
## 1-click full rebuild: regenerates Trees/Props + Snowbank Mounds + Tree Fruits + World AO, GI & Reflections Map!
@export var regenerate_all: bool = false:
	set(val):
		regenerate_all = false
		if val:
			run_regenerate_all()

@export var generate_all_chunks: bool = false:
	set(val):
		if val and terrain_parent:
			_spawn_on_all_chunks()
		elif val:
			push_warning("ChunkTreeSpawner: assign Terrain Parent first.")
		generate_all_chunks = false

@export var clear_all_trees: bool = false:
	set(val):
		if val:
			var removed := _remove_all_trees()
			print("ChunkTreeSpawner: removed %d tree MultiMeshes." % removed)
		clear_all_trees = false


# ---------------------------------------------------------------------------
# Spawning
# ---------------------------------------------------------------------------
func run_regenerate_all() -> void:
	if _busy:
		push_warning("ChunkTreeSpawner: already generating, please wait.")
		return
	if terrain_parent == null:
		push_warning("ChunkTreeSpawner: assign Terrain Parent first.")
		return
	_busy = true
	await _do_spawn()
	if is_inside_tree():
		var sroot: Node = _scene_root()
		if sroot != null:
			var mound_cnt: int = SnowbankBakerScript.build_mounds_in_scene(sroot, sroot if Engine.is_editor_hint() else null)
			var tf := sroot.get_node_or_null("TreeFruits")
			if tf != null and tf.has_method("populate_from_trees"):
				tf.call("populate_from_trees", sroot)
			var baker := sroot.get_node_or_null("TerrainWorldMapBaker")
			if baker != null and baker.has_method("_run_bake"):
				baker.call("_run_bake", true, true, true)
			print("ChunkTreeSpawner [Regenerate All]: DONE! Updated Trees + %d SnowbankMounds + TreeFruits + AO/GI/Reflections Map. Save scene (Ctrl+S)." % mound_cnt)
	_busy = false
	if Engine.is_editor_hint():
		notify_property_list_changed()


func _spawn_on_all_chunks() -> void:
	if _busy:
		push_warning("ChunkTreeSpawner: already generating, please wait.")
		return
	_busy = true
	await _do_spawn()
	_busy = false


## Runs in slices: one chunk per frame, so the editor never freezes.
func _do_spawn() -> void:
	if not is_inside_tree():
		return

	var variants := _collect_variants()
	if variants.is_empty():
		push_warning("ChunkTreeSpawner: assign at least one mesh with a count above 0.")
		return

	var chunks := _collect_chunks()
	if chunks.is_empty():
		push_warning("ChunkTreeSpawner: no MeshInstance3D named '%s*' found under Terrain Parent." % chunk_prefix)
		return

	_remove_all_trees()

	var rng := RandomNumberGenerator.new()
	if random_seed != 0:
		rng.seed = random_seed
	else:
		rng.randomize()

	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = rng.randi()
	noise.frequency = 1.0 / maxf(cluster_size, 1.0)

	print("ChunkTreeSpawner: scanning scene for obstacles...")
	var obstacle_boxes := _collect_obstacle_boxes()
	var path_mask_img := _load_path_mask_image()
	var world_bounds := _measure_world_bounds(chunks)
	var path_min := Vector2(world_bounds.position.x, world_bounds.position.z)
	var path_inv := Vector2(1.0 / maxf(world_bounds.size.x, 1.0), 1.0 / maxf(world_bounds.size.z, 1.0))
	print("ChunkTreeSpawner: found %d obstacle boxes. Starting %d chunks." % [obstacle_boxes.size(), chunks.size()])
	var scene_root := _scene_root()
	var space_state := get_world_3d().direct_space_state
	var tree_grid := {}       # spatial hash for canopy tree spacing
	var understory_grid := {} # separate spatial hash for bushes/flowers/stones

	var stats := {
		"trees": 0, "mmis": 0, "no_ground": 0, "not_terrain": 0,
		"obstacle": 0, "path": 0, "slope": 0, "underwater": 0, "cluster": 0, "spacing": 0, "other_chunk": 0,
	}

	var chunk_index := 0
	for chunk in chunks:
		chunk_index += 1
		await get_tree().process_frame
		if not is_inside_tree():
			return
		if not is_instance_valid(chunk):
			continue
		space_state = get_world_3d().direct_space_state
		print("ChunkTreeSpawner: chunk %d / %d" % [chunk_index, chunks.size()])
		var aabb := chunk.get_aabb()
		if aabb.size.x < 0.01 or aabb.size.z < 0.01:
			aabb = AABB(Vector3(-8.0, -1.0, -8.0), Vector3(16.0, 2.0, 16.0))
		var center := aabb.get_center()
		var half := Vector2(aabb.size.x, aabb.size.z) * 0.5 * chunk_fill_ratio
		var ray_top: float = aabb.end.y + RAY_HEIGHT
		var ray_len: float = aabb.size.y + RAY_HEIGHT + RAY_DEPTH

		for variant in _pick_variants(variants, rng):
			var wanted: int = variant["count"]
			var offset: float = variant["offset"]
			var base_size: float = variant["base_size"]
			var is_canopy: bool = bool(variant.get("is_canopy", true))
			var v_grid: Dictionary = tree_grid if is_canopy else understory_grid
			var v_spacing: float = min_tree_spacing if is_canopy else understory_spacing
			var tforms: Array[Transform3D] = []

			for _a in wanted * ATTEMPTS_PER_TREE:
				if tforms.size() >= wanted:
					break

				# Sample in the chunk's local space so rotated or off-centre chunks still work.
				var lx := center.x + rng.randf_range(-half.x, half.x)
				var lz := center.z + rng.randf_range(-half.y, half.y)
				var ray_from := chunk.to_global(Vector3(lx, ray_top, lz))
				var ray_to := ray_from + Vector3.DOWN * ray_len

				var query := PhysicsRayQueryParameters3D.create(ray_from, ray_to)
				query.collide_with_areas = false
				query.collide_with_bodies = true
				var hit := space_state.intersect_ray(query)
				if hit.is_empty():
					stats.no_ground += 1
					continue

				# 1. Something tagged (house, platform, prop) is hit first: never plant here.
				var collider := hit["collider"] as Node
				if _is_obstacle_collider(collider, scene_root):
					stats.obstacle += 1
					continue
				# 2. Only plant on real terrain.
				if not _is_terrain_collider(collider):
					stats.not_terrain += 1
					continue
				# 2b. The ground belongs to a neighbouring chunk: it will plant there itself.
				#     This keeps every tree inside its own chunk, so culling boxes stay tight.
				if not _belongs_to_chunk(collider, chunk):
					stats.other_chunk += 1
					continue

				var pos: Vector3 = hit["position"]
				var normal: Vector3 = hit["normal"]

				# 3. Not on cliffs or underwater.
				if rad_to_deg(acos(clampf(normal.dot(Vector3.UP), -1.0, 1.0))) > max_slope_degrees:
					stats.slope += 1
					continue
				if pos.y <= water_level + min_height_above_water:
					stats.underwater += 1
					continue

				# 4. Keep a clear margin around obstacles, even where the ray hit bare ground.
				if _inside_any_box(pos, obstacle_boxes):
					stats.obstacle += 1
					continue
				if _is_on_painted_path(pos, path_mask_img, path_min, path_inv):
					stats.path += 1
					continue

				# 5. Groves and clearings.
				if clustering > 0.0:
					var n := noise.get_noise_2d(pos.x, pos.z) * 0.5 + 0.5
					var density := lerpf(1.0, smoothstep(0.3, 0.7, n), clustering)
					if rng.randf() > density:
						stats.cluster += 1
						continue

				# 6. No overlapping crowns / props (canopy trees and understory spaced separately).
				if not _spacing_ok(v_grid, pos, v_spacing):
					stats.spacing += 1
					continue

				_register_position(v_grid, pos, v_spacing)
				var align_amt: float = 1.0 if bool(variant.get("flat_groundcover", false)) else slope_alignment
				tforms.append(_make_tree_transform(pos, normal, offset, base_size, align_amt, rng))

			if tforms.is_empty():
				continue
			_build_mmi(chunk, variant, tforms)
			stats.mmis += 1
			stats.trees += tforms.size()

	print("ChunkTreeSpawner: placed %d trees in %d MultiMeshes across %d chunks." % [stats.trees, stats.mmis, chunks.size()])
	print("  Rejected -> no ground: %d | not terrain: %d | obstacle: %d | path: %d | slope: %d | underwater: %d | clustering: %d | spacing: %d | other chunk: %d" % [
		stats.no_ground, stats.not_terrain, stats.obstacle, stats.path, stats.slope, stats.underwater, stats.cluster, stats.spacing, stats.other_chunk])
	if stats.trees == 0:
		push_warning("ChunkTreeSpawner: 0 trees placed. Do the chunks have collision (StaticBody3D)? Is Chunk Prefix correct?")


func _make_tree_transform(pos: Vector3, normal: Vector3, offset: float, base_size: float, align_amt: float, rng: RandomNumberGenerator) -> Transform3D:
	var s := rng.randf_range(minf(min_scale, max_scale), maxf(min_scale, max_scale)) * base_size
	var up := Vector3.UP.lerp(normal, align_amt).normalized()
	var align := Basis(Quaternion(Vector3.UP, up))
	var b := align * Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(s, s, s))
	return Transform3D(b, pos + Vector3.DOWN * offset * s)


func _build_mmi(chunk: MeshInstance3D, variant: Dictionary, world_transforms: Array[Transform3D]) -> void:
	var v_num: int = int(variant["index"]) + 1
	var to_chunk := chunk.global_transform.affine_inverse()
	var chosen_mat := _material_for_variant_idx(int(variant["index"]))
	var m_lod0: Mesh = variant.get("mesh_lod0", variant.get("mesh"))
	var m_lod1: Mesh = variant.get("mesh_lod1")
	var m_lod2: Mesh = variant.get("mesh_lod2")

	# LOD 0:
	var mmi0 := MultiMeshInstance3D.new()
	mmi0.name = "ChunkTree_%d" % v_num
	mmi0.set_meta(TAG_META, TAG_VALUE)
	mmi0.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if variant["cast_shadow"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi0.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if chosen_mat != null:
		mmi0.material_override = chosen_mat

	var mm0 := MultiMesh.new()
	mm0.transform_format = MultiMesh.TRANSFORM_3D
	mm0.mesh = m_lod0
	mm0.instance_count = world_transforms.size()
	for i in world_transforms.size():
		mm0.set_instance_transform(i, to_chunk * world_transforms[i])
	mmi0.multimesh = mm0

	mmi0.visibility_range_begin = 0.0
	if m_lod1 != null:
		mmi0.visibility_range_end = lod1_distance
		mmi0.visibility_range_end_margin = lod_margin
		mmi0.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	elif m_lod2 != null:
		mmi0.visibility_range_end = lod2_distance
		mmi0.visibility_range_end_margin = lod_margin
		mmi0.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	else:
		mmi0.visibility_range_end = visibility_range_end
		mmi0.visibility_range_end_margin = visibility_range_margin
		mmi0.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

	mmi0.add_to_group("chunk_mmi")
	chunk.add_child(mmi0)
	_set_owner(mmi0)

	# LOD 1 (if assigned):
	if m_lod1 != null:
		var mmi1 := MultiMeshInstance3D.new()
		mmi1.name = "ChunkTree_%d_LOD1" % v_num
		mmi1.set_meta(TAG_META, TAG_VALUE)
		mmi1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi1.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if chosen_mat != null:
			mmi1.material_override = chosen_mat

		var mm1 := MultiMesh.new()
		mm1.transform_format = MultiMesh.TRANSFORM_3D
		mm1.mesh = m_lod1
		mm1.instance_count = world_transforms.size()
		for i in world_transforms.size():
			mm1.set_instance_transform(i, to_chunk * world_transforms[i])
		mmi1.multimesh = mm1

		mmi1.visibility_range_begin = lod1_distance
		mmi1.visibility_range_begin_margin = lod_margin
		mmi1.visibility_range_end = lod2_distance if m_lod2 != null else visibility_range_end
		mmi1.visibility_range_end_margin = lod_margin if m_lod2 != null else visibility_range_margin
		mmi1.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

		mmi1.add_to_group("chunk_mmi")
		chunk.add_child(mmi1)
		_set_owner(mmi1)

	# LOD 2 (if assigned):
	if m_lod2 != null:
		var mmi2 := MultiMeshInstance3D.new()
		mmi2.name = "ChunkTree_%d_LOD2" % v_num
		mmi2.set_meta(TAG_META, TAG_VALUE)
		mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi2.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if chosen_mat != null:
			mmi2.material_override = chosen_mat

		var mm2 := MultiMesh.new()
		mm2.transform_format = MultiMesh.TRANSFORM_3D
		mm2.mesh = m_lod2
		mm2.instance_count = world_transforms.size()
		for i in world_transforms.size():
			mm2.set_instance_transform(i, to_chunk * world_transforms[i])
		mmi2.multimesh = mm2

		mmi2.visibility_range_begin = lod2_distance if m_lod1 != null else lod1_distance
		mmi2.visibility_range_begin_margin = lod_margin
		mmi2.visibility_range_end = visibility_range_end
		mmi2.visibility_range_end_margin = visibility_range_margin
		mmi2.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

		mmi2.add_to_group("chunk_mmi")
		chunk.add_child(mmi2)
		_set_owner(mmi2)


# ---------------------------------------------------------------------------
# Spacing grid
# ---------------------------------------------------------------------------
func _cell_of(pos: Vector3, spacing: float) -> Vector2i:
	var s := maxf(spacing, 0.01)
	return Vector2i(floori(pos.x / s), floori(pos.z / s))


func _spacing_ok(grid: Dictionary, pos: Vector3, spacing: float) -> bool:
	if spacing <= 0.0:
		return true
	var cell := _cell_of(pos, spacing)
	var p2 := Vector2(pos.x, pos.z)
	var min_sq := spacing * spacing
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(cell.x + dx, cell.y + dz)
			if grid.has(key):
				for other in grid[key]:
					if (other as Vector2).distance_squared_to(p2) < min_sq:
						return false
	return true


func _register_position(grid: Dictionary, pos: Vector3, spacing: float) -> void:
	if spacing <= 0.0:
		return
	var key := _cell_of(pos, spacing)
	var arr: Array = grid.get(key, [])
	arr.append(Vector2(pos.x, pos.z))
	grid[key] = arr


# ---------------------------------------------------------------------------
# Variants
# ---------------------------------------------------------------------------
func _collect_variants() -> Array[Dictionary]:
	var meshes: Array[Mesh] = [mesh_1, mesh_2, mesh_3, mesh_4, mesh_5, mesh_6, mesh_7, mesh_8, mesh_9, mesh_10, mesh_11, mesh_12, mesh_13, mesh_14, mesh_15, mesh_16]
	var meshes_lod1: Array[Mesh] = [mesh_1_lod1, mesh_2_lod1, mesh_3_lod1, mesh_4_lod1, mesh_5_lod1, mesh_6_lod1, mesh_7_lod1, mesh_8_lod1, mesh_9_lod1, mesh_10_lod1, mesh_11_lod1, mesh_12_lod1, mesh_13_lod1, mesh_14_lod1, mesh_15_lod1, mesh_16_lod1]
	var meshes_lod2: Array[Mesh] = [mesh_1_lod2, mesh_2_lod2, mesh_3_lod2, mesh_4_lod2, mesh_5_lod2, mesh_6_lod2, mesh_7_lod2, mesh_8_lod2, mesh_9_lod2, mesh_10_lod2, mesh_11_lod2, mesh_12_lod2, mesh_13_lod2, mesh_14_lod2, mesh_15_lod2, mesh_16_lod2]
	var counts: Array[int] = [chunk_count_1, chunk_count_2, chunk_count_3, chunk_count_4, chunk_count_5, chunk_count_6, chunk_count_7, chunk_count_8, chunk_count_9, chunk_count_10, chunk_count_11, chunk_count_12, chunk_count_13, chunk_count_14, chunk_count_15, chunk_count_16]
	var offsets: Array[float] = [offset_1, offset_2, offset_3, offset_4, offset_5, offset_6, offset_7, offset_8, offset_9, offset_10, offset_11, offset_12, offset_13, offset_14, offset_15, offset_16]
	var base_sizes: Array[float] = [base_size_1, base_size_2, base_size_3, base_size_4, base_size_5, base_size_6, base_size_7, base_size_8, base_size_9, base_size_10, base_size_11, base_size_12, base_size_13, base_size_14, base_size_15, base_size_16]
	var shadows: Array[bool] = [shadow_1, shadow_2, shadow_3, shadow_4, shadow_5, shadow_6, shadow_7, shadow_8, shadow_9, shadow_10, shadow_11, shadow_12, shadow_13, shadow_14, shadow_15, shadow_16]
	
	var out: Array[Dictionary] = []
	for i in 16:
		if meshes[i] and counts[i] > 0:
			var aabb := meshes[i].get_aabb()
			var flat_cover: bool = aabb.size.y < 0.35
			var is_canopy: bool = aabb.size.y >= 3.5 and aabb.size.x >= 1.0
			out.append({
				"index": i, 
				"mesh": meshes[i], 
				"mesh_lod0": meshes[i],
				"mesh_lod1": meshes_lod1[i],
				"mesh_lod2": meshes_lod2[i],
				"count": counts[i], 
				"offset": offsets[i], 
				"base_size": base_sizes[i],
				"cast_shadow": shadows[i],
				"flat_groundcover": flat_cover,
				"is_canopy": is_canopy,
			})
	return out


func get_lod_mesh(variant_1based: int, lod_level: int) -> Mesh:
	var idx := variant_1based - 1
	if idx < 0 or idx >= 16:
		return null
	match lod_level:
		0:
			var m0: Array[Mesh] = [mesh_1, mesh_2, mesh_3, mesh_4, mesh_5, mesh_6, mesh_7, mesh_8, mesh_9, mesh_10, mesh_11, mesh_12, mesh_13, mesh_14, mesh_15, mesh_16]
			return m0[idx]
		1:
			var m1: Array[Mesh] = [mesh_1_lod1, mesh_2_lod1, mesh_3_lod1, mesh_4_lod1, mesh_5_lod1, mesh_6_lod1, mesh_7_lod1, mesh_8_lod1, mesh_9_lod1, mesh_10_lod1, mesh_11_lod1, mesh_12_lod1, mesh_13_lod1, mesh_14_lod1, mesh_15_lod1, mesh_16_lod1]
			return m1[idx]
		2:
			var m2: Array[Mesh] = [mesh_1_lod2, mesh_2_lod2, mesh_3_lod2, mesh_4_lod2, mesh_5_lod2, mesh_6_lod2, mesh_7_lod2, mesh_8_lod2, mesh_9_lod2, mesh_10_lod2, mesh_11_lod2, mesh_12_lod2, mesh_13_lod2, mesh_14_lod2, mesh_15_lod2, mesh_16_lod2]
			return m2[idx]
	return null


func find_variant_for_mesh(target_mesh: Mesh) -> int:
	if target_mesh == null:
		return -1
	var m0: Array[Mesh] = [mesh_1, mesh_2, mesh_3, mesh_4, mesh_5, mesh_6, mesh_7, mesh_8, mesh_9, mesh_10, mesh_11, mesh_12, mesh_13, mesh_14, mesh_15, mesh_16]
	var m1: Array[Mesh] = [mesh_1_lod1, mesh_2_lod1, mesh_3_lod1, mesh_4_lod1, mesh_5_lod1, mesh_6_lod1, mesh_7_lod1, mesh_8_lod1, mesh_9_lod1, mesh_10_lod1, mesh_11_lod1, mesh_12_lod1, mesh_13_lod1, mesh_14_lod1, mesh_15_lod1, mesh_16_lod1]
	var m2: Array[Mesh] = [mesh_1_lod2, mesh_2_lod2, mesh_3_lod2, mesh_4_lod2, mesh_5_lod2, mesh_6_lod2, mesh_7_lod2, mesh_8_lod2, mesh_9_lod2, mesh_10_lod2, mesh_11_lod2, mesh_12_lod2, mesh_13_lod2, mesh_14_lod2, mesh_15_lod2, mesh_16_lod2]
	var t_path := target_mesh.resource_path
	var t_id := target_mesh.get_instance_id()
	for i in 16:
		if m0[i] != null and (m0[i].get_instance_id() == t_id or (t_path != "" and m0[i].resource_path == t_path)):
			return i + 1
		if m1[i] != null and (m1[i].get_instance_id() == t_id or (t_path != "" and m1[i].resource_path == t_path)):
			return i + 1
		if m2[i] != null and (m2[i].get_instance_id() == t_id or (t_path != "" and m2[i].resource_path == t_path)):
			return i + 1
	return -1


func get_variant_lod_meshes(variant_1based: int) -> Dictionary:
	return {
		"lod0": get_lod_mesh(variant_1based, 0),
		"lod1": get_lod_mesh(variant_1based, 1),
		"lod2": get_lod_mesh(variant_1based, 2)
	}


func _pick_variants(variants: Array[Dictionary], rng: RandomNumberGenerator) -> Array[Dictionary]:
	# Pick canopy trees first so every forest chunk receives trees before understory groundcover runs.
	var canopy_pool: Array[Dictionary] = []
	var under_pool: Array[Dictionary] = []
	for v in variants:
		if bool(v.get("is_canopy", true)):
			canopy_pool.append(v)
		else:
			under_pool.append(v)

	var picked: Array[Dictionary] = []
	var take_canopy: int = canopy_pool.size() if max_variants_per_chunk <= 0 else mini(max_variants_per_chunk, canopy_pool.size())
	for i in take_canopy:
		var j := rng.randi_range(0, canopy_pool.size() - 1)
		picked.append(canopy_pool[j])
		canopy_pool.remove_at(j)

	var take_under: int = under_pool.size() if max_understory_per_chunk <= 0 else mini(max_understory_per_chunk, under_pool.size())
	for i in take_under:
		var j := rng.randi_range(0, under_pool.size() - 1)
		picked.append(under_pool[j])
		under_pool.remove_at(j)
	return picked


# ---------------------------------------------------------------------------
# Terrain / obstacle detection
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


## Walks up from the hit collider. Anything tagged on the way (the body itself, the house root,
## a "Props" container...) makes it an obstacle. Stops at the terrain parent so terrain is never one.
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


## Bounding boxes (grown by the margin) of every tagged obstacle in the open scene.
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
			push_warning("ChunkTreeSpawner: ignored a huge obstacle box on '%s'." % node.name)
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
func _is_tree_mmi(node: Node) -> bool:
	if not node is MultiMeshInstance3D:
		return false
	return node.get_meta(TAG_META, "") == TAG_VALUE or node.name.begins_with("ChunkTree_") or node.name.begins_with("MacroTree_")


func _get_foliage_batches_node() -> Node:
	if get_parent() != null:
		var fb := get_parent().get_node_or_null("FoliageBatches")
		if fb != null:
			return fb
	var root := _scene_root()
	if root != null:
		return root.get_node_or_null("FoliageBatches")
	return null


func _collect_tree_mmis() -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	var fb := _get_foliage_batches_node()
	if fb != null:
		for child in fb.get_children():
			if _is_tree_mmi(child):
				out.append(child as MultiMeshInstance3D)
	for chunk in _collect_chunks():
		for child in chunk.get_children():
			if _is_tree_mmi(child):
				out.append(child as MultiMeshInstance3D)
	return out


func _remove_all_trees() -> int:
	var removed := 0
	for chunk in _collect_chunks():
		for child in chunk.get_children():
			if _is_tree_mmi(child):
				child.free()
				removed += 1
	var fb := _get_foliage_batches_node()
	if fb != null:
		for child in fb.get_children():
			if _is_tree_mmi(child):
				child.free()
				removed += 1
	# Leftovers from the old spawner: MMIs created directly under this node.
	for child in get_children():
		if child is MultiMeshInstance3D and child.name.begins_with("Variant_"):
			child.free()
			removed += 1
	return removed


func _material_for_variant_idx(v_idx: int) -> Material:
	if v_idx == 0:
		return bush_material_res if bush_material_res != null else tree_material_res
	if v_idx == 5 or v_idx == 7:
		return flower_material_res if flower_material_res != null else tree_material_res
	if v_idx == 8 or v_idx == 9 or v_idx == 10:
		return stone_material_res if stone_material_res != null else tree_material_res
	return tree_material_res


func _update_materials() -> void:
	if not is_inside_tree():
		return
	for mmi in _collect_tree_mmis():
		var parts: PackedStringArray = mmi.name.split("_")
		var v_idx: int = (int(parts[1]) - 1) if parts.size() >= 2 else 1
		var chosen_mat := _material_for_variant_idx(v_idx)
		if chosen_mat != null:
			mmi.material_override = chosen_mat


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


# ---------------------------------------------------------------------------
# Runtime 3D Physics (PhysicsServer3D)
# ---------------------------------------------------------------------------
@export_category("Runtime 3D Collisions")
## Assign primitive shapes (CylinderShape3D for trees, SphereShape3D for rocks).
## Grass/bushes should be left empty. The shapes automatically scale with the trees.
@export var variant_shapes: Array[Shape3D] = [
	null, null, null, null, null, null, null, null,
	null, null, null, null, null, null, null, null
]

const COL_CELL_SIZE := 8.0
const COL_ACTIVE_RADIUS := 16.0
const COL_STEP_M := 2.0
const COL_POOL_CYL := 48
const COL_POOL_SPH := 24
const COL_POOL_CAP := 16

var _physics_bodies: Array[RID] = []
var _physics_shapes: Array[RID] = []
var _col_grid: Dictionary = {} # Vector2i(8m cell) -> Array[Dictionary] {pos, type, r, h}
var _cyl_pool: Array[Dictionary] = []
var _sph_pool: Array[Dictionary] = []
var _cap_pool: Array[Dictionary] = []
var _last_col_cell := Vector2i(999999, 999999)
var _col_cached_cam: Camera3D = null
var _tree_canopy_cache: Dictionary = {} # node.name -> { "CANOPY_RADIUS", "CANOPY_HEIGHT_MIN", "CANOPY_HEIGHT_MAX", "TRUNK_RADIUS" }
var _cached_tree_mmis: Array[MultiMeshInstance3D] = []

func _ready() -> void:
	if Engine.is_editor_hint(): return
	_cache_tree_canopy_bounds()
	_build_server_collisions()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _col_grid.is_empty():
		return
	_update_collider_pool(false)


## Caches tree canopy geometry bounds from base meshes once at startup (zero runtime raycasts).
func _cache_tree_canopy_bounds() -> void:
	_tree_canopy_cache.clear()
	_cached_tree_mmis.clear()
	for mmi in _collect_tree_mmis():
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null or mmi.multimesh.instance_count <= 0:
			continue
		var aabb: AABB = mmi.multimesh.mesh.get_aabb()
		# Filter to full canopy trees (exclude flowers, small stones, and low bushes)
		if aabb.size.y < 4.5 or aabb.size.x < 1.0:
			continue
		var canopy_radius: float = aabb.size.x / 2.0
		var canopy_height_min: float = aabb.size.y * 0.5
		var canopy_height_max: float = aabb.size.y
		var trunk_radius: float = canopy_radius * 0.15
		_tree_canopy_cache[mmi.name] = {
			"CANOPY_RADIUS": canopy_radius,
			"CANOPY_HEIGHT_MIN": canopy_height_min,
			"CANOPY_HEIGHT_MAX": canopy_height_max,
			"TRUNK_RADIUS": trunk_radius,
		}
		_cached_tree_mmis.append(mmi)


func get_tree_canopy_cache() -> Dictionary:
	if _tree_canopy_cache.is_empty():
		_cache_tree_canopy_bounds()
	return _tree_canopy_cache


func get_cached_tree_mmis() -> Array[MultiMeshInstance3D]:
	if _cached_tree_mmis.is_empty():
		_cache_tree_canopy_bounds()
	return _cached_tree_mmis


## Computes global fruit spawn coordinates directly inside tree canopies via cached AABB math + Transform3D.
func sample_canopy_fruit_spawns(max_fruits: int = 48, rng_seed: int = 445566) -> Array[Dictionary]:
	if _tree_canopy_cache.is_empty():
		_cache_tree_canopy_bounds()
	var out: Array[Dictionary] = []
	if _cached_tree_mmis.is_empty():
		return out

	var rng := RandomNumberGenerator.new()
	rng.seed = rng_seed
	var per_mmi_step_base := maxi(1, int(_cached_tree_mmis.size() / maxi(1, max_fruits)))

	for mmi_idx in range(0, _cached_tree_mmis.size(), per_mmi_step_base):
		if out.size() >= max_fruits:
			break
		var mmi := _cached_tree_mmis[mmi_idx]
		var bounds: Dictionary = _tree_canopy_cache.get(mmi.name, {})
		if bounds.is_empty():
			continue
		var mm := mmi.multimesh
		var count: int = mm.instance_count
		if count <= 0:
			continue

		var canopy_r: float = float(bounds["CANOPY_RADIUS"])
		var trunk_r: float = float(bounds["TRUNK_RADIUS"])
		var min_h: float = float(bounds["CANOPY_HEIGHT_MIN"])
		var max_h: float = float(bounds["CANOPY_HEIGHT_MAX"])

		var step := maxi(1, count / 2)
		var inst_idx := 0
		while inst_idx < count and out.size() < max_fruits:
			var tree_xf: Transform3D = mmi.global_transform * _get_mm_instance_transform(mm, inst_idx)
			var angle: float = rng.randf_range(0.0, TAU)
			var r: float = rng.randf_range(trunk_r, canopy_r)
			var local_y: float = rng.randf_range(min_h, max_h)
			var local_pos := Vector3(cos(angle) * r, local_y, sin(angle) * r)
			var global_pos: Vector3 = tree_xf * local_pos
			out.append({
				"pos": global_pos,
				"ground_y": tree_xf.origin.y + 0.18,
			})
			inst_idx += step
	return out

func _alloc_collider_slot(shape_type: int, space_rid: RID) -> Dictionary:
	var shape_rid := RID()
	if shape_type == 0:
		shape_rid = PhysicsServer3D.cylinder_shape_create()
		PhysicsServer3D.shape_set_data(shape_rid, {"radius": 0.4, "height": 4.0})
	elif shape_type == 1:
		shape_rid = PhysicsServer3D.sphere_shape_create()
		PhysicsServer3D.shape_set_data(shape_rid, 0.6)
	else:
		shape_rid = PhysicsServer3D.capsule_shape_create()
		PhysicsServer3D.shape_set_data(shape_rid, {"radius": 0.4, "height": 4.0})

	var body_rid := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body_rid, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(body_rid, space_rid)
	PhysicsServer3D.body_add_shape(body_rid, shape_rid, Transform3D.IDENTITY)
	PhysicsServer3D.body_set_state(body_rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(0.0, -9999.0, 0.0)))
	PhysicsServer3D.body_set_param(body_rid, PhysicsServer3D.BODY_PARAM_FRICTION, 0.0)
	PhysicsServer3D.body_set_param(body_rid, PhysicsServer3D.BODY_PARAM_BOUNCE, 0.0)
	_physics_bodies.append(body_rid)
	_physics_shapes.append(shape_rid)
	return {"body": body_rid, "shape": shape_rid, "active": false}


func _build_server_collisions() -> void:
	var w3d := get_world_3d()
	if w3d == null:
		return
	var space_rid := w3d.space
	_col_grid.clear()
	var counts_by_type := [0, 0, 0]

	for mmi in _collect_tree_mmis():
		var mm := mmi.multimesh
		if mm == null or mm.instance_count <= 0:
			continue
		if mmi.name.ends_with("_LOD1") or mmi.name.ends_with("_LOD2"):
			continue
		var parts: PackedStringArray = mmi.name.split("_")
		if parts.size() <= 1:
			continue
		var v_idx: int = int(parts[1]) - 1
		if v_idx < 0 or v_idx >= variant_shapes.size() or variant_shapes[v_idx] == null:
			continue
		var base_shape: Shape3D = variant_shapes[v_idx]
		var mmi_xf := mmi.global_transform

		for i in mm.instance_count:
			var tform: Transform3D = mmi_xf * _get_mm_instance_transform(mm, i)
			var scale_multiplier: float = tform.basis.get_scale().x
			var center_pos := tform.origin
			var s_type: int = -1
			var r_val: float = 0.4
			var h_val: float = 2.0

			if base_shape is CylinderShape3D:
				var cyl := base_shape as CylinderShape3D
				h_val = cyl.height * scale_multiplier
				r_val = cyl.radius * scale_multiplier
				center_pos += Vector3.UP * (h_val * 0.5)
				s_type = 0
			elif base_shape is SphereShape3D:
				var sph := base_shape as SphereShape3D
				r_val = sph.radius * scale_multiplier
				center_pos += Vector3.UP * (r_val * 0.6)
				s_type = 1
			elif base_shape is CapsuleShape3D:
				var cap := base_shape as CapsuleShape3D
				h_val = cap.height * scale_multiplier
				r_val = cap.radius * scale_multiplier
				center_pos += Vector3.UP * (h_val * 0.5)
				s_type = 2

			if s_type < 0:
				continue
			counts_by_type[s_type] += 1
			var ckey := Vector2i(floori(center_pos.x / COL_CELL_SIZE), floori(center_pos.z / COL_CELL_SIZE))
			var bucket: Array = _col_grid.get(ckey, [])
			bucket.append({"pos": center_pos, "type": s_type, "r": r_val, "h": h_val})
			_col_grid[ckey] = bucket

	_cyl_pool.clear()
	_sph_pool.clear()
	_cap_pool.clear()
	for i in mini(COL_POOL_CYL, maxi(counts_by_type[0], 0)):
		_cyl_pool.append(_alloc_collider_slot(0, space_rid))
	for i in mini(COL_POOL_SPH, maxi(counts_by_type[1], 0)):
		_sph_pool.append(_alloc_collider_slot(1, space_rid))
	for i in mini(COL_POOL_CAP, maxi(counts_by_type[2], 0)):
		_cap_pool.append(_alloc_collider_slot(2, space_rid))

	_last_col_cell = Vector2i(999999, 999999)
	_update_collider_pool(true)


func _update_collider_pool(force: bool) -> void:
	if _col_grid.is_empty():
		return
	if _col_cached_cam == null or not is_instance_valid(_col_cached_cam):
		var vp := get_viewport()
		_col_cached_cam = vp.get_camera_3d() if vp != null else null
	var ref_pos: Vector3 = _col_cached_cam.global_position if _col_cached_cam != null else Vector3.ZERO
	var cur_cell := Vector2i(floori(ref_pos.x / COL_STEP_M), floori(ref_pos.z / COL_STEP_M))
	if not force and cur_cell == _last_col_cell:
		return
	_last_col_cell = cur_cell

	var cx: int = floori(ref_pos.x / COL_CELL_SIZE)
	var cz: int = floori(ref_pos.z / COL_CELL_SIZE)
	var cr: int = ceili(COL_ACTIVE_RADIUS / COL_CELL_SIZE)
	var r2_max: float = COL_ACTIVE_RADIUS * COL_ACTIVE_RADIUS

	var near_cyl: Array[Dictionary] = []
	var near_sph: Array[Dictionary] = []
	var near_cap: Array[Dictionary] = []
	for gz in range(cz - cr, cz + cr + 1):
		for gx in range(cx - cr, cx + cr + 1):
			var bucket_v: Variant = _col_grid.get(Vector2i(gx, gz))
			if not (bucket_v is Array):
				continue
			for item in (bucket_v as Array):
				var p: Vector3 = item["pos"]
				var dx: float = p.x - ref_pos.x
				var dz: float = p.z - ref_pos.z
				var d2: float = dx * dx + dz * dz
				if d2 > r2_max:
					continue
				var entry := {"pos": p, "r": item["r"], "h": item["h"], "d2": d2}
				var st: int = int(item["type"])
				if st == 0:
					near_cyl.append(entry)
				elif st == 1:
					near_sph.append(entry)
				else:
					near_cap.append(entry)

	_assign_pool_slots(_cyl_pool, near_cyl, 0)
	_assign_pool_slots(_sph_pool, near_sph, 1)
	_assign_pool_slots(_cap_pool, near_cap, 2)


func _assign_pool_slots(pool: Array[Dictionary], near: Array[Dictionary], shape_type: int) -> void:
	if pool.is_empty():
		return
	if near.size() > pool.size():
		near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["d2"]) < float(b["d2"])
		)
	var n_active: int = mini(near.size(), pool.size())
	for i in pool.size():
		var slot: Dictionary = pool[i]
		var body_rid: RID = slot["body"]
		if i < n_active:
			var item: Dictionary = near[i]
			var shape_rid: RID = slot["shape"]
			if shape_type == 0 or shape_type == 2:
				PhysicsServer3D.shape_set_data(shape_rid, {"radius": float(item["r"]), "height": float(item["h"])})
			else:
				PhysicsServer3D.shape_set_data(shape_rid, float(item["r"]))
			PhysicsServer3D.body_set_state(body_rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), item["pos"]))
			slot["active"] = true
		elif bool(slot["active"]):
			PhysicsServer3D.body_set_state(body_rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(), Vector3(0.0, -9999.0, 0.0)))
			slot["active"] = false

func _get_mm_instance_transform(mm: MultiMesh, idx: int) -> Transform3D:
	var xf: Transform3D = mm.get_instance_transform(idx)
	if xf == Transform3D.IDENTITY:
		var buf: PackedFloat32Array = mm.buffer
		var stride: int = 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
		var base: int = idx * stride
		if buf.size() >= base + 12:
			xf = Transform3D(
				Basis(
					Vector3(buf[base], buf[base + 4], buf[base + 8]),
					Vector3(buf[base + 1], buf[base + 5], buf[base + 9]),
					Vector3(buf[base + 2], buf[base + 6], buf[base + 10])
				),
				Vector3(buf[base + 3], buf[base + 7], buf[base + 11])
			)
	return xf


func _exit_tree() -> void:
	_col_grid.clear()
	_cyl_pool.clear()
	_sph_pool.clear()
	_cap_pool.clear()
	# Flush all C++ memory cleanly when exiting the game
	for body in _physics_bodies:
		if body.is_valid():
			PhysicsServer3D.free_rid(body)
	_physics_bodies.clear()
	
	for shape in _physics_shapes:
		if shape.is_valid():
			PhysicsServer3D.free_rid(shape)
	_physics_shapes.clear()
