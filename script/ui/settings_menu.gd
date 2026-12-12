extends TextureRect

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")
const CozyMultiplayerUIScript := preload("res://script/ui/cozy_multiplayer_ui.gd")
const FPS_PRESETS: PackedInt32Array = [0, 60, 90, 120, 144]

@onready var time_manager = get_node_or_null("/root/Main/TimeManager")

@onready var shadow_button: Button = $MarginContainer/VBoxContainer/ShadowToggle
@onready var fps_cap_button: Button = $MarginContainer/VBoxContainer/FpsCapToggle

@onready var res_scale_slider: HSlider = $MarginContainer/VBoxContainer/ResSlider/HSlider
@onready var res_scale_label: Label = $MarginContainer/VBoxContainer/ResSlider/Label

@onready var visibility_slider: HSlider = $MarginContainer/VBoxContainer/VisibilitySlider/HSlider
@onready var visibility_label: Label = $MarginContainer/VBoxContainer/VisibilitySlider/Label

@onready var sensi_label: Label = $MarginContainer/VBoxContainer/SensiSlider/Label
@onready var sensi_slider: HSlider = $MarginContainer/VBoxContainer/SensiSlider/HSlider

@onready var sound_label: Label = $MarginContainer/VBoxContainer/SoundSlider/Label
@onready var sound_slider: HSlider = $MarginContainer/VBoxContainer/SoundSlider/HSlider

var _dev_console: Control = null
var _fps_preset_idx: int = 4
var _active_tab: int = 0
var _last_shadow_toggle_msec: int = 0
var _last_fps_toggle_msec: int = 0
var _ui_poll_accum: float = 0.0

var _settings_vbox: VBoxContainer = null
var _pipeline_btn: Button = null
var _collectable_look_btn: Button = null
var _fx_profile_btn: Button = null
var _ao_mode_btn: Button = null
var _gi_mode_btn: Button = null
var _dyn_res_row: HBoxContainer = null
var _dyn_res_label: Label = null
var _dyn_res_slider: HSlider = null
var _ao_str_row: HBoxContainer = null
var _ao_str_label: Label = null
var _ao_str_slider: HSlider = null
var _gi_str_row: HBoxContainer = null
var _gi_str_label: Label = null
var _gi_str_slider: HSlider = null
var _part_opt_btn: Button = null
var _part_rng_row: HBoxContainer = null
var _part_rng_label: Label = null
var _part_rng_slider: HSlider = null
var _g_lod1_row: HBoxContainer = null
var _g_lod1_label: Label = null
var _g_lod1_slider: HSlider = null
var _g_lod2_row: HBoxContainer = null
var _g_lod2_label: Label = null
var _g_lod2_slider: HSlider = null
var _t_lod1_row: HBoxContainer = null
var _t_lod1_label: Label = null
var _t_lod1_slider: HSlider = null
var _t_lod2_row: HBoxContainer = null
var _t_lod2_label: Label = null
var _t_lod2_slider: HSlider = null
var _shadows_enable_btn: Button = null
var _shadow_atlas_btn: Button = null
var _shadow_splits_btn: Button = null
var _shad_filter_btn: Button = null
var _shadow_range_btn: Button = null
var _moon_light_btn: Button = null
var _pbr_atlas_btn: Button = null
var _grass_pbr_btn: Button = null
var _far_trees_btn: Button = null
var _grass_shaded_btn: Button = null
var _leaves_3d_btn: Button = null
var _dyn_mode_btn: Button = null
var _tab_bar: HBoxContainer = null
var _tab_settings_btn: Button = null
var _tab_mp_btn: Button = null
var _mp_scroll: ScrollContainer = null
var _mp_ui: VBoxContainer = null

var _flash_btn: TouchScreenButton = null
var _flash_badge: Label = null
var _last_flash_ui: int = -1

var _sprint_btn: TouchScreenButton = null
var _sprint_badge: Label = null
var _last_sprint_ui: int = -1

var _crouch_btn: TouchScreenButton = null
var _crouch_badge: Label = null
var _last_crouch_ui: int = -1
var _last_dive_ui: int = -1
var _joy_ctrl: Control = null

var _jump_btn: TouchScreenButton = null
var _jump_badge: Label = null
var _last_swim_ui: int = -1


func _ready() -> void:
	_settings_vbox = get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	_apply_cozy_styles()
	_build_tabs_and_mp()
	_upgrade_legacy_hud_labels()
	_setup_touch_buttons.call_deferred()

	res_scale_slider.value = get_viewport().scaling_3d_scale
	_update_res_label(res_scale_slider.value)

	if visibility_slider != null:
		var init_vis := 1.0
		if time_manager != null and time_manager.has_method("get_visibility_distance_scale"):
			init_vis = float(time_manager.call("get_visibility_distance_scale"))
		visibility_slider.value = clampf(init_vis, visibility_slider.min_value, visibility_slider.max_value)
		_update_visibility_label(visibility_slider.value)

	var lp := _get_local_player()
	if lp != null:
		sensi_slider.value = float(lp.get("MOUSE_SENSITIVITY")) * 10.0
	_update_sensi_label(sensi_slider.value)

	var bus_idx: int = 0
	var current_linear: float = 0.0 if AudioServer.is_bus_mute(bus_idx) else db_to_linear(AudioServer.get_bus_volume_db(bus_idx))
	sound_slider.value = clampf(current_linear, 0.0, 1.0)
	_update_sound_label(sound_slider.value)

	if get_tree() != null:
		if not get_tree().has_meta("_fps_cap_initialized"):
			get_tree().set_meta("_fps_cap_initialized", true)
			if Engine.max_fps <= 0:
				Engine.max_fps = FPS_PRESETS[4]
		if not get_tree().has_meta("_focused_max_fps"):
			get_tree().set_meta("_focused_max_fps", Engine.max_fps)
	elif Engine.max_fps <= 0:
		Engine.max_fps = FPS_PRESETS[4]
	_sync_fps_preset_index()
	refresh_labels()

	_dev_console = get_node_or_null("../../DevConsole") as Control
	if _dev_console == null and get_tree() and get_tree().root:
		_dev_console = get_tree().root.find_child("DevConsole", true, false) as Control

	res_scale_slider.value_changed.connect(_on_res_scale_changed)
	if visibility_slider != null:
		visibility_slider.value_changed.connect(_on_visibility_scale_changed)
	sensi_slider.value_changed.connect(_on_sensi_changed)
	sound_slider.value_changed.connect(_on_sound_changed)
	visibility_changed.connect(_on_visibility_changed)

	# Allow mouse clicks on Quality & FPS buttons on PC while debouncing against TouchScreenButton
	if shadow_button != null:
		shadow_button.mouse_filter = Control.MOUSE_FILTER_STOP
		shadow_button.focus_mode = Control.FOCUS_NONE
		shadow_button.pressed.connect(_on_shadow_toggle_touch_pressed)
	if fps_cap_button != null:
		fps_cap_button.mouse_filter = Control.MOUSE_FILTER_STOP
		fps_cap_button.focus_mode = Control.FOCUS_NONE
		fps_cap_button.pressed.connect(_on_fps_cap_toggle_touch_pressed)

	_select_tab(0)
	visible = false


func _get_local_player() -> Node3D:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.has_method("get_local_player"):
		var lp_v: Variant = net_mgr.call("get_local_player")
		if lp_v is Node3D and is_instance_valid(lp_v):
			return lp_v as Node3D
	if get_tree() != null:
		var lps := get_tree().get_nodes_in_group("local_player")
		if not lps.is_empty() and is_instance_valid(lps[0]):
			return lps[0] as Node3D
	return get_node_or_null("/root/Main/Player") as Node3D


