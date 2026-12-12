@tool
extends SceneTree
## Headless CLI runner to regenerate a dense balanced forest (canopy + understory)
## via TreeManager (ChunkTreeSpawner) and save directly into scene/main.tscn.
## Follow up with cli_bake_world_maps.gd and cli_bake_scene_decorations.gd.

var _started: bool = false
var _done: bool = false


func _process(_delta: float) -> bool:
	if _done:
		return true
	if _started:
		return false
	_started = true
	_run_async()
	return false


static func _set_owner_recursive(node: Node, owner_root: Node) -> void:
	if node != owner_root and (node.scene_file_path == "" or node.get_parent() == owner_root):
		node.owner = owner_root
	for ch in node.get_children():
		if node.scene_file_path == "":
			_set_owner_recursive(ch, owner_root)


func _run_async() -> void:
	var scene_path := "res://scene/main.tscn"
	print("[DenseForest CLI] Loading %s..." % scene_path)
	var packed := ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("[DenseForest CLI] Failed to load main.tscn")
		_done = true
		quit(1)
		return

	var main_root := packed.instantiate()
	var tree_mgr := main_root.get_node_or_null("TreeManager") as ChunkTreeSpawner
	if tree_mgr == null:
		push_error("[DenseForest CLI] TreeManager not found")
		main_root.free()
		_done = true
		quit(1)
		return

	# Detach runtime directors so adding main_root to SceneTree exposes Chunk_* colliders cleanly
	var detached: Array[Dictionary] = []
	for dname in ["Player", "StickSpawner", "TimeManager", "WeatherManager", "DynamicLightMap", "GrassManager", "WaterSurface", "UI", "ClipmapGrass"]:
		var n := main_root.get_node_or_null(dname)
		if n != null:
			detached.append({"node": n, "index": n.get_index()})
			main_root.remove_child(n)

	self.root.add_child(main_root)
	self.current_scene = main_root
	await physics_frame
	await physics_frame

	tree_mgr.set_process(false)
	tree_mgr._exit_tree()

	# Configure normal balanced canopy + understory preset on TreeManager
	tree_mgr.lod1_distance = 18.0
	tree_mgr.lod2_distance = 36.0
	tree_mgr.min_tree_spacing = 4.8
	tree_mgr.understory_spacing = 1.2
	tree_mgr.chunk_fill_ratio = 0.9
	tree_mgr.clustering = 0.531
	tree_mgr.max_variants_per_chunk = 2
	tree_mgr.max_understory_per_chunk = 2
	tree_mgr.random_seed = 4242
	tree_mgr.chunk_count_1 = 3   # bush01
	tree_mgr.chunk_count_2 = 4   # tree_new
	tree_mgr.chunk_count_3 = 5   # tree03
	tree_mgr.chunk_count_4 = 1   # tree04
	tree_mgr.chunk_count_5 = 2   # tree05
	tree_mgr.chunk_count_6 = 16  # flower01
	tree_mgr.chunk_count_7 = 5   # tree07
	tree_mgr.chunk_count_8 = 7   # flower02
	tree_mgr.chunk_count_9 = 2   # stone01
	tree_mgr.chunk_count_10 = 5  # stone02
	tree_mgr.chunk_count_11 = 4  # stone03

	await tree_mgr._do_spawn()

	# Assign scene ownership to all newly generated ChunkTree_* nodes so PackedScene saves them
	var terrain := main_root.get_node_or_null("terrain12x12")
	var saved_tree_nodes := 0
	var saved_tree_instances := 0
	if terrain != null:
		for chunk in terrain.get_children():
			for ch in chunk.get_children():
				if ch is MultiMeshInstance3D and ch.name.begins_with("ChunkTree_"):
					ch.owner = main_root
					saved_tree_nodes += 1
					if (ch as MultiMeshInstance3D).multimesh != null:
						saved_tree_instances += (ch as MultiMeshInstance3D).multimesh.instance_count

	print("[DenseForest CLI] Generated %d ChunkTree nodes (%d total tree/prop instances)." % [saved_tree_nodes, saved_tree_instances])

	self.current_scene = null
	self.root.remove_child(main_root)
	for entry in detached:
		var n: Node = entry["node"]
		var orig_idx: int = int(entry["index"])
		main_root.add_child(n)
		main_root.move_child(n, mini(orig_idx, main_root.get_child_count() - 1))
		n.owner = main_root
		_set_owner_recursive(n, main_root)

	var new_packed := PackedScene.new()
	var pack_err := new_packed.pack(main_root)
	if pack_err != OK:
		push_error("[DenseForest CLI] Failed to pack main.tscn: %d" % pack_err)
		main_root.free()
		_done = true
		quit(1)
		return

	var save_err := ResourceSaver.save(new_packed, scene_path)
	if save_err != OK:
		push_error("[DenseForest CLI] Failed to save main.tscn: %d" % save_err)
		main_root.free()
		_done = true
		quit(1)
		return

	main_root.free()
	print("[DenseForest CLI] SUCCESS! Saved dense forest into %s." % scene_path)
	_done = true
	quit(0)
