extends Node
## LAN-only Co-op Multiplayer Director (ENet + UDP LAN/Hotspot Discovery + Direct IP).
## Supports 2..6 players (hard cap 6) with separate 7/7 stick bundles per survivor.
## Offline solo by default (binds no network sockets until Host or Scan/Join is used).

signal room_state_changed
signal roster_updated
signal discovered_rooms_changed
signal network_notice(message: String, is_warn: bool)
signal connection_failed_notice(reason: String)
signal chat_message_received(sender_id: int, sender_name: String, slot: int, message: String, is_self: bool)

const DEFAULT_PORT: int = 27840
const DISCOVERY_PORT: int = 27841
const DISCOVERY_MAGIC: String = "VINDIGO_LAN_V1"
const MIN_MAX_PLAYERS: int = 2
const MAX_PLAYERS_HARD_CAP: int = 6
const DEFAULT_MAX_PLAYERS: int = 6

const PLAYER_SCENE_PATH: String = "res://scene/player.tscn"
const SPAWN_ORIGIN := Vector3(-1.3536268, 6.2, -1.0809622)
const PROFILE_CACHE_PATH: String = "user://player_profile.json"

const SLOT_COLORS: Array[Color] = [
	Color(0.86, 0.65, 0.28, 1.0), # Slot 0: Ochre Honey
	Color(0.38, 0.68, 0.45, 1.0), # Slot 1: Pine Sage
	Color(0.78, 0.34, 0.29, 1.0), # Slot 2: Rust Ember
	Color(0.36, 0.58, 0.80, 1.0), # Slot 3: Dusk Azure
	Color(0.66, 0.44, 0.72, 1.0), # Slot 4: Heath Plum
	Color(0.78, 0.72, 0.58, 1.0), # Slot 5: Birch Sand
]

const SLOT_SPAWN_OFFSETS: Array[Vector2] = [
	Vector2(0.0, 0.0),
	Vector2(1.55, 0.45),
	Vector2(-1.55, 0.45),
	Vector2(1.30, 1.65),
	Vector2(-1.30, 1.65),
	Vector2(0.0, 2.05),
]

var local_name: String = ""
var room_name: String = ""
var max_players: int = DEFAULT_MAX_PLAYERS
var active_port: int = DEFAULT_PORT

## Connected peers: peer_id (int) -> {"name": String, "slot": int, "ping_ms": int}
var peers: Dictionary = {}
## Live player CharacterBody3D map: peer_id (int) -> Node3D
var player_nodes: Dictionary = {}
## Discovered LAN rooms: "ip:port" -> {"ip": String, "port": int, "room": String, "host": String, "players": int, "max_players": int, "last_seen": int}
var discovered_rooms: Dictionary = {}

var _is_connecting: bool = false
var _connect_timeout: float = 0.0
var _connect_target_label: String = ""
var last_host_ip: String = ""
var last_direct_ip: String = ""
var last_direct_port: int = DEFAULT_PORT
var saved_room_name: String = ""

var _beacon_sender: PacketPeerUDP = null
var _beacon_accum: float = 0.0

var _scanner_udp: PacketPeerUDP = null
var _scanner_active: bool = false
var _scanner_error: String = ""
var _scanner_prune_accum: float = 0.0
var _ping_accum: float = 0.0

var _player_scene_res: PackedScene = null
var _pending_leave_reason: String = ""
var _pending_rejects: Dictionary = {}
var _has_local_setup: bool = false
var _in_leave: bool = false
var _beacon_sid: int = 0
var _lp_rx_rev: int = 0
var _lp_rx_total: int = 0
var _lp_rx_expected: int = 0
var _lp_rx_chunks: Dictionary = {}


func _ready() -> void:
	_load_profile_cache()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if local_name.is_empty():
		local_name = "Survivor-%02d" % rng.randi_range(10, 99)
	if room_name.is_empty():
		room_name = saved_room_name if not saved_room_name.is_empty() else ("%s's Camp" % local_name)

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	_close_beacon_sender()
	set_discovery_listening(false)
	if multiplayer.has_multiplayer_peer():
		var mp := multiplayer.multiplayer_peer
		multiplayer.multiplayer_peer = null
		if mp != null:
			mp.close()


func _process(delta: float) -> void:
	if _is_connecting:
		_connect_timeout -= delta
		if _connect_timeout <= 0.0:
			_is_connecting = false
			var reason := "Timed out connecting to %s." % _connect_target_label
			leave_session("")
			emit_signal("connection_failed_notice", reason)
			emit_signal("network_notice", reason, true)

	if is_mp_host():
		_beacon_accum += delta
		if _beacon_accum >= 0.90:
			_beacon_accum = 0.0
			_send_lan_beacon()

		_ping_accum += delta
		if _ping_accum >= 1.50:
			_ping_accum = 0.0
			_refresh_host_pings()

	if _scanner_active:
		_poll_discovery_packets()
		_scanner_prune_accum += delta
		if _scanner_prune_accum >= 1.0:
			_scanner_prune_accum = 0.0
			_prune_stale_rooms()


# ---------------------------------------------------------------------------
# Status Queries & Helpers
# ---------------------------------------------------------------------------
func is_mp_active() -> bool:
	if not is_inside_tree() or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return false
	var mp := multiplayer.multiplayer_peer
	if mp == null or mp is OfflineMultiplayerPeer:
		return false
	return mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func is_mp_host() -> bool:
	return is_mp_active() and multiplayer.is_server()


func is_mp_client() -> bool:
	return is_mp_active() and not multiplayer.is_server()


func is_connecting_client() -> bool:
	return _is_connecting


func is_room_ready() -> bool:
	return is_mp_host() or (is_mp_client() and _has_local_setup)


func _get_valid_player_node(pid: int) -> Node3D:
	var raw: Variant = player_nodes.get(pid, null)
	if raw == null or not is_instance_valid(raw):
		return null
	return raw as Node3D


func get_local_peer_id() -> int:
	if is_mp_active():
		return multiplayer.get_unique_id()
	return 1


func get_slot_color(slot: int) -> Color:
	if SLOT_COLORS.is_empty():
		return Color.WHITE
	return SLOT_COLORS[posmod(slot, SLOT_COLORS.size())]