func _apply_cozy_styles() -> void:
	# Position anchor comfortably above the HUD hotbar
	var anchor := get_parent() as Control
	if anchor != null:
		anchor.offset_left = -250.0
		anchor.offset_top = -185.0
		anchor.offset_right = 250.0
		anchor.offset_bottom = 185.0

	texture = null
	var bg := Panel.new()
	bg.name = "CozyBackdrop"
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", CozyThemeScript.make_atlas_pill(Color.WHITE, 16, 14, "panel_9slice_warm"))
	add_child(bg)
	move_child(bg, 0)

	var close_btn := get_node_or_null("CloseSettings") as TextureButton
	if close_btn != null:
		close_btn.focus_mode = Control.FOCUS_NONE
		close_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		close_btn.offset_left = -38.0
		close_btn.offset_top = 10.0
		close_btn.offset_right = -10.0
		close_btn.offset_bottom = 38.0
		close_btn.scale = Vector2(1.0, 1.0)
		close_btn.ignore_texture_size = true
		close_btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		close_btn.texture_normal = CozyThemeScript.get_atlas_texture("touch_close")

	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin != null:
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.offset_left = 16.0
		margin.offset_top = 48.0
		margin.offset_right = -16.0
		margin.offset_bottom = -12.0
		margin.add_theme_constant_override("margin_top", 0)
		margin.add_theme_constant_override("margin_left", 0)
		margin.add_theme_constant_override("margin_right", 0)
		margin.add_theme_constant_override("margin_bottom", 0)

	if _settings_vbox != null:
		_settings_vbox.add_theme_constant_override("separation", 6)
		_settings_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		# Group toggles into compact 2-column rows
		if shadow_button != null and fps_cap_button != null:
			var row1 := _settings_vbox.get_node_or_null("Row1_Toggles") as HBoxContainer
			if row1 == null:
				row1 = HBoxContainer.new()
				row1.name = "Row1_Toggles"
				row1.add_theme_constant_override("separation", 8)
				_settings_vbox.add_child(row1)
				_settings_vbox.move_child(row1, 0)
				shadow_button.reparent(row1)
				fps_cap_button.reparent(row1)
				shadow_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				fps_cap_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			CozyThemeScript.apply_button(shadow_button, CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 12, 8, 10, 5)
			CozyThemeScript.apply_button(fps_cap_button, CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 12, 8, 10, 5)

		var row_fx := _settings_vbox.get_node_or_null("Row_FXProfile") as HBoxContainer
		if row_fx == null:
			row_fx = HBoxContainer.new()
			row_fx.name = "Row_FXProfile"
			row_fx.add_theme_constant_override("separation", 8)
			_settings_vbox.add_child(row_fx)
			_settings_vbox.move_child(row_fx, 1)
		if _fx_profile_btn == null:
			_fx_profile_btn = Button.new()
			_fx_profile_btn.name = "FxProfileToggle"
			_fx_profile_btn.focus_mode = Control.FOCUS_NONE
			_fx_profile_btn.mouse_filter = Control.MOUSE_FILTER_STOP
			_fx_profile_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_fx_profile_btn.pressed.connect(_on_fx_profile_pressed)
		if _fx_profile_btn.get_parent() == null:
			row_fx.add_child(_fx_profile_btn)
		elif _fx_profile_btn.get_parent() != row_fx:
			_fx_profile_btn.reparent(row_fx)
		_update_fx_profile_button()
		if _ao_mode_btn == null:
			_ao_mode_btn = Button.new()
			_ao_mode_btn.name = "AoModeToggle"
			_ao_mode_btn.focus_mode = Control.FOCUS_NONE
			_ao_mode_btn.mouse_filter = Control.MOUSE_FILTER_STOP
			_ao_mode_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_ao_mode_btn.pressed.connect(_on_ao_mode_pressed)
		if _ao_mode_btn.get_parent() == null:
			row_fx.add_child(_ao_mode_btn)
		elif _ao_mode_btn.get_parent() != row_fx:
			_ao_mode_btn.reparent(row_fx)
		_update_ao_mode_button()
		if _gi_mode_btn == null:
			_gi_mode_btn = Button.new()
			_gi_mode_btn.name = "GiModeToggle"
			_gi_mode_btn.focus_mode = Control.FOCUS_NONE
			_gi_mode_btn.mouse_filter = Control.MOUSE_FILTER_STOP
			_gi_mode_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_gi_mode_btn.pressed.connect(_on_gi_mode_pressed)
		if _gi_mode_btn.get_parent() == null:
			row_fx.add_child(_gi_mode_btn)
		elif _gi_mode_btn.get_parent() != row_fx:
			_gi_mode_btn.reparent(row_fx)
		_update_gi_mode_button()

		if _dyn_res_row == null:
			_dyn_res_row = HBoxContainer.new()
			_dyn_res_row.name = "DynMapResSlider"
			_dyn_res_row.add_theme_constant_override("separation", 8)
			_dyn_res_label = Label.new()
			_dyn_res_label.custom_minimum_size = Vector2(130.0, 0.0)
			CozyThemeScript.apply_font(_dyn_res_label, true, 12, CozyThemeScript.TEXT_CREAM, true)
			_dyn_res_slider = HSlider.new()
			_dyn_res_slider.min_value = 32.0
			_dyn_res_slider.max_value = 256.0
			_dyn_res_slider.step = 32.0
			_dyn_res_slider.value = 128.0
			_dyn_res_slider.custom_minimum_size = Vector2(180.0, 22.0)
			_dyn_res_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_dyn_res_slider.focus_mode = Control.FOCUS_NONE
			CozyThemeScript.apply_slider(_dyn_res_slider)
			_dyn_res_slider.value_changed.connect(_on_dyn_res_changed)
			_dyn_res_row.add_child(_dyn_res_label)
			_dyn_res_row.add_child(_dyn_res_slider)
			_settings_vbox.add_child(_dyn_res_row)
			_settings_vbox.move_child(_dyn_res_row, 2)
		_update_dyn_res_ui()

		if _ao_str_row == null:
			_ao_str_row = HBoxContainer.new()
			_ao_str_row.name = "AoStrengthSlider"
			_ao_str_row.add_theme_constant_override("separation", 8)
			_ao_str_label = Label.new()
			_ao_str_label.custom_minimum_size = Vector2(130.0, 0.0)
			CozyThemeScript.apply_font(_ao_str_label, true, 12, CozyThemeScript.TEXT_CREAM, true)
			_ao_str_slider = HSlider.new()
			_ao_str_slider.min_value = 0.0
			_ao_str_slider.max_value = 2.0
			_ao_str_slider.step = 0.05
			_ao_str_slider.value = 1.0
			_ao_str_slider.custom_minimum_size = Vector2(180.0, 22.0)
			_ao_str_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_ao_str_slider.focus_mode = Control.FOCUS_NONE
			CozyThemeScript.apply_slider(_ao_str_slider)
			_ao_str_slider.value_changed.connect(_on_ao_str_changed)
			_ao_str_row.add_child(_ao_str_label)
			_ao_str_row.add_child(_ao_str_slider)
			_settings_vbox.add_child(_ao_str_row)
			_settings_vbox.move_child(_ao_str_row, 3)
		_update_ao_str_ui()

		if _gi_str_row == null:
			_gi_str_row = HBoxContainer.new()
			_gi_str_row.name = "GiStrengthSlider"
			_gi_str_row.add_theme_constant_override("separation", 8)
			_gi_str_label = Label.new()
			_gi_str_label.custom_minimum_size = Vector2(130.0, 0.0)
			CozyThemeScript.apply_font(_gi_str_label, true, 12, CozyThemeScript.TEXT_CREAM, true)
			_gi_str_slider = HSlider.new()
			_gi_str_slider.min_value = 0.0
			_gi_str_slider.max_value = 3.0
			_gi_str_slider.step = 0.1
			_gi_str_slider.value = 1.0
			_gi_str_slider.custom_minimum_size = Vector2(180.0, 22.0)
			_gi_str_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_gi_str_slider.focus_mode = Control.FOCUS_NONE
			CozyThemeScript.apply_slider(_gi_str_slider)
			_gi_str_slider.value_changed.connect(_on_gi_str_changed)
			_gi_str_row.add_child(_gi_str_label)
			_gi_str_row.add_child(_gi_str_slider)
			_settings_vbox.add_child(_gi_str_row)
			_settings_vbox.move_child(_gi_str_row, 4)
		_update_gi_str_ui()

		if _part_opt_btn == null:
			_part_opt_btn = Button.new()
			_part_opt_btn.name = "ParticleOptToggle"
			_part_opt_btn.focus_mode = Control.FOCUS_NONE
			_part_opt_btn.mouse_filter = Control.MOUSE_FILTER_STOP
			_part_opt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_part_opt_btn.pressed.connect(_on_part_opt_pressed)
			_settings_vbox.add_child(_part_opt_btn)
			_settings_vbox.move_child(_part_opt_btn, 5)
		_update_part_opt_button()

		if _part_rng_row == null:
			_part_rng_row = HBoxContainer.new()
			_part_rng_row.name = "ParticleRangeSlider"
			_part_rng_row.add_theme_constant_override("separation", 8)
			_part_rng_label = Label.new()
			_part_rng_label.custom_minimum_size = Vector2(130.0, 0.0)
			CozyThemeScript.apply_font(_part_rng_label, true, 12, CozyThemeScript.TEXT_CREAM, true)
			_part_rng_slider = HSlider.new()
			_part_rng_slider.min_value = 6.0
			_part_rng_slider.max_value = 24.0
			_part_rng_slider.step = 1.0
			_part_rng_slider.value = 14.0
			_part_rng_slider.custom_minimum_size = Vector2(180.0, 22.0)
			_part_rng_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_part_rng_slider.focus_mode = Control.FOCUS_NONE
			CozyThemeScript.apply_slider(_part_rng_slider)
			_part_rng_slider.value_changed.connect(_on_part_rng_changed)
			_part_rng_row.add_child(_part_rng_label)
			_part_rng_row.add_child(_part_rng_slider)
			_settings_vbox.add_child(_part_rng_row)
			_settings_vbox.move_child(_part_rng_row, 6)
		_update_part_rng_ui()

		if _g_lod1_row == null:
			var r_gl1 := _make_lod_slider_row("GrassLod1Slider", 2.0, 20.0, 0.5, 8.0, _on_g_lod1_changed, 7)
			_g_lod1_row = r_gl1["row"] as HBoxContainer
			_g_lod1_label = r_gl1["label"] as Label
			_g_lod1_slider = r_gl1["slider"] as HSlider
		if _g_lod2_row == null:
			var r_gl2 := _make_lod_slider_row("GrassLod2Slider", 4.0, 22.0, 0.5, 14.0, _on_g_lod2_changed, 8)
			_g_lod2_row = r_gl2["row"] as HBoxContainer
			_g_lod2_label = r_gl2["label"] as Label
			_g_lod2_slider = r_gl2["slider"] as HSlider
		if _t_lod1_row == null:
			var r_tl1 := _make_lod_slider_row("TreeLod1Slider", 6.0, 48.0, 1.0, 18.0, _on_t_lod1_changed, 9)
			_t_lod1_row = r_tl1["row"] as HBoxContainer
			_t_lod1_label = r_tl1["label"] as Label
			_t_lod1_slider = r_tl1["slider"] as HSlider
		if _t_lod2_row == null:
			var r_tl2 := _make_lod_slider_row("TreeLod2Slider", 12.0, 72.0, 1.0, 36.0, _on_t_lod2_changed, 10)
			_t_lod2_row = r_tl2["row"] as HBoxContainer
			_t_lod2_label = r_tl2["label"] as Label
			_t_lod2_slider = r_tl2["slider"] as HSlider
		_update_lod_sliders_ui()

		var row_sh1 := _ensure_settings_row("Row_ShadowMaster", 11)
		if _shadows_enable_btn == null:
			_shadows_enable_btn = _create_settings_btn("ShadowsEnableToggle", _on_shadows_enable_pressed, row_sh1)
		if _shadow_atlas_btn == null:
			_shadow_atlas_btn = _create_settings_btn("ShadowAtlasToggle", _on_shadow_atlas_pressed, row_sh1)

		var row_sh2 := _ensure_settings_row("Row_ShadowDetail", 12)
		if _shadow_splits_btn == null:
			_shadow_splits_btn = _create_settings_btn("ShadowSplitsToggle", _on_shadow_splits_pressed, row_sh2)
		if _shad_filter_btn == null:
			_shad_filter_btn = _create_settings_btn("ShadowFilterToggle", _on_shad_filter_pressed, row_sh2)

		var row_sh3 := _ensure_settings_row("Row_ShadowRange", 13)
		if _shadow_range_btn == null:
			_shadow_range_btn = _create_settings_btn("ShadowRangeToggle", _on_shadow_range_pressed, row_sh3)
		if _moon_light_btn == null:
			_moon_light_btn = _create_settings_btn("MoonLightToggle", _on_moon_light_pressed, row_sh3)

		var row_pbr := _ensure_settings_row("Row_PbrTex", 14)
		if _pbr_atlas_btn == null:
			_pbr_atlas_btn = _create_settings_btn("PbrAtlasToggle", _on_pbr_atlas_pressed, row_pbr)
		if _grass_pbr_btn == null:
			_grass_pbr_btn = _create_settings_btn("GrassPbrToggle", _on_grass_pbr_pressed, row_pbr)

		var row_trees := _ensure_settings_row("Row_FarTrees", 15)
		if _far_trees_btn == null:
			_far_trees_btn = _create_settings_btn("FarTreesToggle", _on_far_trees_pressed, row_trees)
		if _grass_shaded_btn == null:
			_grass_shaded_btn = _create_settings_btn("GrassShadedToggle", _on_grass_shaded_pressed, row_trees)

		var row_leaves := _ensure_settings_row("Row_Leaves3D", 16)
		if _leaves_3d_btn == null:
			_leaves_3d_btn = _create_settings_btn("Leaves3dToggle", _on_leaves_3d_pressed, row_leaves)
		if _dyn_mode_btn == null:
			_dyn_mode_btn = _create_settings_btn("DynLightModeToggle", _on_dyn_mode_pressed, row_leaves)
		_refresh_perf_test_buttons()

		var debug_btn := get_node_or_null("MarginContainer/VBoxContainer/Debug_Button") as Button
		if debug_btn == null:
			debug_btn = _settings_vbox.get_node_or_null("Row2_Actions/Debug_Button") as Button
		if debug_btn != null:
			if _collectable_look_btn == null:
				_collectable_look_btn = Button.new()
				_collectable_look_btn.name = "CollectableLookToggle"
				_collectable_look_btn.focus_mode = Control.FOCUS_NONE
				_collectable_look_btn.mouse_filter = Control.MOUSE_FILTER_STOP
				_collectable_look_btn.pressed.connect(_on_collectable_look_pressed)
			var row2 := _settings_vbox.get_node_or_null("Row2_Actions") as HBoxContainer
			if row2 == null:
				row2 = HBoxContainer.new()
				row2.name = "Row2_Actions"
				row2.add_theme_constant_override("separation", 8)
				_settings_vbox.add_child(row2)
				_settings_vbox.move_child(row2, 2)
			if _collectable_look_btn.get_parent() == null:
				row2.add_child(_collectable_look_btn)
			elif _collectable_look_btn.get_parent() != row2:
				_collectable_look_btn.reparent(row2)
			if debug_btn.get_parent() != row2:
				debug_btn.reparent(row2)
			_collectable_look_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			debug_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			debug_btn.text = "Toggle Performance Stats"
			debug_btn.focus_mode = Control.FOCUS_NONE
			CozyThemeScript.apply_button(_collectable_look_btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.ACCENT_HONEY, 12, 8, 10, 5)
			CozyThemeScript.apply_button(debug_btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 12, 8, 10, 5)

		var row_pipe := _ensure_settings_row("Row_RenderPipeline", 0)
		if _pipeline_btn == null:
			_pipeline_btn = _create_settings_btn("PipelineToggle", _on_pipeline_pressed, row_pipe)
		elif _pipeline_btn.get_parent() != row_pipe:
			_pipeline_btn.reparent(row_pipe)
		_update_pipeline_button()

		for pair in [
			[sensi_label, sensi_slider],
			[sound_label, sound_slider],
			[res_scale_label, res_scale_slider],
			[visibility_label, visibility_slider],
		]:
			var lbl := pair[0] as Label
			var sld := pair[1] as HSlider
			if lbl != null:
				lbl.custom_minimum_size = Vector2(130.0, 0.0)
				CozyThemeScript.apply_font(lbl, true, 12, CozyThemeScript.TEXT_CREAM, true)
			if sld != null:
				sld.custom_minimum_size = Vector2(180.0, 22.0)
				sld.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				sld.focus_mode = Control.FOCUS_NONE
				CozyThemeScript.apply_slider(sld)

		var quit_btn := get_node_or_null("MarginContainer/VBoxContainer/Quit_Button") as Button
		if quit_btn == null:
			quit_btn = _settings_vbox.get_node_or_null("Quit_Button") as Button
		if quit_btn != null:
			quit_btn.text = "Quit Game"
			quit_btn.focus_mode = Control.FOCUS_NONE
			quit_btn.custom_minimum_size = Vector2(160.0, 28.0)
			quit_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			CozyThemeScript.apply_button(quit_btn, Color(0.28, 0.12, 0.11, 0.90), Color(0.84, 0.44, 0.40, 0.62), 12, 8, 12, 5)

		# Wrap settings in a ScrollContainer so small screens never clip or overflow
		if margin != null and not (_settings_vbox.get_parent() is ScrollContainer):
			var settings_scroll := ScrollContainer.new()
			settings_scroll.name = "SettingsScroll"
			settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			margin.add_child(settings_scroll)
			_settings_vbox.reparent(settings_scroll)


