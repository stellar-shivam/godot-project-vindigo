extends Control
class_name SurvivalHUD
## Cozy floating woodland survival pills (no heavy dark backdrop box):
## [Heart HP]  [Split Hunger: 50% Food | 50% Water]  [Reactive Warmth] + Slim Stamina Ribbon
## plus contextual "Sip Water (G)" and status hint pills above.

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")

const HEALTH_BAR_W := 86.0
const HUNGER_BAR_W := 96.0
const BAR_H := 13.0


## Lightweight atlas-backed progress bar: pure NinePatchRect from ui_master_atlas (zero shaders, zero batch flushes).
class AtlasBar extends Control:
	var ratio: float = 1.0
	var fill_color: Color = Color.WHITE
	var is_danger: bool = false
	var alpha_mul: float = 1.0
	var fill_region_key: String = "bar_fill_health"

	var _track: NinePatchRect = null
	var _fill: NinePatchRect = null

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		var atlas := CozyThemeScript.get_master_atlas()
		_track = NinePatchRect.new()
		_track.mouse_filter = MOUSE_FILTER_IGNORE
		_track.texture = atlas
		_track.region_rect = CozyThemeScript.ATLAS_REGIONS.get("bar_track", Rect2(512, 256, 256, 64))
		_track.patch_margin_left = 6
		_track.patch_margin_right = 6
		_track.patch_margin_top = 4
		_track.patch_margin_bottom = 4
		_track.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		_track.modulate = Color.WHITE
		add_child(_track)

		_fill = NinePatchRect.new()
		_fill.mouse_filter = MOUSE_FILTER_IGNORE
		_fill.texture = atlas
		_fill.region_rect = CozyThemeScript.ATLAS_REGIONS.get(fill_region_key, Rect2(0, 384, 256, 32))
		_fill.patch_margin_left = 6
		_fill.patch_margin_right = 6
		_fill.patch_margin_top = 4
		_fill.patch_margin_bottom = 4
		_fill.position = Vector2.ZERO
		_fill.size = Vector2(custom_minimum_size.x * ratio, custom_minimum_size.y)
		_fill.modulate = Color.WHITE
		add_child(_fill)

	func update_ratio(new_ratio: float, new_color: Color = Color.WHITE, new_alpha_mul: float = 1.0) -> void:
		ratio = clampf(new_ratio, 0.0, 1.0)
		fill_color = new_color
		alpha_mul = new_alpha_mul
		var w := custom_minimum_size.x if custom_minimum_size.x > 0.0 else size.x
		var h := custom_minimum_size.y if custom_minimum_size.y > 0.0 else size.y
		if _fill != null:
			_fill.size = Vector2(w * ratio, h)
			_fill.modulate = new_color
			_fill.visible = (ratio > 0.005)
		if _track != null:
			_track.modulate = Color.WHITE