func get_local_player() -> Node3D:
	var tree := get_tree()
	if tree == null:
		return null
	var lp := tree.get_nodes_in_group("local_player")
	if not lp.is_empty() and is_instance_valid(lp[0]):
		return lp[0] as Node3D
	var main_p := get_node_or_null("/root/Main/Player") as Node3D
	if main_p != null and is_instance_valid(main_p):
		return main_p
	var ps := tree.get_nodes_in_group("player")
	if not ps.is_empty() and is_instance_valid(ps[0]):
		return ps[0] as Node3D
	return null


func set_local_name(new_name: String) -> String:
	var cleaned := _sanitize_name(new_name)
	if cleaned.is_empty():
		return local_name
	var prev_default_room := "%s's Camp" % local_name
	local_name = cleaned
	if room_name.is_empty() or room_name == prev_default_room:
		room_name = "%s's Camp" % local_name
	_save_profile_cache()
	if is_mp_host():
		if peers.has(1):
			(peers[1] as Dictionary)["name"] = local_name
		var lp := get_local_player()
		if lp != null and lp.has_method("set_player_display_name"):
			lp.call("set_player_display_name", local_name)
		_broadcast_roster()
	elif is_mp_client():
		var lp2 := get_local_player()
		if lp2 != null and lp2.has_method("set_player_display_name"):
			lp2.call("set_player_display_name", local_name)
		_rpc_update_my_name.rpc_id(1, local_name)
	emit_signal("roster_updated")
	return local_name


func get_local_lan_ips() -> PackedStringArray:
	var preferred := PackedStringArray()
	var others := PackedStringArray()
	for addr in IP.get_local_addresses():
		if "." not in addr or ":" in addr:
			continue
		if addr.begins_with("127.") or addr.begins_with("169.254."):
			continue
		if _is_private_ipv4(addr):
			if addr not in preferred:
				preferred.append(addr)
		elif addr not in others:
			others.append(addr)
	for o in others:
		preferred.append(o)
	if preferred.is_empty():
		preferred.append("127.0.0.1")
	return preferred


func get_primary_lan_ip() -> String:
	var ips := get_local_lan_ips()
	return ips[0] if not ips.is_empty() else "127.0.0.1"


func get_tailscale_ip() -> String:
	for addr in IP.get_local_addresses():
		if _is_tailscale_ipv4(addr):
			return addr
	return ""


func get_scanner_error() -> String:
	return _scanner_error


func get_player_count() -> int:
	if not is_mp_active():
		return 1
	return maxi(1, peers.size())


# ---------------------------------------------------------------------------
# Session Lifecycle: Host / Join / Leave
# ---------------------------------------------------------------------------
func host_room(p_room_name: String = "", p_max_players: int = DEFAULT_MAX_PLAYERS, p_port: int = DEFAULT_PORT) -> Dictionary:
	leave_session("")
	set_discovery_listening(false)

	max_players = clampi(p_max_players, MIN_MAX_PLAYERS, MAX_PLAYERS_HARD_CAP)
	active_port = clampi(p_port, 1024, 65535)
	var clean_room := p_room_name.strip_edges().substr(0, 26)
	saved_room_name = clean_room
	room_name = clean_room if not clean_room.is_empty() else ("%s's Camp" % local_name)
	_save_profile_cache()

	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_server(active_port, MAX_PLAYERS_HARD_CAP + 2)
	if err != OK:
		var msg := "Failed to host on port %d (err=%d)." % [active_port, err]
		emit_signal("network_notice", msg, true)
		return {"ok": false, "error": msg}

	multiplayer.multiplayer_peer = enet
	_is_connecting = false
	_has_local_setup = true
	_pending_rejects.clear()
	_pending_leave_reason = ""
	_beacon_sid = int(randi() & 0x7fffffff) | 1

	peers.clear()
	player_nodes.clear()
	peers[1] = {"name": local_name, "slot": 0, "ping_ms": 0}

	var lp := get_local_player()
	if lp != null:
		if lp.has_method("configure_network_identity"):
			lp.call("configure_network_identity", 1, 0, local_name, true)
		player_nodes[1] = lp

	_open_beacon_sender()
	_beacon_accum = 0.90
	_send_lan_beacon()

	emit_signal("room_state_changed")
	emit_signal("roster_updated")
	var info := "Hosting LAN camp '%s' (max %d) on %s:%d" % [room_name, max_players, get_primary_lan_ip(), active_port]
	emit_signal("network_notice", info, false)
	return {"ok": true, "ip": get_primary_lan_ip(), "port": active_port, "max_players": max_players}


func join_room(ip: String, p_port: int = DEFAULT_PORT) -> Dictionary:
	var target_ip := ip.strip_edges()
	if target_ip.is_empty():
		var empty_err := "Enter a valid LAN IP address."
		emit_signal("network_notice", empty_err, true)
		return {"ok": false, "error": empty_err}

	leave_session("")
	active_port = clampi(p_port, 1024, 65535)
	last_host_ip = target_ip
	if target_ip != "127.0.0.1" and target_ip != "localhost":
		last_direct_ip = target_ip
		last_direct_port = active_port
		_save_profile_cache()

	var enet := ENetMultiplayerPeer.new()
	var err := enet.create_client(target_ip, active_port)
	if err != OK:
		var msg := "Could not connect to %s:%d (err=%d)." % [target_ip, active_port, err]
		emit_signal("connection_failed_notice", msg)
		emit_signal("network_notice", msg, true)
		return {"ok": false, "error": msg}

	multiplayer.multiplayer_peer = enet
	_is_connecting = true
	_connect_timeout = 8.0
	_connect_target_label = "%s:%d" % [target_ip, active_port]

	emit_signal("room_state_changed")
	emit_signal("network_notice", "Connecting to LAN host %s..." % _connect_target_label, false)
	return {"ok": true}


func leave_session(notice_msg: String = "Left LAN camp.") -> void:
	if _in_leave:
		return
	_in_leave = true
	var cur_mp := multiplayer.multiplayer_peer if multiplayer.has_multiplayer_peer() else null
	var has_real_peer := cur_mp != null and not (cur_mp is OfflineMultiplayerPeer)
	var had_session := _is_connecting or has_real_peer or peers.size() > 1 or _has_local_setup
	_is_connecting = false
	_has_local_setup = false
	_connect_timeout = 0.0
	_pending_rejects.clear()
	_lp_rx_rev = 0
	_lp_rx_total = 0
	_lp_rx_expected = 0
	_lp_rx_chunks.clear()
	_close_beacon_sender()

	if has_real_peer:
		if cur_mp.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			if multiplayer.is_server():
				for pid in multiplayer.get_peers():
					cur_mp.disconnect_peer(pid, false)
				cur_mp.poll()
			elif 1 in multiplayer.get_peers():
				cur_mp.disconnect_peer(1, false)
				cur_mp.poll()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		cur_mp.close()
	elif cur_mp == null:
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

	_clear_remote_puppets()
	peers.clear()
	player_nodes.clear()

	var lp := get_local_player()
	if lp != null:
		if lp.has_method("configure_network_identity"):
			lp.call("configure_network_identity", 1, 0, local_name, true)
		player_nodes[1] = lp

	_in_leave = false
	if had_session:
		emit_signal("room_state_changed")
		emit_signal("roster_updated")
		if not notice_msg.is_empty():
			emit_signal("network_notice", notice_msg, false)