func _build_tabs_and_mp() -> void:
	_tab_bar = HBoxContainer.new()
	_tab_bar.name = "TabBar"
	_tab_bar.add_theme_constant_override("separation", 8)
	_tab_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_tab_bar.offset_left = 16.0
	_tab_bar.offset_top = 10.0
	_tab_bar.offset_right = -48.0
	_tab_bar.offset_bottom = 42.0
	add_child(_tab_bar)

	_tab_settings_btn = Button.new()
	_tab_settings_btn.text = "Camp Settings"
	_tab_settings_btn.focus_mode = Control.FOCUS_NONE
	_tab_settings_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_settings_btn.pressed.connect(func() -> void: _select_tab(0))
	_tab_bar.add_child(_tab_settings_btn)

	_tab_mp_btn = Button.new()
	_tab_mp_btn.text = "LAN Co-op (2-6)"
	_tab_mp_btn.focus_mode = Control.FOCUS_NONE
	_tab_mp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_mp_btn.pressed.connect(func() -> void: _select_tab(1))
	_tab_bar.add_child(_tab_mp_btn)

	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin != null:
		_mp_scroll = ScrollContainer.new()
		_mp_scroll.name = "MultiplayerScroll"
		_mp_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_mp_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_mp_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_mp_scroll.visible = false
		margin.add_child(_mp_scroll)

		_mp_ui = CozyMultiplayerUIScript.new()
		_mp_ui.name = "CozyMultiplayerUI"
		_mp_scroll.add_child(_mp_ui)


