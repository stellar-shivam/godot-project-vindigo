@tool
extends SceneTree

var _frame_count: int = 0
var _main_scene: Node = null
var _time_mgr: Node = null
var _settings_menu: Control = null
var _dev_console: Control = null

func _init() -> void:
	print("==================================================")
	print("Starting Test: 31 Shader Effects Suite & FX Profile")
	print("==================================================")
	var scene_res := load("res://scene/main.tscn") as PackedScene
	if scene_res == null:
		push_error("Failed to load scene/main.tscn")
		quit(1)
		return
	_main_scene = scene_res.instantiate()
	root.add_child(_main_scene)

	process_frame.connect(_on_process_frame)

func _on_process_frame() -> void:
	_frame_count += 1
	if _frame_count == 3:
		_run_effects_tests()
	elif _frame_count == 5:
		print("==================================================")
		print("ALL 31 EFFECTS SUITE TESTS PASSED SUCCESSFULLY!")
		print("==================================================")
		quit(0)

func _run_effects_tests() -> void:
	_time_mgr = _main_scene.get_node_or_null("TimeManager")
	assert(_time_mgr != null, "TimeManager node not found in main.tscn")

	print("\n--- TEST 1: Method Signatures ---")
	assert(_time_mgr.has_method("is_effects_profile_fast"), "Missing is_effects_profile_fast")
	assert(_time_mgr.has_method("set_effects_profile"), "Missing set_effects_profile")
	assert(_time_mgr.has_method("toggle_effects_profile"), "Missing toggle_effects_profile")
	assert(_time_mgr.has_method("get_effects_status"), "Missing get_effects_status")
	assert(_time_mgr.has_method("get_effects_status_text"), "Missing get_effects_status_text")
	assert(_time_mgr.has_method("set_granular_effect"), "Missing set_granular_effect")
	assert(_time_mgr.has_method("reset_granular_effects"), "Missing reset_granular_effects")
	print("[PASS] All TimeManager effect methods verified.")

	print("\n--- TEST 2: Verify All 31 Effects in Status Table ---")
	var status_list: Array[Dictionary] = _time_mgr.call("get_effects_status")
	print("Reported effects count: %d" % status_list.size())
	assert(status_list.size() == 31, "Expected exactly 31 effects, got %d" % status_list.size())

	for item in status_list:
		var id: int = int(item["id"])
		var name: String = str(item["name"])
		var group: String = str(item["group"])
		var tier: String = str(item["tier"])
		var state: String = str(item["state"])
		var note: String = str(item["note"])
		print("  #%2d [%s] %-30s (%s) -> %s (%s)" % [id, tier.to_upper(), name, group, state, note])
	print("[PASS] All 31 effects mapped and verified.")

	print("\n--- TEST 3: Switch to FAST Profile ---")
	_time_mgr.call("set_effects_profile", true)
	assert(bool(_time_mgr.call("is_effects_profile_fast")) == true, "Expected is_effects_profile_fast == true")

	var norm_active: bool = bool(_time_mgr.call("is_normal_mapping_active"))
	print("is_normal_mapping_active in FAST profile: %s (expected false)" % str(norm_active))
	assert(norm_active == false, "Expected normal mapping false in Fast profile")

	var target_terrain_shader: Shader = _time_mgr.call("get_target_terrain_shader", false)
	print("Target terrain shader in FAST profile: %s" % target_terrain_shader.resource_path)
	assert(target_terrain_shader.resource_path.contains("terrain_lite"), "Expected terrain_lite shader in Fast profile")

	var target_unified_shader: Shader = _time_mgr.call("get_target_unified_shader")
	print("Target unified shader in FAST profile: %s" % target_unified_shader.resource_path)
	assert(target_unified_shader.resource_path.contains("vindigo_base"), "Expected vindigo_base shader in Fast profile")

	var tr_mat: ShaderMaterial = _time_mgr.get("_terrain_material") as ShaderMaterial
	if tr_mat != null:
		var dirt_contrast: float = float(tr_mat.get_shader_parameter("dirt_grain_contrast"))
		var cloud_str: float = float(tr_mat.get_shader_parameter("cloud_shadow_strength"))
		print("Terrain dirt_grain_contrast in FAST: %f (expected 0.0)" % dirt_contrast)
		print("Terrain cloud_shadow_strength in FAST: %f (expected 0.40)" % cloud_str)
		assert(dirt_contrast < 0.01, "Expected dirt_grain_contrast 0.0 in Fast profile")
		assert(absf(cloud_str - 0.40) < 0.05, "Expected cloud_shadow_strength 0.40 in Fast profile")
	print("[PASS] Fast profile toggles and shader swap verified.")

	print("\n--- TEST 4: Switch to FULL Profile ---")
	_time_mgr.call("set_effects_profile", false)
	assert(bool(_time_mgr.call("is_effects_profile_fast")) == false, "Expected is_effects_profile_fast == false")

	norm_active = bool(_time_mgr.call("is_normal_mapping_active"))
	print("is_normal_mapping_active in FULL profile: %s (expected true)" % str(norm_active))
	assert(norm_active == true, "Expected normal mapping true in Full profile")

	target_terrain_shader = _time_mgr.call("get_target_terrain_shader", false)
	print("Target terrain shader in FULL profile: %s" % target_terrain_shader.resource_path)
	assert(not target_terrain_shader.resource_path.contains("terrain_lite"), "Expected full terrain shader in Full profile")

	target_unified_shader = _time_mgr.call("get_target_unified_shader")
	print("Target unified shader in FULL profile: %s" % target_unified_shader.resource_path)
	assert(target_unified_shader.resource_path.contains("vindigo_max"), "Expected vindigo_max shader in Full profile")

	if tr_mat != null:
		var dirt_contrast: float = float(tr_mat.get_shader_parameter("dirt_grain_contrast"))
		var cloud_str: float = float(tr_mat.get_shader_parameter("cloud_shadow_strength"))
		print("Terrain dirt_grain_contrast in FULL: %f (expected 0.42)" % dirt_contrast)
		print("Terrain cloud_shadow_strength in FULL: %f (expected 0.62)" % cloud_str)
		assert(absf(dirt_contrast - 0.42) < 0.05, "Expected dirt_grain_contrast 0.42 in Full profile")
		assert(absf(cloud_str - 0.62) < 0.05, "Expected cloud_shadow_strength 0.62 in Full profile")
	print("[PASS] Full profile restoration verified.")

	print("\n--- TEST 5: Granular Overrides ---")
	_time_mgr.call("set_granular_effect", "normal", false)
	norm_active = bool(_time_mgr.call("is_normal_mapping_active"))
	assert(norm_active == false, "Expected normal mapping override false")

	_time_mgr.call("set_granular_effect", "dirt", false)
	if tr_mat != null:
		assert(float(tr_mat.get_shader_parameter("dirt_grain_contrast")) < 0.01, "Expected dirt override 0.0")

	_time_mgr.call("reset_granular_effects")
	norm_active = bool(_time_mgr.call("is_normal_mapping_active"))
	assert(norm_active == true, "Expected reset to restore normal mapping true in Full profile")
	print("[PASS] Granular overrides and reset verified.")

	print("\n--- TEST 6: SettingsMenu FX Profile Button ---")
	_settings_menu = _main_scene.find_child("SettingsMenu", true, false) as Control
	assert(_settings_menu != null, "SettingsMenu not found in scene tree")
	var fx_btn := _settings_menu.get_node_or_null("MarginContainer/VBoxContainer/Row_FXProfile/FxProfileToggle") as Button
	if fx_btn == null:
		fx_btn = _settings_menu.get_node_or_null("MarginContainer/SettingsScroll/VBoxContainer/Row_FXProfile/FxProfileToggle") as Button
	assert(fx_btn != null, "FxProfileToggle button not found in SettingsMenu")
	print("FxProfileToggle button text: '%s'" % fx_btn.text)
	assert(fx_btn.text.contains("Shader FX:"), "Button text should contain 'Shader FX:'")

	# Test clicking button
	_settings_menu.call("_on_fx_profile_pressed")
	print("After press 1, button text: '%s'" % fx_btn.text)
	assert(fx_btn.text.contains("Fast"), "Button text should now show Fast")

	_settings_menu.call("_on_fx_profile_pressed")
	print("After press 2, button text: '%s'" % fx_btn.text)
	assert(fx_btn.text.contains("Full"), "Button text should now show Full")
	print("[PASS] SettingsMenu FX Profile button verified.")

	print("\n--- TEST 7: DevConsole /effects Command ---")
	_dev_console = _main_scene.find_child("DevConsole", true, false) as Control
	assert(_dev_console != null, "DevConsole not found in scene tree")

	_dev_console.call("_cmd_effects", PackedStringArray(["fast"]))
	assert(bool(_time_mgr.call("is_effects_profile_fast")) == true, "Expected console /effects fast to activate fast profile")

	_dev_console.call("_cmd_effects", PackedStringArray(["full"]))
	assert(bool(_time_mgr.call("is_effects_profile_fast")) == false, "Expected console /effects full to activate full profile")

	_dev_console.call("_cmd_effects", PackedStringArray(["status"]))
	print("[PASS] DevConsole /effects command verified.")
