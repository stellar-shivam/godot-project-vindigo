@tool
extends SceneTree
## Headless CLI runner for Method 3 SnowbankMounds (delegates to shared SnowbankBaker).

const SnowbankBakerScript := preload("res://script/world/snowbank_baker.gd")
const SCENE_PATH := "res://scene/main.tscn"


func _init() -> void:
	print("[SnowbankBaker CLI] Saving mesh & placing drifts around cabin, boulders, and trees...")
	var mound_mesh := SnowbankBakerScript.build_snowbank_mound_mesh()
	ResourceSaver.save(mound_mesh, SnowbankBakerScript.MOUND_MESH_PATH)

	var packed := ResourceLoader.load(SCENE_PATH, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("[SnowbankBaker CLI] Failed to load main.tscn")
		quit(1)
		return
	var root := packed.instantiate()
	SnowbankBakerScript.build_mounds_in_scene(root, root)

	var save_packed := PackedScene.new()
	if save_packed.pack(root) != OK:
		push_error("[SnowbankBaker CLI] Failed to pack scene")
		root.free()
		quit(1)
		return
	var err := ResourceSaver.save(save_packed, SCENE_PATH)
	root.free()
	if err != OK:
		push_error("[SnowbankBaker CLI] Failed to save main.tscn (err=%d)" % err)
		quit(1)
		return
	print("[SnowbankBaker CLI] DONE!")
	quit(0)
