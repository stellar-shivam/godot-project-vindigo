@tool
class_name BirdFlock
extends MultiMeshInstance3D
## Extreme Mobile-Optimized Bird Flock.
## Samples full terrain12x12 world AABB so birds scatter across the entire map.
## All motion, flight paths, and wing flapping execute purely in the vertex shader.
## Zero CPU processing in _process().

const BIRD_COUNT := 36
const BIRD_SHADER_PATH := "res://shaders/birds.gdshader"
const FALLBACK_MIN_BOUND := Vector2(-96.0, -96.0)
const FALLBACK_MAX_BOUND := Vector2(160.0, 160.0)

@export var rebuild_flocks: bool = false:
	set(val):
		rebuild_flocks = false
		if val and Engine.is_editor_hint() and is_inside_tree():
			bake_into_scene(get_tree().edited_scene_root)
			notify_property_list_changed()


func _ready() -> void:
	if material_override == null:
		var sh := load(BIRD_SHADER_PATH) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			material_override = sm
	if multimesh == null or multimesh.instance_count <= 0:
		_setup_multimesh()


func bake_into_scene(owner_root: Node = null) -> void:
	if material_override == null:
		var sh := load(BIRD_SHADER_PATH) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			material_override = sm
	_setup_multimesh()
	if owner_root != null:
		owner = owner_root


func _compute_terrain_world_aabb() -> AABB:
	var tree_root := get_tree().root if is_inside_tree() else null
	var terrain: Node3D = tree_root.find_child("terrain12x12", true, false) as Node3D if tree_root != null else null
	if terrain == null:
		return AABB(
			Vector3(FALLBACK_MIN_BOUND.x, 0.0, FALLBACK_MIN_BOUND.y),
			Vector3(FALLBACK_MAX_BOUND.x - FALLBACK_MIN_BOUND.x, 30.0, FALLBACK_MAX_BOUND.y - FALLBACK_MIN_BOUND.y)
		)

	var combined := AABB()
	var has_bounds := false
	for child in terrain.get_children():
		if child is MeshInstance3D and child.name.begins_with("Chunk_"):
			var mi := child as MeshInstance3D
			var local_box := mi.get_aabb()
			if local_box.size.length_squared() < 0.001 and mi.mesh != null:
				local_box = mi.mesh.get_aabb()
			var world_box: AABB = mi.global_transform * local_box
			if not has_bounds:
				combined = world_box
				has_bounds = true
			else:
				combined = combined.merge(world_box)

	if not has_bounds:
		return AABB(
			Vector3(FALLBACK_MIN_BOUND.x, 0.0, FALLBACK_MIN_BOUND.y),
			Vector3(FALLBACK_MAX_BOUND.x - FALLBACK_MIN_BOUND.x, 30.0, FALLBACK_MAX_BOUND.y - FALLBACK_MIN_BOUND.y)
		)
	return combined


func _setup_multimesh() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.6)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = BIRD_COUNT

	var terrain_aabb := _compute_terrain_world_aabb()
	var min_x := terrain_aabb.position.x + 8.0
	var max_x := terrain_aabb.end.x - 8.0
	var min_z := terrain_aabb.position.z + 8.0
	var max_z := terrain_aabb.end.z - 8.0
	if max_x <= min_x:
		min_x = FALLBACK_MIN_BOUND.x
		max_x = FALLBACK_MAX_BOUND.x
	if max_z <= min_z:
		min_z = FALLBACK_MIN_BOUND.y
		max_z = FALLBACK_MAX_BOUND.y

	var rng := RandomNumberGenerator.new()
	rng.seed = 98765

	var buf := PackedFloat32Array()
	buf.resize(BIRD_COUNT * 12)
	for i in BIRD_COUNT:
		var x := rng.randf_range(min_x, max_x)
		var z := rng.randf_range(min_z, max_z)
		var y := rng.randf_range(0.0, 8.0)

		var o := i * 12
		buf[o + 0] = 1.0; buf[o + 1] = 0.0; buf[o + 2] = 0.0; buf[o + 3] = x
		buf[o + 4] = 0.0; buf[o + 5] = 1.0; buf[o + 6] = 0.0; buf[o + 7] = y
		buf[o + 8] = 0.0; buf[o + 9] = 0.0; buf[o + 10] = 1.0; buf[o + 11] = z

	mm.buffer = buf
	multimesh = mm
	# Expand custom_aabb to encompass full terrain + shader flight_radius (24m) & bird_altitude (22m)
	var cull_box := AABB(
		Vector3(min_x - 30.0, -10.0, min_z - 30.0),
		Vector3((max_x - min_x) + 60.0, 56.0, (max_z - min_z) + 60.0)
	)
	custom_aabb = global_transform.affine_inverse() * cull_box
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