## Thin split bar: left half = food (orange), right half = water (blue).
class AtlasSplitBar extends Control:
	var food_ratio: float = 1.0
	var water_ratio: float = 1.0
	var is_food_danger: bool = false
	var is_water_danger: bool = false

	var _track: NinePatchRect = null
	var _food_fill: NinePatchRect = null
	var _water_fill: NinePatchRect = null

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		var atlas := CozyThemeScript.get_master_atlas()
		_track = NinePatchRect.new()
		_track.mouse_filter = MOUSE_FILTER_IGNORE
		_track.texture = atlas
		_track.region_rect = CozyThemeScript.ATLAS_REGIONS.get("bar_track", Rect2(512, 256, 256, 64))
		_track.patch_margin_left = 6
		_track.patch_margin_right = 6
		_track.patch_margin_top = 4
		_track.patch_margin_bottom = 4
		_track.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		_track.modulate = Color.WHITE
		add_child(_track)

		_food_fill = NinePatchRect.new()
		_food_fill.mouse_filter = MOUSE_FILTER_IGNORE
		_food_fill.texture = atlas
		_food_fill.region_rect = CozyThemeScript.ATLAS_REGIONS.get("bar_fill_food", Rect2(256, 384, 256, 32))
		_food_fill.patch_margin_left = 6
		_food_fill.patch_margin_right = 6
		_food_fill.patch_margin_top = 4
		_food_fill.patch_margin_bottom = 4
		_food_fill.position = Vector2.ZERO
		_food_fill.size = Vector2(custom_minimum_size.x * 0.5 * food_ratio, custom_minimum_size.y)
		_food_fill.modulate = Color.WHITE
		add_child(_food_fill)

		_water_fill = NinePatchRect.new()
		_water_fill.mouse_filter = MOUSE_FILTER_IGNORE
		_water_fill.texture = atlas
		_water_fill.region_rect = CozyThemeScript.ATLAS_REGIONS.get("bar_fill_water", Rect2(512, 384, 256, 32))
		_water_fill.patch_margin_left = 6
		_water_fill.patch_margin_right = 6
		_water_fill.patch_margin_top = 4
		_water_fill.patch_margin_bottom = 4
		_water_fill.position = Vector2(custom_minimum_size.x * 0.5, 0.0)
		_water_fill.size = Vector2(custom_minimum_size.x * 0.5 * water_ratio, custom_minimum_size.y)
		_water_fill.modulate = Color.WHITE
		add_child(_water_fill)

	func update_bar(new_food: float, new_water: float,
			new_fd_danger: bool, new_wt_danger: bool) -> void:
		food_ratio = clampf(new_food, 0.0, 1.0)
		water_ratio = clampf(new_water, 0.0, 1.0)
		is_food_danger = new_fd_danger
		is_water_danger = new_wt_danger
		var w := custom_minimum_size.x if custom_minimum_size.x > 0.0 else size.x
		var h := custom_minimum_size.y if custom_minimum_size.y > 0.0 else size.y
		var half_w := w * 0.5
		if _food_fill != null:
			_food_fill.size = Vector2(half_w * food_ratio, h)
			_food_fill.visible = (food_ratio > 0.005)
			if is_food_danger:
				var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.008)
				_food_fill.modulate = Color.WHITE.lerp(Color(1.0, 0.25, 0.15, 1.0), pulse * 0.6)
			else:
				_food_fill.modulate = Color.WHITE
		if _water_fill != null:
			_water_fill.position = Vector2(half_w, 0.0)
			_water_fill.size = Vector2(half_w * water_ratio, h)
			_water_fill.visible = (water_ratio > 0.005)
			if is_water_danger:
				var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.008)
				_water_fill.modulate = Color.WHITE.lerp(Color(0.20, 0.40, 0.95, 1.0), pulse * 0.6)
			else:
				_water_fill.modulate = Color.WHITE

# --- Keep old typedefs as aliases so the _refresh_from_player references compile ---
class HealthBarControl extends Control:
	var ratio: float = 1.0
	var fill_color: Color = Color.WHITE
	var is_danger: bool = false
	var _bar: AtlasBar = null

	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _ready() -> void:
		_bar = AtlasBar.new()
		_bar.fill_region_key = "bar_fill_health"
		_bar.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		add_child(_bar)
		refresh_bar()

	func refresh_bar() -> void:
		if _bar != null:
			var pulse_col := Color.WHITE
			if is_danger:
				var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.009)
				pulse_col = Color.WHITE.lerp(Color(1.0, 0.20, 0.20, 1.0), pulse * 0.6)
			_bar.update_ratio(ratio, pulse_col)
		else:
			super.queue_redraw()  # fallback


class SplitHungerBarControl extends Control:
	var food_ratio: float = 1.0
	var water_ratio: float = 1.0
	var is_food_danger: bool = false
	var is_water_danger: bool = false
	var _bar: AtlasSplitBar = null
	# Unused fields kept for compat (not read)
	var track_sb = null; var food_sb = null; var water_sb = null

	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _ready() -> void:
		_bar = AtlasSplitBar.new()
		_bar.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		add_child(_bar)

	func refresh_bar() -> void:
		if _bar != null:
			_bar.update_bar(food_ratio, water_ratio, is_food_danger, is_water_danger)
		else:
			super.queue_redraw()  # fallback


class StaminaBarControl extends Control:
	var ratio: float = 1.0
	var alpha_mul: float = 0.66
	var fill_color: Color = Color.WHITE
	var _bar: AtlasBar = null
	# Unused fields kept for compat
	var track_sb = null; var fill_sb = null

	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _ready() -> void:
		_bar = AtlasBar.new()
		_bar.fill_region_key = "bar_fill_stamina"
		_bar.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		add_child(_bar)

	func refresh_bar() -> void:
		if _bar != null:
			_bar.update_ratio(ratio, Color.WHITE, alpha_mul)
		else:
			super.queue_redraw()  # fallback