func kick_peer(target_id: int, reason: String = "Kicked by host.") -> bool:
	if not is_mp_host() or target_id <= 1 or not peers.has(target_id):
		return false
	var kicked_name: String = str((peers[target_id] as Dictionary).get("name", "Player"))
	_pending_rejects[target_id] = true
	_rpc_kicked.rpc_id(target_id, reason)
	var peer_ref := multiplayer.multiplayer_peer
	get_tree().create_timer(0.18).timeout.connect(func() -> void:
		if is_mp_host() and peer_ref != null and peer_ref == multiplayer.multiplayer_peer:
			if target_id in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(target_id, false)
			elif peers.has(target_id):
				_on_peer_disconnected(target_id)
	)
	emit_signal("network_notice", "Removed %s from camp." % kicked_name, false)
	return true


# ---------------------------------------------------------------------------
# Discovery (UDP LAN / Hotspot Beacons)
# ---------------------------------------------------------------------------
func set_discovery_listening(enabled: bool) -> void:
	if enabled == _scanner_active:
		return
	if enabled:
		_scanner_error = ""
		if is_mp_host():
			_scanner_active = false
			return
		var udp := PacketPeerUDP.new()
		var err := udp.bind(DISCOVERY_PORT)
		if err != OK:
			udp.close()
			_scanner_udp = null
			_scanner_active = false
			_scanner_error = "LAN scan port busy on this device; use Direct IP."
			emit_signal("discovered_rooms_changed")
			return
		_scanner_udp = udp
		_scanner_active = true
	else:
		_scanner_active = false
		_scanner_error = ""
		if _scanner_udp != null:
			_scanner_udp.close()
			_scanner_udp = null


func clear_discovered_rooms() -> void:
	discovered_rooms.clear()
	emit_signal("discovered_rooms_changed")


func _open_beacon_sender() -> void:
	_close_beacon_sender()
	var udp := PacketPeerUDP.new()
	udp.set_broadcast_enabled(true)
	var err := udp.bind(0)
	if err != OK:
		udp.close()
		return
	_beacon_sender = udp


func _close_beacon_sender() -> void:
	if _beacon_sender != null:
		_beacon_sender.close()
		_beacon_sender = null


func _send_lan_beacon() -> void:
	if _beacon_sender == null or not is_mp_host():
		return
	var payload := {
		"magic": DISCOVERY_MAGIC,
		"sid": _beacon_sid,
		"port": active_port,
		"room": room_name,
		"host": local_name,
		"players": peers.size(),
		"max": max_players,
	}
	var bytes := JSON.stringify(payload).to_utf8_buffer()
	var targets := PackedStringArray(["255.255.255.255", "127.0.0.1"])
	for ip in get_local_lan_ips():
		var octets := ip.split(".")
		if octets.size() == 4:
			var bcast := "%s.%s.%s.255" % [octets[0], octets[1], octets[2]]
			if bcast not in targets:
				targets.append(bcast)
	for dest in targets:
		_beacon_sender.set_dest_address(dest, DISCOVERY_PORT)
		_beacon_sender.put_packet(bytes)


func _poll_discovery_packets() -> void:
	if _scanner_udp == null:
		return
	var changed := false
	var safety := 0
	while _scanner_udp.get_available_packet_count() > 0 and safety < 24:
		safety += 1
		var pkt := _scanner_udp.get_packet()
		var sender_ip := _scanner_udp.get_packet_ip()
		if sender_ip.is_empty():
			continue
		var txt := pkt.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(txt)
		if not (parsed is Dictionary):
			continue
		var d: Dictionary = parsed
		if str(d.get("magic", "")) != DISCOVERY_MAGIC:
			continue
		var port: int = clampi(int(d.get("port", DEFAULT_PORT)), 1024, 65535)
		var sid: int = int(d.get("sid", 0))
		var key := ("sid_%d" % sid) if sid != 0 else ("%s:%d" % [sender_ip, port])
		var chosen_ip := sender_ip
		if discovered_rooms.has(key):
			var prev_ip := str((discovered_rooms[key] as Dictionary).get("ip", ""))
			if sender_ip == "127.0.0.1" and not prev_ip.is_empty() and prev_ip != "127.0.0.1":
				chosen_ip = prev_ip
		discovered_rooms[key] = {
			"ip": chosen_ip,
			"port": port,
			"room": str(d.get("room", "LAN Camp")),
			"host": str(d.get("host", "Host")),
			"players": maxi(1, int(d.get("players", 1))),
			"max_players": clampi(int(d.get("max", DEFAULT_MAX_PLAYERS)), MIN_MAX_PLAYERS, MAX_PLAYERS_HARD_CAP),
			"last_seen": Time.get_ticks_msec(),
		}
		changed = true
	if changed:
		emit_signal("discovered_rooms_changed")


func _prune_stale_rooms() -> void:
	var now := Time.get_ticks_msec()
	var stale: Array[String] = []
	for key in discovered_rooms.keys():
		var info: Dictionary = discovered_rooms[key]
		if now - int(info.get("last_seen", 0)) > 3600:
			stale.append(str(key))
	if stale.is_empty():
		return
	for k in stale:
		discovered_rooms.erase(k)
	emit_signal("discovered_rooms_changed")


# ---------------------------------------------------------------------------
# ENet Callbacks
# ---------------------------------------------------------------------------
func _schedule_reject_disconnect(peer_id: int, reason: String) -> void:
	_pending_rejects[peer_id] = true
	if peer_id in multiplayer.get_peers():
		_rpc_kicked.rpc_id(peer_id, reason)
	var peer_ref := multiplayer.multiplayer_peer
	get_tree().create_timer(0.18).timeout.connect(func() -> void:
		if is_mp_host() and peer_ref != null and peer_ref == multiplayer.multiplayer_peer:
			if peer_id in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(peer_id, false)
			elif peers.has(peer_id):
				_on_peer_disconnected(peer_id)
	)


