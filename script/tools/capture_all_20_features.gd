extends SceneTree

# High-fidelity automated gameplay showcase capture suite
# Captures 20 screenshots demonstrating every single gameplay mechanic in Project Vindigo

const ARTIFACT_DIR := "C:/Users/HP/.gemini/antigravity/brain/e87e1235-93b3-43bd-892a-4809c4001574"
const MAIN_SCENE_PATH := "res://scene/main.tscn"

var _frames: int = 0
var _main: Node = null
var _player: Node3D = null
var _hud: Control = null
var _hotbar: Control = null
var _inv_ui: Control = null
var _settings_menu: Control = null
var _tm: Node = null
var _campfire: Node3D = null
var _falling_fruit_node: Node3D = null

func _init() -> void:
	print("[Showcase] Starting 20-Feature Gameplay Showcase...")
	var packed := load(MAIN_SCENE_PATH) as PackedScene
	_main = packed.instantiate()
	self.root.add_child(_main)

func _process(_delta: float) -> bool:
	_frames += 1

	if _frames == 1:
		_bind_nodes()
		return false

	# State 1: Third-Person Cozy Survivor View
	if _frames == 6:
		_player.global_position = Vector3(-1.35, 6.2, -1.08)
		_player.set("third_person_mode", true)
		_player.set("active_tool_slot", 0)
		_player.set("collectable1", 3)
		_player.set("target_yaw", deg_to_rad(-165.0))
		_player.set("target_pitch", deg_to_rad(8.0))
		_player.call("_sync_camera_transform")
	elif _frames == 14:
		_save_frame("ss_01_third_person_cozy_survivor.png")

	# State 2: First-Person Woodland Path Exploration
	elif _frames == 16:
		_player.set("third_person_mode", false)
		_player.global_position = Vector3(-5.0, 6.8, -8.0)
		_player.set("target_yaw", deg_to_rad(-140.0))
		_player.set("target_pitch", deg_to_rad(-2.0))
		_player.call("_sync_camera_transform")
	elif _frames == 22:
		_save_frame("ss_02_woodland_path_exploration.png")

	# State 3: Collecting Fallen Sticks (Ground Sticks & Bundle)
	elif _frames == 24:
		_player.global_position = Vector3(-1.0, 5.8, -4.5)
		_player.set("active_tool_slot", 0)
		_player.set("collectable1", 4)
		_player.set("target_yaw", deg_to_rad(-60.0))
		_player.set("target_pitch", deg_to_rad(-32.0))
		_player.call("_show_hotbar_msg", "Picked up Stick (4/7 in bundle)")
		_player.call("_sync_camera_transform")
	elif _frames == 30:
		_save_frame("ss_03_collecting_fallen_sticks.png")

	# State 4: Harvest Pole Equipped (Aiming at Canopies)
	elif _frames == 32:
		_player.set("active_tool_slot", 1)
		_player.set("has_pole", true)
		_player.set("target_yaw", deg_to_rad(30.0))
		_player.set("target_pitch", deg_to_rad(22.0))
		_player.call("_ensure_held_tools_visuals")
		_player.call("_update_held_sticks_visuals")
		_player.call("_show_hotbar_msg", "Harvest Pole equipped (Aim at canopies for fruit)")
		_player.call("_sync_camera_transform")
	elif _frames == 38:
		_save_frame("ss_04_harvest_pole_held.png")

	# State 5: Tree Fruit Harvest (Falling Fruit from Canopy)
	elif _frames == 40:
		_player.global_position = Vector3(-3.5, 6.4, -6.0)
		_player.set("target_yaw", deg_to_rad(45.0))
		_player.set("target_pitch", deg_to_rad(28.0))
		_spawn_falling_fruit()
		_player.call("_show_hotbar_msg", "Shook canopy — fruit falling!")
		_player.call("_sync_camera_transform")
	elif _frames == 46:
		_save_frame("ss_05_tree_fruit_harvest.png")
		if _falling_fruit_node != null:
			_falling_fruit_node.queue_free()
			_falling_fruit_node = null

	# State 6: Eating Fresh Forest Fruit
	elif _frames == 48:
		_player.set("fruit_count", 5)
		_player.set("food", 75.0)
		_player.call("_play_eat_hand_animation", false)
		_player.call("_show_hotbar_msg", "Ate Forest Fruit (+30 Food)")
	elif _frames == 54:
		_save_frame("ss_06_eating_fresh_forest_fruit.png")

	# State 7: Held Water Bucket
	elif _frames == 56:
		_player.set("active_tool_slot", 2)
		_player.set("has_bucket", true)
		_player.set("bucket_state", 0) # EMPTY
		_player.set("bucket_fill", 0.0)
		_player.set("target_yaw", deg_to_rad(-120.0))
		_player.set("target_pitch", deg_to_rad(-10.0))
		_player.call("_ensure_held_tools_visuals")
		_player.call("_update_held_sticks_visuals")
		_player.call("_show_hotbar_msg", "Water Bucket equipped (Ready to fill or place)")
		_player.call("_sync_camera_transform")
	elif _frames == 62:
		_save_frame("ss_07_held_water_bucket.png")

	# State 8: Filling Bucket at Lake
	elif _frames == 64:
		_player.global_position = Vector3(-11.5, 0.45, 76.0)
		_player.set("target_yaw", deg_to_rad(10.0))
		_player.set("target_pitch", deg_to_rad(-16.0))
		_player.set("active_tool_slot", 2)
		_player.set("has_bucket", true)
		_player.set("bucket_fill", 100.0)
		_player.set("bucket_state", 1) # LAKEWATER
		_player.call("_update_held_bucket_water_visual")
		_player.call("_show_hotbar_msg", "Filled Bucket with Lake Water (100%)")
		_player.call("_sync_camera_transform")
	elif _frames == 70:
		_save_frame("ss_08_filling_bucket_at_lake.png")

	# State 9: Drinking from Water Bucket
	elif _frames == 72:
		var held_b := _player.get("_held_bucket_mesh") as Node3D
		if held_b != null:
			held_b.rotation_degrees.x = -32.0
			held_b.position = Vector3(0.24, -0.08, -0.25)
		_player.call("_show_hotbar_msg", "Drank from Bucket (80% left)")
	elif _frames == 78:
		_save_frame("ss_09_drinking_from_bucket.png")

	# State 10: Placed Bucket in the World
	elif _frames == 80:
		var held_b2 := _player.get("_held_bucket_mesh") as Node3D
		if held_b2 != null:
			held_b2.rotation_degrees = Vector3(-10.0, 12.0, 0.0)
			held_b2.position = Vector3(0.26, -0.23, -0.52)
		_player.global_position = Vector3(-6.0, 6.4, -6.0)
		_player.set("target_yaw", deg_to_rad(0.0))
		_player.set("target_pitch", deg_to_rad(-24.0))
		_player.call("_spawn_world_bucket", Vector3(-6.0, 6.3, -4.5), Vector3.UP)
		_player.call("_show_hotbar_msg", "Placed Bucket in the world (Pickup with E)")
		_player.call("_sync_camera_transform")
	elif _frames == 88:
		_save_frame("ss_10_placed_bucket_in_world.png")

	# State 11: Fishing Cast Line at Lake
	elif _frames == 90:
		_player.global_position = Vector3(-11.5, 0.45, 76.0)
		_player.set("target_yaw", deg_to_rad(15.0))
		_player.set("target_pitch", deg_to_rad(-8.0))
		_player.set("active_tool_slot", 3)
		_player.set("has_fishing_rod", true)
		_player.call("start_fishing")
		_player.call("_sync_camera_transform")
	elif _frames == 98:
		_save_frame("ss_11_fishing_cast_line_at_lake.png")

	# State 12: Fishing Bobber Bite Alert
	elif _frames == 100:
		_player.set("is_fishing", true)
		_player.set("fish_bite", true)
		_player.set("fishing_timer", 3.8)
		_player.call("_show_hotbar_msg", "FISH ON THE LINE! Tap REEL IN! 🐟")
		if _hotbar != null and _hotbar.has_method("_poll_action_state"):
			_hotbar.call("_poll_action_state", true)
	elif _frames == 106:
		_save_frame("ss_12_fishing_bobber_bite.png")

	# State 13: Caught River Trout Arc
	elif _frames == 108:
		_player.call("_play_fish_catch_animation", 0)
		_player.set("raw_fish_count", 1)
		_player.set("is_fishing", false)
		_player.set("fish_bite", false)
		_player.call("_show_hotbar_msg", "Caught a River Trout! 🐟 (+1 Raw Fish)")
		if _hotbar != null and _hotbar.has_method("_poll_action_state"):
			_hotbar.call("_poll_action_state", true)
	elif _frames == 114:
		_save_frame("ss_13_caught_river_trout.png")

	# State 14: Cozy Cottage & Hearth (Wide 3rd Person View)
	elif _frames == 116:
		_player.global_position = Vector3(-14.2, 8.0, -16.5)
		_player.set("target_yaw", deg_to_rad(-135.0))
		_player.set("target_pitch", deg_to_rad(6.0))
		_player.set("third_person_mode", true)
		_player.call("_show_hotbar_msg", "Resting by the Campfire & Cottage")
		_player.call("_sync_camera_transform")
	elif _frames == 124:
		_save_frame("ss_14_cozy_cottage_and_hearth.png")

	# State 15: Fueling Campfire with Sticks
	elif _frames == 126:
		_player.set("third_person_mode", false)
		_player.global_position = Vector3(-17.2, 8.0, -19.4)
		_player.set("target_yaw", deg_to_rad(-120.0))
		_player.set("target_pitch", deg_to_rad(-26.0))
		if _campfire != null:
			_campfire.set("fuel_time", 45.0)
			_campfire.set("lit", true)
			_campfire.call("_sync_lit_state")
		_player.call("_show_hotbar_msg", "Added Stick Fuel (+45s fire)")
		_player.call("_sync_camera_transform")
	elif _frames == 132:
		_save_frame("ss_15_fueling_campfire.png")

	# State 16: Cooking Fish & Fruits on Campfire Hearth
	elif _frames == 134:
		if _campfire != null and "cook_slots" in _campfire:
			var slots: Array = _campfire.get("cook_slots")
			slots[0] = {"type": 3, "prog": 0.45} # RAW_FISH
			slots[1] = {"type": 1, "prog": 0.65} # RAW_FRUIT
			slots[2] = {"type": 4, "prog": 1.0}  # COOKED_FISH
			slots[3] = {"type": 2, "prog": 1.0}  # COOKED_FRUIT
			_campfire.call("_sync_lit_state")
			var slot_mats: Array = _campfire.get("_slot_mats")
			var slot_meshes: Array = _campfire.get("_slot_meshes")
			for i in 4:
				if i < slot_meshes.size(): slot_meshes[i].visible = true
				if i < slot_mats.size():
					match i:
						0: slot_mats[i].albedo_color = Color(0.65, 0.82, 0.96) # Raw fish
						1: slot_mats[i].albedo_color = Color(0.96, 0.44, 0.18) # Raw fruit
						2: slot_mats[i].albedo_color = Color(0.78, 0.48, 0.18) # Cooked fish
						3: slot_mats[i].albedo_color = Color(0.72, 0.42, 0.16) # Cooked fruit
		_player.call("_show_hotbar_msg", "Cooking Fish & Fruits on Campfire Hearth")
	elif _frames == 140:
		_save_frame("ss_16_cooking_fish_and_fruit.png")

	# State 17: Eating Cooked Fish (+60 Food, +25 HP)
	elif _frames == 142:
		_player.set("cooked_fish_count", 2)
		_player.call("_play_eat_hand_animation", true)
		_player.set("health", 100.0)
		_player.set("food", 95.0)
		_player.call("_show_hotbar_msg", "Ate Cooked Fish (+60 Food, +25 HP)!")
	elif _frames == 148:
		_save_frame("ss_17_eating_cooked_fish.png")

	# State 18: Night Exploration with Flashlight Beam
	elif _frames == 150:
		if _tm != null:
			_tm.set("time_of_day", 0.0) # Midnight
			_tm.call("_apply_time_update", 1.0)
		_player.global_position = Vector3(-6.0, 6.8, -8.0)
		_player.set("target_yaw", deg_to_rad(45.0))
		_player.set("target_pitch", deg_to_rad(-6.0))
		var spot: SpotLight3D = _player.get("spot_light") as SpotLight3D
		if spot != null:
			spot.visible = true
			spot.light_energy = 18.0
		_player.call("_push_flashlight_globals")
		_player.call("_show_hotbar_msg", "Flashlight ON — Navigating midnight woods")
		_player.call("_sync_camera_transform")
	elif _frames == 158:
		_save_frame("ss_18_night_exploration_flashlight.png")

	# State 19: Inventory Backpack Modal UI
	elif _frames == 160:
		var spot2: SpotLight3D = _player.get("spot_light") as SpotLight3D
		if spot2 != null: spot2.visible = false
		if _tm != null:
			_tm.set("time_of_day", 0.292) # Golden hour
			_tm.call("_apply_time_update", 1.0)
		if _inv_ui != null and _inv_ui.has_method("open_inventory"):
			_inv_ui.call("open_inventory")
	elif _frames == 168:
		_save_frame("ss_19_inventory_backpack_ui.png")

	# State 20: Settings Menu & LAN / Tailscale Co-op Lobby
	elif _frames == 170:
		if _inv_ui != null and _inv_ui.has_method("close_inventory"):
			_inv_ui.call("close_inventory")
		if _settings_menu != null and _settings_menu.has_method("open_settings"):
			_settings_menu.call("open_settings", 1) # Tab 1: LAN Co-op (Tailscale, Direct IP, Host)
	elif _frames == 178:
		_save_frame("ss_20_settings_and_coop_menu.png")
		print("==================================================")
		print(">>> ALL 20 GAMEPLAY SCREENSHOTS CAPTURED! <<<")
		print("==================================================")
		quit(0)
		return true

	return false