var _player: Node = null

var _health_bar: HealthBarControl = null
var _health_lbl: Label = null

var _hunger_bar: SplitHungerBarControl = null

var _temp_pill: PanelContainer = null
var _temp_pill_sb: StyleBox = null
var _temp_icon: TextureRect = null
var _temp_arrow: Label = null
var _prev_temp_val: float = 52.0

var _stamina_row: HBoxContainer = null
var _stamina_bar: StaminaBarControl = null
var _stamina_icon: TextureRect = null

var _drink_btn: Button = null
var _hint_pill: PanelContainer = null
var _hint_lbl: Label = null

var _warning_pill: PanelContainer = null
var _warning_lbl: Label = null
var _last_warn_text: String = ""
var _vignette: ColorRect = null
var _world_action_btn: Button = null

var _death_layer: Control = null
var _eyelid_top: ColorRect = null
var _eyelid_bot: ColorRect = null
var _death_card: PanelContainer = null
var _death_cause_lbl: Label = null
var _death_tip_lbl: Label = null

# Dirty caches
var _last_hp: float = -1.0
var _last_food: float = -1.0
var _last_water: float = -1.0
var _last_stam: float = -1.0
var _last_exhausted: int = -1
var _last_temp_tier: int = -1
var _last_hint: String = "__init__"
var _last_can_drink: int = -1
var _poll_accum: float = 0.0


static func sample_temp_gradient(t: float) -> Color:
	var n := clampf(t / 100.0, 0.0, 1.0)
	if n < 0.25:
		return Color(0.18, 0.45, 0.92).lerp(Color(0.20, 0.75, 0.88), n / 0.25)
	elif n < 0.50:
		return Color(0.20, 0.75, 0.88).lerp(Color(0.32, 0.82, 0.48), (n - 0.25) / 0.25)
	elif n < 0.75:
		return Color(0.32, 0.82, 0.48).lerp(Color(0.96, 0.72, 0.22), (n - 0.50) / 0.25)
	else:
		return Color(0.96, 0.72, 0.22).lerp(Color(0.95, 0.24, 0.16), (n - 0.75) / 0.25)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	_resolve_player()
	_refresh_from_player(true)


func _resolve_player() -> void:
	if _player != null and is_instance_valid(_player) and _player.is_in_group("local_player"):
		return
	_player = null
	if get_tree():
		var local_players := get_tree().get_nodes_in_group("local_player")
		if not local_players.is_empty():
			_player = local_players[0]
	if _player == null:
		_player = get_node_or_null("/root/Main/Player")
	if _player == null and get_tree():
		var players := get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			_player = players[0]


func _process(delta: float) -> void:
	_update_world_action_button()
	_poll_accum += delta
	if _poll_accum < 0.08:
		return
	_poll_accum = 0.0
	_refresh_from_player(false)


func _update_world_action_button() -> void:
	if _world_action_btn == null:
		return
	_resolve_player()
	if _player == null or not is_instance_valid(_player) or not _player.has_method("get_world_interaction_prompt"):
		_world_action_btn.visible = false
		return
	var prompt: Dictionary = _player.call("get_world_interaction_prompt")
	if prompt.is_empty():
		_world_action_btn.visible = false
		return
	var wpos: Vector3 = prompt.get("world_pos", Vector3.ZERO)
	var txt: String = str(prompt.get("text", "Interact [E]"))
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam == null or cam.is_position_behind(wpos):
		_world_action_btn.visible = false
		return
	var spos: Vector2 = cam.unproject_position(wpos)
	var vp_size := get_viewport_rect().size
	if spos.x < 15.0 or spos.x > vp_size.x - 15.0 or spos.y < 15.0 or spos.y > vp_size.y - 15.0:
		_world_action_btn.visible = false
		return
	_world_action_btn.text = txt
	_world_action_btn.visible = true
	_world_action_btn.position = spos - (_world_action_btn.size * 0.5)


