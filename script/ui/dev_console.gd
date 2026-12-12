extends Control
class_name DevConsole
## In-game chat & developer command console for PC keyboard and Android touch testing.
## Supports quick /commands, chat messages, command history, tab completion, and
## 1-tap quick-test buttons (Clear, Rain, Storm, Bolt, Noon, Sunset, Night, RTX, FPS).

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")
const WeatherManagerScript = preload("res://script/core/weather_manager.gd")
const MAX_LOG_LINES: int = 80
const FEED_MAX_LINES: int = 4
const FEED_FADE_DELAY: float = 6.0
const FEED_FADE_DURATION: float = 1.5

const COMMANDS: PackedStringArray = [
	"/help",
	"/weather",
	"/rain",
	"/wet",
	"/puddles",
	"/wind",
	"/winddir",
	"/overcast",
	"/bolt",
	"/lightning",
	"/rtx",
	"/sunbeams",
	"/godrays",
	"/leaves",
	"/ambience",
	"/time",
	"/dawn",
	"/morning",
	"/noon",
	"/sunset",
	"/night",
	"/pause",
	"/timescale",
	"/dread",
	"/shadows",
	"/graphics",
	"/preset",
	"/effects",
	"/viz",
	"/dynmode",
	"/pipeline",
	"/trixel",
	"/fx",
	"/profile",
	"/fpscap",
	"/fps",
	"/highlight",
	"/look",
	"/stats",
	"/res",
	"/pos",
	"/tp",
	"/spawn",
	"/swim",
	"/crouch",
	"/puppet",
	"/thirdperson",
	"/speed",
	"/jump",
	"/flash",
	"/sticks",
	"/vitals",
	"/heal",
	"/damage",
	"/eat",
	"/food",
	"/drink",
	"/water",
	"/hunger",
	"/temp",
	"/freeze",
	"/burn",
	"/stamina",
	"/mp",
	"/lan",
	"/host",
	"/join",
	"/leave",
	"/rooms",
	"/name",
	"/players",
	"/kick",
	"/clear",
	"/say",
	"/query",
	"/ask",
	"/patch",
]

var is_open: bool = false
var _keep_open_after_submit: bool = true
var _rtx_fallback: bool = true

var _player: CharacterBody3D = null
var _time_manager: Node = null
var _weather_manager: WeatherManagerScript = null
var _settings_menu: Control = null
var _net_mgr: Node = null
var _base_day_duration: float = 420.0

var _toggle_btn: Button = null
var _highlight_btn: Button = null
var _highlight_chip_btn: Button = null
var _feed_panel: PanelContainer = null
var _feed_label: RichTextLabel = null
var _panel: PanelContainer = null
var _status_label: Label = null
var _log_label: RichTextLabel = null
var _input_edit: LineEdit = null
var _send_btn: Button = null
var _close_btn: Button = null
var _rtx_chip_btn: Button = null

var _log_lines: PackedStringArray = PackedStringArray()
var _history: PackedStringArray = PackedStringArray()
var _history_idx: int = -1
var _feed_timer: float = 0.0
var _status_accum: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_build_ui()
	_resolve_refs()
	_sync_rtx_chip()
	sync_highlight_chip()

	if _net_mgr != null and not _net_mgr.is_connected("network_notice", _on_net_notice):
		_net_mgr.connect("network_notice", _on_net_notice)

	log_system("Camp chat ready. Press / or F2 (PC) or tap CMD (mobile). Type /help or /mp.")


func _on_net_notice(msg: String, is_warn: bool) -> void:
	if is_warn:
		log_warn(msg)
	else:
		log_system(msg)


func _exit_tree() -> void:
	if get_tree():
		get_tree().set_meta("dev_console_open", false)


func _resolve_refs() -> void:
	_net_mgr = get_node_or_null("/root/NetworkManager")

	if _player == null or not is_instance_valid(_player) or not _player.is_in_group("local_player"):
		var lp_group := get_tree().get_nodes_in_group("local_player") if get_tree() else []
		if not lp_group.is_empty() and is_instance_valid(lp_group[0]):
			_player = lp_group[0] as CharacterBody3D
		else:
			_player = get_node_or_null("/root/Main/Player") as CharacterBody3D
			if _player == null and get_tree():
				var players := get_tree().get_nodes_in_group("player")
				if not players.is_empty():
					_player = players[0] as CharacterBody3D

	if _time_manager == null or not is_instance_valid(_time_manager):
		_time_manager = get_node_or_null("/root/Main/TimeManager")
		if _time_manager != null and "day_duration" in _time_manager:
			_base_day_duration = float(_time_manager.get("day_duration"))

	if _weather_manager == null or not is_instance_valid(_weather_manager):
		_weather_manager = get_node_or_null("/root/Main/WeatherManager") as WeatherManagerScript

	if _settings_menu == null or not is_instance_valid(_settings_menu):
		_settings_menu = get_node_or_null("/root/Main/UI/UI/SettingAnchor/SettingsMenu") as Control
		if _settings_menu == null:
			_settings_menu = get_node_or_null("/root/Main/UI/SettingAnchor/SettingsMenu") as Control
		if _settings_menu == null and get_tree() and get_tree().root:
			_settings_menu = get_tree().root.find_child("SettingsMenu", true, false) as Control


func _is_settings_open() -> bool:
	return _settings_menu != null and is_instance_valid(_settings_menu) and _settings_menu.visible


func _process(delta: float) -> void:
	_step_viz(delta)
	var hide_feed := is_open or _is_settings_open()
	if not is_open and _feed_timer > 0.0:
		_feed_timer -= delta
		if _feed_panel != null:
			if hide_feed:
				_feed_panel.visible = false
			elif _feed_timer <= 0.0:
				_feed_panel.visible = false
				_feed_panel.modulate.a = 1.0
			elif _feed_timer < FEED_FADE_DURATION:
				_feed_panel.visible = true
				_feed_panel.modulate.a = clampf(_feed_timer / FEED_FADE_DURATION, 0.0, 1.0)
			else:
				_feed_panel.visible = true
				_feed_panel.modulate.a = 1.0
	elif _feed_panel != null and hide_feed:
		_feed_panel.visible = false

	if is_open:
		_status_accum += delta
		if _status_accum >= 0.25:
			_status_accum = 0.0
			_update_status_line()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_console()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if is_open:
		return
	if _settings_menu != null and is_instance_valid(_settings_menu) and _settings_menu.visible:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var kc: int = event.keycode
		if kc == KEY_SLASH or kc == KEY_KP_DIVIDE or event.unicode == 47:
			open_console("/", false)
			get_viewport().set_input_as_handled()
		elif kc == KEY_F2 or kc == KEY_QUOTELEFT:
			open_console("", true)
			get_viewport().set_input_as_handled()
		elif (kc == KEY_ENTER or kc == KEY_KP_ENTER) and not _is_mobile():
			open_console("", false)
			get_viewport().set_input_as_handled()
		elif kc == KEY_H:
			_cycle_highlight_from_hud()
			get_viewport().set_input_as_handled()


func is_point_over_ui(pos: Vector2) -> bool:
	if is_open:
		return true
	if _toggle_btn != null and _toggle_btn.visible and _toggle_btn.get_global_rect().has_point(pos):
		return true
	if _highlight_btn != null and _highlight_btn.visible and _highlight_btn.get_global_rect().has_point(pos):
		return true
	return false


func open_console(prefill: String = "", keep_open: bool = true) -> void:
	_resolve_refs()
	is_open = true
	_keep_open_after_submit = keep_open
	if get_tree():
		get_tree().set_meta("dev_console_open", true)

	if _settings_menu != null and is_instance_valid(_settings_menu) and _settings_menu.visible:
		_settings_menu.visible = false

	Input.action_release("ui_accept")
	if _player != null and _player.has_method("set_chat_open"):
		_player.set_chat_open(true)

	if _panel != null:
		_panel.visible = true
	if _feed_panel != null:
		_feed_panel.visible = false
	if _toggle_btn != null:
		_toggle_btn.visible = false
	if _highlight_btn != null:
		_highlight_btn.visible = false

	_sync_rtx_chip()
	sync_highlight_chip()
	_update_status_line()

	if _input_edit != null:
		_input_edit.text = prefill
		_input_edit.caret_column = prefill.length()
		if not _is_mobile():
			_input_edit.call_deferred("grab_focus")


