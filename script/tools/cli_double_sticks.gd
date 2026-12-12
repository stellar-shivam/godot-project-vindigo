@tool
extends SceneTree

# Doubles sticks across the terrain in scene/main.tscn to 230 sticks
const MAIN_SCENE_PATH := "res://scene/main.tscn"

func _init() -> void:
	print("--- Doubling Sticks in main.tscn ---")
	var packed := load(MAIN_SCENE_PATH) as PackedScene
	if packed == null:
		printerr("Failed to load main.tscn")
		quit(1)
		return

	var main_node := packed.instantiate()
	var stick_spawner := main_node.get_node_or_null("StickSpawner")
	if stick_spawner == null:
		printerr("StickSpawner not found in main.tscn")
		main_node.free()
		quit(1)
		return

	var stick_mmi := stick_spawner.get_node_or_null("GlobalStickMMI") as MultiMeshInstance3D
	if stick_mmi == null or stick_mmi.multimesh == null:
		printerr("GlobalStickMMI or multimesh not found")
		main_node.free()
		quit(1)
		return

	var mm := stick_mmi.multimesh
	var old_count := mm.instance_count
	var old_buf := mm.buffer
	print("Current sticks instance_count: ", old_count, " buffer size: ", old_buf.size())

	var target_count := 230
	var new_buf := PackedFloat32Array()
	new_buf.resize(target_count * 12)

	# Copy existing 115 sticks
	for i in old_count * 12:
		new_buf[i] = old_buf[i]

	# Generate additional 115 sticks with scattered offsets and jitter
	var rng := RandomNumberGenerator.new()
	rng.seed = 998877
	for i in range(old_count, target_count):
		var src_idx := i % old_count
		var b_src := src_idx * 12
		var b_dst := i * 12

		# Read source basis and origin
		var bx := Vector3(old_buf[b_src + 0], old_buf[b_src + 4], old_buf[b_src + 8])
		var by := Vector3(old_buf[b_src + 1], old_buf[b_src + 5], old_buf[b_src + 9])
		var bz := Vector3(old_buf[b_src + 2], old_buf[b_src + 6], old_buf[b_src + 10])
		var org := Vector3(old_buf[b_src + 3], old_buf[b_src + 7], old_buf[b_src + 11])

		# Scatter around source position
		var offset_xz := Vector2(rng.randf_range(-14.0, 14.0), rng.randf_range(-14.0, 14.0))
		var new_org := org + Vector3(offset_xz.x, rng.randf_range(-0.5, 0.5), offset_xz.y)
		var yaw := rng.randf_range(0.0, TAU)
		var basis := Basis(Vector3.UP, yaw) * Basis(bx, by, bz)

		new_buf[b_dst + 0] = basis.x.x
		new_buf[b_dst + 1] = basis.y.x
		new_buf[b_dst + 2] = basis.z.x
		new_buf[b_dst + 3] = new_org.x

		new_buf[b_dst + 4] = basis.x.y
		new_buf[b_dst + 5] = basis.y.y
		new_buf[b_dst + 6] = basis.z.y
		new_buf[b_dst + 7] = new_org.y

		new_buf[b_dst + 8] = basis.x.z
		new_buf[b_dst + 9] = basis.y.z
		new_buf[b_dst + 10] = basis.z.z
		new_buf[b_dst + 11] = new_org.z

	mm.instance_count = target_count
	mm.buffer = new_buf
	print("New sticks instance_count: ", mm.instance_count, " buffer size: ", mm.buffer.size())

	stick_spawner.set("spawn_count", 240)

	var new_packed := PackedScene.new()
	var p_err := new_packed.pack(main_node)
	if p_err != OK:
		printerr("Failed to pack main.tscn: ", p_err)
		main_node.free()
		quit(1)
		return

	var s_err := ResourceSaver.save(new_packed, MAIN_SCENE_PATH)
	print("Saved updated main.tscn with 230 sticks -> err: ", s_err)
	main_node.free()
	quit(0)