func _refresh_from_player(force: bool) -> void:
	_resolve_player()
	if _player == null or not _player.has_method("get_vitals_snapshot"):
		return
	var s: Dictionary = _player.call("get_vitals_snapshot")

	var hp: float = float(s.get("health", 100.0))
	var fd: float = float(s.get("food", 100.0))
	var wt: float = float(s.get("water", 100.0))
	var st: float = float(s.get("stamina", 100.0))
	var exhausted: int = 1 if bool(s.get("is_exhausted", false)) else 0
	var temp_val: float = float(s.get("temperature", 55.0))
	var temp_lbl: String = str(s.get("temp_label", "Comfy"))
	var hint: String = str(s.get("hint", ""))
	var can_drink: int = 1 if bool(s.get("can_drink_water", false)) else 0

	# 1. Health Pill & Low HP Danger Pulsing
	var hp_danger := (hp < 40.0)
	if force or absf(hp - _last_hp) >= 0.25 or hp_danger != _health_bar.is_danger:
		_last_hp = hp
		_health_bar.is_danger = hp_danger
		_health_bar.ratio = clampf(hp / 100.0, 0.0, 1.0)
		_health_lbl.text = "%d" % int(round(hp))
		if hp <= 25.0:
			_health_bar.fill_color = Color(1.0, 0.24, 0.26, 0.96)
		elif hp <= 55.0:
			_health_bar.fill_color = Color(0.95, 0.36, 0.30, 0.94)
		else:
			_health_bar.fill_color = Color(0.90, 0.30, 0.33, 0.95)
		_health_bar.refresh_bar()

	if _health_lbl != null and _health_bar != null and _health_lbl.get_parent() != _health_bar and _health_bar.is_inside_tree():
		_health_lbl.global_position = _health_bar.global_position
		_health_lbl.size = _health_bar.size
	if _temp_arrow != null and _temp_pill != null and _temp_arrow.get_parent() != _temp_pill and _temp_pill.is_inside_tree():
		_temp_arrow.global_position = _temp_pill.global_position + Vector2(_temp_pill.size.x - 8.0, -4.0)

	if _vignette != null:
		if hp < 40.0:
			_vignette.visible = true
			var severity := clampf((40.0 - hp) / 40.0, 0.0, 1.0)
			var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.007)
			_vignette.color = Color(0.70, 0.04, 0.04, (0.06 + 0.16 * severity) * pulse)
		else:
			_vignette.visible = false

	# 2. Split Hunger Pill (Left 50% Food, Right 50% Water) & Danger Pulsing
	var hunger_dirty := force
	var fd_danger := (fd < 40.0)
	var wt_danger := (wt < 40.0)
	if force or absf(fd - _last_food) >= 0.25 or fd_danger != _hunger_bar.is_food_danger:
		_last_food = fd
		_hunger_bar.is_food_danger = fd_danger
		_hunger_bar.food_ratio = clampf(fd / 100.0, 0.0, 1.0)
		hunger_dirty = true
	if force or absf(wt - _last_water) >= 0.25 or wt_danger != _hunger_bar.is_water_danger:
		_last_water = wt
		_hunger_bar.is_water_danger = wt_danger
		_hunger_bar.water_ratio = clampf(wt / 100.0, 0.0, 1.0)
		hunger_dirty = true
	if hunger_dirty:
		_hunger_bar.refresh_bar()

	# 3. Continuous Reactive Temperature Gradient (0..100) + Trend Arrow
	var temp_col := sample_temp_gradient(temp_val)
	if _temp_pill_sb is StyleBoxTexture:
		_temp_pill_sb.modulate_color = Color(temp_col.r, temp_col.g, temp_col.b, 0.90)
	elif _temp_pill_sb is StyleBoxFlat:
		_temp_pill_sb.bg_color = Color(temp_col.r * 0.22, temp_col.g * 0.22, temp_col.b * 0.22, 0.92)
		_temp_pill_sb.border_color = Color(temp_col.r, temp_col.g, temp_col.b, 0.88)
	_temp_icon.self_modulate = temp_col

	var t_delta := temp_val - _prev_temp_val
	_prev_temp_val = temp_val
	if _temp_arrow != null:
		if t_delta > 0.05:
			_temp_arrow.text = "↑"
			_temp_arrow.add_theme_color_override("font_color", Color(1.0, 0.74, 0.32))
		elif t_delta < -0.05:
			_temp_arrow.text = "↓"
			_temp_arrow.add_theme_color_override("font_color", Color(0.52, 0.84, 1.0))
		else:
			_temp_arrow.text = ""

	# Low vitals warning (<40%) with pop-in animation
	var warn_msg := ""
	if hp < 40.0:
		warn_msg = "⚠ Low Health — Eat or Warm Up"
	elif wt < 40.0:
		warn_msg = "⚠ Dehydrated — Drink Lake Water or Bucket"
	elif fd < 40.0:
		warn_msg = "⚠ Hunger — Eat Forest Fruits"

	if not warn_msg.is_empty():
		_show_vital_warning(warn_msg)
	else:
		_hide_vital_warning()

	# 4. Floating Slim Stamina Ribbon (softens subtly via direct color alpha, zero group pass)
	if force or absf(st - _last_stam) >= 0.25 or exhausted != _last_exhausted:
		_last_stam = st
		_last_exhausted = exhausted
		var alpha_mul := 0.66 if (st >= 99.5 and exhausted == 0) else 1.0
		_stamina_bar.ratio = clampf(st / 100.0, 0.0, 1.0)
		_stamina_bar.alpha_mul = alpha_mul
		if exhausted == 1:
			_stamina_bar.fill_color = Color(0.95, 0.45, 0.22, 0.95)
			_stamina_icon.self_modulate = Color(0.98, 0.52, 0.26, alpha_mul)
		else:
			_stamina_bar.fill_color = CozyThemeScript.ACCENT_HONEY
			_stamina_icon.self_modulate = Color(CozyThemeScript.ACCENT_HONEY.r, CozyThemeScript.ACCENT_HONEY.g, CozyThemeScript.ACCENT_HONEY.b, alpha_mul)
		_stamina_bar.refresh_bar()

	# 5. Contextual Lake Drink Button
	if force or can_drink != _last_can_drink:
		_last_can_drink = can_drink
		_drink_btn.visible = (can_drink == 1)

	# 6. Auto-hiding Hint Label (no background, crisp drop shadow)
	if force or hint != _last_hint:
		_last_hint = hint
		if hint.is_empty():
			_hint_pill.visible = false
		else:
			_hint_pill.visible = true
			_hint_lbl.text = hint
			if bool(s.get("is_burning", false)) or temp_val >= 85.0:
				_hint_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.68))
			elif bool(s.get("is_freezing", false)) or temp_val <= 12.0:
				_hint_lbl.add_theme_color_override("font_color", Color(0.84, 0.95, 1.0))
			elif bool(s.get("is_warm", false)):
				_hint_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.70))
			else:
				_hint_lbl.add_theme_color_override("font_color", CozyThemeScript.TEXT_CREAM)


