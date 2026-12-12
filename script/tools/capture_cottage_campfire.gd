extends SceneTree

var _frames: int = 0
var _main: Node = null

func _init() -> void:
    print("[CaptureCottage] Starting game capture...")
    var packed := load("res://scene/main.tscn") as PackedScene
    _main = packed.instantiate()
    self.root.add_child(_main)

func _process(_delta: float) -> bool:
    _frames += 1

    var player := _main.find_child("Player", true, false) as Node3D
    var cam := player.find_child("Camera3D", true, false) as Camera3D if player != null else null
    var tm := _main.find_child("TimeManager", true, false)

    if _frames == 10:
        # Stand on the clearing / trail path looking directly at the cottage porch, door, window, and campfire
        if player != null and cam != null:
            player.global_position = Vector3(-16.5, 8.8, -17.2)
            var target := Vector3(-20.5, 9.2, -22.5)
            player.look_at(Vector3(target.x, player.global_position.y, target.z), Vector3.UP)
            cam.look_at(target, Vector3.UP)

    elif _frames == 25:
        # Frame 1: Day view of cottage and campfire on terrain
        _save_frame("C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/gameplay_cottage_campfire_day.png")
        print("[CaptureCottage] Saved gameplay_cottage_campfire_day.png")

        # Now set to night and turn on flashlight to verify intensity
        if tm != null:
            tm.set("time_of_day", 0.78)
            if tm.has_method("_update_sun_and_sky"):
                tm.call("_update_sun_and_sky", 0.78)
        if player != null:
            if not bool(player.call("is_flashlight_on")):
                player.call("toggleFlashlight")

    elif _frames == 38:
        # Frame 2: Night view showing increased flashlight intensity illuminating cottage & campfire
        _save_frame("C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574/gameplay_flashlight_night.png")
        print("[CaptureCottage] Saved gameplay_flashlight_night.png")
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
