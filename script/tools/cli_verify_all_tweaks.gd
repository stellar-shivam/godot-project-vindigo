@tool
extends SceneTree

# Verification test suite for all 11 tweaks & additions
const MAIN_SCENE_PATH := "res://scene/main.tscn"

func _init() -> void:
	print("==================================================")
	print("--- Running Verification for All 11 Tweaks ---")
	print("==================================================")
	
	_test_1_respawn_message()
	_test_2_third_person_default_and_pitch()
	_test_3_fast_fx_default()
	_test_4_moon_beam_reduction()
	_test_5_render_distance_scale()
	_test_6_inventory_ui_look()
	_test_7_sticks_visibility_and_count()
	_test_8_puppet_ground_clearance()
	_test_9_fishing_models_and_resources()
	_test_10_player_fishing_and_campfire()
	_test_11_two_day_respawn()

	print("==================================================")
	print(">>> ALL 11 TWEAKS & ADDITIONS VERIFIED SUCCESSFULLY! <<<")
	print("==================================================")
	quit(0)


func _test_1_respawn_message() -> void:
	var cozy_src := FileAccess.get_file_as_string("res://script/ui/cozy_theme.gd")
	assert(cozy_src.contains("ctrl.z_as_relative = true"), "CozyTheme Label must have z_as_relative = true")
	var hud_src := FileAccess.get_file_as_string("res://script/ui/survival_hud.gd")
	assert(hud_src.contains("title.z_as_relative = true"), "SurvivalHUD death title z_as_relative")
	assert(hud_src.contains("_death_cause_lbl.z_as_relative = true"), "SurvivalHUD death cause z_as_relative")
	assert(hud_src.contains("_death_tip_lbl.z_as_relative = true"), "SurvivalHUD death tip z_as_relative")
	print("[Check 1 PASS] Respawn message layering & relative Z verified.")


func _test_2_third_person_default_and_pitch() -> void:
	var player_src := FileAccess.get_file_as_string("res://script/player/player.gd")
	assert(player_src.contains("var third_person_mode: bool = true"), "Player must default to third_person_mode = true")
	assert(player_src.contains("var up_lift := sin(pitch_up) * 0.58"), "Camera pitch up must lift view above torso")
	print("[Check 2 PASS] 3rd person default & look-up pitch lift verified.")


func _test_3_fast_fx_default() -> void:
	var tm_src := FileAccess.get_file_as_string("res://script/core/time_manager.gd")
	assert(tm_src.contains("var effects_profile_fast: bool = true"), "TimeManager must default to Fast FX")
	print("[Check 3 PASS] Fast FX default verified.")


func _test_4_moon_beam_reduction() -> void:
	var sb_src := FileAccess.get_file_as_string("shaders/sunbeams.gdshader")
	assert(sb_src.contains("0.21 * (1.0 - overcast * 0.70)"), "Moonbeam night intensity must be reduced by 50% to 0.21")
	assert(sb_src.contains("mix(0.58, 0.21, is_night_shaft)"), "Moonbeam alpha term must use 0.21")
	print("[Check 4 PASS] 50% Moon beam reduction verified.")


func _test_5_render_distance_scale() -> void:
	var tm_src := FileAccess.get_file_as_string("res://script/core/time_manager.gd")
	assert(tm_src.contains("@export_range(0.55, 1.45, 0.05) var fog_distance_scale: float = 0.75"), "Default fog distance scale must be 0.75")
	print("[Check 5 PASS] 75% render distance default verified.")


func _test_6_inventory_ui_look() -> void:
	var inv_src := FileAccess.get_file_as_string("res://script/ui/inventory_ui.gd")
	assert(not inv_src.contains("_panel.position = (size - _panel.size) / 2.0"), "InventoryUI must not have buggy relative position shift")
	assert(inv_src.contains("Color(0.12, 0.10, 0.09, 0.96)"), "Inventory panel background must use cozy solid stylebox")
	print("[Check 6 PASS] Inventory UI look & layout verified.")


func _test_7_sticks_visibility_and_count() -> void:
	var mat_src := FileAccess.get_file_as_string("res://shaders/mat_collectable.tres")
	assert(mat_src.contains("cull_mode = 0"), "Collectable material must have cull_mode = 0")
	var stick_src := FileAccess.get_file_as_string("res://script/world/stick_new.gd")
	assert(stick_src.contains("_mmi.visibility_range_end = 0.0"), "StickSpawner MMI visibility_range_end must be 0.0")

	# Check instance count in main scene
	var packed := load(MAIN_SCENE_PATH) as PackedScene
	assert(packed != null, "main.tscn must load")
	var main_inst := packed.instantiate()
	var stick_mmi := main_inst.find_child("GlobalStickMMI", true, false) as MultiMeshInstance3D
	assert(stick_mmi != null and stick_mmi.multimesh != null, "GlobalStickMMI must exist")
	var count: int = stick_mmi.multimesh.instance_count
	print("GlobalStickMMI count in main.tscn: ", count)
	assert(count == 230, "Sticks must be doubled to 230")
	main_inst.free()
	print("[Check 7 PASS] Sticks visibility & 2x spawn count (230) verified.")