func _select_tab(idx: int) -> void:
	_active_tab = clampi(idx, 0, 1)
	var settings_scroll := get_node_or_null("MarginContainer/SettingsScroll") as Control
	if settings_scroll != null:
		settings_scroll.visible = (_active_tab == 0)
	elif _settings_vbox != null:
		_settings_vbox.visible = (_active_tab == 0)
	if _mp_scroll != null:
		_mp_scroll.visible = (_active_tab == 1)

	if _tab_settings_btn != null:
		var sel0 := _active_tab == 0
		CozyThemeScript.apply_button(
			_tab_settings_btn,
			Color(0.24, 0.21, 0.13, 0.96) if sel0 else CozyThemeScript.BG_SUBPANEL,
			CozyThemeScript.ACCENT_HONEY if sel0 else CozyThemeScript.BORDER_WARM,
			13, 10, 10, 5
		)
	if _tab_mp_btn != null:
		var sel1 := _active_tab == 1
		CozyThemeScript.apply_button(
			_tab_mp_btn,
			Color(0.16, 0.24, 0.17, 0.96) if sel1 else CozyThemeScript.BG_SUBPANEL,
			CozyThemeScript.ACCENT_PINE if sel1 else CozyThemeScript.BORDER_WARM,
			13, 10, 10, 5
		)

	if _mp_ui != null and _mp_ui.has_method("set_tab_active"):
		_mp_ui.call("set_tab_active", visible and _active_tab == 1)


func open_settings(tab_idx: int = -1) -> void:
	if tab_idx >= 0:
		_active_tab = clampi(tab_idx, 0, 1)
	if _dev_console == null or not is_instance_valid(_dev_console):
		_dev_console = get_tree().root.find_child("DevConsole", true, false) as Control
	if _dev_console != null and _dev_console.has_method("close_console"):
		_dev_console.call("close_console")
	visible = true
	_select_tab(_active_tab)
	refresh_labels()


func close_settings() -> void:
	visible = false


func _on_visibility_changed() -> void:
	var vp := get_viewport()
	if not visible and vp != null:
		vp.gui_release_focus()
	if _mp_ui != null and _mp_ui.has_method("set_tab_active"):
		_mp_ui.call("set_tab_active", visible and _active_tab == 1)

	var lp := _get_local_player()
	if lp != null and lp.has_method("set_chat_open"):
		var console_open := false
		if get_tree() != null:
			console_open = bool(get_tree().get_meta("dev_console_open", false))
		if visible:
			lp.call("set_chat_open", true)
		elif not console_open:
			lp.call("set_chat_open", false)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_settings()
		get_viewport().set_input_as_handled()


func _upgrade_legacy_hud_labels() -> void:
	var objective := (get_node_or_null("../../TextOverlay/Objective") if get_node_or_null("../../TextOverlay/Objective") else get_node_or_null("../../Objective")) as Label
	if objective != null:
		objective.mouse_filter = Control.MOUSE_FILTER_IGNORE
		objective.remove_theme_stylebox_override("normal")
		CozyThemeScript.apply_font(objective, true, 21, CozyThemeScript.TEXT_CREAM, true)
		objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		objective.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


func _setup_touch_buttons() -> void:
	var gear_btn := get_node_or_null("../../Settings/SettingsButton") as TouchScreenButton
	if gear_btn != null:
		gear_btn.texture_normal = CozyThemeScript.bake_touch_icon("gear")
		gear_btn.modulate = Color.WHITE

	_flash_btn = get_node_or_null("../../FlashlightToggle/FlashlightToggleButton") as TouchScreenButton
	if _flash_btn != null:
		_flash_btn.texture_normal = CozyThemeScript.bake_touch_icon("hand")
		_flash_btn.modulate = Color.WHITE
		_flash_badge = _attach_touch_badge(_flash_btn, "USE")

	_sprint_btn = get_node_or_null("../../SprintToggle/SprintToggleButton") as TouchScreenButton
	if _sprint_btn != null:
		_sprint_btn.texture_normal = CozyThemeScript.bake_touch_icon("sprint")
		_sprint_btn.modulate = Color.WHITE
		_sprint_badge = _attach_touch_badge(_sprint_btn, "WALK")

	_crouch_btn = get_node_or_null("../../CrouchToggle/CrouchToggleButton") as TouchScreenButton
	if _crouch_btn != null:
		_crouch_btn.texture_normal = CozyThemeScript.bake_touch_icon("crouch")
		_crouch_btn.modulate = Color.WHITE
		_crouch_badge = _attach_touch_badge(_crouch_btn, "STAND")
		if not _crouch_btn.released.is_connected(_on_crouch_toggle_button_released):
			_crouch_btn.released.connect(_on_crouch_toggle_button_released)

	_joy_ctrl = get_node_or_null("../../Joystick/Virtual Joystick") as Control
	if _joy_ctrl == null and get_tree() != null and get_tree().root != null:
		_joy_ctrl = get_tree().root.find_child("Virtual Joystick", true, false) as Control

	_jump_btn = get_node_or_null("../../Jump/JumpButton") as TouchScreenButton
	if _jump_btn != null:
		_jump_btn.texture_normal = CozyThemeScript.bake_touch_icon("jump")
		_jump_btn.modulate = Color.WHITE
		_jump_badge = _attach_touch_badge(_jump_btn, "JUMP")

	var close_btn := get_node_or_null("CloseSettings") as TextureButton
	if close_btn != null:
		close_btn.texture_normal = CozyThemeScript.bake_touch_icon("close")

	_sync_action_visuals()


