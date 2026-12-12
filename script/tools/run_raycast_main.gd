extends SceneTree

func _init():
    change_scene_to_file("res://scene/main.tscn")
    process_frame.connect(_on_frame, CONNECT_ONE_SHOT)

func _on_frame():
    root.add_child(load("res://script/tools/run_terrain_raycast.gd").new())
