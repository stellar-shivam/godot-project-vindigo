@tool
extends SceneTree
## Headless CLI runner to update terrain_path_mask.png (when bounds expand),
## bake terrain_world_map.png, terrain_gi_map.png, terrain_refl_map.png across
## all Chunk_* nodes, and persist global_gi_bounds to project.godot.

var _started: bool = false
var _done: bool = false


func _process(_delta: float) -> bool:
	if _done:
		return true
	if _started:
		return false
	_started = true
	_run()
	_done = true
	return true


func _strip_runtime_scripts(node: Node, keep_node: Node) -> void:
	if node != keep_node and node.get_script() != null:
		node.set_script(null)
	for child in node.get_children():
		_strip_runtime_scripts(child, keep_node)


func _run() -> void:
	var scene_path := "res://scene/main.tscn"
	print("[WorldMap CLI] Loading %s..." % scene_path)
	var packed := ResourceLoader.load(scene_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if packed == null:
		push_error("[WorldMap CLI] Failed to load main.tscn")
		quit(1)
		return

	var main_root := packed.instantiate()
	var baker := main_root.get_node_or_null("TerrainWorldMapBaker") as TerrainWorldMapBaker
	if baker == null:
		push_error("[WorldMap CLI] TerrainWorldMapBaker not found")
		main_root.free()
		quit(1)
		return

	# Prevent gameplay/runtime batchers from mutating scene before baker scans it
	_strip_runtime_scripts(main_root, baker)
	self.root.add_child(main_root)

	var chunks := baker._collect_chunks()
	if chunks.is_empty():
		push_error("[WorldMap CLI] No chunks found under terrain12x12")
		quit(1)
		return

	var bounds := baker._measure_world_bounds(chunks)
	var new_min := Vector2(bounds.position.x, bounds.position.z)
	var new_size := Vector2(maxf(bounds.size.x, 1.0), maxf(bounds.size.z, 1.0))
	var new_inv := Vector2(1.0 / new_size.x, 1.0 / new_size.y)

	# Check existing material bounds so we only remap terrain_path_mask.png when world bounds grew
	var c0 := chunks[0]
	var sm := c0.material_override as ShaderMaterial
	if sm == null and c0.mesh != null:
		sm = c0.get_active_material(0) as ShaderMaterial
	if sm != null:
		var old_min_v: Variant = sm.get_shader_parameter("world_map_min")
		var old_inv_v: Variant = sm.get_shader_parameter("world_map_inv_size")
		if old_min_v is Vector2 and old_inv_v is Vector2:
			var old_min: Vector2 = old_min_v as Vector2
			var old_inv: Vector2 = old_inv_v as Vector2
			if old_inv.x > 1e-6 and old_inv.y > 1e-6 and (not old_min.is_equal_approx(new_min) or not old_inv.is_equal_approx(new_inv)):
				var old_size := Vector2(1.0 / old_inv.x, 1.0 / old_inv.y)
				_remap_path_mask(baker.path_mask_path, old_min, old_size, new_min, new_size, maxi(baker.resolution, 128))

	baker._stamp_child_paths_and_bake(false, false)
	baker._run_bake(true, true, true)

	var gi_bounds := Vector4(new_min.x, new_min.y, new_inv.x, new_inv.y)
	if ProjectSettings.has_setting("shader_globals/global_gi_bounds"):
		ProjectSettings.set_setting("shader_globals/global_gi_bounds", {"type": "vec4", "value": gi_bounds})
		var err := ProjectSettings.save()
		print("[WorldMap CLI] Saved global_gi_bounds=%s (err=%d)" % [str(gi_bounds), err])

	self.root.remove_child(main_root)
	main_root.free()
	print("[WorldMap CLI] DONE. world_map_min=%s world_map_inv_size=%s" % [str(new_min), str(new_inv)])
	quit(0)


func _remap_path_mask(mask_path: String, old_min: Vector2, old_size: Vector2, new_min: Vector2, new_size: Vector2, out_res: int) -> void:
	var abs_mask := ProjectSettings.globalize_path(mask_path)
	var old_img := Image.new()
	if not FileAccess.file_exists(abs_mask) or old_img.load(abs_mask) != OK:
		return
	var ow: int = old_img.get_width()
	var oh: int = old_img.get_height()
	if ow <= 1 or oh <= 1:
		return
	var out_bytes := PackedByteArray()
	out_bytes.resize(out_res * out_res)
	out_bytes.fill(0)

	var old_max := old_min + old_size
	for py in out_res:
		var wz: float = new_min.y + (float(py) + 0.5) / float(out_res) * new_size.y
		if wz < old_min.y or wz > old_max.y:
			continue
		var fy: float = clampf((wz - old_min.y) / old_size.y * float(oh) - 0.5, 0.0, float(oh - 1))
		var y0: int = floori(fy)
		var y1: int = mini(y0 + 1, oh - 1)
		var ty: float = fy - float(y0)
		var row: int = py * out_res
		for px in out_res:
			var wx: float = new_min.x + (float(px) + 0.5) / float(out_res) * new_size.x
			if wx < old_min.x or wx > old_max.x:
				continue
			var fx: float = clampf((wx - old_min.x) / old_size.x * float(ow) - 0.5, 0.0, float(ow - 1))
			var x0: int = floori(fx)
			var x1: int = mini(x0 + 1, ow - 1)
			var tx: float = fx - float(x0)
			var c00: float = old_img.get_pixel(x0, y0).r
			var c10: float = old_img.get_pixel(x1, y0).r
			var c01: float = old_img.get_pixel(x0, y1).r
			var c11: float = old_img.get_pixel(x1, y1).r
			var val: float = lerpf(lerpf(c00, c10, tx), lerpf(c01, c11, tx), ty)
			out_bytes[row + px] = clampi(int(val * 255.0 + 0.5), 0, 255)

	var new_img := Image.create_from_data(out_res, out_res, false, Image.FORMAT_L8, out_bytes)
	var err := new_img.save_png(abs_mask)
	print("[WorldMap CLI] Remapped %s from [%s +%s] to [%s +%s] (err=%d)" % [
		mask_path, str(old_min), str(old_size), str(new_min), str(new_size), err
	])

