extends VBoxContainer
class_name CozyMultiplayerUI
## Cozy Woodland LAN Co-op tab panel embedded inside SettingsMenu.
## Supports Hosting (2..6 players), auto UDP LAN/Hotspot discovery, Direct IP+Port join,
## live Roster with slot color badges & RTT ping, Host kick controls, and clean Leave.

const CozyThemeScript := preload("res://script/ui/cozy_theme.gd")

var _net_mgr: Node = null
var _max_players_sel: int = 6
var _tab_active: bool = false

var _name_edit: LineEdit = null
var _save_name_btn: Button = null
var _ip_label: Label = null
var _notice_label: Label = null

var _offline_box: VBoxContainer = null
var _room_name_edit: LineEdit = null
var _max_val_label: Label = null
var _rooms_status_label: Label = null
var _rooms_list: VBoxContainer = null
var _direct_ip_edit: LineEdit = null
var _direct_port_edit: LineEdit = null

var _connecting_box: VBoxContainer = null
var _connecting_label: Label = null

var _lobby_box: VBoxContainer = null
var _lobby_title_label: Label = null
var _lobby_meta_label: Label = null
var _roster_list: VBoxContainer = null


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_mgr = get_node_or_null("/root/NetworkManager")
	_build_ui()
	_connect_network_signals()
	_sync_profile_fields()
	refresh_all()


func set_tab_active(active: bool) -> void:
	_tab_active = active
	if _net_mgr == null:
		_net_mgr = get_node_or_null("/root/NetworkManager")
	if _net_mgr != null and _net_mgr.has_method("set_discovery_listening"):
		var should_scan := active and (not bool(_net_mgr.call("is_mp_active")))
		_net_mgr.call("set_discovery_listening", should_scan)
	if active:
		_sync_profile_fields()
		refresh_all()


func refresh_all() -> void:
	_refresh_ip_label()
	_refresh_state()
	_refresh_roster()
	_refresh_discovered_rooms()


func _connect_network_signals() -> void:
	if _net_mgr == null:
		return
	if not _net_mgr.is_connected("room_state_changed", _on_room_state_changed):
		_net_mgr.connect("room_state_changed", _on_room_state_changed)
	if not _net_mgr.is_connected("roster_updated", _on_roster_updated):
		_net_mgr.connect("roster_updated", _on_roster_updated)
	if not _net_mgr.is_connected("discovered_rooms_changed", _on_discovered_rooms_changed):
		_net_mgr.connect("discovered_rooms_changed", _on_discovered_rooms_changed)
	if not _net_mgr.is_connected("network_notice", _on_network_notice):
		_net_mgr.connect("network_notice", _on_network_notice)
	if not _net_mgr.is_connected("connection_failed_notice", _on_connection_failed_notice):
		_net_mgr.connect("connection_failed_notice", _on_connection_failed_notice)


