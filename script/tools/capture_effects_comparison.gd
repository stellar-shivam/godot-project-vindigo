@tool
extends SceneTree

var _frame_count: int = 0
var _main_scene: Node = null
var _time_mgr: Node = null
var _vp: SubViewport = null
var _cam: Camera3D = null

func _init() -> void:
	print("Starting Effects Profile visual comparison capture...")
	var scene_res := load("res://scene/main.tscn") as PackedScene
	if scene_res == null:
		quit(1)
		return
	_main_scene = scene_res.instantiate()
	root.add_child(_main_scene)

	process_frame.connect(_on_process_frame)

func _on_process_frame() -> void:
	_frame_count += 1
	if _frame_count == 1:
		_time_mgr = _main_scene.get_node_or_null("TimeManager")
		if _time_mgr != null:
			_time_mgr.set("time_of_day", 0.292) # Golden Hour
			_time_mgr.call("set_effects_profile", false) # Start in Full

	elif _frame_count == 15:
		# Capture Full profile
		var img := root.get_viewport().get_texture().get_image()
		if img != null:
			var save_path := "C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/fx_profile_full.png"
			img.save_png(save_path)
			print("Captured Full Profile: %s (%dx%d)" % [save_path, img.get_width(), img.get_height()])
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var vram := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("FULL Profile Metrics: %d draws, %d primitives, %.2f MB VRAM" % [draws, prims, vram])

		# Switch to Fast Profile
		if _time_mgr != null:
			_time_mgr.call("set_effects_profile", true)
			print("Switched to FAST Profile.")

	elif _frame_count == 30:
		# Capture Fast profile
		var img := root.get_viewport().get_texture().get_image()
		if img != null:
			var save_path := "C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/fx_profile_fast.png"
			img.save_png(save_path)
			print("Captured Fast Profile: %s (%dx%d)" % [save_path, img.get_width(), img.get_height()])
		var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		var vram := float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / (1024.0 * 1024.0)
		print("FAST Profile Metrics: %d draws, %d primitives, %.2f MB VRAM" % [draws, prims, vram])

	elif _frame_count == 35:
		print("Capture complete.")
		quit(0)
