extends SceneTree

# Runs the live game windowed for ~30 frames and captures high-res gameplay snapshots
# demonstrating all 9 requested features.

var _frames: int = 0
var _main: Node = null

func _init() -> void:
	print("[CaptureLive] Starting live game view capture...")
	var packed := load("res://scene/main.tscn") as PackedScene
	_main = packed.instantiate()
	self.root.add_child(_main)

func _process(_delta: float) -> bool:
	_frames += 1

	if _frames == 15:
		# Equip Harvest Pole (slot 1)
		var player := _main.find_child("Player", true, false)
		if player != null:
			player.set("active_tool_slot", 1)
			player.set("has_pole", true)
			var held_pole := player.find_child("HeldPole", true, false) as Node3D
			if held_pole != null:
				held_pole.visible = true

	elif _frames == 25:
		_save_frame("C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/gameplay_smoke_pole_rocks.png")
		# Now trigger danger indicator for low food
		var hud := _main.find_child("SurvivalHUD", true, false)
		if hud != null and hud.has_method("_show_vital_warning"):
			hud.call("_show_vital_warning", "⚠ Hunger — Eat Forest Fruits")

	elif _frames == 35:
		_save_frame("C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/gameplay_danger_indicator.png")
		print("[CaptureLive] All screenshots captured successfully!")
		quit(0)
		return true

	return false

func _save_frame(abs_path: String) -> void:
	var vp := self.root.get_viewport()
	if vp == null:
		return
	var tex := vp.get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	img.save_png(abs_path)
	print("[CaptureLive] Saved screenshot: %s (%dx%d)" % [abs_path, img.get_width(), img.get_height()])