func _build_ui() -> void:
	# 1. Profile & LAN IP Row
	var profile_card := _make_card(8)
	add_child(profile_card)
	var prof_vbox := VBoxContainer.new()
	prof_vbox.add_theme_constant_override("separation", 5)
	profile_card.add_child(prof_vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 6)
	prof_vbox.add_child(top_row)

	var name_lbl := Label.new()
	name_lbl.text = "Name:"
	CozyThemeScript.apply_font(name_lbl, true, 12, CozyThemeScript.TEXT_CREAM, true)
	top_row.add_child(name_lbl)

	_name_edit = _make_line_edit("Survivor Name", 16)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_submitted.connect(func(_t: String) -> void: _on_save_name_pressed())
	top_row.add_child(_name_edit)

	_save_name_btn = _make_btn("Save", CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 12)
	_save_name_btn.custom_minimum_size = Vector2(58.0, 28.0)
	_save_name_btn.pressed.connect(_on_save_name_pressed)
	top_row.add_child(_save_name_btn)

	_ip_label = Label.new()
	_ip_label.text = "My LAN IP: 127.0.0.1"
	CozyThemeScript.apply_font(_ip_label, false, 11, CozyThemeScript.ACCENT_HONEY, true)
	prof_vbox.add_child(_ip_label)

	# Inline feedback line
	_notice_label = Label.new()
	_notice_label.text = ""
	_notice_label.visible = false
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CozyThemeScript.apply_font(_notice_label, false, 11, CozyThemeScript.ACCENT_PINE, true)
	add_child(_notice_label)

	# 2. Offline View (Host + Nearby Scan + Direct Join)
	_offline_box = VBoxContainer.new()
	_offline_box.add_theme_constant_override("separation", 8)
	add_child(_offline_box)

	# Host Card
	var host_card := _make_card(10)
	_offline_box.add_child(host_card)
	var host_v := VBoxContainer.new()
	host_v.add_theme_constant_override("separation", 6)
	host_card.add_child(host_v)

	var host_hdr := Label.new()
	host_hdr.text = "Host LAN Camp"
	CozyThemeScript.apply_font(host_hdr, true, 13, CozyThemeScript.ACCENT_HONEY, true)
	host_v.add_child(host_hdr)

	var room_row := HBoxContainer.new()
	room_row.add_theme_constant_override("separation", 6)
	host_v.add_child(room_row)

	_room_name_edit = _make_line_edit("Camp Name (optional)", 26)
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_row.add_child(_room_name_edit)

	var host_btn := _make_btn("Host LAN", Color(0.18, 0.28, 0.16, 0.95), Color(0.55, 0.84, 0.56, 0.65), 12)
	host_btn.custom_minimum_size = Vector2(92.0, 28.0)
	host_btn.pressed.connect(_on_host_pressed)
	room_row.add_child(host_btn)

	var max_row := HBoxContainer.new()
	max_row.add_theme_constant_override("separation", 6)
	host_v.add_child(max_row)

	var max_lbl := Label.new()
	max_lbl.text = "Max Survivors (2 - 6):"
	max_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CozyThemeScript.apply_font(max_lbl, false, 12, CozyThemeScript.TEXT_MUTED, true)
	max_row.add_child(max_lbl)

	var minus_btn := _make_btn("-", CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 13)
	minus_btn.custom_minimum_size = Vector2(30.0, 26.0)
	minus_btn.pressed.connect(func() -> void: _adjust_max_players(-1))
	max_row.add_child(minus_btn)

	_max_val_label = Label.new()
	_max_val_label.text = str(_max_players_sel)
	_max_val_label.custom_minimum_size = Vector2(26.0, 0.0)
	_max_val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(_max_val_label, true, 13, CozyThemeScript.TEXT_CREAM, true)
	max_row.add_child(_max_val_label)

	var plus_btn := _make_btn("+", CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 13)
	plus_btn.custom_minimum_size = Vector2(30.0, 26.0)
	plus_btn.pressed.connect(func() -> void: _adjust_max_players(1))
	max_row.add_child(plus_btn)

	# Nearby LAN Discovery Card
	var scan_card := _make_card(10)
	_offline_box.add_child(scan_card)
	var scan_v := VBoxContainer.new()
	scan_v.add_theme_constant_override("separation", 5)
	scan_card.add_child(scan_v)

	var scan_hdr_row := HBoxContainer.new()
	scan_hdr_row.add_theme_constant_override("separation", 6)
	scan_v.add_child(scan_hdr_row)

	var scan_hdr := Label.new()
	scan_hdr.text = "Nearby LAN Camps"
	scan_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	CozyThemeScript.apply_font(scan_hdr, true, 13, CozyThemeScript.ACCENT_HONEY, true)
	scan_hdr_row.add_child(scan_hdr)

	var refresh_btn := _make_btn("Scan", CozyThemeScript.BG_BUTTON, CozyThemeScript.BORDER_WARM, 11)
	refresh_btn.custom_minimum_size = Vector2(60.0, 24.0)
	refresh_btn.pressed.connect(_on_refresh_scan_pressed)
	scan_hdr_row.add_child(refresh_btn)

	_rooms_status_label = Label.new()
	_rooms_status_label.text = "Listening for camps on Wi-Fi / Hotspot..."
	_rooms_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CozyThemeScript.apply_font(_rooms_status_label, false, 11, CozyThemeScript.TEXT_MUTED, true)
	scan_v.add_child(_rooms_status_label)

	_rooms_list = VBoxContainer.new()
	_rooms_list.add_theme_constant_override("separation", 4)
	scan_v.add_child(_rooms_list)

	# Direct IP Card
	var direct_card := _make_card(10)
	_offline_box.add_child(direct_card)
	var dir_v := VBoxContainer.new()
	dir_v.add_theme_constant_override("separation", 5)
	direct_card.add_child(dir_v)

	var dir_hdr := Label.new()
	dir_hdr.text = "Direct Join by LAN IP"
	CozyThemeScript.apply_font(dir_hdr, true, 12, CozyThemeScript.TEXT_CREAM, true)
	dir_v.add_child(dir_hdr)

	var dir_row := HBoxContainer.new()
	dir_row.add_theme_constant_override("separation", 6)
	dir_v.add_child(dir_row)

	_direct_ip_edit = _make_line_edit("LAN IP or Tailscale 100.x.y.z", 45)
	_direct_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_direct_ip_edit.text_submitted.connect(func(_t: String) -> void: _on_join_ip_pressed())
	dir_row.add_child(_direct_ip_edit)

	_direct_port_edit = _make_line_edit("27840", 5)
	_direct_port_edit.text = "27840"
	_direct_port_edit.custom_minimum_size = Vector2(64.0, 0.0)
	dir_row.add_child(_direct_port_edit)

	var join_ip_btn := _make_btn("Join IP", Color(0.22, 0.24, 0.34, 0.94), Color(0.55, 0.72, 0.94, 0.62), 12)
	join_ip_btn.custom_minimum_size = Vector2(76.0, 28.0)
	join_ip_btn.pressed.connect(_on_join_ip_pressed)
	dir_row.add_child(join_ip_btn)

	# 3. Connecting View
	_connecting_box = VBoxContainer.new()
	_connecting_box.add_theme_constant_override("separation", 8)
	_connecting_box.visible = false
	add_child(_connecting_box)

	var conn_card := _make_card(12)
	_connecting_box.add_child(conn_card)
	var conn_v := VBoxContainer.new()
	conn_v.add_theme_constant_override("separation", 8)
	conn_card.add_child(conn_v)

	_connecting_label = Label.new()
	_connecting_label.text = "Connecting to LAN host..."
	_connecting_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	CozyThemeScript.apply_font(_connecting_label, true, 13, CozyThemeScript.ACCENT_HONEY, true)
	conn_v.add_child(_connecting_label)

	var cancel_btn := _make_btn("Cancel Connection", Color(0.28, 0.12, 0.11, 0.90), Color(0.84, 0.44, 0.40, 0.62), 12)
	cancel_btn.pressed.connect(_on_leave_pressed)
	conn_v.add_child(cancel_btn)

	# 4. In-Room Lobby View
	_lobby_box = VBoxContainer.new()
	_lobby_box.add_theme_constant_override("separation", 8)
	_lobby_box.visible = false
	add_child(_lobby_box)

	var lobby_card := _make_card(10)
	_lobby_box.add_child(lobby_card)
	var lobby_v := VBoxContainer.new()
	lobby_v.add_theme_constant_override("separation", 5)
	lobby_card.add_child(lobby_v)

	_lobby_title_label = Label.new()
	_lobby_title_label.text = "CAMP ACTIVE"
	CozyThemeScript.apply_font(_lobby_title_label, true, 14, CozyThemeScript.ACCENT_PINE, true)
	lobby_v.add_child(_lobby_title_label)

	_lobby_meta_label = Label.new()
	_lobby_meta_label.text = ""
	_lobby_meta_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	CozyThemeScript.apply_font(_lobby_meta_label, false, 11, CozyThemeScript.TEXT_MUTED, true)
	lobby_v.add_child(_lobby_meta_label)

	var roster_card := _make_card(10)
	_lobby_box.add_child(roster_card)
	var roster_v := VBoxContainer.new()
	roster_v.add_theme_constant_override("separation", 5)
	roster_card.add_child(roster_v)

	var roster_hdr := Label.new()
	roster_hdr.text = "Survivors in Camp (Separate 7/7 Bundles)"
	CozyThemeScript.apply_font(roster_hdr, true, 12, CozyThemeScript.ACCENT_HONEY, true)
	roster_v.add_child(roster_hdr)

	_roster_list = VBoxContainer.new()
	_roster_list.add_theme_constant_override("separation", 4)
	roster_v.add_child(_roster_list)

	var leave_btn := _make_btn("Leave Camp", Color(0.28, 0.12, 0.11, 0.90), Color(0.84, 0.44, 0.40, 0.62), 12)
	leave_btn.custom_minimum_size = Vector2(0.0, 30.0)
	leave_btn.pressed.connect(_on_leave_pressed)
	_lobby_box.add_child(leave_btn)