func _bind_nodes() -> void:
	_player = _main.find_child("Player", true, false) as Node3D
	_hud = _main.find_child("SurvivalHUD", true, false) as Control
	_hotbar = _main.find_child("Hotbar", true, false) as Control
	_inv_ui = _main.find_child("InventoryUI", true, false) as Control
	_settings_menu = _main.find_child("SettingsMenu", true, false) as Control
	_tm = _main.find_child("TimeManager", true, false)
	_campfire = _main.find_child("Campfire", true, false) as Node3D

func _spawn_falling_fruit() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	sphere.radial_segments = 6
	sphere.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.albedo_color = Color(0.96, 0.44, 0.18)

	_falling_fruit_node = MeshInstance3D.new()
	_falling_fruit_node.mesh = sphere
	_falling_fruit_node.material_override = mat
	_falling_fruit_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_falling_fruit_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_falling_fruit_node.global_position = _player.global_position + Vector3(0.4, 2.8, -1.8)
	_main.add_child(_falling_fruit_node)

func _save_frame(filename: String) -> void:
	var vp := self.root.get_viewport()
	if vp == null:
		return
	var tex := vp.get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null:
		return
	var full_path := "%s/%s" % [ARTIFACT_DIR, filename]
	img.save_png(full_path)
	print("[Showcase] Saved screenshot #%02d: %s (%dx%d)" % [_frames, filename, img.get_width(), img.get_height()])