# ---------------------------------------------------------------------------
# UI Construction (Floating Cozy Pills — Zero Heavy Backdrop Box)
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	_vignette = ColorRect.new()
	_vignette.name = "HealthVignette"
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.color = Color(0.70, 0.04, 0.04, 0.0)
	_vignette.visible = false
	add_child(_vignette)

	# Top contextual bar above vitals: [Sip Water (G)]  [Cozy Hint Pill]
	var prompt_row := HBoxContainer.new()
	prompt_row.name = "PromptRow"
	prompt_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prompt_row.add_theme_constant_override("separation", 8)
	prompt_row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	prompt_row.offset_left = -220.0
	prompt_row.offset_right = 220.0
	prompt_row.offset_top = -190.0
	prompt_row.offset_bottom = -164.0
	add_child(prompt_row)

	_drink_btn = Button.new()
	_drink_btn.name = "DrinkWaterButton"
	_drink_btn.text = "Sip Water (G)"
	_drink_btn.focus_mode = Control.FOCUS_NONE
	_drink_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_drink_btn.icon = CozyThemeScript.bake_hud_icon("droplet")
	_drink_btn.expand_icon = true
	_drink_btn.add_theme_color_override("icon_normal_color", CozyThemeScript.ACCENT_WATER)
	_drink_btn.add_theme_color_override("icon_hover_color", Color(0.75, 0.94, 1.0))
	CozyThemeScript.apply_button(_drink_btn, Color(0.09, 0.20, 0.26, 0.86), Color(0.38, 0.82, 0.98, 0.76), 12, 12, 11, 4)
	_drink_btn.visible = false
	_drink_btn.pressed.connect(func() -> void:
		_resolve_player()
		if _player != null and _player.has_method("drink_lake_water"):
			_player.call("drink_lake_water")
			_refresh_from_player(true)
	)
	prompt_row.add_child(_drink_btn)

	_hint_pill = PanelContainer.new()
	_hint_pill.name = "SurvivalHint"
	_hint_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_pill.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_hint_pill.visible = false
	prompt_row.add_child(_hint_pill)

	_hint_lbl = Label.new()
	_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(_hint_lbl, true, 12, CozyThemeScript.TEXT_CREAM, true)
	_hint_pill.add_child(_hint_lbl)

	# Transparent Vitals Cluster (no enclosing box!)
	var cluster := VBoxContainer.new()
	cluster.name = "VitalsDock"
	cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cluster.alignment = BoxContainer.ALIGNMENT_CENTER
	cluster.add_theme_constant_override("separation", 6)
	cluster.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	cluster.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cluster.offset_left = -220.0
	cluster.offset_right = 220.0
	cluster.offset_top = -62.0
	cluster.offset_bottom = -14.0
	add_child(cluster)

	var row1 := HBoxContainer.new()
	row1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row1.alignment = BoxContainer.ALIGNMENT_CENTER
	row1.add_theme_constant_override("separation", 8)
	cluster.add_child(row1)

	# --- 1. Floating Health Pill (atlas 9-slice) ---
	var hp_pill := PanelContainer.new()
	hp_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_pill.add_theme_stylebox_override("panel", CozyThemeScript.make_atlas_pill(Color.WHITE, 9, 4, "panel_9slice_health"))
	row1.add_child(hp_pill)

	var hp_box := HBoxContainer.new()
	hp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_box.add_theme_constant_override("separation", 6)
	hp_pill.add_child(hp_box)

	hp_box.add_child(_make_icon_rect(CozyThemeScript.bake_hud_icon("heart"), Vector2(15, 15), Color.WHITE))

	_health_bar = HealthBarControl.new()
	_health_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_health_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_health_bar.custom_minimum_size = Vector2(HEALTH_BAR_W, BAR_H)
	hp_box.add_child(_health_bar)

	_health_lbl = Label.new()
	_health_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_health_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_health_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_health_lbl.text = "100"
	CozyThemeScript.apply_font(_health_lbl, true, 10, CozyThemeScript.TEXT_CREAM, false)
	_health_lbl.z_index = 10
	_health_lbl.z_as_relative = false

	var text_overlay := get_tree().root.find_child("TextOverlay", true, false) as Control if (get_tree() and get_tree().root) else null
	if text_overlay != null:
		text_overlay.add_child(_health_lbl)
	else:
		_health_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		_health_bar.add_child(_health_lbl)

	# --- 2. Floating Split Hunger Pill (atlas 9-slice) ---
	var h_pill := PanelContainer.new()
	h_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h_pill.add_theme_stylebox_override("panel", CozyThemeScript.make_atlas_pill(Color.WHITE, 9, 4, "panel_9slice_warm"))
	row1.add_child(h_pill)

	var hunger_box := HBoxContainer.new()
	hunger_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hunger_box.add_theme_constant_override("separation", 5)
	h_pill.add_child(hunger_box)

	hunger_box.add_child(_make_icon_rect(CozyThemeScript.bake_hud_icon("apple"), Vector2(15, 15), Color.WHITE))

	_hunger_bar = SplitHungerBarControl.new()
	_hunger_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hunger_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hunger_bar.custom_minimum_size = Vector2(HUNGER_BAR_W, BAR_H)
	hunger_box.add_child(_hunger_bar)

	hunger_box.add_child(_make_icon_rect(CozyThemeScript.bake_hud_icon("droplet"), Vector2(14, 15), Color.WHITE))

	# --- 3. Floating Reactive Temperature Circular Icon (atlas 9-slice) ---
	_temp_pill = PanelContainer.new()
	_temp_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_temp_pill.custom_minimum_size = Vector2(26.0, 26.0)
	_temp_pill_sb = CozyThemeScript.make_atlas_pill(Color.WHITE, 0, 0, "panel_9slice_warm")
	_temp_pill.add_theme_stylebox_override("panel", _temp_pill_sb)
	row1.add_child(_temp_pill)

	var temp_center := CenterContainer.new()
	temp_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_temp_pill.add_child(temp_center)

	_temp_icon = _make_icon_rect(CozyThemeScript.bake_hud_icon("thermo"), Vector2(14, 15), Color.WHITE)
	temp_center.add_child(_temp_icon)

	_temp_arrow = Label.new()
	_temp_arrow.name = "TempArrow"
	_temp_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_temp_arrow.text = ""
	CozyThemeScript.apply_font(_temp_arrow, true, 9, Color.WHITE, false)
	_temp_arrow.z_index = 10
	_temp_arrow.z_as_relative = false
	if text_overlay != null:
		text_overlay.add_child(_temp_arrow)
	else:
		_temp_arrow.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_temp_arrow.offset_left = -10.0
		_temp_arrow.offset_top = -6.0
		_temp_arrow.offset_right = 2.0
		_temp_arrow.offset_bottom = 5.0
		_temp_pill.add_child(_temp_arrow)

	# --- 4. Floating Slim Stamina Ribbon (custom _draw bar, zero group alpha) ---
	_stamina_row = HBoxContainer.new()
	_stamina_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_stamina_row.add_theme_constant_override("separation", 6)
	cluster.add_child(_stamina_row)

	_stamina_icon = _make_icon_rect(CozyThemeScript.bake_hud_icon("bolt"), Vector2(12, 12), Color.WHITE)
	_stamina_row.add_child(_stamina_icon)

	_stamina_bar = StaminaBarControl.new()
	_stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_bar.custom_minimum_size = Vector2(228.0, 8.0)
	_stamina_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_stamina_row.add_child(_stamina_bar)

	_build_warning_pill()
	_build_aim_indicator()
	_build_world_action_btn()
	_build_death_screen()