func _make_card(pad: int = 10) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_theme_stylebox_override("panel", CozyThemeScript.make_pill(CozyThemeScript.BG_SUBPANEL, CozyThemeScript.BORDER_WARM, 11, pad, 8, false))
	return pc


func _make_line_edit(placeholder: String, max_len: int) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.max_length = max_len
	le.focus_mode = Control.FOCUS_ALL
	var fr := CozyThemeScript.font_regular()
	if fr != null:
		le.add_theme_font_override("font", fr)
	le.add_theme_font_size_override("font_size", 12)
	le.add_theme_color_override("font_color", CozyThemeScript.TEXT_CREAM)
	le.add_theme_color_override("font_placeholder_color", CozyThemeScript.TEXT_MUTED)
	le.add_theme_stylebox_override("normal", CozyThemeScript.make_pill(Color(0.06, 0.05, 0.042, 0.92), CozyThemeScript.BORDER_WARM, 8, 8, 4, false))
	le.add_theme_stylebox_override("focus", CozyThemeScript.make_pill(Color(0.09, 0.075, 0.062, 0.98), CozyThemeScript.ACCENT_HONEY, 8, 8, 4, false))
	return le


func _make_btn(label: String, bg: Color, border: Color, font_sz: int) -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	CozyThemeScript.apply_button(b, bg, border, font_sz, 8, 10, 4)
	return b