func _attach_touch_badge(btn: TouchScreenButton, initial_text: String) -> Label:
	var lbl := Label.new()
	lbl.text = initial_text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	CozyThemeScript.apply_font(lbl, true, 10, CozyThemeScript.TEXT_MUTED, false)
	lbl.z_index = 10
	lbl.z_as_relative = false
	var bsize := btn.texture_normal.get_size() * btn.scale if btn.texture_normal != null else Vector2(86.0, 86.0)
	lbl.custom_minimum_size = Vector2(52.0, 15.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var text_overlay := get_node_or_null("../../TextOverlay") as Control
	if text_overlay == null and get_tree() != null and get_tree().root != null:
		text_overlay = get_tree().root.find_child("TextOverlay", true, false) as Control

	if text_overlay != null:
		text_overlay.add_child(lbl)
		lbl.global_position = btn.global_position + Vector2(bsize.x * 0.5 - 26.0, bsize.y + 1.0)
	else:
		lbl.position = btn.position + Vector2(bsize.x * 0.5 - 26.0, bsize.y + 1.0)
		btn.get_parent().add_child(lbl)
	return lbl


func _process(delta: float) -> void:
	_ui_poll_accum += delta
	if _ui_poll_accum < 0.08:
		return
	_ui_poll_accum = 0.0
	_sync_action_visuals()


func _sync_action_visuals() -> void:
	var lp := _get_local_player()
	if (_joy_ctrl == null or not is_instance_valid(_joy_ctrl)) and get_tree() != null and get_tree().root != null:
		_joy_ctrl = get_tree().root.find_child("Virtual Joystick", true, false) as Control

	if _sprint_btn != null:
		var joy_sp: bool = _joy_ctrl != null and bool(_joy_ctrl.get("is_sprinting"))
		var p_sp: bool = lp != null and is_instance_valid(lp) and bool(lp.get("is_currently_sprinting"))
		var sprint_on: int = 1 if (Input.is_action_pressed("sprint") or joy_sp or p_sp) else 0
		if sprint_on != _last_sprint_ui:
			_last_sprint_ui = sprint_on
			_sprint_btn.modulate = Color(1.0, 0.88, 0.42, 0.98) if sprint_on == 1 else Color.WHITE
			if _sprint_badge != null:
				_sprint_badge.text = "SPRINT" if sprint_on == 1 else "WALK"
				_sprint_badge.add_theme_color_override("font_color", CozyThemeScript.ACCENT_HONEY if sprint_on == 1 else CozyThemeScript.TEXT_MUTED)

	if _flash_btn != null and lp != null and is_instance_valid(lp):
		_flash_btn.modulate = Color.WHITE
		if _flash_badge != null and _flash_badge.text != "USE":
			_flash_badge.text = "USE"
			_flash_badge.add_theme_color_override("font_color", CozyThemeScript.TEXT_CREAM)

	var sw_on: int = 1 if (lp != null and is_instance_valid(lp) and bool(lp.get("is_swimming"))) else 0
	if _crouch_btn != null and lp != null and is_instance_valid(lp):
		if sw_on == 1:
			var diving: int = 1 if (bool(lp.get("_touch_dive_held")) or Input.is_action_pressed("crouch") or Input.is_key_pressed(KEY_C)) else 0
			if _last_dive_ui != diving or _last_crouch_ui != 2:
				_last_dive_ui = diving
				_last_crouch_ui = 2
				_crouch_btn.modulate = Color(0.48, 0.90, 1.0, 0.98) if diving == 1 else Color.WHITE
				if _crouch_badge != null:
					_crouch_badge.text = "DIVING" if diving == 1 else "DIVE"
					_crouch_badge.add_theme_color_override("font_color", CozyThemeScript.ACCENT_WATER)
		else:
			_last_dive_ui = -1
			var cr_on: int = 1 if bool(lp.get("is_crouching")) else 0
			if cr_on != _last_crouch_ui:
				_last_crouch_ui = cr_on
				_crouch_btn.modulate = Color(0.68, 0.92, 0.68, 0.98) if cr_on == 1 else Color.WHITE
				if _crouch_badge != null:
					_crouch_badge.text = "CROUCH" if cr_on == 1 else "STAND"
					_crouch_badge.add_theme_color_override("font_color", CozyThemeScript.ACCENT_PINE if cr_on == 1 else CozyThemeScript.TEXT_MUTED)

	if _jump_badge != null and lp != null and is_instance_valid(lp):
		if sw_on != _last_swim_ui:
			_last_swim_ui = sw_on
			_jump_badge.text = "RISE" if sw_on == 1 else "JUMP"
			_jump_badge.add_theme_color_override("font_color", CozyThemeScript.ACCENT_WATER if sw_on == 1 else CozyThemeScript.TEXT_MUTED)


func _get_effective_fps_cap() -> int:
	if get_tree() != null and bool(get_tree().get_meta("_window_unfocused", false)):
		var saved := int(get_tree().get_meta("_focused_max_fps", FPS_PRESETS[4]))
		return saved if saved >= 0 else FPS_PRESETS[4]
	return Engine.max_fps if Engine.max_fps >= 0 else FPS_PRESETS[_fps_preset_idx]


func refresh_labels() -> void:
	if shadow_button != null and time_manager != null and time_manager.has_method("get_graphics_preset_name"):
		var pname: String = str(time_manager.call("get_graphics_preset_name"))
		shadow_button.text = "Shadows: Potato (Off)" if pname == "Potato" else ("Quality Preset: %s" % pname)
	if fps_cap_button != null:
		_sync_fps_preset_index()
		var cap: int = _get_effective_fps_cap()
		fps_cap_button.text = "FPS Cap: Off (Unlimited)" if cap == 0 else ("FPS Cap: %d" % cap)
	if res_scale_slider != null and is_instance_valid(res_scale_slider):
		var cur_res := get_viewport().scaling_3d_scale
		if absf(res_scale_slider.value - cur_res) > 0.005:
			res_scale_slider.set_value_no_signal(cur_res)
		_update_res_label(cur_res)
	if visibility_slider != null and time_manager != null and time_manager.has_method("get_visibility_distance_scale"):
		var vis_s := clampf(float(time_manager.call("get_visibility_distance_scale")), visibility_slider.min_value, visibility_slider.max_value)
		if absf(visibility_slider.value - vis_s) > 0.005:
			visibility_slider.set_value_no_signal(vis_s)
		_update_visibility_label(vis_s)
	if _collectable_look_btn != null and time_manager != null and time_manager.has_method("get_collectable_highlight_label"):
		_collectable_look_btn.text = "Collectable Look: %s" % str(time_manager.call("get_collectable_highlight_label"))
	_update_pipeline_button()
	_update_fx_profile_button()
	_update_ao_mode_button()
	_update_gi_mode_button()
	_update_dyn_res_ui()
	_update_ao_str_ui()
	_update_gi_str_ui()
	_update_part_opt_button()
	_update_part_rng_ui()
	_update_lod_sliders_ui()
	_refresh_perf_test_buttons()


## Called dynamically by AutoQuality when the automatic governor adapts resolution scale
func set_res_scale_from_auto(scale: float) -> void:
	if res_scale_slider != null and is_instance_valid(res_scale_slider):
		res_scale_slider.set_value_no_signal(scale)
	_update_res_label(scale)


func _sync_fps_preset_index() -> void:
	var cur := _get_effective_fps_cap()
	var best_idx := 4
	var best_diff := 999999
	for i in FPS_PRESETS.size():
		var diff := absi(cur - FPS_PRESETS[i])
		if diff < best_diff:
			best_diff = diff
			best_idx = i
	_fps_preset_idx = best_idx


func _on_res_scale_changed(value: float) -> void:
	get_viewport().scaling_3d_scale = value
	_update_res_label(value)
	# Notify AutoQuality so it doesn't fight the user's manual choice
	var aq := get_node_or_null("/root/AutoQuality")
	if aq != null and aq.has_method(&"notify_user_res_change"):
		aq.call(&"notify_user_res_change", value)


func _update_res_label(value: float) -> void:
	res_scale_label.text = "Resolution: %d%%" % int(round(value * 100.0))


func _on_visibility_scale_changed(value: float) -> void:
	if time_manager != null and time_manager.has_method("set_visibility_distance_scale"):
		time_manager.call("set_visibility_distance_scale", value)
	elif time_manager != null:
		time_manager.set("fog_distance_scale", value)
	_update_visibility_label(value)


func _update_visibility_label(value: float) -> void:
	if visibility_label != null:
		visibility_label.text = "Visibility: %d%%" % int(round(value * 100.0))


func _on_sensi_changed(value: float) -> void:
	var lp := _get_local_player()
	if lp != null:
		lp.set("MOUSE_SENSITIVITY", value / 10.0)
	_update_sensi_label(value)


func _update_sensi_label(value: float) -> void:
	sensi_label.text = "Sensitivity: %d%%" % int(round(value * 1000.0))


func _on_sound_changed(value: float) -> void:
	var bus_idx: int = 0
	if value <= 0.001:
		AudioServer.set_bus_mute(bus_idx, true)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(value))
	_update_sound_label(value)