func _on_peer_connected(id: int) -> void:
	if is_mp_host():
		if peers.size() >= max_players:
			_schedule_reject_disconnect(id, "Camp is full (%d / %d players)." % [peers.size(), max_players])


func _on_peer_disconnected(id: int) -> void:
	if _in_leave:
		return
	_pending_rejects.erase(id)
	if is_mp_host():
		if peers.has(id):
			var info: Dictionary = peers[id]
			var pname := str(info.get("name", "Player"))
			peers.erase(id)
			_despawn_remote_puppet_local(id)
			_broadcast_roster()
			if not multiplayer.get_peers().is_empty():
				_rpc_despawn_remote_player.rpc(id)
			_send_lan_beacon()
			emit_signal("network_notice", "%s left camp." % pname, false)
	else:
		if id != 1 and peers.has(id):
			peers.erase(id)
			_despawn_remote_puppet_local(id)
			emit_signal("roster_updated")


func _on_connected_to_server() -> void:
	_is_connecting = false
	_has_local_setup = false
	_connect_timeout = 0.0
	set_discovery_listening(false)
	var my_id := multiplayer.get_unique_id()
	peers.clear()
	player_nodes.clear()
	peers[my_id] = {"name": local_name, "slot": 0, "ping_ms": 0}
	var lp := get_local_player()
	if lp != null:
		if lp.has_method("configure_network_identity"):
			lp.call("configure_network_identity", my_id, 0, local_name, true)
		player_nodes[my_id] = lp
	_rpc_register_player.rpc_id(1, local_name)
	emit_signal("room_state_changed")


func _on_connection_failed() -> void:
	if _in_leave:
		return
	var reason := _pending_leave_reason if not _pending_leave_reason.is_empty() else ("Connection failed (%s)." % _connect_target_label)
	_pending_leave_reason = ""
	leave_session("")
	emit_signal("connection_failed_notice", reason)
	emit_signal("network_notice", reason, true)


func _on_server_disconnected() -> void:
	if _in_leave:
		return
	var msg := _pending_leave_reason if not _pending_leave_reason.is_empty() else "Host closed the LAN camp."
	_pending_leave_reason = ""
	leave_session("")
	emit_signal("connection_failed_notice", msg)
	emit_signal("network_notice", msg, true)


# ---------------------------------------------------------------------------
# Registration, Spawning & Late-Join Snapshot RPCs
# ---------------------------------------------------------------------------
@rpc("any_peer", "reliable")
func _rpc_register_player(raw_name: String) -> void:
	if not is_mp_host():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id <= 1 or _pending_rejects.has(sender_id) or peers.has(sender_id):
		return
	if peers.size() >= max_players:
		_schedule_reject_disconnect(sender_id, "Camp is full (%d / %d players)." % [peers.size(), max_players])
		return

	var pname := _sanitize_name(raw_name)
	if pname.is_empty():
		pname = "Survivor-%d" % (sender_id % 100)

	var slot := _allocate_slot()
	peers[sender_id] = {"name": pname, "slot": slot, "ping_ms": 0}
	var spawn_pos := _compute_slot_spawn_pos(slot)

	var remote_node := _spawn_or_update_puppet_local(sender_id, spawn_pos, slot, pname)
	if remote_node != null:
		player_nodes[sender_id] = remote_node

	# 1. Send all currently existing players (Host + other peers) to the new client
	for pid_var in peers.keys():
		var pid: int = int(pid_var)
		if pid == sender_id:
			continue
		var pinfo: Dictionary = peers[pid]
		var pnode := _get_valid_player_node(pid)
		var ppos := pnode.global_position if pnode != null else _compute_slot_spawn_pos(int(pinfo.get("slot", 0)))
		var state := _read_player_net_dict(pnode)
		_rpc_spawn_remote_player.rpc_id(
			sender_id,
			pid,
			ppos,
			int(pinfo.get("slot", 0)),
			str(pinfo.get("name", "Survivor")),
			state
		)

	# 2. Push initial world state (sticks, time, weather, campfire) BEFORE revealing ready state
	_send_world_snapshot_to_peer(sender_id)

	# 3. Tell the newly joined player its assigned slot, spawn position, and room metadata
	_rpc_assign_local_setup.rpc_id(sender_id, slot, spawn_pos, room_name, max_players, peers)

	# 4. Inform all other already-connected clients about the newcomer & updated roster
	var live_ids := PackedInt32Array(multiplayer.get_peers())
	for other_id in peers.keys():
		var oid: int = int(other_id)
		if oid == 1 or oid == sender_id or _pending_rejects.has(oid) or not (oid in live_ids):
			continue
		_rpc_spawn_remote_player.rpc_id(oid, sender_id, spawn_pos, slot, pname, {})
	_broadcast_roster()

	_send_lan_beacon()
	emit_signal("network_notice", "%s joined camp (%d/%d)." % [pname, peers.size(), max_players], false)


@rpc("authority", "reliable")
func _rpc_assign_local_setup(slot: int, spawn_pos: Vector3, p_room: String, p_max: int, full_roster: Dictionary) -> void:
	if is_mp_host():
		return
	var my_id := multiplayer.get_unique_id()
	room_name = p_room
	max_players = clampi(p_max, MIN_MAX_PLAYERS, MAX_PLAYERS_HARD_CAP)
	peers = full_roster.duplicate(true)
	_has_local_setup = true

	var lp := get_local_player()
	if lp != null:
		if lp.has_method("configure_network_identity"):
			lp.call("configure_network_identity", my_id, slot, local_name, true)
		if lp.has_method("set_stick_count"):
			lp.call("set_stick_count", 0)
		lp.global_position = spawn_pos
		if "velocity" in lp:
			lp.set("velocity", Vector3.ZERO)
		if lp.has_method("send_network_state_now"):
			lp.call("send_network_state_now", true)
		player_nodes[my_id] = lp

	emit_signal("room_state_changed")
	emit_signal("roster_updated")
	emit_signal("network_notice", "Joined '%s' (%d/%d)." % [room_name, peers.size(), max_players], false)