func _sync_profile_fields() -> void:
	if _net_mgr == null:
		return
	var disk_profile: Dictionary = {}
	if not DisplayServer.get_name().to_lower().contains("headless") and FileAccess.file_exists("user://player_profile.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://player_profile.json"))
		if parsed is Dictionary:
			disk_profile = parsed as Dictionary

	var cur_name := str(_net_mgr.get("local_name"))
	var cached_name := str(disk_profile.get("name", "")).strip_edges()
	if _name_edit != null and not _name_edit.has_focus():
		_name_edit.text = cached_name if (cur_name.begins_with("Survivor-") and not cached_name.is_empty()) else cur_name
	if _room_name_edit != null:
		_room_name_edit.placeholder_text = "%s's Camp" % (_name_edit.text if (_name_edit != null and not _name_edit.text.is_empty()) else cur_name)
		var saved_room := str(_net_mgr.get("saved_room_name")) if _net_mgr.get("saved_room_name") != null else str(disk_profile.get("room_name", ""))
		if _room_name_edit.text.is_empty() and not _room_name_edit.has_focus() and not saved_room.is_empty():
			_room_name_edit.text = saved_room
	if _direct_ip_edit != null and _direct_ip_edit.text.is_empty() and not _direct_ip_edit.has_focus():
		var dip := str(_net_mgr.get("last_direct_ip")) if _net_mgr.get("last_direct_ip") != null else ""
		if dip.is_empty():
			dip = str(disk_profile.get("last_direct_ip", ""))
		if not dip.is_empty():
			_direct_ip_edit.text = dip
	if _direct_port_edit != null and not _direct_port_edit.has_focus():
		var dport := int(_net_mgr.get("last_direct_port")) if _net_mgr.get("last_direct_port") != null else int(disk_profile.get("last_direct_port", 27840))
		if dport >= 1024 and dport <= 65535 and (_direct_port_edit.text.is_empty() or _direct_port_edit.text == "27840"):
			_direct_port_edit.text = str(dport)


func _refresh_ip_label() -> void:
	if _ip_label == null or _net_mgr == null:
		return
	var ip := str(_net_mgr.call("get_primary_lan_ip"))
	var ts_ip: String = str(_net_mgr.call("get_tailscale_ip")) if _net_mgr.has_method("get_tailscale_ip") else ""
	if not ts_ip.is_empty():
		_ip_label.text = "LAN: %s | Tailscale: %s (Port %d)" % [ip, ts_ip, int(_net_mgr.get("active_port"))]
	else:
		_ip_label.text = "My LAN IP: %s   (Port %d)" % [ip, int(_net_mgr.get("active_port"))]