func _update_sound_label(value: float) -> void:
	sound_label.text = "Sound: %d%%" % int(round(value * 100.0))


func _on_settings_button_pressed() -> void:
	if visible:
		close_settings()
	else:
		open_settings()


func _on_flashlight_toggle_button_pressed() -> void:
	var lp := _get_local_player()
	if lp != null and lp.has_method("use_active_tool"):
		lp.call("use_active_tool")
	elif lp != null and lp.has_method("toggleFlashlight"):
		lp.call("toggleFlashlight")
	_sync_action_visuals()


func _on_crouch_toggle_button_pressed() -> void:
	var lp := _get_local_player()
	if lp != null and is_instance_valid(lp):
		if bool(lp.get("is_swimming")) and lp.has_method("set_touch_dive"):
			lp.call("set_touch_dive", true)
		elif lp.has_method("toggleCrouch"):
			lp.call("toggleCrouch")
	_sync_action_visuals()


func _on_crouch_toggle_button_released() -> void:
	var lp := _get_local_player()
	if lp != null and is_instance_valid(lp) and lp.has_method("set_touch_dive"):
		lp.call("set_touch_dive", false)
	_sync_action_visuals()


func _on_shadow_toggle_touch_pressed() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_shadow_toggle_msec < 40:
		return
	_last_shadow_toggle_msec = now
	if time_manager != null and time_manager.has_method("cycle_graphics_preset"):
		time_manager.call("cycle_graphics_preset")
	elif time_manager != null and time_manager.has_method("toggleShadowSettings"):
		time_manager.call("toggleShadowSettings")
	refresh_labels()
	# Notify AutoQuality so it respects the manual preset choice
	var aq := get_node_or_null("/root/AutoQuality")
	if aq != null and time_manager != null and aq.has_method(&"notify_user_preset_change"):
		aq.call(&"notify_user_preset_change", int(time_manager.call(&"get_graphics_preset")))


func _on_fps_cap_toggle_touch_pressed() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_fps_toggle_msec < 40:
		return
	_last_fps_toggle_msec = now
	_fps_preset_idx = (_fps_preset_idx + 1) % FPS_PRESETS.size()
	var next_cap := FPS_PRESETS[_fps_preset_idx]
	if get_tree() != null:
		get_tree().set_meta("_focused_max_fps", next_cap)
	if get_tree() == null or not bool(get_tree().get_meta("_window_unfocused", false)):
		Engine.max_fps = next_cap
	refresh_labels()


func _on_close_settings_pressed() -> void:
	close_settings()


func _on_quit_button_pressed() -> void:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.has_method("leave_session"):
		net_mgr.call("leave_session", "")
	get_tree().quit()


func _on_debug_button_pressed() -> void:
	var fps_c := get_node_or_null("/root/FpsCounter")
	if fps_c and fps_c.has_method("toggleStatsDisplay"):
		fps_c.call("toggleStatsDisplay")


func _on_collectable_look_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_collectable_highlight_mode"):
		time_manager.call("cycle_collectable_highlight_mode")
	refresh_labels()
	if _dev_console != null and is_instance_valid(_dev_console) and _dev_console.has_method("sync_highlight_chip"):
		_dev_console.call("sync_highlight_chip")


func _on_pipeline_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_render_pipeline"):
		time_manager.call("toggle_render_pipeline")
	refresh_labels()


func _update_pipeline_button() -> void:
	if _pipeline_btn == null:
		return
	var is_trixel: bool = false
	var lbl: String = "Pipeline: Classic PBR"
	if time_manager != null:
		if time_manager.has_method("is_trixel_pipeline"):
			is_trixel = bool(time_manager.call("is_trixel_pipeline"))
		if time_manager.has_method("get_render_pipeline_label"):
			lbl = str(time_manager.call("get_render_pipeline_label"))
	_pipeline_btn.text = lbl
	_style_toggle_btn(_pipeline_btn, is_trixel)


func _on_fx_profile_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_effects_profile"):
		time_manager.call("toggle_effects_profile")
	_update_fx_profile_button()


func _update_fx_profile_button() -> void:
	if _fx_profile_btn == null:
		return
	var is_fast: bool = false
	if time_manager != null and time_manager.has_method("is_effects_profile_fast"):
		is_fast = bool(time_manager.call("is_effects_profile_fast"))
	if is_fast:
		_fx_profile_btn.text = "Shader FX: Fast (High FPS)"
		CozyThemeScript.apply_button(_fx_profile_btn, Color(0.16, 0.28, 0.18, 0.92), Color(0.48, 0.92, 0.55, 0.85), 12, 8, 10, 5)
	else:
		_fx_profile_btn.text = "Shader FX: Full (AAA Engine)"
		CozyThemeScript.apply_button(_fx_profile_btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.ACCENT_HONEY, 12, 8, 10, 5)


func _on_ao_mode_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_dynamic_ao"):
		time_manager.call("toggle_dynamic_ao")
	_update_ao_mode_button()


func _update_ao_mode_button() -> void:
	if _ao_mode_btn == null:
		return
	var is_dyn: bool = true
	if time_manager != null and time_manager.has_method("is_dynamic_ao_enabled"):
		is_dyn = bool(time_manager.call("is_dynamic_ao_enabled"))
	if is_dyn:
		_ao_mode_btn.text = "AO: Dynamic (Realtime)"
		CozyThemeScript.apply_button(_ao_mode_btn, Color(0.16, 0.28, 0.18, 0.92), Color(0.48, 0.92, 0.55, 0.85), 12, 8, 10, 5)
	else:
		_ao_mode_btn.text = "AO: Baked (Classic)"
		CozyThemeScript.apply_button(_ao_mode_btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.ACCENT_HONEY, 12, 8, 10, 5)