@rpc("authority", "reliable")
func _rpc_spawn_remote_player(p_id: int, p_pos: Vector3, slot: int, p_name: String, state: Dictionary) -> void:
	if is_mp_host() or p_id == multiplayer.get_unique_id():
		return
	var puppet := _spawn_or_update_puppet_local(p_id, p_pos, slot, p_name)
	if puppet != null and not state.is_empty() and puppet.has_method("apply_network_snapshot"):
		puppet.call("apply_network_snapshot",
			state.get("pos", p_pos),
			float(state.get("yaw", 0.0)),
			float(state.get("pitch", 0.0)),
			int(state.get("flags", 0)),
			int(state.get("sticks", 0)),
			true
		)


@rpc("authority", "reliable")
func _rpc_despawn_remote_player(p_id: int) -> void:
	if is_mp_host():
		return
	var pname := str((peers.get(p_id, {}) as Dictionary).get("name", "Player"))
	peers.erase(p_id)
	_despawn_remote_puppet_local(p_id)
	emit_signal("roster_updated")
	emit_signal("network_notice", "%s left camp." % pname, false)


@rpc("authority", "reliable")
func _rpc_sync_roster(full_roster: Dictionary) -> void:
	if is_mp_host():
		return
	peers = full_roster.duplicate(true)
	for pid_var in peers.keys():
		var pid: int = int(pid_var)
		var pinfo: Dictionary = peers[pid]
		var pnode := _get_valid_player_node(pid)
		if pnode != null and pnode.has_method("set_player_display_name"):
			pnode.call("set_player_display_name", str(pinfo.get("name", "Survivor")))
	emit_signal("roster_updated")


@rpc("any_peer", "reliable")
func _rpc_update_my_name(raw_name: String) -> void:
	if not is_mp_host():
		return
	var sid := multiplayer.get_remote_sender_id()
	if not peers.has(sid):
		return
	var cleaned := _sanitize_name(raw_name)
	if cleaned.is_empty():
		return
	(peers[sid] as Dictionary)["name"] = cleaned
	var pnode := _get_valid_player_node(sid)
	if pnode != null and pnode.has_method("set_player_display_name"):
		pnode.call("set_player_display_name", cleaned)
	_broadcast_roster()


@rpc("authority", "reliable")
func _rpc_kicked(reason: String) -> void:
	_pending_leave_reason = ""
	leave_session("")
	emit_signal("connection_failed_notice", reason)
	emit_signal("network_notice", reason, true)


# ---------------------------------------------------------------------------
# Player Movement & State Sync (Relayed through NetworkManager to avoid path mismatch)
# ---------------------------------------------------------------------------
func send_local_player_state(pos: Vector3, yaw: float, pitch: float, flags: int, sticks: int, reliable: bool = false) -> void:
	if not is_mp_active() or _is_connecting or multiplayer.get_peers().is_empty():
		return
	if reliable:
		_rpc_player_state_reliable.rpc(pos, yaw, pitch, flags, sticks)
	else:
		_rpc_player_state_fast.rpc(pos, yaw, pitch, flags, sticks)


@rpc("any_peer", "unreliable_ordered", "call_remote")
func _rpc_player_state_fast(pos: Vector3, yaw: float, pitch: float, flags: int, sticks: int) -> void:
	_apply_incoming_player_state(multiplayer.get_remote_sender_id(), pos, yaw, pitch, flags, sticks)


@rpc("any_peer", "reliable", "call_remote")
func _rpc_player_state_reliable(pos: Vector3, yaw: float, pitch: float, flags: int, sticks: int) -> void:
	_apply_incoming_player_state(multiplayer.get_remote_sender_id(), pos, yaw, pitch, flags, sticks)


func _apply_incoming_player_state(sender_id: int, pos: Vector3, yaw: float, pitch: float, flags: int, sticks: int) -> void:
	if sender_id <= 0 or sender_id == get_local_peer_id():
		return
	var puppet := _get_valid_player_node(sender_id)
	if puppet == null:
		return
	if puppet.has_method("apply_network_snapshot"):
		puppet.call("apply_network_snapshot", pos, yaw, pitch, flags, sticks, false)


# ---------------------------------------------------------------------------
# World Snapshot Helpers & Chat Relay
# ---------------------------------------------------------------------------
func _send_world_snapshot_to_peer(target_id: int) -> void:
	var main_node := get_node_or_null("/root/Main")
	if main_node == null:
		return
	var sticks_node := main_node.get_node_or_null("StickSpawner")
	if sticks_node != null and sticks_node.has_method("get_collected_mask_bytes"):
		var mask_bytes: PackedByteArray = sticks_node.call("get_collected_mask_bytes")
		var count: int = int(sticks_node.call("get_stick_total_count")) if sticks_node.has_method("get_stick_total_count") else 0
		sticks_node.rpc_id(target_id, "_rpc_apply_sticks_snapshot", mask_bytes, count)

	var tm := main_node.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("send_network_snapshot_to"):
		tm.call("send_network_snapshot_to", target_id)

	var wm := main_node.get_node_or_null("WeatherManager")
	if wm != null and wm.has_method("send_network_snapshot_to"):
		wm.call("send_network_snapshot_to", target_id)

	var cf := main_node.get_node_or_null("Campfire")
	if cf != null and cf.has_method("send_network_snapshot_to"):
		cf.call("send_network_snapshot_to", target_id)

	var lpatch := get_node_or_null("/root/LivePatcher")
	if lpatch != null and lpatch.has_method("send_patch_to_peer_via_enet"):
		lpatch.call("send_patch_to_peer_via_enet", target_id)

	# Push world items snapshot (placed buckets & dropped tools)
	_rpc_sync_world_items_snapshot.rpc_id(target_id, _build_world_items_snapshot())


# ---------------------------------------------------------------------------
# Network World Items & Placed Bucket Synchronization
# ---------------------------------------------------------------------------
var _world_items: Dictionary = {} # net_id (String) -> Node3D

func register_world_item(net_id: String, node: Node3D) -> void:
	if net_id.is_empty() or node == null:
		return
	_world_items[net_id] = node

func unregister_world_item(net_id: String) -> void:
	_world_items.erase(net_id)

func get_world_item(net_id: String) -> Node3D:
	return _world_items.get(net_id, null)