func _refresh_state() -> void:
	if _net_mgr == null:
		return
	var is_conn := bool(_net_mgr.call("is_connecting_client"))
	var is_act := bool(_net_mgr.call("is_mp_active"))
	var is_hst := bool(_net_mgr.call("is_mp_host"))

	_offline_box.visible = (not is_conn) and (not is_act)
	_connecting_box.visible = is_conn
	_lobby_box.visible = is_act and (not is_conn)

	if _tab_active and _net_mgr.has_method("set_discovery_listening"):
		_net_mgr.call("set_discovery_listening", _offline_box.visible)

	if _lobby_box.visible:
		var r_name := str(_net_mgr.get("room_name"))
		var p_cnt := int(_net_mgr.call("get_player_count"))
		var m_cnt := int(_net_mgr.get("max_players"))
		var port := int(_net_mgr.get("active_port"))
		if is_hst:
			var lan_ip := str(_net_mgr.call("get_primary_lan_ip"))
			var ts_ip := str(_net_mgr.call("get_tailscale_ip")) if _net_mgr.has_method("get_tailscale_ip") else ""
			_lobby_title_label.text = "HOSTING: %s (%d / %d)" % [r_name, p_cnt, m_cnt]
			_lobby_title_label.add_theme_color_override("font_color", CozyThemeScript.ACCENT_PINE)
			if not ts_ip.is_empty():
				_lobby_meta_label.text = "Wi-Fi: %s:%d | Tailscale: %s:%d" % [lan_ip, port, ts_ip, port]
			else:
				_lobby_meta_label.text = "Tell friends on same Wi-Fi/Hotspot: %s:%d" % [lan_ip, port]
		else:
			_lobby_title_label.text = "CONNECTED: %s (%d / %d)" % [r_name, p_cnt, m_cnt]
			_lobby_title_label.add_theme_color_override("font_color", CozyThemeScript.ACCENT_WATER)
			_lobby_meta_label.text = "Host manages day time, weather & world sticks. Push friends carefully!"


func _refresh_roster() -> void:
	if _roster_list == null or _net_mgr == null:
		return
	for c in _roster_list.get_children():
		c.queue_free()

	var peer_dict_var: Variant = _net_mgr.get("peers")
	if not (peer_dict_var is Dictionary):
		return
	var peer_dict: Dictionary = peer_dict_var
	var ids: Array[int] = []
	for k in peer_dict.keys():
		ids.append(int(k))
	ids.sort_custom(func(a: int, b: int) -> bool:
		var sa: int = int((peer_dict[a] as Dictionary).get("slot", 99))
		var sb: int = int((peer_dict[b] as Dictionary).get("slot", 99))
		return sa < sb
	)

	var my_id := int(_net_mgr.call("get_local_peer_id"))
	var am_host := bool(_net_mgr.call("is_mp_host"))

	for pid in ids:
		var info: Dictionary = peer_dict[pid]
		var pname := str(info.get("name", "Survivor"))
		var slot := int(info.get("slot", 0))
		var ping := int(info.get("ping_ms", 0))
		var col_v: Variant = _net_mgr.call("get_slot_color", slot)
		var scol: Color = col_v as Color if col_v is Color else CozyThemeScript.ACCENT_HONEY

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_roster_list.add_child(row)

		var swatch := ColorRect.new()
		swatch.color = scol
		swatch.custom_minimum_size = Vector2(10.0, 16.0)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)

		var tags := ""
		if pid == 1:
			tags += " (Host)"
		if pid == my_id:
			tags += " (You)"

		var name_lbl := Label.new()
		name_lbl.text = pname + tags
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		CozyThemeScript.apply_font(name_lbl, pid == my_id, 12, CozyThemeScript.TEXT_CREAM, true)
		row.add_child(name_lbl)

		var ping_lbl := Label.new()
		ping_lbl.text = "Host" if pid == 1 else ("%d ms" % ping)
		CozyThemeScript.apply_font(ping_lbl, false, 11, CozyThemeScript.TEXT_MUTED, true)
		row.add_child(ping_lbl)

		if am_host and pid > 1:
			var kick_btn := _make_btn("Kick", Color(0.32, 0.14, 0.12, 0.90), Color(0.86, 0.46, 0.42, 0.58), 11)
			kick_btn.custom_minimum_size = Vector2(46.0, 22.0)
			var captured_pid := pid
			kick_btn.pressed.connect(func() -> void:
				if _net_mgr != null:
					_net_mgr.call("kick_peer", captured_pid)
			)
			row.add_child(kick_btn)


