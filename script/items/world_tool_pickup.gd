class_name WorldToolPickup
extends Node3D
## Lightweight world drop pickup for HarvestPole and dropped Sticks.
## Uses PhysicsServer3D for optional ground collision and frees RIDs cleanly on pickup.

enum DropKind { STICK = 0, POLE = 1, FRUIT = 2, RAW_FISH = 3, COOKED_FISH = 4, COOKED_FRUIT = 5 }

const COLLECTABLE_MAT_PATH := "res://shaders/mat_collectable.tres"
const STICK_MESH_PATH := "res://models/game_ready/stick_onhand.tres"
const POLE_MESH_PATH := "res://models/game_ready/harvest_pole.tres"
const RAW_FISH_MESH_PATH := "res://models/game_ready/fish_trout.tres"
const COOKED_FISH_MESH_PATH := "res://models/game_ready/fish_cooked.tres"

var kind: DropKind = DropKind.STICK
var net_id: String = ""
var _phys_body: RID = RID()
var _phys_shape: RID = RID()


func setup(drop_kind: DropKind, world_xf: Transform3D) -> void:
	kind = drop_kind
	global_transform = world_xf
	add_to_group("world_pickup")

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "MeshInstance3D"
	var mpath := STICK_MESH_PATH
	match kind:
		DropKind.POLE:
			mpath = POLE_MESH_PATH
		DropKind.RAW_FISH:
			mpath = RAW_FISH_MESH_PATH
		DropKind.COOKED_FISH:
			mpath = COOKED_FISH_MESH_PATH
		DropKind.FRUIT, DropKind.COOKED_FRUIT:
			var sph := SphereMesh.new()
			sph.radius = 0.22
			sph.height = 0.44
			sph.radial_segments = 8
			sph.rings = 4
			mesh_inst.mesh = sph
		_:
			mpath = STICK_MESH_PATH

	if mesh_inst.mesh == null and not mpath.is_empty():
		mesh_inst.mesh = load(mpath) as Mesh

	mesh_inst.material_override = load(COLLECTABLE_MAT_PATH) as Material
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	if kind == DropKind.POLE:
		mesh_inst.scale = Vector3(1.0, 1.0, 1.0)
		mesh_inst.position = Vector3(0.0, 0.04, 0.0)
		mesh_inst.rotation_degrees = Vector3(90.0, randf_range(-180.0, 180.0), 0.0)
	elif kind == DropKind.RAW_FISH or kind == DropKind.COOKED_FISH:
		mesh_inst.scale = Vector3(0.85, 0.85, 0.85)
		mesh_inst.position = Vector3(0.0, 0.08, 0.0)
		mesh_inst.rotation_degrees = Vector3(0.0, randf_range(-180.0, 180.0), 90.0)
	elif kind == DropKind.FRUIT or kind == DropKind.COOKED_FRUIT:
		mesh_inst.scale = Vector3(0.9, 0.9, 0.9)
		mesh_inst.position = Vector3(0.0, 0.14, 0.0)
	else:
		mesh_inst.scale = Vector3(1.0, 1.0, 1.0)
		mesh_inst.position = Vector3(0.0, 0.10, 0.0)
		mesh_inst.rotation_degrees = Vector3(0.0, randf_range(-25.0, 25.0), 0.0)
	add_child(mesh_inst)

	_create_physics_body()


func _exit_tree() -> void:
	clear_physics_body()


func _create_physics_body() -> void:
	clear_physics_body()
	var w3d := get_world_3d()
	if w3d == null or not w3d.space.is_valid():
		return
	var shape_rid := PhysicsServer3D.box_shape_create()
	var half_ext := Vector3(0.10, 0.06, 0.36)
	match kind:
		DropKind.POLE:
			half_ext = Vector3(0.14, 0.08, 0.85)
		DropKind.RAW_FISH, DropKind.COOKED_FISH:
			half_ext = Vector3(0.12, 0.08, 0.32)
		DropKind.FRUIT, DropKind.COOKED_FRUIT:
			half_ext = Vector3(0.16, 0.16, 0.16)
		_:
			half_ext = Vector3(0.10, 0.06, 0.36)
	PhysicsServer3D.shape_set_data(shape_rid, half_ext)
	var body_rid := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body_rid, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(body_rid, 1)
	PhysicsServer3D.body_set_collision_mask(body_rid, 0)
	PhysicsServer3D.body_add_shape(body_rid, shape_rid, Transform3D.IDENTITY)
	PhysicsServer3D.body_set_state(body_rid, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	PhysicsServer3D.body_set_space(body_rid, w3d.space)
	_phys_shape = shape_rid
	_phys_body = body_rid


func clear_physics_body() -> void:
	if _phys_body.is_valid():
		PhysicsServer3D.free_rid(_phys_body)
		_phys_body = RID()
	if _phys_shape.is_valid():
		PhysicsServer3D.free_rid(_phys_shape)
		_phys_shape = RID()


func get_physics_body_rid() -> RID:
	return _phys_body