func _build_world_items_snapshot() -> Array:
	var snap: Array = []
	var to_clean: Array[String] = []
	for net_id in _world_items.keys():
		var node: Node = _world_items[net_id]
		if node == null or not is_instance_valid(node):
			to_clean.append(net_id)
			continue
		if node is BucketItem:
			var bkt := node as BucketItem
			snap.append({
				"kind": "bucket",
				"net_id": net_id,
				"pos": bkt.global_position,
				"basis": bkt.global_basis,
				"fill": bkt.fill_amount,
				"state": int(bkt.state)
			})
		elif node is WorldToolPickup:
			var tool_p := node as WorldToolPickup
			snap.append({
				"kind": "tool",
				"net_id": net_id,
				"drop_kind": int(tool_p.kind),
				"xform": tool_p.global_transform
			})
	for dead_id in to_clean:
		_world_items.erase(dead_id)
	return snap

@rpc("authority", "reliable")
func _rpc_sync_world_items_snapshot(snapshot: Array) -> void:
	for item_data in snapshot:
		if not (item_data is Dictionary):
			continue
		var data: Dictionary = item_data
		var net_id: String = str(data.get("net_id", ""))
		if net_id.is_empty():
			continue
		var kind: String = str(data.get("kind", ""))
		if kind == "bucket":
			var pos: Vector3 = data.get("pos", Vector3.ZERO)
			var b_basis: Basis = data.get("basis", Basis())
			var fill: float = float(data.get("fill", 0.0))
			var st: int = int(data.get("state", 0))
			_spawn_bucket_node(net_id, pos, b_basis, fill, st)
		elif kind == "tool":
			var drop_kind: int = int(data.get("drop_kind", 0))
			var xform: Transform3D = data.get("xform", Transform3D())
			_spawn_tool_node(net_id, drop_kind, xform)

func sync_spawn_placed_bucket(pos: Vector3, norm: Vector3, fill: float, state: int) -> String:
	var my_id := multiplayer.get_unique_id() if (multiplayer != null and multiplayer.has_multiplayer_peer()) else 1
	var net_id := "bkt_%d_%d_%d" % [my_id, Time.get_ticks_msec(), randi() % 1000]
	var up_dir := norm.lerp(Vector3.UP, 0.70).normalized()
	var b_basis := Basis(Quaternion(Vector3.UP, up_dir)) if up_dir.length_squared() > 0.01 else Basis()
	if is_mp_active():
		_rpc_spawn_placed_bucket.rpc(net_id, pos, b_basis, fill, state)
	else:
		_spawn_bucket_node(net_id, pos, b_basis, fill, state)
	return net_id

@rpc("any_peer", "call_local", "reliable")
func _rpc_spawn_placed_bucket(net_id: String, pos: Vector3, b_basis: Basis, fill: float, state: int) -> void:
	_spawn_bucket_node(net_id, pos, b_basis, fill, state)

func _spawn_bucket_node(net_id: String, pos: Vector3, b_basis: Basis, fill: float, state: int) -> BucketItem:
	if _world_items.has(net_id) and is_instance_valid(_world_items[net_id]):
		var existing := _world_items[net_id] as BucketItem
		if existing != null:
			existing.fill_amount = fill
			existing.state = state as BucketItem.BucketState
			return existing

	var parent_node := get_node_or_null("/root/Main")
	if parent_node == null:
		var r := get_tree().root
		parent_node = r.get_child(r.get_child_count() - 1)
	if parent_node == null:
		return null

	var bkt_scn: PackedScene = load("res://scene/items/bucket.tscn") as PackedScene
	if bkt_scn == null:
		return null
	var new_bkt := bkt_scn.instantiate() as BucketItem
	if new_bkt == null:
		return null
	new_bkt.name = "Bucket_" + net_id
	new_bkt.set("net_id", net_id)
	parent_node.add_child(new_bkt)
	new_bkt.global_position = pos
	new_bkt.global_basis = b_basis
	new_bkt.state = state as BucketItem.BucketState
	new_bkt.fill_amount = fill
	new_bkt.is_placed = true
	new_bkt.sync_physics_transform()
	register_world_item(net_id, new_bkt)

	var tm := parent_node.get_node_or_null("TimeManager")
	if tm != null:
		if tm.has_method("register_unified_material"):
			var bkt_mi := new_bkt.get_node_or_null("MeshInstance3D") as MeshInstance3D
			if bkt_mi != null and bkt_mi.material_override != null:
				tm.call("register_unified_material", bkt_mi.material_override)
		if tm.has_method("register_collectable_outline"):
			tm.call("register_collectable_outline", new_bkt)
	return new_bkt

func sync_spawn_dropped_item(drop_kind: int, xform: Transform3D) -> String:
	var my_id := multiplayer.get_unique_id() if (multiplayer != null and multiplayer.has_multiplayer_peer()) else 1
	var net_id := "drop_%d_%d_%d" % [my_id, Time.get_ticks_msec(), randi() % 1000]
	if is_mp_active():
		_rpc_spawn_dropped_item.rpc(net_id, drop_kind, xform)
	else:
		_spawn_tool_node(net_id, drop_kind, xform)
	return net_id

@rpc("any_peer", "call_local", "reliable")
func _rpc_spawn_dropped_item(net_id: String, drop_kind: int, xform: Transform3D) -> void:
	_spawn_tool_node(net_id, drop_kind, xform)

func _spawn_tool_node(net_id: String, drop_kind: int, xform: Transform3D) -> WorldToolPickup:
	if _world_items.has(net_id) and is_instance_valid(_world_items[net_id]):
		return _world_items[net_id] as WorldToolPickup

	var parent_node := get_node_or_null("/root/Main")
	if parent_node == null:
		var r := get_tree().root
		parent_node = r.get_child(r.get_child_count() - 1)
	if parent_node == null:
		return null

	var drop := WorldToolPickup.new()
	var prefix := "Stick_"
	match drop_kind:
		1: prefix = "Pole_"
		2: prefix = "Fruit_"
		3: prefix = "RawFish_"
		4: prefix = "CookedFish_"
		5: prefix = "CookedFruit_"
		_: prefix = "Stick_"
	drop.name = prefix + net_id
	drop.set("net_id", net_id)
	parent_node.add_child(drop)
	drop.setup(drop_kind as WorldToolPickup.DropKind, xform)
	register_world_item(net_id, drop)

	var tm := parent_node.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("register_collectable_outline"):
		tm.call("register_collectable_outline", drop)
	return drop

func sync_update_bucket(net_id: String, fill: float, state: int) -> void:
	if is_mp_active():
		_rpc_update_bucket_state.rpc(net_id, fill, state)
	else:
		_apply_bucket_update_local(net_id, fill, state)

@rpc("any_peer", "call_local", "reliable")
func _rpc_update_bucket_state(net_id: String, fill: float, state: int) -> void:
	_apply_bucket_update_local(net_id, fill, state)