func close_console() -> void:
	if not is_open:
		return
	is_open = false
	if get_tree():
		get_tree().set_meta("dev_console_open", false)

	if _input_edit != null:
		_input_edit.release_focus()
	if _panel != null:
		_panel.visible = false
	if _toggle_btn != null:
		_toggle_btn.visible = true
	if _highlight_btn != null:
		_highlight_btn.visible = true
	if _feed_panel != null and _feed_timer > 0.0 and not _log_lines.is_empty():
		_feed_panel.visible = true
		_feed_panel.modulate.a = clampf(_feed_timer / FEED_FADE_DURATION, 0.0, 1.0)

	if _player != null and _player.has_method("set_chat_open"):
		_player.set_chat_open(false)


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	# Compact cozy pill trigger tucked cleanly under "Sticks  X / 7"
	_toggle_btn = Button.new()
	_toggle_btn.name = "ToggleConsoleButton"
	_toggle_btn.text = ""
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_toggle_btn.position = Vector2(20.0, 52.0)
	_toggle_btn.custom_minimum_size = Vector2(68.0, 28.0)
	_toggle_btn.size = Vector2(68.0, 28.0)
	var btn_sb := CozyThemeScript.make_atlas_pill(Color.WHITE, 11, 4, "panel_9slice_warm")
	_toggle_btn.add_theme_stylebox_override("normal", btn_sb)
	_toggle_btn.add_theme_stylebox_override("hover", btn_sb)
	_toggle_btn.add_theme_stylebox_override("pressed", btn_sb)
	_toggle_btn.modulate = Color.WHITE
	_toggle_btn.pressed.connect(func() -> void: open_console("", true))
	add_child(_toggle_btn)

	var toggle_lbl := Label.new()
	toggle_lbl.text = "Chat"
	toggle_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toggle_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	toggle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toggle_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(toggle_lbl, true, 11, CozyThemeScript.TEXT_CREAM, false)
	toggle_lbl.z_index = 10
	toggle_lbl.z_as_relative = false
	_toggle_btn.add_child(toggle_lbl)

	# Default collectable visual look ([6] Black Ink + Pulse) is active; switcher remains available via /highlight or Settings.

	# Auto-fading drop-shadowed feed text under toggle button (non-clickable, no background)
	_feed_panel = PanelContainer.new()
	_feed_panel.name = "ChatFeedPanel"
	_feed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed_panel.position = Vector2(20.0, 87.0)
	_feed_panel.custom_minimum_size = Vector2(360.0, 0.0)
	_feed_panel.size = Vector2(420.0, 20.0)
	_feed_panel.visible = false
	_feed_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_feed_panel)

	_feed_label = RichTextLabel.new()
	_feed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed_label.bbcode_enabled = true
	_feed_label.fit_content = true
	_feed_label.scroll_active = false
	_feed_label.custom_minimum_size = Vector2(400.0, 0.0)
	_feed_label.add_theme_color_override("default_color", CozyThemeScript.TEXT_CREAM)
	_feed_label.z_index = 10
	_feed_label.z_as_relative = false
	CozyThemeScript.apply_richtext_fonts(_feed_label, 12)
	CozyThemeScript.apply_richtext_shadow(_feed_label)
	_feed_panel.add_child(_feed_label)

	# Full open Chat & Test Console panel (sized cleanly to clear bottom-left touch controls)
	_panel = PanelContainer.new()
	_panel.name = "ConsolePanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.position = Vector2(20.0, 52.0)
	_panel.custom_minimum_size = Vector2(464.0, 286.0)
	_panel.size = Vector2(474.0, 296.0)
	_panel.visible = false
	_panel.add_theme_stylebox_override("panel", CozyThemeScript.make_panel(CozyThemeScript.BG_PANEL, CozyThemeScript.BORDER_STRONG, 15, 13, 11))
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	_panel.add_child(vbox)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)

	var title := Label.new()
	title.text = ">_ Camp Chat & CMD"
	CozyThemeScript.apply_font(title, true, 14, CozyThemeScript.ACCENT_HONEY, true)
	header.add_child(title)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	CozyThemeScript.apply_font(_status_label, false, 11, CozyThemeScript.TEXT_MUTED, true)
	header.add_child(_status_label)

	_close_btn = Button.new()
	_close_btn.text = "X"
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.custom_minimum_size = Vector2(28.0, 24.0)
	CozyThemeScript.apply_button(_close_btn, Color(0.28, 0.12, 0.11, 0.88), Color(0.84, 0.44, 0.40, 0.65), 12, 8, 8, 2)
	_close_btn.pressed.connect(close_console)
	header.add_child(_close_btn)

	# Scrollable Log Output
	var log_bg := PanelContainer.new()
	log_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_bg.custom_minimum_size = Vector2(0.0, 124.0)
	log_bg.add_theme_stylebox_override("panel", CozyThemeScript.make_pill(CozyThemeScript.BG_SUBPANEL, CozyThemeScript.BORDER_WARM, 10, 9, 7, false))
	vbox.add_child(log_bg)

	_log_label = RichTextLabel.new()
	_log_label.bbcode_enabled = true
	_log_label.scroll_following = true
	_log_label.fit_content = false
	_log_label.add_theme_color_override("default_color", CozyThemeScript.TEXT_CREAM)
	CozyThemeScript.apply_richtext_fonts(_log_label, 12)
	log_bg.add_child(_log_label)

	# 1-Tap Quick-Test Chips Row (no soft keyboard needed on Tecno KL4!)
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 5)
	chips.add_theme_constant_override("v_separation", 4)
	vbox.add_child(chips)

	_add_chip(chips, "Clear", "/weather clear")
	_add_chip(chips, "Rain", "/weather rain")
	_add_chip(chips, "Storm", "/weather storm")
	_add_chip(chips, "Bolt", "/bolt")
	_add_chip(chips, "Dawn", "/dawn")
	_add_chip(chips, "Noon", "/time noon")
	_add_chip(chips, "Sunset", "/time sunset")
	_add_chip(chips, "Night", "/time night")
	_add_chip(chips, "Swim", "/swim")
	_rtx_chip_btn = _add_chip(chips, "RTX: ON", "/rtx toggle")
	_highlight_chip_btn = _add_chip(chips, "Look [0]", "/highlight cycle")
	_add_chip(chips, "FPS", "/fps")

	# Input Row
	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 6)
	vbox.add_child(input_row)

	_input_edit = LineEdit.new()
	_input_edit.placeholder_text = "Type /help, /dawn, /swim, /weather storm, or say..."
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.clear_button_enabled = true
	_input_edit.focus_mode = Control.FOCUS_ALL
	var fr := CozyThemeScript.font_regular()
	if fr != null:
		_input_edit.add_theme_font_override("font", fr)
	_input_edit.add_theme_font_size_override("font_size", 13)
	_input_edit.add_theme_color_override("font_color", CozyThemeScript.TEXT_CREAM)
	_input_edit.add_theme_color_override("font_placeholder_color", CozyThemeScript.TEXT_MUTED)
	_input_edit.add_theme_stylebox_override("normal", CozyThemeScript.make_pill(CozyThemeScript.BG_SUBPANEL, CozyThemeScript.BORDER_WARM, 9, 10, 5, false))
	_input_edit.add_theme_stylebox_override("focus", CozyThemeScript.make_pill(Color(0.095, 0.08, 0.066, 0.96), CozyThemeScript.ACCENT_HONEY, 9, 10, 5, false))
	_input_edit.text_submitted.connect(_on_text_submitted)
	_input_edit.gui_input.connect(_on_input_gui_input)
	input_row.add_child(_input_edit)

	_send_btn = Button.new()
	_send_btn.text = "Send"
	_send_btn.focus_mode = Control.FOCUS_NONE
	_send_btn.custom_minimum_size = Vector2(60.0, 30.0)
	CozyThemeScript.apply_button(_send_btn, Color(0.24, 0.21, 0.13, 0.94), CozyThemeScript.BORDER_STRONG, 12, 9, 10, 5)
	_send_btn.pressed.connect(func() -> void: _on_text_submitted(_input_edit.text))
	input_row.add_child(_send_btn)


