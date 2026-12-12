@tool
class_name FruitBaker
extends Node3D
## Editor-only utility to pre-bake pooled TreeFruits MultiMeshInstance3D directly into main.tscn.
## Eliminates runtime tree AABB scanning and MultiMesh allocation on low-end Android devices.

const FRUIT_SCENE_PATH := "res://scene/items/tree_fruit.tscn"
const COLLECTABLE_MAT_PATH := "res://shaders/mat_collectable.tres"

@export var bake_fruits: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_bake_in_editor()
		bake_fruits = false

@export var clear_fruits: bool = false:
	set(val):
		if val and Engine.is_editor_hint() and is_inside_tree():
			_clear_baked_fruits(get_tree().edited_scene_root)
		clear_fruits = false


func _bake_in_editor() -> void:
	var root := get_tree().edited_scene_root
	if root == null:
		push_error("[FruitBaker] No edited_scene_root open in editor.")
		return
	bake_into_scene(root, true)


static func bake_into_scene(root: Node, unify_collectable_materials: bool = true) -> int:
	if root == null:
		return 0

	_clear_baked_fruits(root)

	var shared_mat := load(COLLECTABLE_MAT_PATH) as Material
	var fruit_scene := load(FRUIT_SCENE_PATH) as PackedScene
	if fruit_scene == null:
		push_error("[FruitBaker] Missing res://scene/items/tree_fruit.tscn")
		return 0

	var fruits_mmi := fruit_scene.instantiate() as MultiMeshInstance3D
	if fruits_mmi == null:
		push_error("[FruitBaker] Failed to instantiate tree_fruit.tscn")
		return 0

	fruits_mmi.name = "TreeFruits"
	root.add_child(fruits_mmi)
	fruits_mmi.owner = root
	if shared_mat != null:
		fruits_mmi.material_override = shared_mat

	if fruits_mmi.has_method("populate_from_trees"):
		fruits_mmi.call("populate_from_trees", root)

	# Clear scene_file_path so packed scene persists baked multimesh, custom_aabb, and baked_ground_ys directly in main.tscn
	fruits_mmi.scene_file_path = ""

	if unify_collectable_materials and shared_mat != null:
		var stick_spawner := root.find_child("StickSpawner", true, false)
		if stick_spawner != null:
			stick_spawner.set("stick_material", shared_mat)
		var global_sticks := root.find_child("GlobalStickMMI", true, false) as MultiMeshInstance3D
		if global_sticks != null:
			global_sticks.material_override = shared_mat

	var count := fruits_mmi.multimesh.instance_count if fruits_mmi.multimesh != null else 0
	print("[FruitBaker] Baked %d canopy fruits directly into %s (shared collectable mat: %s)." % [count, root.name, COLLECTABLE_MAT_PATH])
	return count


static func _clear_baked_fruits(root: Node) -> void:
	if root == null:
		return
	var existing := root.get_node_or_null("TreeFruits")
	if existing != null:
		existing.free()

