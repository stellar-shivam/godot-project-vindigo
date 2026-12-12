@tool
extends SceneTree
## Headless CLI runner to pre-bake TreeFruits + shared collectable ShaderMaterial into scene/main.tscn.
## Usage: godot --headless -s res://script/tools/cli_bake_fruits.gd

const FRUIT_BAKER_SCRIPT := preload("res://script/tools/fruit_baker.gd")

func _init() -> void:
	var scene_path := "res://scene/main.tscn"
	print("[FruitBaker CLI] Loading %s..." % scene_path)
	var packed := ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("[FruitBaker CLI] Failed to load main.tscn")
		quit(1)
		return

	var root := packed.instantiate()
	if root == null:
		push_error("[FruitBaker CLI] Failed to instantiate main.tscn")
		quit(1)
		return

	var baked_count: int = FRUIT_BAKER_SCRIPT.bake_into_scene(root, true)
	if baked_count <= 0:
		push_error("[FruitBaker CLI] Baked 0 fruits; aborting save.")
		root.free()
		quit(1)
		return

	var new_packed := PackedScene.new()
	var pack_err := new_packed.pack(root)
	if pack_err != OK:
		push_error("[FruitBaker CLI] Failed to pack main.tscn: %d" % pack_err)
		root.free()
		quit(1)
		return

	var save_err := ResourceSaver.save(new_packed, scene_path)
	if save_err != OK:
		push_error("[FruitBaker CLI] Failed to save main.tscn: %d" % save_err)
		root.free()
		quit(1)
		return

	root.free()
	print("[FruitBaker CLI] SUCCESS! Baked %d fruits and unified collectable material into main.tscn." % baked_count)
	quit(0)