func _add_chip(parent: Control, label: String, cmd: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(44.0, 24.0)
	CozyThemeScript.apply_button(btn, CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 11, 8, 8, 2)
	btn.pressed.connect(func() -> void:
		execute_command(cmd)
		_sync_rtx_chip()
		_update_status_line()
	)
	parent.add_child(btn)
	return btn


# ---------------------------------------------------------------------------
# Input / History / Tab Completion
# ---------------------------------------------------------------------------
func _on_input_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	var kc: int = event.keycode
	if kc == KEY_ESCAPE:
		close_console()
		_input_edit.accept_event()
	elif kc == KEY_UP:
		_history_step(-1)
		_input_edit.accept_event()
	elif kc == KEY_DOWN:
		_history_step(1)
		_input_edit.accept_event()
	elif kc == KEY_TAB:
		_autocomplete()
		_input_edit.accept_event()


func _history_step(dir: int) -> void:
	if _history.is_empty():
		return
	if dir < 0:
		if _history_idx == -1:
			_history_idx = _history.size() - 1
		elif _history_idx > 0:
			_history_idx -= 1
	else:
		if _history_idx == -1:
			return
		if _history_idx < _history.size() - 1:
			_history_idx += 1
		else:
			_history_idx = -1
			_input_edit.text = ""
			return

	_input_edit.text = _history[_history_idx]
	_input_edit.caret_column = _input_edit.text.length()


func _autocomplete() -> void:
	var txt := _input_edit.text.strip_edges()
	if not txt.begins_with("/") or txt.contains(" "):
		return
	var lower := txt.to_lower()
	var matches: PackedStringArray = PackedStringArray()
	for cmd in COMMANDS:
		if cmd.begins_with(lower):
			matches.append(cmd)
	if matches.size() == 1:
		var completed: String = matches[0] + " "
		_input_edit.text = completed
		_input_edit.caret_column = completed.length()
	elif matches.size() > 1:
		log_system("Matches: " + ", ".join(matches))


func _on_text_submitted(raw_text: String) -> void:
	var line := raw_text.strip_edges()
	_input_edit.text = ""
	if line.is_empty():
		close_console()
		return

	if _history.is_empty() or _history[_history.size() - 1] != line:
		_history.append(line)
	_history_idx = -1

	var cmd_lower := line.to_lower()
	if line.begins_with("/"):
		execute_command(line)
	else:
		_submit_chat_line(line)

	_sync_rtx_chip()
	_update_status_line()

	if not _keep_open_after_submit and cmd_lower != "/help":
		close_console()
	elif not _is_mobile() and is_open:
		_input_edit.call_deferred("grab_focus")


func _submit_chat_line(msg: String) -> void:
	_resolve_refs()
	if _net_mgr != null and _net_mgr.has_method("send_chat_message"):
		_net_mgr.call("send_chat_message", msg)
	else:
		log_player_chat("You", CozyThemeScript.ACCENT_HONEY, msg, true)


# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
func _log_line(bbcode_line: String) -> void:
	_log_lines.append(bbcode_line)
	while _log_lines.size() > MAX_LOG_LINES:
		_log_lines.remove_at(0)

	if _log_label != null:
		_log_label.text = "\n".join(_log_lines)

	_feed_timer = FEED_FADE_DELAY + FEED_FADE_DURATION
	if _feed_label != null:
		var start_idx: int = maxi(0, _log_lines.size() - FEED_MAX_LINES)
		var tail: PackedStringArray = PackedStringArray()
		for i in range(start_idx, _log_lines.size()):
			tail.append(_log_lines[i])
		_feed_label.text = "\n".join(tail)
	if _feed_panel != null:
		_feed_panel.reset_size()
		if not is_open and not _is_settings_open():
			_feed_panel.visible = true
			_feed_panel.modulate.a = 1.0


func log_system(msg: String) -> void:
	_log_line("[color=#9ee0a8][System][/color] " + _escape_bbcode(msg))


func log_warn(msg: String) -> void:
	_log_line("[color=#f29b5e][Warn][/color] " + _escape_bbcode(msg))


func log_player_chat(sender_name: String, col: Color, msg: String, _is_self: bool) -> void:
	var c := col.lerp(Color(0.98, 0.96, 0.90, 1.0), 0.25)
	_log_line("[color=#%s][b]%s:[/b][/color] %s" % [c.to_html(false), _escape_bbcode(sender_name), _escape_bbcode(msg)])


func _escape_bbcode(s: String) -> String:
	return s.replace("[", "\u0001").replace("]", "[rb]").replace("\u0001", "[lb]")


func _require_world_authority(action_label: String) -> bool:
	if _net_mgr != null and _net_mgr.has_method("is_mp_client") and bool(_net_mgr.call("is_mp_client")):
		log_warn("Only the Host can change %s in LAN co-op." % action_label)
		return false
	return true


# ---------------------------------------------------------------------------
# Command Execution
# ---------------------------------------------------------------------------
func execute_command(raw_line: String) -> void:
	_resolve_refs()
	var cleaned := raw_line.strip_edges()
	if cleaned.is_empty():
		return
	if not cleaned.begins_with("/"):
		_submit_chat_line(cleaned)
		return

	var parts := cleaned.split(" ", false)
	var cmd := parts[0].to_lower()
	var args: PackedStringArray = PackedStringArray()
	for i in range(1, parts.size()):
		args.append(parts[i])

	match cmd:
		"/help":
			_cmd_help()
		"/clear":
			_log_lines.clear()
			if _log_label != null:
				_log_label.text = ""
			if _feed_label != null:
				_feed_label.text = ""
			_feed_timer = 0.0
		"/say":
			var msg := " ".join(args)
			if msg.is_empty():
				log_warn("Usage: /say <message>")
			else:
				_submit_chat_line(msg)
		"/query", "/ask":
			var q_txt := " ".join(args).strip_edges()
			if q_txt.is_empty():
				log_warn("Usage: /query <development question for Antigravity IDE>")
			else:
				_submit_chat_line("query: " + q_txt)
				if _net_mgr == null or not _net_mgr.is_mp_active():
					log_system("Tip: Connect in LAN camp (/host) with Antigravity joined to get live IDE answers.")
		"/patch":
			_cmd_patch(args)
		"/weather":
			_cmd_weather(args)
		"/rain":
			_cmd_weather_float("rain", args, 0.0, 1.0, "Rain intensity")
		"/wet", "/puddles":
			_cmd_weather_float("wet", args, 0.0, 1.0, "Ground wetness & puddles")
		"/wind":
			_cmd_weather_float("wind", args, 0.0, 2.5, "Wind speed")
		"/winddir":
			_cmd_weather_float("winddir", args, -360.0, 720.0, "Wind azimuth (deg)")
		"/overcast":
			_cmd_weather_float("overcast", args, 0.0, 1.0, "Cloud overcast")
		"/bolt", "/lightning":
			if not _require_world_authority("lightning"):
				return
			if _weather_manager == null:
				log_warn("WeatherManager node not found in Main.")
			else:
				_weather_manager.trigger_lightning(true)
				_refresh_time_manager()
				log_system("Lightning bolt triggered!")
		"/rtx":
			_cmd_rtx(args)
		"/sunbeams", "/godrays":
			_cmd_sunbeams(args)
		"/leaves":
			_cmd_leaves(args)
		"/ambience":
			_cmd_ambience(args)
		"/time":
			_cmd_time(args)
		"/dawn", "/sunrise":
			_cmd_time(PackedStringArray(["dawn"]))
		"/morning":
			_cmd_time(PackedStringArray(["morning"]))
		"/noon", "/day":
			_cmd_time(PackedStringArray(["noon"]))
		"/sunset":
			_cmd_time(PackedStringArray(["sunset"]))
		"/night":
			_cmd_time(PackedStringArray(["night"]))
		"/pause":
			_cmd_pause()
		"/timescale":
			_cmd_timescale(args)
		"/dread":
			_cmd_dread(args)
		"/shadows":
			_cmd_shadows(args)
		"/graphics", "/preset":
			_cmd_graphics(args)
		"/effects", "/fx", "/profile":
			_cmd_effects(args)
		"/viz":
			_cmd_viz(args)
		"/dynmode":
			_cmd_dynmode(args)
		"/pipeline", "/trixel":
			_cmd_pipeline(args)
		"/fpscap":
			_cmd_fpscap(args)
		"/highlight", "/look":
			_cmd_highlight(args)
		"/fps", "/stats":
			var fps_node := get_node_or_null("/root/FpsCounter")
			if fps_node != null and fps_node.has_method("toggleStatsDisplay"):
				fps_node.toggleStatsDisplay()
				log_system("Detailed stats toggled.")
			else:
				log_warn("FpsCounter autoload unavailable.")
		"/res":
			_cmd_res(args)
		"/pos":
			_cmd_pos()
		"/tp":
			_cmd_tp(args)
		"/spawn":
			if _player != null:
				_player.global_position = Vector3(-17.5, 9.6, -18.0)
				_player.velocity = Vector3.ZERO
				log_system("Teleported to Campfire Spawn Point (-17.5, 9.6, -18.0).")
			else:
				log_warn("Player not found.")
		"/respawn", "/respawn_resources":
			if _time_manager != null and _time_manager.has_method("trigger_2day_respawn"):
				_time_manager.call("trigger_2day_respawn")
				log_system("Triggered 2-day respawn cycle: sticks and fruits reset!")
			else:
				log_warn("TimeManager unavailable.")
		"/swim":
			_cmd_swim()
		"/crouch":
			if _player != null and _player.has_method("toggleCrouch"):
				_player.toggleCrouch()
				log_system("Crouch: %s" % ("ON" if bool(_player.get("is_crouching")) else "OFF"))
			else:
				log_warn("Player not found.")
		"/speed":
			_cmd_speed(args)
		"/puppet", "/thirdperson":
			if _player != null and _player.has_method("toggle_third_person"):
				var is_tp: bool = bool(_player.call("toggle_third_person"))
				log_system("Third-person cozy survivor view: %s" % ("ENABLED" if is_tp else "DISABLED"))
			else:
				log_warn("Player not found.")
		"/jump":
			_cmd_jump(args)
		"/flash":
			if _player != null and _player.has_method("toggleFlashlight"):
				_player.toggleFlashlight()
				log_system("Flashlight toggled.")
			else:
				log_warn("Player not found.")
		"/sticks":
			_cmd_sticks(args)
		"/vitals":
			_cmd_vitals()
		"/heal":
			_cmd_heal(args)
		"/damage", "/hurt":
			_cmd_damage(args)
		"/eat":
			_cmd_add_need("food", args)
		"/food":
			_cmd_set_need("food", args)
		"/drink":
			_cmd_add_need("water", args)
		"/water":
			_cmd_set_need("water", args)
		"/hunger":
			_cmd_hunger(args)
		"/temp":
			_cmd_temp(args)
		"/freeze":
			_cmd_temp(PackedStringArray(["5"]))
		"/burn":
			_cmd_temp(PackedStringArray(["95"]))
		"/stamina":
			_cmd_stamina(args)
		"/mp", "/lan":
			_cmd_mp()
		"/host":
			_cmd_host(args)
		"/join":
			_cmd_join(args)
		"/leave":
			_cmd_leave()
		"/rooms":
			_cmd_rooms()
		"/name":
			_cmd_name(args)
		"/players":
			_cmd_players()
		"/kick":
			_cmd_kick(args)
		_:
			log_warn("Unknown command '%s'. Type /help for list." % cmd)


func _cmd_help() -> void:
	_log_line("[color=#a8e2b0][b]--- Commands ---[/b][/color]")
	log_system("/weather <clear|breezy|overcast|rain|storm|auto>")
	log_system("/rain <0..1> | /wet <0..1> | /overcast <0..1> | /wind <0..2.5> | /winddir <deg>")
	log_system("/bolt (lightning strike) | /rtx <on|off|toggle> | /sunbeams <on|off|toggle> | /leaves <on|off|toggle>")
	log_system("/ambience <on|off|toggle> | /time <0..1|dawn|noon|golden|sunset|night> | /dawn | /noon | /sunset | /night")
	log_system("/pause | /timescale <x> | /dread <0..1> | /graphics <potato|balanced|high|cycle> | /fpscap <off|60|90|120|144|cycle>")
	log_system("/effects <fast|full|status|toggle|<name> on/off> — Control 31 shader effects suite")
	log_system("/shadows <potato|balanced|high|on|off|toggle> | /res <0.25..1.0> | /fps")
	log_system("/highlight <0..7|pulse|rim|contrast|glint|black|white|blackpulse|whitepulse|cycle> (or H / Look pill)")
	log_system("/pos | /tp <spawn|house|campfire|dock|lake|x z|x y z> | /swim | /crouch | /speed <mult> | /jump <vel|reset>")
	log_system("/vitals | /heal [amt] | /damage [amt] | /food <0..100> | /water <0..100> | /hunger <0..100> (G near lake to sip)")
	log_system("/temp <0..100|auto|freezing|cold|comfy|warm|burning> | /freeze | /burn | /stamina <0..100>")
	log_system("/flash | /sticks <0..7|reset|refill> | /clear | <text> to chat")
	log_system("Dev AI: /query <question> | /ask <question> | /patch <status|push|pull|reload|clear>")
	log_system("LAN Co-op: /mp | /host [2..6] [name] | /join <ip> [port] | /rooms | /players | /name <nick> | /kick <id|name> | /leave")


func _cmd_weather(args: PackedStringArray) -> void:
	if _weather_manager == null:
		log_warn("WeatherManager node not found in Main.")
		return
	if args.is_empty():
		var st: Dictionary = _weather_manager.get_weather_state()
		log_system("Weather: %s (rain=%.2f, wet=%.2f, wind=%.2f, overcast=%.2f, rtx=%s)" % [
			str(st["preset"]), float(st["rain"]), float(st["wetness"]),
			float(st["wind"]), float(st["overcast"]), str(st["rtx"])
		])
		return
	if not _require_world_authority("weather"):
		return
	var res: String = _weather_manager.set_weather_preset(args[0], true)
	if res.is_empty():
		log_warn("Invalid preset '%s'. Use: clear, breezy, overcast, rain, storm, auto" % args[0])
	else:
		_refresh_time_manager()
		log_system("Weather set to: " + res)


func _cmd_weather_float(param: String, args: PackedStringArray, lo: float, hi: float, label: String) -> void:
	if not _require_world_authority(param):
		return
	if _weather_manager == null:
		log_warn("WeatherManager node not found.")
		return
	if args.is_empty() or not args[0].is_valid_float():
		log_warn("Usage: /%s <%.1f..%.1f>" % [param, lo, hi])
		return
	var val := clampf(args[0].to_float(), lo, hi)
	_weather_manager.set_manual_param(param, val)
	_refresh_time_manager()
	log_system("%s set to %.2f" % [label, val])


func _cmd_rtx(args: PackedStringArray) -> void:
	var current: bool = _weather_manager.rtx_features_enabled if _weather_manager != null else _rtx_fallback

	var next_val := not current
	if not args.is_empty():
		var a := args[0].to_lower()
		if a in ["on", "1", "true", "enable"]:
			next_val = true
		elif a in ["off", "0", "false", "disable"]:
			next_val = false
		elif a == "toggle":
			next_val = not current
		else:
			log_warn("Usage: /rtx <on|off|toggle>")
			return

	_rtx_fallback = next_val
	if _weather_manager != null:
		_weather_manager.set_rtx_enabled(next_val)
	else:
		RenderingServer.global_shader_parameter_set("global_rtx_strength", 1.0 if next_val else 0.0)
	_refresh_time_manager()
	log_system("Zero-overhead RTX lighting, rays, bloom & puddles: %s" % ("ON" if next_val else "OFF"))


func _cmd_sunbeams(args: PackedStringArray) -> void:
	if _weather_manager == null:
		log_warn("WeatherManager node not found in Main.")
		return
	var cur: bool = _weather_manager.sunbeams_enabled
	var nxt: bool = not cur
	if not args.is_empty():
		var a := args[0].to_lower()
		if a in ["on", "1", "true", "enable"]:
			nxt = true
		elif a in ["off", "0", "false", "disable"]:
			nxt = false
		elif a == "toggle":
			nxt = not cur
		else:
			log_warn("Usage: /sunbeams <on|off|toggle>")
			return
	_weather_manager.set_sunbeams_enabled(nxt)
	log_system("Volumetric canopy sunbeams: %s" % ("ON" if nxt else "OFF"))


func _cmd_leaves(args: PackedStringArray) -> void:
	if _weather_manager == null:
		log_warn("WeatherManager node not found in Main.")
		return
	var cur: bool = _weather_manager.leaves_enabled
	var nxt: bool = not cur
	if not args.is_empty():
		var a := args[0].to_lower()
		if a in ["on", "1", "true", "enable"]:
			nxt = true
		elif a in ["off", "0", "false", "disable"]:
			nxt = false
		elif a == "toggle":
			nxt = not cur
		else:
			log_warn("Usage: /leaves <on|off|toggle>")
			return
	_weather_manager.set_leaves_enabled(nxt)
	log_system("Falling canopy leaves: %s" % ("ON" if nxt else "OFF"))


func _cmd_ambience(args: PackedStringArray) -> void:
	if _weather_manager == null:
		log_warn("WeatherManager node not found in Main.")
		return
	var cur: bool = _weather_manager.ambience_enabled
	var nxt: bool = not cur
	if not args.is_empty():
		var a := args[0].to_lower()
		if a in ["on", "1", "true", "enable"]:
			nxt = true
		elif a in ["off", "0", "false", "disable"]:
			nxt = false
		elif a == "toggle":
			nxt = not cur
		else:
			log_warn("Usage: /ambience <on|off|toggle>")
			return
	_weather_manager.set_ambience_enabled(nxt)
	log_system("Ambient soundscape (wind, birds, crickets, owl, creaks): %s" % ("ON" if nxt else "OFF"))


func _cmd_time(args: PackedStringArray) -> void:
	if _time_manager == null:
		log_warn("TimeManager not found.")
		return
	if args.is_empty():
		var t_cur: float = float(_time_manager.get("time_of_day"))
		log_system("Time of day: %.3f (%.1f h)" % [t_cur, t_cur * 24.0])
		return
	if not _require_world_authority("time"):
		return

	var a := args[0].to_lower()
	var t_val: float = -1.0
	match a:
		"midnight": t_val = 0.0
		"dawn", "sunrise": t_val = 0.25
		"morning": t_val = 0.33
		"noon", "day": t_val = 0.50
		"golden": t_val = 0.70
		"sunset": t_val = 0.75
		"dusk": t_val = 0.80
		"night": t_val = 0.92
		_:
			if a.is_valid_float():
				t_val = clampf(a.to_float(), 0.0, 1.0)
	if t_val < 0.0:
		log_warn("Usage: /time <0..1 | midnight|dawn|morning|noon|golden|sunset|dusk|night>")
		return

	_time_manager.set("time_of_day", t_val)
	_refresh_time_manager()
	log_system("Time set to %.2f (%s)" % [t_val, a])


func _cmd_pause() -> void:
	if not _require_world_authority("day/night pause"):
		return
	if _time_manager == null:
		log_warn("TimeManager not found.")
		return
	var paused: bool = not bool(_time_manager.get("is_paused"))
	_time_manager.set("is_paused", paused)
	_refresh_time_manager()
	log_system("Day/Night cycle %s." % ("PAUSED" if paused else "RESUMED"))


func _cmd_timescale(args: PackedStringArray) -> void:
	if not _require_world_authority("timescale"):
		return
	if _time_manager == null:
		log_warn("TimeManager not found.")
		return
	if args.is_empty() or not args[0].is_valid_float():
		log_warn("Usage: /timescale <multiplier> (e.g. 1, 5, 20)")
		return
	var mult := clampf(args[0].to_float(), 0.05, 60.0)
	_time_manager.set("day_duration", maxf(1.0, _base_day_duration / mult))
	_refresh_time_manager()
	log_system("Time speed set to %.2fx (day_duration=%.1fs)" % [mult, float(_time_manager.get("day_duration"))])


func _cmd_dread(args: PackedStringArray) -> void:
	if not _require_world_authority("dread"):
		return
	if _time_manager == null:
		log_warn("TimeManager not found.")
		return
	if args.is_empty() or not args[0].is_valid_float():
		log_warn("Usage: /dread <0..1>")
		return
	var v := clampf(args[0].to_float(), 0.0, 1.0)
	_time_manager.set("dread", v)
	_refresh_time_manager()
	log_system("Dread set to %.2f" % v)


func _cmd_shadows(args: PackedStringArray) -> void:
	if _time_manager == null:
		log_warn("TimeManager not found.")
		return
	if args.is_empty() or args[0].to_lower() == "toggle":
		if _time_manager.has_method("toggleShadowSettings"):
			_time_manager.toggleShadowSettings()
		else:
			var cur := bool(_time_manager.get("enable_shadows"))
			_time_manager.set("enable_shadows", not cur)
			_refresh_time_manager()
		_sync_settings_labels()
		var pname: String = _time_manager.get_graphics_preset_name() if _time_manager.has_method("get_graphics_preset_name") else ("ON" if bool(_time_manager.get("enable_shadows")) else "OFF")
		log_system("Shadows preset: %s" % pname)
		return

	var a := args[0].to_lower()
	if a in ["potato", "off", "0", "false"]:
		if _time_manager.has_method("set_graphics_preset"):
			_time_manager.set_graphics_preset(0)
		else:
			_time_manager.set("enable_shadows", false)
			_refresh_time_manager()
		_sync_settings_labels()
		log_system("Graphics / Shadows set to: Potato (Shadows OFF)")
	elif a in ["balanced", "on", "1", "true"]:
		if _time_manager.has_method("set_graphics_preset"):
			_time_manager.set_graphics_preset(1)
		else:
			_time_manager.set("enable_shadows", true)
			_refresh_time_manager()
		_sync_settings_labels()
		log_system("Graphics / Shadows set to: Balanced")
	elif a in ["high", "2"]:
		if _time_manager.has_method("set_graphics_preset"):
			_time_manager.set_graphics_preset(2)
		else:
			_time_manager.set("enable_shadows", true)
			_refresh_time_manager()
		_sync_settings_labels()
		log_system("Graphics / Shadows set to: High")
	else:
		log_warn("Usage: /shadows <potato|balanced|high|on|off|toggle>")


func _cmd_graphics(args: PackedStringArray) -> void:
	if _time_manager == null or not _time_manager.has_method("set_graphics_preset"):
		log_warn("TimeManager graphics presets unavailable.")
		return
	if args.is_empty():
		var cur_name: String = _time_manager.get_graphics_preset_name()
		log_system("Graphics preset: %s (Use: /graphics <potato|balanced|high|ultra|cycle>)" % cur_name)
		return
	var a := args[0].to_lower()
	var preset_id := -1
	match a:
		"potato", "0", "off":
			preset_id = 0
		"balanced", "1", "med", "medium":
			preset_id = 1
		"high", "2":
			preset_id = 2
		"ultra", "3":
			preset_id = 3
		"cycle", "next":
			var next_name: String = _time_manager.cycle_graphics_preset()
			_sync_settings_labels()
			log_system("Graphics preset cycled to: %s" % next_name)
			return
		_:
			log_warn("Usage: /graphics <potato|balanced|high|ultra|cycle>")
			return
	_time_manager.set_graphics_preset(preset_id)
	_sync_settings_labels()
	log_system("Graphics preset set to: %s" % _time_manager.get_graphics_preset_name())


func _cmd_effects(args: PackedStringArray) -> void:
	if _time_manager == null:
		log_warn("TimeManager unavailable.")
		return
	if args.is_empty() or args[0].to_lower() in ["help", "?"]:
		log_system("[color=#a8e2b0][b]--- Environmental Shader Effects Suite (31 Effects) ---[/b][/color]")
		log_system("/effects fast — Enable Optimized High-Performance Profile (kills heavy micro-effects, keeps Core 10)")
		log_system("/effects full — Enable Full Environmental Engine (all 31 effects at AAA fidelity)")
		log_system("/effects toggle — Toggle between Fast and Full profiles")
		log_system("/effects status — Print live status table for all 31 effects")
		log_system("/effects reset — Reset granular overrides back to active profile defaults")
		log_system("Granular controls: /effects <normal|dirt|clouds|fog|mist|stone|ao|sh|dynlight|wind|wet|dither> <on|off>")
		return

	var sub := args[0].to_lower()
	match sub:
		"fast", "opt", "lite":
			_time_manager.call("set_effects_profile", true)
			_sync_settings_labels()
			log_system("[color=#88e898]FX Profile: FAST (Optimized). Heavy fragment parallax, baked maps, and grain noise disabled.[/color]")
		"full", "max", "aaa":
			_time_manager.call("set_effects_profile", false)
			_sync_settings_labels()
			log_system("[color=#ffd76a]FX Profile: FULL (AAA). All 31 visual phenomena active at full fidelity.[/color]")
		"toggle":
			var is_fast: bool = bool(_time_manager.call("toggle_effects_profile"))
			_sync_settings_labels()
			log_system("FX Profile toggled to: %s" % ("FAST (Optimized)" if is_fast else "FULL (AAA)"))
		"status", "list", "info":
			if _time_manager.has_method("get_effects_status_text"):
				var lines: PackedStringArray = str(_time_manager.call("get_effects_status_text")).split("\n")
				for l in lines:
					if not l.strip_edges().is_empty():
						_log_line(l)
			else:
				log_warn("Effects status not supported by TimeManager.")
		"reset", "clear":
			if _time_manager.has_method("reset_granular_effects"):
				_time_manager.call("reset_granular_effects")
				_sync_settings_labels()
				log_system("Granular shader effect overrides reset to profile defaults.")
		"normal", "parallax":
			_handle_fx_toggle("normal", "2-Step Contact Parallax & Normal Mapping", args)
		"dirt", "grain":
			_handle_fx_toggle("dirt", "Dirt Grain Detail Noise", args)
		"clouds", "cloud":
			_handle_fx_toggle("clouds", "Cloud Shadows", args)
		"fog":
			_handle_fx_toggle("fog", "Volumetric Fog", args)
		"mist":
			_handle_fx_toggle("mist", "Mist Patchiness", args)
		"stone", "rock", "cliff":
			_handle_fx_toggle("stone", "Slope-Based Stone Transitions", args)
		"ao":
			_handle_fx_toggle("ao", "Ground Ambient Occlusion", args)
		"sh":
			_handle_fx_toggle("sh", "Spherical Harmonics Ambient Lighting", args)
		"dynlight", "flashlight":
			_handle_fx_toggle("dynlight", "Dynamic GI Light Clipmap", args)
		"wind":
			_handle_fx_toggle("wind", "Wind Sway", args)
		"wet", "puddle", "puddles":
			_handle_fx_toggle("wet", "Wet Surface Physics & Puddles", args)
		"dither":
			_handle_fx_toggle("dither", "Anti-banding Dithering", args)
		_:
			log_warn("Unknown effect '%s'. Type /effects help or /effects status." % sub)


func _handle_fx_toggle(fx_key: String, label: String, args: PackedStringArray) -> void:
	if args.size() < 2:
		log_warn("Usage: /effects %s <on|off>" % fx_key)
		return
	var val_str := args[1].to_lower()
	var enable := true
	if val_str in ["off", "0", "false", "disable"]:
		enable = false
	elif val_str in ["on", "1", "true", "enable"]:
		enable = true
	if _time_manager.has_method("set_granular_effect"):
		_time_manager.call("set_granular_effect", fx_key, enable)
		_sync_settings_labels()
		log_system("[color=#a8e2b0]%s:[/color] %s" % [label, "ENABLED" if enable else "DISABLED"])
	else:
		log_warn("TimeManager granular effect switcher unavailable.")


func _cmd_fpscap(args: PackedStringArray) -> void:
	var presets: PackedInt32Array = [0, 60, 90, 120, 144]
	var tree := get_tree()
	var unfocused := tree != null and bool(tree.get_meta("_window_unfocused", false))
	var cur_fps: int = int(tree.get_meta("_focused_max_fps", 144)) if unfocused else Engine.max_fps
	if cur_fps < 0:
		cur_fps = 144
	if args.is_empty():
		var cur_lbl := "Off (Unlimited)" if cur_fps == 0 else str(cur_fps)
		log_system("FPS Cap: %s (Presets: off | 60 | 90 | 120 | 144)" % cur_lbl)
		return
	var a := args[0].to_lower()
	if a in ["cycle", "next"]:
		var idx: int = presets.find(cur_fps)
		idx = (idx + 1) % presets.size() if idx >= 0 else 0
		var next_val := presets[idx]
		if tree != null:
			tree.set_meta("_focused_max_fps", next_val)
		if not unfocused:
			Engine.max_fps = next_val
		_sync_settings_labels()
		log_system("FPS Cap set to %s" % ("Off (Unlimited)" if next_val == 0 else str(next_val)))
		return
	var parsed_val: int = -1
	if a in ["off", "unlimited", "none", "inf", "uncapped", "0"]:
		parsed_val = 0
	elif a.is_valid_int():
		parsed_val = a.to_int()
	if parsed_val in presets:
		if tree != null:
			tree.set_meta("_focused_max_fps", parsed_val)
		if not unfocused:
			Engine.max_fps = parsed_val
		_sync_settings_labels()
		log_system("FPS Cap set to %s" % ("Off (Unlimited)" if parsed_val == 0 else str(parsed_val)))
		return
	log_warn("Usage: /fpscap <off|60|90|120|144|cycle>")


func _sync_settings_labels() -> void:
	if _settings_menu != null and is_instance_valid(_settings_menu) and _settings_menu.has_method("refresh_labels"):
		_settings_menu.refresh_labels()


func _cmd_res(args: PackedStringArray) -> void:
	if args.is_empty() or not args[0].is_valid_float():
		log_system("Current 3D resolution scale: %.0f%%" % [get_viewport().scaling_3d_scale * 100.0])
		return
	var s := clampf(args[0].to_float(), 0.25, 1.0)
	get_viewport().scaling_3d_scale = s
	if _settings_menu != null and _settings_menu.has_node("MarginContainer/VBoxContainer/ResSlider/HSlider"):
		var slider := _settings_menu.get_node("MarginContainer/VBoxContainer/ResSlider/HSlider") as HSlider
		if slider != null:
			slider.value = s
	log_system("3D resolution scale set to %d%%" % int(round(s * 100.0)))


func _cmd_pos() -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	var p := _player.global_position
	var yaw_deg := wrapf(rad_to_deg(_player.rotation.y), -180.0, 180.0)
	var sticks: int = int(_player.get("collectable1")) if "collectable1" in _player else 0
	var tod: float = float(_time_manager.get("time_of_day")) if _time_manager != null else 0.0
	log_system("Pos (%.1f, %.1f, %.1f) Yaw %.0f | Sticks %d/7 | Time %.2f" % [p.x, p.y, p.z, yaw_deg, sticks, tod])


func _cmd_tp(args: PackedStringArray) -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	if args.is_empty():
		log_warn("Usage: /tp <spawn | house | campfire | dock | lake | x z | x y z>")
		return

	var target := _player.global_position
	var sub := args[0].to_lower()
	if sub == "spawn":
		target = _snap_ground(-1.35, -1.08, 6.4)
	elif sub == "house":
		target = _snap_ground(-22.0, -14.2, 11.2)
	elif sub == "campfire":
		target = _snap_ground(-21.2, -18.5, 10.6)
	elif sub in ["dock", "pier"]:
		target = Vector3(11.4, 1.56, 85.4)
	elif sub in ["lake", "swim", "water"]:
		_cmd_swim()
		return
	elif args.size() == 2 and args[0].is_valid_float() and args[1].is_valid_float():
		target = _snap_ground(args[0].to_float(), args[1].to_float(), _player.global_position.y)
	elif args.size() >= 3 and args[0].is_valid_float() and args[1].is_valid_float() and args[2].is_valid_float():
		target = Vector3(args[0].to_float(), args[1].to_float(), args[2].to_float())
	else:
		log_warn("Usage: /tp <spawn | house | campfire | dock | lake | x z | x y z>")
		return

	_player.velocity = Vector3.ZERO
	_player.global_position = target
	if _player.has_method("send_network_state_now"):
		_player.call("send_network_state_now", true)
	log_system("Teleported to (%.1f, %.1f, %.1f)" % [target.x, target.y, target.z])


func _cmd_swim() -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	# Prefer scenic forest lake closest to world center (-0.5, 0, 83.5) with deep water
	var target := Vector3(-0.5, -0.15, 83.5)
	var ws_list := get_tree().get_nodes_in_group("water_surface")
	if not ws_list.is_empty():
		var ws := ws_list[0]
		if ws != null and ws.has_method("get_water_centers") and ws.has_method("get_water_depth_at"):
			var water_y: float = float(ws.get("water_level")) if "water_level" in ws else 0.0
			var centers: Array = ws.call("get_water_centers")
			var best_score: float = INF
			var best_pt: Vector3 = target
			for c in centers:
				var cp: Vector3 = c
				for ox in [-3.0, 0.0, 3.0]:
					for oz in [-3.0, 0.0, 3.0]:
						var q := Vector3(cp.x + float(ox), water_y, cp.z + float(oz))
						var d: float = float(ws.call("get_water_depth_at", q))
						if d >= 1.1:
							var dist_home := Vector2(q.x, q.z).length()
							if dist_home < best_score:
								best_score = dist_home
								best_pt = Vector3(q.x, water_y - 0.15, q.z)
			if best_score < INF:
				target = best_pt
	_player.velocity = Vector3.ZERO
	_player.global_position = target
	if _player.has_method("send_network_state_now"):
		_player.call("send_network_state_now", true)
	log_system("Splashed into lake at (%.1f, %.1f, %.1f)." % [target.x, target.y, target.z])


func _snap_ground(x: float, z: float, fallback_y: float) -> Vector3:
	if _player == null or _player.get_world_3d() == null:
		return Vector3(x, fallback_y, z)
	var space := _player.get_world_3d().direct_space_state
	if space == null:
		return Vector3(x, fallback_y, z)
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 80.0, z), Vector3(x, -80.0, z))
	q.exclude = [_player.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var pos: Vector3 = hit["position"]
		return Vector3(x, pos.y + 1.15, z)
	return Vector3(x, fallback_y, z)


func _cmd_speed(args: PackedStringArray) -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	if args.is_empty() or not args[0].is_valid_float():
		log_warn("Usage: /speed <multiplier> (e.g. 1.0, 2.5)")
		return
	var v := clampf(args[0].to_float(), 0.1, 10.0)
	_player.set("speed_multiplier", v)
	log_system("Move speed multiplier set to %.2fx" % v)


func _cmd_jump(args: PackedStringArray) -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	if args.is_empty():
		log_warn("Usage: /jump <velocity|reset>")
		return
	if args[0].to_lower() == "reset":
		_player.set("custom_jump_velocity", -1.0)
		log_system("Jump velocity reset to default.")
		return
	if not args[0].is_valid_float():
		log_warn("Usage: /jump <velocity|reset>")
		return
	var v := clampf(args[0].to_float(), 1.0, 40.0)
	_player.set("custom_jump_velocity", v)
	log_system("Jump velocity set to %.1f" % v)


func _cmd_sticks(args: PackedStringArray) -> void:
	if _player == null or not _player.has_method("set_stick_count"):
		log_warn("Player stick handler unavailable.")
		return
	if args.is_empty():
		log_warn("Usage: /sticks <0..7 | reset | refill>")
		return
	var arg0 := args[0].to_lower()
	if arg0 in ["refill", "respawn", "world"]:
		if not _require_world_authority("world stick respawn"):
			return
		var sp := get_node_or_null("/root/Main/StickSpawner")
		if sp != null and sp.has_method("reset_all_world_sticks"):
			sp.call("reset_all_world_sticks")
			log_system("Refilled all world sticks.")
		else:
			log_warn("StickSpawner not found.")
		return
	var count: int = 0
	if arg0 == "reset":
		count = 0
	elif arg0.is_valid_int():
		count = clampi(arg0.to_int(), 0, 7)
	else:
		log_warn("Usage: /sticks <0..7 | reset | refill>")
		return
	_player.set_stick_count(count)
	log_system("Sticks set to %d / 7" % count)


func _cmd_vitals() -> void:
	if _player == null or not _player.has_method("get_vitals_snapshot"):
		log_warn("Player vitals unavailable.")
		return
	var s: Dictionary = _player.call("get_vitals_snapshot")
	log_system("HP %.0f%% | Hunger %.0f%% (Food %.0f%% / Water %.0f%%) | Temp %.0f (%s) | Stamina %.0f%% | Warm=%s Shelter=%s" % [
		float(s["health"]), float(s["hunger"]), float(s["food"]), float(s["water"]),
		float(s["temperature"]), str(s["temp_label"]), float(s["stamina"]),
		str(s["is_warm"]), str(s["is_sheltered"])
	])


func _cmd_heal(args: PackedStringArray) -> void:
	if _player == null or not _player.has_method("heal"):
		log_warn("Player not found.")
		return
	if args.is_empty() or args[0].to_lower() == "all":
		if _player.has_method("reset_vitals"):
			_player.call("reset_vitals")
		else:
			_player.call("heal", 100.0)
			_player.call("add_food", 100.0)
			_player.call("add_water", 100.0)
			_player.call("set_stamina", 100.0)
			_player.call("set_temperature_manual", -1.0)
		log_system("Full vitals restored & temp reset to Auto.")
		return
	if args[0].is_valid_float():
		var amt := maxf(0.0, args[0].to_float())
		_player.call("heal", amt)
		log_system("Healed +%.0f HP (now %.0f%%)." % [amt, float(_player.get("health"))])
	else:
		log_warn("Usage: /heal [amt | all]")


func _cmd_damage(args: PackedStringArray) -> void:
	if _player == null or not _player.has_method("apply_damage"):
		log_warn("Player not found.")
		return
	var amt := 20.0
	if not args.is_empty():
		if args[0].is_valid_float():
			amt = clampf(args[0].to_float(), 1.0, 200.0)
		else:
			log_warn("Usage: /damage [amount]")
			return
	_player.call("apply_damage", amt, "Took %.0f damage" % amt)
	log_system("Dealt %.0f damage (HP: %.0f%%)." % [amt, float(_player.get("health"))])


func _cmd_add_need(field: String, args: PackedStringArray) -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	var amt := 35.0
	if not args.is_empty():
		if args[0].is_valid_float():
			amt = args[0].to_float()
		else:
			log_warn("Usage: /%s [amount]" % ("eat" if field == "food" else "drink"))
			return
	if field == "food":
		_player.call("add_food", amt)
		log_system("Food -> %.0f%% (Hunger %.0f%%)" % [float(_player.get("food")), float(_player.call("get_hunger"))])
	else:
		_player.call("add_water", amt)
		log_system("Water -> %.0f%% (Hunger %.0f%%)" % [float(_player.get("water")), float(_player.call("get_hunger"))])


func _cmd_set_need(field: String, args: PackedStringArray) -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	if args.is_empty() or not args[0].is_valid_float():
		log_warn("Usage: /%s <0..100>" % field)
		return
	var val := clampf(args[0].to_float(), 0.0, 100.0)
	_player.set(field, val)
	log_system("%s set to %.0f%% (Hunger %.0f%%)" % [field.capitalize(), val, float(_player.call("get_hunger"))])


func _cmd_hunger(args: PackedStringArray) -> void:
	if _player == null:
		log_warn("Player not found.")
		return
	if args.is_empty() or not args[0].is_valid_float():
		log_system("Hunger: %.0f%% (50%% Food %.0f%% + 50%% Water %.0f%%)" % [
			float(_player.call("get_hunger")), float(_player.get("food")), float(_player.get("water"))
		])
		return
	var val := clampf(args[0].to_float(), 0.0, 100.0)
	_player.set("food", val)
	_player.set("water", val)
	log_system("Hunger set to %.0f%% (Food=%.0f%%, Water=%.0f%%)" % [val, val, val])


func _cmd_temp(args: PackedStringArray) -> void:
	if _player == null or not _player.has_method("set_temperature_manual"):
		log_warn("Player not found.")
		return
	if args.is_empty():
		log_system("Temp: %.1f (%s)" % [float(_player.get("temperature")), str(_player.call("get_temperature_label"))])
		return
	var a := args[0].to_lower()
	var val := -999.0
	match a:
		"auto", "reset": val = -1.0
		"freezing", "freeze": val = 5.0
		"cold": val = 20.0
		"comfy", "normal": val = 55.0
		"warm": val = 78.0
		"burning", "burn": val = 95.0
		_:
			if a.is_valid_float():
				val = clampf(a.to_float(), 0.0, 100.0)
	if val < -10.0:
		log_warn("Usage: /temp <0..100|auto|freezing|cold|comfy|warm|burning>")
		return
	_player.call("set_temperature_manual", val)
	if val < 0.0:
		log_system("Temperature returned to Auto reactive simulation.")
	else:
		log_system("Temperature locked to %.0f (%s)." % [val, str(_player.call("get_temperature_label"))])


func _cmd_stamina(args: PackedStringArray) -> void:
	if _player == null or not _player.has_method("set_stamina"):
		log_warn("Player not found.")
		return
	var val := 100.0
	if not args.is_empty():
		if args[0].is_valid_float():
			val = clampf(args[0].to_float(), 0.0, 100.0)
		else:
			log_warn("Usage: /stamina <0..100>")
			return
	_player.call("set_stamina", val)
	log_system("Stamina set to %.0f%%." % val)


func _cmd_mp() -> void:
	if _settings_menu != null and is_instance_valid(_settings_menu) and _settings_menu.has_method("open_settings"):
		_settings_menu.call("open_settings", 1)
	else:
		log_warn("SettingsMenu unavailable.")


func _cmd_host(args: PackedStringArray) -> void:
	if _net_mgr == null:
		log_warn("NetworkManager unavailable.")
		return
	var max_p: int = 6
	var start_idx: int = 0
	if not args.is_empty() and args[0].is_valid_int():
		max_p = clampi(args[0].to_int(), 2, 6)
		start_idx = 1
	var r_parts := PackedStringArray()
	for i in range(start_idx, args.size()):
		r_parts.append(args[i])
	var r_name := " ".join(r_parts)
	_net_mgr.call("host_room", r_name, max_p, 27840)


func _cmd_join(args: PackedStringArray) -> void:
	if _net_mgr == null:
		log_warn("NetworkManager unavailable.")
		return
	if args.is_empty():
		log_warn("Usage: /join <ip> [port]")
		return
	var ip := args[0]
	var port := 27840
	if args.size() >= 2 and args[1].is_valid_int():
		port = clampi(args[1].to_int(), 1024, 65535)
	_net_mgr.call("join_room", ip, port)


func _cmd_leave() -> void:
	if _net_mgr == null:
		log_warn("NetworkManager unavailable.")
		return
	if not bool(_net_mgr.call("is_mp_active")) and not bool(_net_mgr.call("is_connecting_client")):
		log_system("Currently in Solo mode.")
		return
	_net_mgr.call("leave_session", "Left LAN camp.")


func _cmd_rooms() -> void:
	if _net_mgr == null:
		log_warn("NetworkManager unavailable.")
		return
	if bool(_net_mgr.call("is_mp_host")):
		log_system("You are currently hosting '%s' on %s:%d." % [
			str(_net_mgr.get("room_name")),
			str(_net_mgr.call("get_primary_lan_ip")),
			int(_net_mgr.get("active_port"))
		])
		return
	_net_mgr.call("set_discovery_listening", true)
	var rooms_v: Variant = _net_mgr.get("discovered_rooms")
	var rooms: Dictionary = rooms_v as Dictionary if rooms_v is Dictionary else {}
	if rooms.is_empty():
		var err := str(_net_mgr.call("get_scanner_error"))
		if not err.is_empty():
			log_warn(err)
		else:
			log_system("Scanning LAN for rooms... run /rooms again in 1s or open /mp.")
		return
	for key in rooms.keys():
		var r: Dictionary = rooms[key]
		log_system("LAN Camp: '%s' by %s (%d/%d) -> /join %s %d" % [
			str(r.get("room", "Camp")),
			str(r.get("host", "Host")),
			int(r.get("players", 1)),
			int(r.get("max_players", 6)),
			str(r.get("ip", "127.0.0.1")),
			int(r.get("port", 27840))
		])


func _cmd_name(args: PackedStringArray) -> void:
	if _net_mgr == null:
		log_warn("NetworkManager unavailable.")
		return
	if args.is_empty():
		log_system("Your survivor name: %s (Usage: /name <nickname>)" % str(_net_mgr.get("local_name")))
		return
	var applied := str(_net_mgr.call("set_local_name", " ".join(args)))
	log_system("Survivor name updated to '%s'." % applied)


func _cmd_players() -> void:
	if _net_mgr == null:
		log_warn("NetworkManager unavailable.")
		return
	if not bool(_net_mgr.call("is_mp_active")):
		log_system("Solo camp: %s (1/1)" % str(_net_mgr.get("local_name")))
		return
	var pdict_v: Variant = _net_mgr.get("peers")
	var pdict: Dictionary = pdict_v as Dictionary if pdict_v is Dictionary else {}
	log_system("Camp Roster (%d / %d):" % [pdict.size(), int(_net_mgr.get("max_players"))])
	var ids: Array[int] = []
	for k in pdict.keys():
		ids.append(int(k))
	ids.sort_custom(func(a: int, b: int) -> bool:
		return int((pdict[a] as Dictionary).get("slot", 99)) < int((pdict[b] as Dictionary).get("slot", 99))
	)
	var my_id := int(_net_mgr.call("get_local_peer_id"))
	for pid in ids:
		var info: Dictionary = pdict[pid]
		var pname := str(info.get("name", "Survivor"))
		var ping := int(info.get("ping_ms", 0))
		var role := "Host" if pid == 1 else ("%dms" % ping)
		var you_tag := " [YOU]" if pid == my_id else ""
		log_system("  Slot %d | id=%d | %s (%s)%s" % [int(info.get("slot", 0)) + 1, pid, pname, role, you_tag])


func _cmd_kick(args: PackedStringArray) -> void:
	if _net_mgr == null or not bool(_net_mgr.call("is_mp_host")):
		log_warn("Only the Host can kick players.")
		return
	if args.is_empty():
		log_warn("Usage: /kick <peer_id | name>")
		return
	var query := " ".join(args).strip_edges()
	var pdict_v: Variant = _net_mgr.get("peers")
	var pdict: Dictionary = pdict_v as Dictionary if pdict_v is Dictionary else {}
	var target_id: int = -1
	if query.is_valid_int():
		target_id = query.to_int()
	else:
		var ql := query.to_lower()
		for k in pdict.keys():
			var pid: int = int(k)
			if pid > 1 and str((pdict[k] as Dictionary).get("name", "")).to_lower() == ql:
				target_id = pid
				break
	if target_id <= 1 or not pdict.has(target_id):
		log_warn("Remote player '%s' not found (check /players)." % query)
		return
	_net_mgr.call("kick_peer", target_id)


func _cmd_patch(args: PackedStringArray) -> void:
	var lp := get_node_or_null("/root/LivePatcher")
	if lp == null:
		log_warn("LivePatcher autoload unavailable.")
		return
	var sub := args[0].to_lower() if not args.is_empty() else "status"
	match sub:
		"status", "info":
			log_system("LivePatch: " + str(lp.call("get_status_summary")))
		"push", "sync":
			if not bool(lp.get("is_server_active")):
				log_warn("Only the Host Dev PC can push patches; clients use /patch pull [ip].")
				return
			var n := int(lp.call("force_push_scan"))
			if n == 0:
				log_system("LivePatch: no modified files on disk (" + str(lp.call("get_status_summary")) + ")")
		"pull":
			var ip_arg := args[1] if args.size() >= 2 else ""
			if lp.call("pull_from_host", ip_arg, false):
				log_system("Fetching latest LivePatch from LAN host...")
		"reload":
			close_console()
			lp.call("soft_reload_scene")
		"clear":
			lp.call("clear_cached_patches")
			log_system("Cleared cached user://live_patch.pck.")
		"auto":
			var cur := bool(lp.get("auto_sync_enabled"))
			var nxt := not cur
			if args.size() >= 2:
				nxt = args[1].to_lower() in ["on", "1", "true", "yes"]
			lp.set("auto_sync_enabled", nxt)
			log_system("LivePatch auto-sync: %s" % ("ON" if nxt else "OFF"))
		_:
			log_warn("Usage: /patch <status|push|pull [ip]|reload|auto <on|off>|clear>")


func _refresh_time_manager() -> void:
	if _time_manager != null and _time_manager.has_method("_apply_time_update, 1.0"):
		_time_manager.call("_apply_time_update, 1.0")
	if _net_mgr != null and bool(_net_mgr.call("is_mp_host")) and _time_manager != null and _time_manager.has_method("broadcast_network_sync"):
		_time_manager.call("broadcast_network_sync", true)


func _sync_rtx_chip() -> void:
	if _rtx_chip_btn == null:
		return
	var on: bool = true
	if _weather_manager != null:
		on = _weather_manager.rtx_features_enabled
	_rtx_chip_btn.text = "RTX: ON" if on else "RTX: OFF"


func sync_highlight_chip() -> void:
	_resolve_refs()
	var label := "[0] Pulse Glow"
	if _time_manager != null and _time_manager.has_method("get_collectable_highlight_label"):
		label = str(_time_manager.call("get_collectable_highlight_label"))
	if _highlight_btn != null:
		_highlight_btn.text = "Look " + label
	if _highlight_chip_btn != null:
		_highlight_chip_btn.text = "Look " + label


func _cycle_highlight_from_hud() -> void:
	_resolve_refs()
	if _time_manager == null or not _time_manager.has_method("cycle_collectable_highlight_mode"):
		return
	var res := str(_time_manager.call("cycle_collectable_highlight_mode"))
	sync_highlight_chip()
	_sync_settings_labels()
	log_system("Collectable Look: %s" % res)


func _cmd_highlight(args: PackedStringArray) -> void:
	if _time_manager == null or not _time_manager.has_method("set_collectable_highlight_mode"):
		log_warn("TimeManager highlight switcher unavailable.")
		return
	var res := ""
	if args.is_empty() or args[0].to_lower() == "cycle":
		res = str(_time_manager.call("cycle_collectable_highlight_mode"))
	else:
		var a := args[0].to_lower()
		var mode := -1
		if a.is_valid_int():
			mode = int(a)
		elif a in ["pulse", "glow", "default"]:
			mode = 0
		elif a in ["rim", "silhouette", "fresnel"]:
			mode = 1
		elif a in ["contrast", "swatch", "palette", "sheen"]:
			mode = 2
		elif a in ["glint", "proximity", "prox"]:
			mode = 3
		elif a in ["outline", "ink", "toon", "black", "blackink"]:
			mode = 4
		elif a in ["white", "whiteink"]:
			mode = 5
		elif a in ["blackpulse", "inkpulse", "bp"]:
			mode = 6
		elif a in ["whitepulse", "wp"]:
			mode = 7
		if mode < 0:
			log_warn("Usage: /highlight <0..7|pulse|rim|contrast|glint|black|white|blackpulse|whitepulse|cycle>")
			return
		res = str(_time_manager.call("set_collectable_highlight_mode", mode))
	sync_highlight_chip()
	_sync_settings_labels()
	log_system("Collectable Look set to: %s" % res)


func _update_status_line() -> void:
	if _status_label == null:
		return
	var mp_prefix := ""
	if _net_mgr != null and bool(_net_mgr.call("is_mp_active")):
		var role := "HOST" if bool(_net_mgr.call("is_mp_host")) else "LAN"
		mp_prefix = "%s %d/%d | " % [role, int(_net_mgr.call("get_player_count")), int(_net_mgr.get("max_players"))]
	if _weather_manager != null:
		var st: Dictionary = _weather_manager.get_weather_state()
		_status_label.text = "%s%s | Rain %d%% | Wet %d%% | Wind %.1f" % [
			mp_prefix,
			str(st["preset"]).to_upper(),
			int(round(float(st["rain"]) * 100.0)),
			int(round(float(st["wetness"]) * 100.0)),
			float(st["wind"])
		]
	else:
		_status_label.text = mp_prefix.trim_suffix(" | ")


func _is_mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("touchscreen")

var _viz_trees: bool = false
var _viz_dynmap: bool = false
var _viz_mi: MeshInstance3D = null
var _viz_imm: ImmediateMesh = null
var _viz_tex_rect: TextureRect = null
var _viz_accum: float = 0.0
const DebugGpuVizScript := preload("res://script/tools/debug_gpu_viz.gd")
var _gpu_viz: Node = null


func _cmd_dynmode(args: PackedStringArray) -> void:
	if _time_manager == null:
		log_warn("TimeManager unavailable.")
		return
	var target: String = args[0].to_lower() if args.size() > 0 else "cycle"
	match target:
		"classic", "0":
			_time_manager.call("set_dyn_light_mode", 0)
		"cascaded", "cascade", "1":
			_time_manager.call("set_dyn_light_mode", 1)
		"polar", "2":
			_time_manager.call("set_dyn_light_mode", 2)
		"cycle", "next", "toggle":
			_time_manager.call("cycle_dyn_light_mode")
		_:
			log_warn("Usage: /dynmode <classic|cascaded|polar|cycle>")
			return
	if _settings_menu != null and _settings_menu.has_method("refresh_labels"):
		_settings_menu.call("refresh_labels")
	log_system(str(_time_manager.call("get_dyn_light_mode_label")))


func _cmd_pipeline(args: PackedStringArray) -> void:
	if _time_manager == null:
		log_warn("TimeManager unavailable.")
		return
	var sub: String = args[0].to_lower() if args.size() > 0 else "toggle"
	match sub:
		"pbr", "classic", "0":
			_time_manager.call("set_render_pipeline", 0)
		"trixel", "tri", "1":
			_time_manager.call("set_render_pipeline", 1)
		"toggle", "switch", "cycle":
			_time_manager.call("toggle_render_pipeline")
		"status":
			pass
		_:
			log_warn("Usage: /pipeline <classic|trixel|toggle|status>")
			return
	if _settings_menu != null and _settings_menu.has_method("refresh_labels"):
		_settings_menu.call("refresh_labels")
	log_system(str(_time_manager.call("get_render_pipeline_label")))


func _cmd_viz(args: PackedStringArray) -> void:
	var sub := args[0].to_lower() if args.size() > 0 else "all"
	var cs := get_tree().current_scene if get_tree() != null else null
	if cs == null and get_tree() != null:
		cs = get_tree().root.get_node_or_null("Main")
	match sub:
		"trees":
			_viz_trees = not _viz_trees
		"dynmap", "probes":
			_viz_dynmap = not _viz_dynmap
		"overdraw", "micro", "quads":
			var mode_name := "micro" if sub == "quads" else sub
			if _gpu_viz == null or not is_instance_valid(_gpu_viz):
				_gpu_viz = DebugGpuVizScript.new()
				_gpu_viz.name = "_DebugGpuViz"
				add_child(_gpu_viz)
			var res: String = str(_gpu_viz.call("toggle_mode", mode_name, cs))
			log_system("GPU Viz mode: %s" % res)
			return
		"off":
			_viz_trees = false
			_viz_dynmap = false
			if _gpu_viz != null and is_instance_valid(_gpu_viz):
				_gpu_viz.call("toggle_mode", "off", cs)
		"all":
			var on: bool = not (_viz_trees and _viz_dynmap)
			_viz_trees = on
			_viz_dynmap = on
		_:
			log_warn("Usage: /viz <trees|dynmap|overdraw|micro|all|off>")
			return
	_sync_viz_nodes()
	log_system("Visualizer: trees=%s | dynmap=%s" % [str(_viz_trees), str(_viz_dynmap)])


func _sync_viz_nodes() -> void:
	if not _viz_trees and not _viz_dynmap:
		if _viz_mi != null and is_instance_valid(_viz_mi):
			_viz_mi.queue_free()
			_viz_mi = null
			_viz_imm = null
		if _viz_tex_rect != null and is_instance_valid(_viz_tex_rect):
			_viz_tex_rect.queue_free()
			_viz_tex_rect = null
		return

	if _viz_mi == null or not is_instance_valid(_viz_mi):
		_viz_imm = ImmediateMesh.new()
		_viz_mi = MeshInstance3D.new()
		_viz_mi.name = "_DebugVizMesh"
		_viz_mi.mesh = _viz_imm
		_viz_mi.extra_cull_margin = 1000.0
		_viz_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.no_depth_test = true
		_viz_mi.material_override = mat
		var cs := get_tree().current_scene if get_tree() != null else null
		if cs == null and get_tree() != null:
			cs = get_tree().root.get_node_or_null("Main")
		if cs != null:
			cs.add_child(_viz_mi)

	if _viz_dynmap and (_viz_tex_rect == null or not is_instance_valid(_viz_tex_rect)):
		_viz_tex_rect = TextureRect.new()
		_viz_tex_rect.name = "_DebugDynMapPreview"
		_viz_tex_rect.custom_minimum_size = Vector2(128, 128)
		_viz_tex_rect.size = Vector2(128, 128)
		_viz_tex_rect.position = Vector2(16, 120)
		_viz_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_viz_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
		var cs2 := get_tree().current_scene if get_tree() != null else null
		if cs2 == null and get_tree() != null:
			cs2 = get_tree().root.get_node_or_null("Main")
		var dlm := cs2.get_node_or_null("DynamicLightMap") if cs2 != null else null
		if dlm != null and "_tex" in dlm:
			_viz_tex_rect.texture = dlm.get("_tex") as Texture2D
		add_child(_viz_tex_rect)
	elif not _viz_dynmap and _viz_tex_rect != null and is_instance_valid(_viz_tex_rect):
		_viz_tex_rect.queue_free()
		_viz_tex_rect = null


func _step_viz(delta: float) -> void:
	if (not _viz_trees and not _viz_dynmap) or _viz_imm == null or not is_instance_valid(_viz_mi):
		return
	_viz_accum += delta
	if _viz_accum < 0.1:
		return
	_viz_accum = 0.0
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_p := cam.global_position if cam != null else Vector3.ZERO
	_viz_mi.custom_aabb = AABB(cam_p - Vector3(120.0, 60.0, 120.0), Vector3(240.0, 120.0, 240.0))
	_viz_imm.clear_surfaces()
	_viz_imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var cs := get_tree().current_scene if get_tree() != null else null
	if cs == null and get_tree() != null:
		cs = get_tree().root.get_node_or_null("Main")
	if cs == null:
		return
	if _viz_trees and cs != null:
		var terrain := cs.get_node_or_null("terrain12x12")
		if terrain != null:
			for chunk in terrain.get_children():
				var has_trees := false
				var tree_box := AABB()
				for ch in chunk.get_children():
					if ch is MultiMeshInstance3D and ch.name.begins_with("ChunkTree_"):
						var mmi := ch as MultiMeshInstance3D
						if not mmi.visible:
							continue
						var b := mmi.global_transform * (mmi.custom_aabb if mmi.custom_aabb.size.length_squared() > 0.01 else mmi.get_aabb())
						if b.size.length_squared() > 0.01:
							tree_box = b if not has_trees else tree_box.merge(b)
							has_trees = true
				if has_trees and tree_box.get_center().distance_to(cam_p) <= 85.0:
					_viz_draw_aabb(tree_box, Color.GREEN)
		var fb := cs.get_node_or_null("FoliageBatches")
		if fb != null:
			for ch in fb.get_children():
				if ch is MultiMeshInstance3D and ch.name.begins_with("SubTree"):
					var mmi := ch as MultiMeshInstance3D
					var box := mmi.global_transform * (mmi.custom_aabb if mmi.custom_aabb.size.length_squared() > 0.01 else mmi.get_aabb())
					if box.get_center().distance_to(cam_p) <= 85.0:
						var c := Color.CYAN if ch.name.contains("LOD2") else (Color.YELLOW if ch.name.contains("LOD1") else Color.GREEN)
						_viz_draw_aabb(box, c)

	if _viz_dynmap and cs != null:
		var dlm := cs.get_node_or_null("DynamicLightMap")
		if dlm != null and "_world_min" in dlm:
			var wmin: Vector2 = dlm.get("_world_min")
			var rng: float = float(dlm.get("DYN_RANGE"))
			var py0 := cam_p.y - 2.0
			var py1 := cam_p.y + 8.0
			_viz_draw_aabb(AABB(Vector3(wmin.x, py0, wmin.y), Vector3(rng, 6.0, rng)), Color.YELLOW)
			var half_r: float = rng * 0.5 + 4.0

			# Tree & boulder AO/GI probes (cyan vertical beacons)
			var gi_pts: Variant = dlm.get("_gi_tree_pts")
			if gi_pts is PackedVector4Array:
				for gt in (gi_pts as PackedVector4Array):
					if absf(gt.x - cam_p.x) <= half_r and absf(gt.y - cam_p.z) <= half_r:
						_viz_draw_beacon(Vector3(gt.x, py0, gt.y), py1, 0.8, Color.CYAN)

			# Warm sources: campfires & lanterns (orange tall beacons)
			var warms: Variant = dlm.get("_warm_sources")
			if warms is Array:
				for ws in (warms as Array):
					if is_instance_valid(ws) and ws is Node3D:
						var wp: Vector3 = (ws as Node3D).global_position
						_viz_draw_beacon(Vector3(wp.x, wp.y - 0.5, wp.z), wp.y + 9.0, 1.1, Color.ORANGE)
			var lnav: Node = dlm.get("_landmark_nav") as Node
			if lnav != null and lnav.has_method("get_lantern_positions"):
				for lp in (lnav.call("get_lantern_positions") as PackedVector3Array):
					_viz_draw_beacon(Vector3(lp.x, lp.y - 0.5, lp.z), lp.y + 7.0, 0.9, Color.ORANGE)

			# Stick fireflies (lime green beacons)
			var sticks_node: Node = dlm.get("_stick_spawner") as Node
			if sticks_node != null and sticks_node.has_method("get_active_sticks"):
				for sp in (sticks_node.call("get_active_sticks") as PackedVector3Array):
					if sp.y > -5000.0 and absf(sp.x - cam_p.x) <= half_r and absf(sp.z - cam_p.z) <= half_r:
						_viz_draw_beacon(sp, sp.y + 4.0, 0.55, Color.LIME_GREEN)

	_viz_imm.surface_end()


func _viz_draw_aabb(b: AABB, c: Color) -> void:
	var p := b.position
	var s := b.size
	var pts := [
		p, p + Vector3(s.x, 0, 0), p + Vector3(s.x, 0, s.z), p + Vector3(0, 0, s.z),
		p + Vector3(0, s.y, 0), p + Vector3(s.x, s.y, 0), p + s, p + Vector3(0, s.y, s.z)
	]
	var edges := [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]]
	for e in edges:
		_viz_imm.surface_set_color(c)
		_viz_imm.surface_add_vertex(pts[e[0]])
		_viz_imm.surface_set_color(c)
		_viz_imm.surface_add_vertex(pts[e[1]])


func _viz_draw_cross(center: Vector3, r: float, c: Color) -> void:
	for d in [Vector3(r, 0, 0), Vector3(0, r, 0), Vector3(0, 0, r)]:
		_viz_imm.surface_set_color(c)
		_viz_imm.surface_add_vertex(center - d)
		_viz_imm.surface_set_color(c)
		_viz_imm.surface_add_vertex(center + d)


func _viz_draw_beacon(base: Vector3, top_y: float, r: float, c: Color) -> void:
	_viz_imm.surface_set_color(c)
	_viz_imm.surface_add_vertex(base)
	_viz_imm.surface_set_color(c)
	_viz_imm.surface_add_vertex(Vector3(base.x, top_y, base.z))
	_viz_draw_cross(Vector3(base.x, (base.y + top_y) * 0.5, base.z), r, c)
