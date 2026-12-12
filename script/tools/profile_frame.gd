extends SceneTree

var _frames: int = 0

func _init() -> void:
	var packed := load("res://scene/main.tscn") as PackedScene
	root.add_child(packed.instantiate())

func _process(delta: float) -> bool:
	_frames += 1
	if _frames == 35:
		print("=== MULTIMESH INVENTORY ===")
		var mmis := []
		_find_mmis(root, mmis)
		print("Total MMIs: ", mmis.size())
		var by_prefix := {}
		var total_instances := 0
		for m in mmis:
			var prefix = m.name.split("_")[0]
			var inst_count = m.multimesh.instance_count if m.multimesh else 0
			total_instances += inst_count
			by_prefix[prefix] = by_prefix.get(prefix, 0) + 1
		for k in by_prefix.keys():
			print("  Prefix '", k, "': count=", by_prefix[k])
		print("Total Instances across all MMIs: ", total_instances)
		quit(0)
		return true
	return false

func _find_mmis(n: Node, out: Array) -> void:
	if n is MultiMeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_find_mmis(c, out)
