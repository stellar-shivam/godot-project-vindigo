@tool
extends SceneTree
## Headless CLI runner to bake Campfire, LandmarkNavigation, BirdFlock, and visible TreeFruits
## directly into scene/main.tscn WITHOUT stripping any scripts or exported node properties.
## Usage: godot --headless -s res://script/tools/cli_bake_scene_decorations.gd

const FRUIT_BAKER_SCRIPT := preload("res://script/tools/fruit_baker.gd")
const BIRD_SCRIPT := preload("res://script/world/bird_flock.gd")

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
	print("[SceneDecor CLI] Loading %s..." % scene_path)
	var packed := ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("[SceneDecor CLI] Failed to load main.tscn")
		_done = true
		quit(1)
		return

	var main_root := packed.instantiate()
	if main_root == null:
		push_error("[SceneDecor CLI] Failed to instantiate main.tscn")
		_done = true
		quit(1)
		return

	# Temporarily detach runtime director/player nodes so adding main_root to SceneTree
	# exposes Chunk_* colliders to physics WITHOUT firing _ready() or clearing exported NodePaths!
	var detached: Array[Dictionary] = []
	for dname in ["Player", "TreeManager", "StickSpawner", "TimeManager", "WeatherManager", "DynamicLightMap", "GrassManager", "WaterSurface", "UI"]:
		var n := main_root.get_node_or_null(dname)
		if n != null:
			detached.append({"node": n, "index": n.get_index()})
			main_root.remove_child(n)

	self.root.add_child(main_root)
	# Wait 2 physics frames so Chunk_* StaticBody3D colliders populate PhysicsServer3D
	await physics_frame
	await physics_frame

	# 1. Bake Campfire (already has Campfire.bake_into_scene)
	var campfire := main_root.get_node_or_null("Campfire") as Node3D
	if campfire != null and campfire.has_method("bake_into_scene"):
		campfire.call("bake_into_scene", main_root)
		print("[SceneDecor CLI] Campfire baked: pos=%s children=%d" % [str(campfire.global_position), campfire.get_child_count()])
	else:
		push_warning("[SceneDecor CLI] Campfire missing bake_into_scene")

	# 2. Bake LandmarkNavigation (Signposts, Stakes, Porch, Dock, Lanterns, Colliders, Smoke)
	var lnav := main_root.find_child("LandmarkNavigation", true, false) as Node3D
	if lnav != null and lnav.has_method("bake_into_scene"):
		lnav.call("bake_into_scene", main_root)
		var lanterns: PackedVector3Array = lnav.get("baked_lantern_positions")
		var labels_node := lnav.get_node_or_null("SignpostLabels")
		var cols_node := lnav.get_node_or_null("LandmarkColliders")
		print("[SceneDecor CLI] LandmarkNavigation baked: children=%d lanterns=%d labels=%d colliders=%d" % [
			lnav.get_child_count(),
			lanterns.size(),
			labels_node.get_child_count() if labels_node != null else 0,
			cols_node.get_child_count() if cols_node != null else 0,
		])
	else:
		push_warning("[SceneDecor CLI] LandmarkNavigation missing bake_into_scene")

	# 3. Bake BirdFlock
	var bird_node := main_root.get_node_or_null("BirdFlock") as MultiMeshInstance3D
	if bird_node == null:
		bird_node = MultiMeshInstance3D.new()
		bird_node.name = "BirdFlock"
		bird_node.position = Vector3.ZERO
		bird_node.set_script(BIRD_SCRIPT)
		main_root.add_child(bird_node)
	bird_node.call("bake_into_scene", main_root)
	var bird_mm := bird_node.multimesh
	print("[SceneDecor CLI] BirdFlock baked: count=%d custom_aabb=%s" % [
		bird_mm.instance_count if bird_mm != null else 0,
		str(bird_node.custom_aabb),
	])

	# 4. Bake Visible Editor-Placed TreeFruits
	var fruit_count: int = FRUIT_BAKER_SCRIPT.bake_into_scene(main_root, true)
	var fruits_node := main_root.get_node_or_null("TreeFruits") as MultiMeshInstance3D
	if fruits_node != null:
		_print_nearest_fruits(fruits_node)

	# Remove from SceneTree before reattaching runtime nodes so nothing fires _ready()
	self.root.remove_child(main_root)

	# Restore detached nodes at their original indices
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
		push_error("[SceneDecor CLI] Failed to pack main.tscn: %d" % pack_err)
		main_root.free()
		_done = true
		quit(1)
		return

	var save_err := ResourceSaver.save(new_packed, scene_path)
	if save_err != OK:
		push_error("[SceneDecor CLI] Failed to save main.tscn: %d" % save_err)
		main_root.free()
		_done = true
		quit(1)
		return

	main_root.free()
	print("[SceneDecor CLI] SUCCESS! Saved baked Campfire, LandmarkNavigation, BirdFlock, and %d TreeFruits into %s." % [fruit_count, scene_path])
	_done = true
	quit(0)


func _print_nearest_fruits(fruits_node: MultiMeshInstance3D) -> void:
	var mm := fruits_node.multimesh
	if mm == null or mm.instance_count <= 0:
		return
	var buf := mm.buffer
	var stride := 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
	var pts: Array[Dictionary] = []
	for i in mm.instance_count:
		var o := i * stride
		var p := Vector3(buf[o + 3], buf[o + 7], buf[o + 11])
		var d := Vector2(p.x, p.z).length()
		pts.append({"idx": i, "pos": p, "dist": d})
	pts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"])
	)
	for k in mini(8, pts.size()):
		var r: Dictionary = pts[k]
		print("[SceneDecor CLI] Nearest Fruit #%d: idx=%d pos=%s dist_xz=%.1fm" % [
			k + 1, int(r["idx"]), str(r["pos"]), float(r["dist"])
		])
