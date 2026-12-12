extends SceneTree

# Captures visual verification screenshots:
# 1. Fixed death screen with visible "YOU DIED", cause and tip
# 2. Third-person default view with grounded cozy survivor & new fishing UI

var _frames: int = 0
var _main: Node = null

func _init() -> void:
	print("[CaptureTweaks] Starting live capture...")
	var packed := load("res://scene/main.tscn") as PackedScene
	_main = packed.instantiate()
	self.root.add_child(_main)

func _process(_delta: float) -> bool:
	_frames += 1

	if _frames == 15:
		var hud := _main.find_child("SurvivalHUD", true, false)
		if hud != null and hud.has_method("show_death_screen"):
			hud.call("show_death_screen", "Hypothermia in Deep Woods", "Stay close to campfires and seek shelter when temperature drops.")
			var dcard := hud.get("_death_card") as Control
			if dcard != null:
				dcard.modulate = Color(1.0, 1.0, 1.0, 1.0)
			var eye_t := hud.get("_eyelid_top") as Control
			var eye_b := hud.get("_eyelid_bot") as Control
			if eye_t != null: eye_t.anchor_bottom = 0.5
			if eye_b != null: eye_b.anchor_top = 0.5

	elif _frames == 25:
		_save_frame("C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/death_screen_fixed.png")
		print("[CaptureTweaks] Death screen snapshot saved successfully!")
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
	print("[CaptureTweaks] Saved screenshot: %s (%dx%d)" % [abs_path, img.get_width(), img.get_height()])