func _apply_bucket_update_local(net_id: String, fill: float, state: int) -> void:
	var node := get_world_item(net_id)
	if node is BucketItem and is_instance_valid(node):
		var bkt := node as BucketItem
		bkt.fill_amount = fill
		bkt.state = state as BucketItem.BucketState

func sync_despawn_item(net_id: String) -> void:
	if is_mp_active():
		_rpc_despawn_network_item.rpc(net_id)
	else:
		_despawn_network_item_local(net_id)

@rpc("any_peer", "call_local", "reliable")
func _rpc_despawn_network_item(net_id: String) -> void:
	_despawn_network_item_local(net_id)

func _despawn_network_item_local(net_id: String) -> void:
	if not _world_items.has(net_id):
		return
	var node: Node = _world_items[net_id]
	_world_items.erase(net_id)
	if node != null and is_instance_valid(node):
		if node is BucketItem:
			var bkt := node as BucketItem
			bkt.is_placed = false
			bkt.clear_physics_body()
		elif node is WorldToolPickup:
			var tool_p := node as WorldToolPickup
			tool_p.clear_physics_body()
		node.queue_free()


func send_chat_message(msg: String) -> void:
	var clean := msg.strip_edges().substr(0, 180)
	if clean.is_empty():
		return
	if not is_mp_active():
		_emit_chat_to_console(local_name, 0, clean, true)
		return
	if is_mp_host():
		_rpc_broadcast_chat.rpc(1, local_name, 0, clean)
	else:
		_rpc_submit_chat.rpc_id(1, clean)


@rpc("any_peer", "reliable")
func _rpc_submit_chat(msg: String) -> void:
	if not is_mp_host():
		return
	var sid := multiplayer.get_remote_sender_id()
	var info: Dictionary = peers.get(sid, {})
	var sname := str(info.get("name", "Survivor"))
	var sslot := int(info.get("slot", 0))
	var clean := msg.strip_edges().substr(0, 180)
	if clean.is_empty():
		return
	_rpc_broadcast_chat.rpc(sid, sname, sslot, clean)


@rpc("authority", "reliable", "call_local")
func _rpc_broadcast_chat(sender_id: int, sender_name: String, slot: int, msg: String) -> void:
	var is_self := sender_id == get_local_peer_id()
	emit_signal("chat_message_received", sender_id, sender_name, slot, msg, is_self)
	_emit_chat_to_console(sender_name, slot, msg, is_self)


func _emit_chat_to_console(sender_name: String, slot: int, msg: String, is_self: bool) -> void:
	var console := get_tree().root.find_child("DevConsole", true, false) if get_tree() and get_tree().root else null
	if console != null and console.has_method("log_player_chat"):
		console.call("log_player_chat", sender_name, get_slot_color(slot), msg, is_self)


# ---------------------------------------------------------------------------
# Internal Spawning / Slot Management
# ---------------------------------------------------------------------------
func _allocate_slot() -> int:
	var used: Dictionary = {}
	for p_info in peers.values():
		used[int((p_info as Dictionary).get("slot", 0))] = true
	for s in range(MAX_PLAYERS_HARD_CAP):
		if not used.has(s):
			return s
	return peers.size() % MAX_PLAYERS_HARD_CAP


func _compute_slot_spawn_pos(slot: int) -> Vector3:
	var off := SLOT_SPAWN_OFFSETS[posmod(slot, SLOT_SPAWN_OFFSETS.size())]
	var x := SPAWN_ORIGIN.x + off.x
	var z := SPAWN_ORIGIN.z + off.y
	var main_node := get_node_or_null("/root/Main")
	if main_node is Node3D:
		var w3d := (main_node as Node3D).get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, 30.0, z), Vector3(x, -10.0, z))
			q.collision_mask = 1
			q.collide_with_areas = false
			q.collide_with_bodies = true
			var hit := w3d.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var hp: Vector3 = hit["position"]
				return Vector3(x, hp.y + 1.15, z)
	return Vector3(x, SPAWN_ORIGIN.y, z)


func _spawn_or_update_puppet_local(p_id: int, p_pos: Vector3, slot: int, p_name: String) -> Node3D:
	var existing := _get_valid_player_node(p_id)
	if existing != null:
		if existing.has_method("configure_network_identity"):
			existing.call("configure_network_identity", p_id, slot, p_name, false)
		return existing

	var main_node := get_node_or_null("/root/Main")
	if main_node == null:
		return null

	if _player_scene_res == null:
		_player_scene_res = load(PLAYER_SCENE_PATH) as PackedScene
	if _player_scene_res == null:
		return null

	var puppet := _player_scene_res.instantiate() as Node3D
	if puppet == null:
		return null
	puppet.name = "Player_%d" % p_id
	if "is_local_controlled" in puppet:
		puppet.set("is_local_controlled", false)
	main_node.add_child(puppet)
	puppet.global_position = p_pos
	if puppet.has_method("configure_network_identity"):
		puppet.call("configure_network_identity", p_id, slot, p_name, false)
	player_nodes[p_id] = puppet
	return puppet


func _despawn_remote_puppet_local(p_id: int) -> void:
	var node := _get_valid_player_node(p_id)
	player_nodes.erase(p_id)
	if node != null and node.name != "Player":
		_free_puppet_node(node)


func _clear_remote_puppets() -> void:
	var my_id := get_local_peer_id()
	for key in player_nodes.keys():
		var pid: int = int(key)
		var node := _get_valid_player_node(pid)
		if node != null and node.name != "Player" and pid != my_id:
			_free_puppet_node(node)
	var main_node := get_node_or_null("/root/Main")
	if main_node != null:
		for child in main_node.get_children():
			if child.name.begins_with("Player_"):
				_free_puppet_node(child)


func _free_puppet_node(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.is_in_group("player"):
		node.remove_from_group("player")
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.queue_free()


func _broadcast_roster() -> void:
	if not is_mp_host():
		return
	if not multiplayer.get_peers().is_empty():
		_rpc_sync_roster.rpc(peers)
	emit_signal("roster_updated")


func _refresh_host_pings() -> void:
	if not is_mp_host():
		return
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return
	var live_ids := PackedInt32Array(multiplayer.get_peers())
	var stale_ids: Array[int] = []
	var changed := false
	for pid_var in peers.keys():
		var pid: int = int(pid_var)
		if pid == 1:
			continue
		if not (pid in live_ids):
			stale_ids.append(pid)
			continue
		if _pending_rejects.has(pid):
			continue
		var p_enet := enet.get_peer(pid)
		if p_enet != null:
			var rtt: int = clampi(int(p_enet.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)), 0, 9999)
			var info: Dictionary = peers[pid]
			if int(info.get("ping_ms", 0)) != rtt:
				info["ping_ms"] = rtt
				changed = true
	for dead_id in stale_ids:
		_on_peer_disconnected(dead_id)
	if changed and stale_ids.is_empty():
		_broadcast_roster()