func _build_world_action_btn() -> void:
	_world_action_btn = Button.new()
	_world_action_btn.name = "WorldActionButton"
	_world_action_btn.focus_mode = Control.FOCUS_NONE
	_world_action_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_world_action_btn.visible = false
	_world_action_btn.custom_minimum_size = Vector2(110, 34)
	CozyThemeScript.apply_button(_world_action_btn, Color(0.18, 0.14, 0.10, 0.94), CozyThemeScript.ACCENT_HONEY, 12, 12, 12, 5)
	_world_action_btn.pressed.connect(func():
		_resolve_player()
		if _player != null and _player.has_method("pickup_nearby_item"):
			_player.call("pickup_nearby_item")
	)
	add_child(_world_action_btn)


func _build_warning_pill() -> void:
	_warning_pill = PanelContainer.new()
	_warning_pill.name = "LowVitalsWarningPill"
	_warning_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warning_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_warning_pill.offset_left = -170.0
	_warning_pill.offset_right = 170.0
	_warning_pill.offset_top = 46.0
	_warning_pill.offset_bottom = 76.0
	_warning_pill.add_theme_stylebox_override("panel", CozyThemeScript.make_pill(Color(0.24, 0.08, 0.08, 0.94), Color(0.96, 0.32, 0.28, 0.90), 12, 12, 5, true))
	_warning_pill.visible = false
	add_child(_warning_pill)

	_warning_lbl = Label.new()
	_warning_lbl.name = "WarningLabel"
	_warning_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_warning_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(_warning_lbl, true, 11, Color(1.0, 0.88, 0.78), true)
	_warning_pill.add_child(_warning_lbl)