func _on_gi_mode_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_dynamic_gi"):
		time_manager.call("toggle_dynamic_gi")
	_update_gi_mode_button()


func _update_gi_mode_button() -> void:
	if _gi_mode_btn == null:
		return
	var is_gi: bool = true
	if time_manager != null and time_manager.has_method("is_dynamic_gi_enabled"):
		is_gi = bool(time_manager.call("is_dynamic_gi_enabled"))
	if is_gi:
		_gi_mode_btn.text = "GI: Dynamic (On)"
		CozyThemeScript.apply_button(_gi_mode_btn, Color(0.16, 0.28, 0.18, 0.92), Color(0.48, 0.92, 0.55, 0.85), 12, 8, 10, 5)
	else:
		_gi_mode_btn.text = "GI: Off"
		CozyThemeScript.apply_button(_gi_mode_btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.ACCENT_HONEY, 12, 8, 10, 5)


func _on_dyn_res_changed(val: float) -> void:
	var sz: int = int(val)
	if time_manager != null and time_manager.has_method("set_dynamic_map_size"):
		time_manager.call("set_dynamic_map_size", sz)
	if _dyn_res_label != null:
		_dyn_res_label.text = "Dyn Map: %dx%d" % [sz, sz]


func _update_dyn_res_ui() -> void:
	var sz: int = 64
	if time_manager != null and time_manager.has_method("get_dynamic_map_size"):
		sz = int(time_manager.call("get_dynamic_map_size"))
	if _dyn_res_slider != null and int(_dyn_res_slider.value) != sz:
		_dyn_res_slider.set_value_no_signal(float(sz))
	if _dyn_res_label != null:
		_dyn_res_label.text = "Dyn Map: %dx%d" % [sz, sz]


func _on_ao_str_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_ao_strength_scale"):
		time_manager.call("set_ao_strength_scale", val)
	if _ao_str_label != null:
		_ao_str_label.text = "AO Strength: %.2fx" % val


func _update_ao_str_ui() -> void:
	var val: float = 1.0
	if time_manager != null and time_manager.has_method("get_ao_strength_scale"):
		val = float(time_manager.call("get_ao_strength_scale"))
	if _ao_str_slider != null and not is_equal_approx(_ao_str_slider.value, val):
		_ao_str_slider.set_value_no_signal(val)
	if _ao_str_label != null:
		_ao_str_label.text = "AO Strength: %.2fx" % val


func _on_gi_str_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_gi_strength_scale"):
		time_manager.call("set_gi_strength_scale", val)
	if _gi_str_label != null:
		_gi_str_label.text = "GI Strength: %.1fx" % val


func _update_gi_str_ui() -> void:
	var val: float = 1.0
	if time_manager != null and time_manager.has_method("get_gi_strength_scale"):
		val = float(time_manager.call("get_gi_strength_scale"))
	if _gi_str_slider != null and not is_equal_approx(_gi_str_slider.value, val):
		_gi_str_slider.set_value_no_signal(val)
	if _gi_str_label != null:
		_gi_str_label.text = "GI Strength: %.1fx" % val


func _on_part_opt_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_particle_opt_enabled"):
		time_manager.call("toggle_particle_opt_enabled")
	_update_part_opt_button()


func _update_part_opt_button() -> void:
	if _part_opt_btn == null:
		return
	var is_opt: bool = true
	if time_manager != null and time_manager.has_method("is_particle_opt_enabled"):
		is_opt = bool(time_manager.call("is_particle_opt_enabled"))
	if is_opt:
		_part_opt_btn.text = "Overdraw Opt: New (Beams/Firefly)"
		CozyThemeScript.apply_button(_part_opt_btn, Color(0.16, 0.28, 0.18, 0.92), Color(0.48, 0.92, 0.55, 0.85), 12, 8, 10, 5)
	else:
		_part_opt_btn.text = "Overdraw Opt: Legacy"
		CozyThemeScript.apply_button(_part_opt_btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.ACCENT_HONEY, 12, 8, 10, 5)


func _on_part_rng_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_particle_draw_range"):
		time_manager.call("set_particle_draw_range", val)
	if _part_rng_label != null:
		_part_rng_label.text = "Particle Range: %dm" % int(roundf(val))


func _update_part_rng_ui() -> void:
	var val: float = 14.0
	if time_manager != null and time_manager.has_method("get_particle_draw_range"):
		val = float(time_manager.call("get_particle_draw_range"))
	if _part_rng_slider != null and not is_equal_approx(_part_rng_slider.value, val):
		_part_rng_slider.set_value_no_signal(val)
	if _part_rng_label != null:
		_part_rng_label.text = "Particle Range: %dm" % int(roundf(val))


func _make_lod_slider_row(row_name: String, min_v: float, max_v: float, step_v: float, init_v: float, cb: Callable, child_idx: int) -> Dictionary:
	var row := HBoxContainer.new()
	row.name = row_name
	row.add_theme_constant_override("separation", 8)
	var lbl := Label.new()
	lbl.custom_minimum_size = Vector2(130.0, 0.0)
	CozyThemeScript.apply_font(lbl, true, 12, CozyThemeScript.TEXT_CREAM, true)
	var sld := HSlider.new()
	sld.min_value = min_v
	sld.max_value = max_v
	sld.step = step_v
	sld.value = init_v
	sld.custom_minimum_size = Vector2(180.0, 22.0)
	sld.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sld.focus_mode = Control.FOCUS_NONE
	CozyThemeScript.apply_slider(sld)
	sld.value_changed.connect(cb)
	row.add_child(lbl)
	row.add_child(sld)
	_settings_vbox.add_child(row)
	_settings_vbox.move_child(row, mini(child_idx, _settings_vbox.get_child_count() - 1))
	return {"row": row, "label": lbl, "slider": sld}


func _on_g_lod1_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_grass_lod1_start"):
		time_manager.call("set_grass_lod1_start", val)
	_update_lod_sliders_ui()


func _on_g_lod2_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_grass_lod2_start"):
		time_manager.call("set_grass_lod2_start", val)
	_update_lod_sliders_ui()


func _on_t_lod1_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_tree_lod1_start"):
		time_manager.call("set_tree_lod1_start", val)
	_update_lod_sliders_ui()


func _on_t_lod2_changed(val: float) -> void:
	if time_manager != null and time_manager.has_method("set_tree_lod2_start"):
		time_manager.call("set_tree_lod2_start", val)
	_update_lod_sliders_ui()


func _update_lod_sliders_ui() -> void:
	var g1: float = 8.0
	var g2: float = 14.0
	var t1: float = 18.0
	var t2: float = 36.0
	if time_manager != null:
		if time_manager.has_method("get_grass_lod1_start"):
			g1 = float(time_manager.call("get_grass_lod1_start"))
		if time_manager.has_method("get_grass_lod2_start"):
			g2 = float(time_manager.call("get_grass_lod2_start"))
		if time_manager.has_method("get_tree_lod1_start"):
			t1 = float(time_manager.call("get_tree_lod1_start"))
		if time_manager.has_method("get_tree_lod2_start"):
			t2 = float(time_manager.call("get_tree_lod2_start"))
	if _g_lod1_slider != null and not is_equal_approx(_g_lod1_slider.value, g1):
		_g_lod1_slider.set_value_no_signal(g1)
	if _g_lod1_label != null:
		_g_lod1_label.text = "Grass LOD1: %.1fm" % g1
	if _g_lod2_slider != null and not is_equal_approx(_g_lod2_slider.value, g2):
		_g_lod2_slider.set_value_no_signal(g2)
	if _g_lod2_label != null:
		_g_lod2_label.text = "Grass LOD2: %.1fm" % g2
	if _t_lod1_slider != null and not is_equal_approx(_t_lod1_slider.value, t1):
		_t_lod1_slider.set_value_no_signal(t1)
	if _t_lod1_label != null:
		_t_lod1_label.text = "Tree LOD1: %dm" % int(roundf(t1))
	if _t_lod2_slider != null and not is_equal_approx(_t_lod2_slider.value, t2):
		_t_lod2_slider.set_value_no_signal(t2)
	if _t_lod2_label != null:
		_t_lod2_label.text = "Tree LOD2: %dm" % int(roundf(t2))