func _read_player_net_dict(pnode: Node3D) -> Dictionary:
	if pnode == null or not is_instance_valid(pnode) or not pnode.has_method("get_network_snapshot"):
		return {}
	var res: Variant = pnode.call("get_network_snapshot")
	return res as Dictionary if res is Dictionary else {}


func _sanitize_name(raw: String) -> String:
	var s := raw.strip_edges().replace("[", "").replace("]", "")
	if s.length() > 16:
		s = s.substr(0, 16)
	return s


func _is_private_ipv4(ip: String) -> bool:
	if ip.begins_with("192.168.") or ip.begins_with("10."):
		return true
	if ip.begins_with("172."):
		var parts := ip.split(".")
		if parts.size() >= 2 and parts[1].is_valid_int():
			var second := parts[1].to_int()
			return second >= 16 and second <= 31
	return false


func _is_tailscale_ipv4(ip: String) -> bool:
	if ip.begins_with("100."):
		var parts := ip.split(".")
		if parts.size() >= 2 and parts[1].is_valid_int():
			var second := parts[1].to_int()
			return second >= 64 and second <= 127
	return false


func get_remote_host_ip() -> String:
	if not last_host_ip.is_empty():
		return last_host_ip
	if not discovered_rooms.is_empty():
		var first: Variant = discovered_rooms.values()[0]
		if first is Dictionary:
			return str((first as Dictionary).get("ip", ""))
	return ""


func _is_headless_process() -> bool:
	return DisplayServer.get_name().to_lower().contains("headless")


func _load_profile_cache() -> void:
	if _is_headless_process() or not FileAccess.file_exists(PROFILE_CACHE_PATH):
		return
	var txt := FileAccess.get_file_as_string(PROFILE_CACHE_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var d := parsed as Dictionary
	var cached_name := _sanitize_name(str(d.get("name", "")))
	if not cached_name.is_empty():
		local_name = cached_name
	var cached_room := str(d.get("room_name", "")).strip_edges().substr(0, 26)
	if not cached_room.is_empty():
		saved_room_name = cached_room
		room_name = cached_room
	var cached_ip := str(d.get("last_direct_ip", "")).strip_edges()
	if not cached_ip.is_empty() and cached_ip != "127.0.0.1":
		last_direct_ip = cached_ip
	var cached_port := int(d.get("last_direct_port", DEFAULT_PORT))
	if cached_port >= 1024 and cached_port <= 65535:
		last_direct_port = cached_port


func _save_profile_cache() -> void:
	if _is_headless_process():
		return
	var clean_name := _sanitize_name(local_name)
	if clean_name.is_empty():
		return
	var existing: Dictionary = {}
	if FileAccess.file_exists(PROFILE_CACHE_PATH):
		var p: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROFILE_CACHE_PATH))
		if p is Dictionary:
			existing = p as Dictionary
	var data := {
		"name": clean_name,
		"room_name": saved_room_name if not saved_room_name.is_empty() else str(existing.get("room_name", "")),
		"last_direct_ip": last_direct_ip if not last_direct_ip.is_empty() else str(existing.get("last_direct_ip", "")),
		"last_direct_port": last_direct_port if last_direct_port >= 1024 else int(existing.get("last_direct_port", DEFAULT_PORT)),
	}
	var f := FileAccess.open(PROFILE_CACHE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))
		f.close()


# ---------------------------------------------------------------------------
# Firewall-Proof ENet LivePatch Relay (UDP 27840 fallback alongside HTTP)
# ---------------------------------------------------------------------------
func send_live_patch_bytes(rev: int, compressed_bytes: PackedByteArray, target_id: int = 0) -> void:
	if not is_mp_host() or compressed_bytes.is_empty() or multiplayer.get_peers().is_empty():
		return
	var chunk_sz := 14336
	var total := compressed_bytes.size()
	var n_chunks := int(ceili(float(total) / float(chunk_sz)))
	if target_id > 1:
		_rpc_lp_begin.rpc_id(target_id, rev, total, n_chunks)
		for ci in range(n_chunks):
			var off := ci * chunk_sz
			_rpc_lp_chunk.rpc_id(target_id, rev, ci, compressed_bytes.slice(off, mini(off + chunk_sz, total)))
		_rpc_lp_commit.rpc_id(target_id, rev)
	else:
		_rpc_lp_begin.rpc(rev, total, n_chunks)
		for ci in range(n_chunks):
			var off := ci * chunk_sz
			_rpc_lp_chunk.rpc(rev, ci, compressed_bytes.slice(off, mini(off + chunk_sz, total)))
		_rpc_lp_commit.rpc(rev)


@rpc("authority", "reliable")
func _rpc_lp_begin(rev: int, total_bytes: int, expected_chunks: int) -> void:
	if is_mp_host():
		return
	_lp_rx_rev = rev
	_lp_rx_total = total_bytes
	_lp_rx_expected = expected_chunks
	_lp_rx_chunks.clear()


@rpc("authority", "reliable")
func _rpc_lp_chunk(rev: int, idx: int, data: PackedByteArray) -> void:
	if is_mp_host() or rev != _lp_rx_rev:
		return
	_lp_rx_chunks[idx] = data


@rpc("authority", "reliable")
func _rpc_lp_commit(rev: int) -> void:
	if is_mp_host() or rev != _lp_rx_rev or _lp_rx_chunks.size() < _lp_rx_expected:
		return
	var assembled := PackedByteArray()
	for ci in range(_lp_rx_expected):
		if not _lp_rx_chunks.has(ci):
			return
		assembled.append_array(_lp_rx_chunks[ci] as PackedByteArray)
	_lp_rx_chunks.clear()
	if assembled.size() != _lp_rx_total or _lp_rx_total <= 0:
		return
	var lpatch := get_node_or_null("/root/LivePatcher")
	if lpatch != null and lpatch.has_method("apply_enet_patch_payload"):
		lpatch.call("apply_enet_patch_payload", rev, assembled)