func _show_vital_warning(msg: String) -> void:
	if _warning_pill == null:
		return
	if _last_warn_text == msg and _warning_pill.visible:
		return
	_last_warn_text = msg
	_warning_lbl.text = msg
	_warning_pill.visible = true
	_warning_pill.pivot_offset = _warning_pill.size * 0.5
	_warning_pill.scale = Vector2(0.5, 0.5)
	var tw := create_tween()
	tw.tween_property(_warning_pill, "scale", Vector2(1.05, 1.05), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_warning_pill, "scale", Vector2.ONE, 0.08)


func _hide_vital_warning() -> void:
	if _warning_pill != null and _warning_pill.visible:
		_warning_pill.visible = false
		_last_warn_text = ""


func _build_death_screen() -> void:
	_death_layer = Control.new()
	_death_layer.name = "DeathScreenLayer"
	_death_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_death_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death_layer.visible = false
	_death_layer.z_index = 120
	add_child(_death_layer)

	_eyelid_top = ColorRect.new()
	_eyelid_top.name = "EyelidTop"
	_eyelid_top.color = Color(0.04, 0.03, 0.03, 1.0)
	_eyelid_top.mouse_filter = Control.MOUSE_FILTER_STOP
	_eyelid_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_eyelid_top.offset_bottom = 0.0
	_death_layer.add_child(_eyelid_top)

	_eyelid_bot = ColorRect.new()
	_eyelid_bot.name = "EyelidBottom"
	_eyelid_bot.color = Color(0.04, 0.03, 0.03, 1.0)
	_eyelid_bot.mouse_filter = Control.MOUSE_FILTER_STOP
	_eyelid_bot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_eyelid_bot.offset_top = 0.0
	_death_layer.add_child(_eyelid_bot)

	_death_card = PanelContainer.new()
	_death_card.name = "DeathCard"
	_death_card.set_anchors_preset(Control.PRESET_CENTER)
	_death_card.offset_left = -190.0
	_death_card.offset_right = 190.0
	_death_card.offset_top = -120.0
	_death_card.offset_bottom = 120.0
	_death_card.custom_minimum_size = Vector2(380, 240)
	_death_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_death_card.add_theme_stylebox_override("panel", CozyThemeScript.make_pill(Color(0.12, 0.09, 0.08, 0.96), Color(0.85, 0.28, 0.24, 0.85), 14, 18, 16, true))
	_death_card.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_death_layer.add_child(_death_card)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 10)
	_death_card.add_child(vb)

	var title := Label.new()
	title.text = "YOU DIED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(title, true, 26, Color(0.96, 0.26, 0.24), true)
	vb.add_child(title)

	_death_cause_lbl = Label.new()
	_death_cause_lbl.text = "Cause: Exhaustion"
	_death_cause_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(_death_cause_lbl, true, 13, CozyThemeScript.TEXT_CREAM, true)
	vb.add_child(_death_cause_lbl)

	_death_tip_lbl = Label.new()
	_death_tip_lbl.text = "Tip: Monitor health, hunger, thirst, and temperature."
	_death_tip_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_tip_lbl.custom_minimum_size = Vector2(330, 0)
	_death_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CozyThemeScript.apply_font(_death_tip_lbl, false, 11, CozyThemeScript.TEXT_MUTED, false)
	vb.add_child(_death_tip_lbl)

	var respawn_btn := Button.new()
	respawn_btn.text = "RESPAWN AT CAMPFIRE"
	respawn_btn.custom_minimum_size = Vector2(210, 38)
	respawn_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	CozyThemeScript.apply_button(respawn_btn, Color(0.35, 0.14, 0.12, 0.95), Color(0.96, 0.42, 0.32, 0.90), 13, 14, 12, 6)
	respawn_btn.pressed.connect(_on_respawn_pressed)
	vb.add_child(respawn_btn)