func _ensure_settings_row(row_name: String, child_idx: int) -> HBoxContainer:
	var row := _settings_vbox.get_node_or_null(row_name) as HBoxContainer
	if row == null:
		row = HBoxContainer.new()
		row.name = row_name
		row.add_theme_constant_override("separation", 8)
		_settings_vbox.add_child(row)
	_settings_vbox.move_child(row, mini(child_idx, _settings_vbox.get_child_count() - 1))
	return row


func _create_settings_btn(btn_name: String, handler: Callable, row: HBoxContainer) -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(handler)
	row.add_child(btn)
	return btn


func _style_toggle_btn(btn: Button, active_green: bool) -> void:
	if active_green:
		CozyThemeScript.apply_button(btn, Color(0.16, 0.28, 0.18, 0.92), Color(0.48, 0.92, 0.55, 0.85), 12, 8, 10, 5)
	else:
		CozyThemeScript.apply_button(btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.ACCENT_HONEY, 12, 8, 10, 5)


func _refresh_perf_test_buttons() -> void:
	_update_tm_bool_btn(_shadows_enable_btn, &"is_shadows_enabled", "Shadows: ON", "Shadows: OFF", true)
	if _shadow_atlas_btn != null:
		var atlas: int = 1024
		if time_manager != null and time_manager.has_method("get_shadow_atlas_size"):
			atlas = int(time_manager.call("get_shadow_atlas_size"))
		_shadow_atlas_btn.text = "Shadow Atlas: %d" % atlas
		_style_toggle_btn(_shadow_atlas_btn, atlas <= 512)
	_update_tm_bool_btn(_shadow_splits_btn, &"is_shadow_2splits", "Splits: 2-Split", "Splits: 1-Split (Fast)", false)
	if _shad_filter_btn != null:
		var f_lbl := "Filter: Soft Low"
		if time_manager != null and time_manager.has_method("get_shadow_filter_label"):
			f_lbl = str(time_manager.call("get_shadow_filter_label"))
		_shad_filter_btn.text = f_lbl
		_style_toggle_btn(_shad_filter_btn, f_lbl.contains("Hard"))
	if _shadow_range_btn != null:
		var rng_m: float = 24.0
		if time_manager != null and time_manager.has_method("get_shadow_range"):
			rng_m = float(time_manager.call("get_shadow_range"))
		_shadow_range_btn.text = "Shadow Range: %dm" % int(roundf(rng_m))
		_style_toggle_btn(_shadow_range_btn, rng_m <= 18.0)
	_update_tm_bool_btn(_moon_light_btn, &"is_night_moon_light_enabled", "Night Moon: ON", "Night Moon: Off (Fast)", true)
	if _pbr_atlas_btn != null:
		var p_lbl := "PBR Atlas: Full 2048"
		if time_manager != null and time_manager.has_method("get_pbr_atlas_mode_label"):
			p_lbl = str(time_manager.call("get_pbr_atlas_mode_label"))
		_pbr_atlas_btn.text = p_lbl
		_style_toggle_btn(_pbr_atlas_btn, p_lbl.contains("512") or p_lbl.contains("Off"))
	if _grass_pbr_btn != null:
		var g_lbl := "Grass PBR: Full"
		if time_manager != null and time_manager.has_method("get_grass_pbr_mode_label"):
			g_lbl = str(time_manager.call("get_grass_pbr_mode_label"))
		_grass_pbr_btn.text = g_lbl
		_style_toggle_btn(_grass_pbr_btn, g_lbl.contains("<10m") or g_lbl.contains("Off"))
	_update_tm_bool_btn(_far_trees_btn, &"is_tree_far_vertex_opt", "Far Trees: Vertex Opt", "Far Trees: Full", true)
	_update_tm_bool_btn(_grass_shaded_btn, &"is_grass_shaded_enabled", "Grass: Shaded (Shadows)", "Grass: Unshaded (Fast)", true)
	_update_tm_bool_btn(_leaves_3d_btn, &"is_leaves_3d_enabled", "Leaves 3D: ON", "Leaves 3D: Off (Fast)", true)
	if _dyn_mode_btn != null:
		var dm_lbl := "Dyn Light: Cascaded 64"
		var dm_idx := 1
		if time_manager != null:
			if time_manager.has_method("get_dyn_light_mode_label"):
				dm_lbl = str(time_manager.call("get_dyn_light_mode_label"))
			if time_manager.has_method("get_dyn_light_mode"):
				dm_idx = int(time_manager.call("get_dyn_light_mode"))
		_dyn_mode_btn.text = dm_lbl
		_style_toggle_btn(_dyn_mode_btn, dm_idx == 2)


func _update_tm_bool_btn(btn: Button, query_method: StringName, text_true: String, text_false: String, green_when_true: bool) -> void:
	if btn == null:
		return
	var val: bool = true
	if time_manager != null and time_manager.has_method(query_method):
		val = bool(time_manager.call(query_method))
	btn.text = text_true if val else text_false
	_style_toggle_btn(btn, val if green_when_true else (not val))


func _on_shadows_enable_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_shadows_enabled"):
		time_manager.call("toggle_shadows_enabled")
	refresh_labels()


func _on_shadow_atlas_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_shadow_atlas_size"):
		time_manager.call("cycle_shadow_atlas_size")
	_refresh_perf_test_buttons()


func _on_shadow_splits_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_shadow_splits"):
		time_manager.call("toggle_shadow_splits")
	_refresh_perf_test_buttons()


func _on_shad_filter_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_shadow_filter_quality"):
		time_manager.call("cycle_shadow_filter_quality")
	_refresh_perf_test_buttons()


func _on_shadow_range_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_shadow_range"):
		time_manager.call("cycle_shadow_range")
	_refresh_perf_test_buttons()


func _on_moon_light_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_night_moon_light"):
		time_manager.call("toggle_night_moon_light")
	_refresh_perf_test_buttons()


func _on_pbr_atlas_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_pbr_atlas_mode"):
		time_manager.call("cycle_pbr_atlas_mode")
	_refresh_perf_test_buttons()


func _on_grass_pbr_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_grass_pbr_mode"):
		time_manager.call("cycle_grass_pbr_mode")
	_refresh_perf_test_buttons()


func _on_far_trees_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_tree_far_vertex_opt"):
		time_manager.call("toggle_tree_far_vertex_opt")
	_refresh_perf_test_buttons()


func _on_grass_shaded_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_grass_shaded"):
		time_manager.call("toggle_grass_shaded")
	_refresh_perf_test_buttons()


func _on_leaves_3d_pressed() -> void:
	if time_manager != null and time_manager.has_method("toggle_leaves_3d"):
		time_manager.call("toggle_leaves_3d")
	_refresh_perf_test_buttons()


func _on_dyn_mode_pressed() -> void:
	if time_manager != null and time_manager.has_method("cycle_dyn_light_mode"):
		time_manager.call("cycle_dyn_light_mode")
	_refresh_perf_test_buttons()


func _on_jump_button_pressed() -> void:
	Input.action_press("ui_accept")
	Input.action_release("ui_accept")


func _on_sprint_toggle_button_pressed() -> void:
	if _joy_ctrl != null and is_instance_valid(_joy_ctrl) and bool(_joy_ctrl.get("is_sprint_locked")):
		if _joy_ctrl.has_method("cancel_sprint_lock"):
			_joy_ctrl.call("cancel_sprint_lock")
		if Input.is_action_pressed("sprint"):
			Input.action_release("sprint")
		_sync_action_visuals()
		return
	if Input.is_action_pressed("sprint"):
		Input.action_release("sprint")
	else:
		Input.action_press("sprint")
	_sync_action_visuals()