func _refresh_discovered_rooms() -> void:
	if _rooms_list == null or _net_mgr == null:
		return
	for c in _rooms_list.get_children():
		c.queue_free()

	var scan_err := str(_net_mgr.call("get_scanner_error"))
	if not scan_err.is_empty():
		_rooms_status_label.text = scan_err
		_rooms_status_label.add_theme_color_override("font_color", Color(0.95, 0.68, 0.40))
		return

	var rooms_v: Variant = _net_mgr.get("discovered_rooms")
	var rooms: Dictionary = rooms_v as Dictionary if rooms_v is Dictionary else {}
	if rooms.is_empty():
		_rooms_status_label.text = "Listening for camps on Wi-Fi / Hotspot (auto-updates)..."
		_rooms_status_label.add_theme_color_override("font_color", CozyThemeScript.TEXT_MUTED)
		return

	_rooms_status_label.text = "Found %d LAN camp(s):" % rooms.size()
	_rooms_status_label.add_theme_color_override("font_color", CozyThemeScript.ACCENT_PINE)

	for key in rooms.keys():
		var r: Dictionary = rooms[key]
		var rip := str(r.get("ip", "127.0.0.1"))
		var rport := int(r.get("port", 27840))
		var rname := str(r.get("room", "LAN Camp"))
		var rhost := str(r.get("host", "Host"))
		var pcur := int(r.get("players", 1))
		var pmax := int(r.get("max_players", 6))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_rooms_list.add_child(row)

		var lbl := Label.new()
		lbl.text = "%s (%s)  [%d/%d]" % [rname, rhost, pcur, pmax]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		CozyThemeScript.apply_font(lbl, false, 12, CozyThemeScript.TEXT_CREAM, true)
		row.add_child(lbl)

		var jbtn := _make_btn("Join", Color(0.18, 0.28, 0.16, 0.94), Color(0.55, 0.84, 0.56, 0.62), 11)
		jbtn.custom_minimum_size = Vector2(56.0, 24.0)
		jbtn.disabled = pcur >= pmax
		jbtn.pressed.connect(func() -> void: _join_target(rip, rport))
		row.add_child(jbtn)


func _adjust_max_players(delta_val: int) -> void:
	_max_players_sel = clampi(_max_players_sel + delta_val, 2, 6)
	if _max_val_label != null:
		_max_val_label.text = str(_max_players_sel)


func _on_save_name_pressed() -> void:
	if _net_mgr == null or _name_edit == null:
		return
	var applied := str(_net_mgr.call("set_local_name", _name_edit.text))
	_name_edit.text = applied
	_show_notice("Name '%s' saved for future sessions." % applied, false)
	if _room_name_edit != null and _room_name_edit.text.is_empty():
		_room_name_edit.placeholder_text = "%s's Camp" % applied


func _on_host_pressed() -> void:
	if _net_mgr == null:
		return
	_on_save_name_pressed()
	var rname := _room_name_edit.text if _room_name_edit != null else ""
	_net_mgr.call("host_room", rname, _max_players_sel, 27840)


func _on_refresh_scan_pressed() -> void:
	if _net_mgr == null:
		return
	_net_mgr.call("clear_discovered_rooms")
	_net_mgr.call("set_discovery_listening", false)
	_net_mgr.call("set_discovery_listening", true)
	_refresh_discovered_rooms()


func _on_join_ip_pressed() -> void:
	if _direct_ip_edit == null:
		return
	var port := 27840
	if _direct_port_edit != null and _direct_port_edit.text.strip_edges().is_valid_int():
		port = clampi(_direct_port_edit.text.strip_edges().to_int(), 1024, 65535)
	_join_target(_direct_ip_edit.text, port)


func _join_target(ip: String, port: int) -> void:
	if _net_mgr == null:
		return
	if _name_edit != null and not _name_edit.text.strip_edges().is_empty():
		_net_mgr.call("set_local_name", _name_edit.text)
	_net_mgr.call("join_room", ip, port)


func _on_leave_pressed() -> void:
	if _net_mgr != null:
		_net_mgr.call("leave_session", "Left LAN camp.")


func _show_notice(msg: String, is_warn: bool) -> void:
	if _notice_label == null:
		return
	_notice_label.text = msg
	_notice_label.visible = not msg.is_empty()
	_notice_label.add_theme_color_override("font_color", Color(0.95, 0.56, 0.44) if is_warn else CozyThemeScript.ACCENT_PINE)


func _on_room_state_changed() -> void:
	refresh_all()


func _on_roster_updated() -> void:
	_sync_profile_fields()
	_refresh_state()
	_refresh_roster()


func _on_discovered_rooms_changed() -> void:
	_refresh_discovered_rooms()


func _on_network_notice(msg: String, is_warn: bool) -> void:
	_show_notice(msg, is_warn)


func _on_connection_failed_notice(reason: String) -> void:
	_show_notice(reason, true)
	refresh_all()