func show_death_screen(cause: String, tip: String) -> void:
	if _death_layer == null:
		return
	var final_cause := cause.strip_edges()
	if final_cause.is_empty():
		final_cause = "Wilderness Hazards"
	var final_tip := tip.strip_edges()
	if final_tip.is_empty():
		final_tip = "Stay warm near campfires, eat fresh food, and drink fresh water."

	_death_cause_lbl.text = "Cause: %s" % final_cause
	_death_tip_lbl.text = "Tip: %s" % final_tip
	_death_layer.visible = true
	var h := get_viewport_rect().size.y * 0.52
	_eyelid_top.offset_bottom = 0.0
	_eyelid_bot.offset_top = 0.0
	_death_card.modulate = Color(1.0, 1.0, 1.0, 0.0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_eyelid_top, "offset_bottom", h, 0.50).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_eyelid_bot, "offset_top", -h, 0.50).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(_death_card, "modulate:a", 1.0, 0.25)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_respawn_pressed() -> void:
	_resolve_player()
	if _player != null and _player.has_method("respawn_at_campfire"):
		_player.call("respawn_at_campfire")
	var tw := create_tween()
	tw.tween_property(_death_card, "modulate:a", 0.0, 0.20)
	tw.set_parallel(true)
	tw.tween_property(_eyelid_top, "offset_bottom", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_eyelid_bot, "offset_top", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func():
		if _death_layer != null:
			_death_layer.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_refresh_from_player(true)
	)


func _build_aim_indicator() -> void:
	var dot := TextureRect.new()
	dot.name = "AimIndicator"
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.custom_minimum_size = Vector2(24.0, 24.0)
	dot.texture = CozyThemeScript.get_atlas_texture("aim_dot")
	dot.self_modulate = Color.WHITE
	dot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.offset_left = -12.0
	dot.offset_right = 12.0
	dot.offset_top = -12.0
	dot.offset_bottom = 12.0
	add_child(dot)


func _make_icon_rect(tex: Texture2D, sz: Vector2, col: Color = Color.WHITE) -> TextureRect:
	var tr := TextureRect.new()
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.texture = tex
	tr.custom_minimum_size = sz
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.self_modulate = col
	return tr