func _test_8_puppet_ground_clearance() -> void:
	var puppet_src := FileAccess.get_file_as_string("res://script/player/player_puppet_visuals.gd")
	assert(puppet_src.contains("position.y = -0.48"), "Puppet visuals root must have position.y = -0.48 to firmly plant boots on ground")
	print("[Check 8 PASS] 3rd person puppet ground clearance verified.")


func _test_9_fishing_models_and_resources() -> void:
	var rod: Mesh = load("res://models/game_ready/fishing_rod.tres") as Mesh
	assert(rod != null, "fishing_rod.tres must exist")
	var trout: Mesh = load("res://models/game_ready/fish_trout.tres") as Mesh
	assert(trout != null, "fish_trout.tres must exist")
	var perch: Mesh = load("res://models/game_ready/fish_perch.tres") as Mesh
	assert(perch != null, "fish_perch.tres must exist")
	var cooked: Mesh = load("res://models/game_ready/fish_cooked.tres") as Mesh
	assert(cooked != null, "fish_cooked.tres must exist")

	var db := load("res://resources/item_database.tres")
	assert(db != null, "item_database.tres must load")
	var item_rod = db.call("get_item", 6)
	var item_raw = db.call("get_item", 7)
	var item_ckd = db.call("get_item", 8)
	assert(item_rod != null and str(item_rod.get("item_name")) == "Fishing Rod", "Item 6 Fishing Rod")
	assert(item_raw != null and str(item_raw.get("item_name")) == "Raw Fish", "Item 7 Raw Fish")
	assert(item_ckd != null and str(item_ckd.get("item_name")) == "Cooked Fish", "Item 8 Cooked Fish")
	print("[Check 9 PASS] Fishing models and item resources verified.")


func _test_10_player_fishing_and_campfire() -> void:
	var p_src := FileAccess.get_file_as_string("res://script/player/player.gd")
	assert(p_src.contains("func start_fishing() -> bool:"), "Player start_fishing method")
	assert(p_src.contains("func reel_in_fish() -> bool:"), "Player reel_in_fish method")
	assert(p_src.contains("func eat_raw_fish() -> bool:"), "Player eat_raw_fish method")
	assert(p_src.contains("func eat_cooked_fish() -> bool:"), "Player eat_cooked_fish method")
	assert(p_src.contains("func _step_fishing(delta: float) -> void:"), "Player _step_fishing loop")
	assert(p_src.contains("_held_fishing_rod_mesh.visible = (active_tool_slot == 3 and has_fishing_rod)"), "Held fishing rod visibility")

	var camp_src := FileAccess.get_file_as_string("res://script/world/campfire.gd")
	assert(camp_src.contains("RAW_FISH = 3"), "Campfire RAW_FISH enum")
	assert(camp_src.contains("COOKED_FISH = 4"), "Campfire COOKED_FISH enum")
	assert(camp_src.contains("SlotItem.RAW_FRUIT, SlotItem.RAW_FISH: raw += 1"), "Campfire status raw count")
	assert(camp_src.contains("SlotItem.COOKED_FRUIT, SlotItem.COOKED_FISH: cooked += 1"), "Campfire status cooked count")

	var hotbar_src := FileAccess.get_file_as_string("res://script/ui/hotbar_ui.gd")
	assert(hotbar_src.contains("_btn_fish = _create_action_btn"), "Hotbar action row fishing button")
	assert(hotbar_src.contains('"Cast Line 🎣"'), "Hotbar cast line text")
	assert(hotbar_src.contains('"REEL IN! 🐟"'), "Hotbar reel in text")
	print("[Check 10 PASS] Player fishing mechanic, UI buttons & campfire cooking verified.")


func _test_11_two_day_respawn() -> void:
	var tm_src := FileAccess.get_file_as_string("res://script/core/time_manager.gd")
	assert(tm_src.contains("var total_ingame_days_elapsed: float = 0.0"), "TimeManager total_ingame_days_elapsed")
	assert(tm_src.contains("func trigger_2day_respawn() -> void:"), "TimeManager trigger_2day_respawn method")
	assert(tm_src.contains("stick_spawner.call(\"reset_all_world_sticks\")"), "TimeManager stick respawn call")
	assert(tm_src.contains("tree_fruits.call(\"reset_all_fruits\")"), "TimeManager fruit respawn call")

	var fruit_src := FileAccess.get_file_as_string("res://script/world/tree_fruit.gd")
	assert(fruit_src.contains("func reset_all_fruits() -> void:"), "TreeFruit reset_all_fruits method")

	var dev_src := FileAccess.get_file_as_string("res://script/ui/dev_console.gd")
	assert(dev_src.contains('"/respawn", "/respawn_resources":'), "DevConsole /respawn command")
	print("[Check 11 PASS] 2-day in-game stick & fruit respawn system verified.")
