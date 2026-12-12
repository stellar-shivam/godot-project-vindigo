extends Node
## Real-Time LAN Live Patcher & Hot-Reload System.
## Runs on Dev PC as a lightweight non-blocking LAN HTTP Patch Server (port 27842)
## and automatically syncs changed .gd / .gdshader / .gdshaderinc / .tscn files to
## connected PC and Android APK clients without APK rebuilds or Godot Editor restarts.

signal patch_applied(rev: int, applied_paths: PackedStringArray, needs_scene_reload: bool)

const PATCH_PORT: int = 27842
const SCAN_DIRS: PackedStringArray = ["res://script", "res://shaders", "res://scene"]
const TRACKED_EXTS: PackedStringArray = [".gd", ".gdshader", ".gdshaderinc", ".tscn"]
const LIVE_PATCH_PCK: String = "user://live_patch.pck"
const LIVE_CACHE_DIR: String = "user://live_patches"
const META_PATH: String = "user://live_patch_meta.json"
const SERVER_STATE_PATH: String = "user://live_patch_server.json"

## Scripts that are unsafe or structural to swap on-the-fly without a soft scene reload
const RELOAD_ONLY_SCRIPTS: PackedStringArray = [
	"res://script/core/live_patcher.gd",
	"res://script/core/network_manager.gd",
	"res://script/ui/cozy_theme.gd",
	"res://script/ui/dev_console.gd",
	"res://script/ui/settings_menu.gd",
	"res://script/ui/survival_hud.gd",
	"res://script/ui/cozy_multiplayer_ui.gd",
]

var auto_sync_enabled: bool = true
var is_server_active: bool = false
var local_rev: int = 0
var manual_host_ip: String = ""

var _tcp_server: TCPServer = null
var _http_clients: Array[Dictionary] = []

var _tracked_mtimes: Dictionary = {} # res_path -> int
var _tracked_hashes: Dictionary = {} # res_path -> String
var _cached_tracked_paths: PackedStringArray = PackedStringArray()
var _scan_cursor: int = 0
var _path_refresh_accum: float = 0.0
var _walk_queue: Array[String] = []
var _walk_build: PackedStringArray = PackedStringArray()
var _dirty_pending: bool = false
var _debounce_timer: float = 0.0
var _scan_timer: float = 0.0
var _server_rev: int = 0
var _server_manifest_json: String = "{}"
var _server_pck_bytes: PackedByteArray = PackedByteArray()
var _server_enet_bytes: PackedByteArray = PackedByteArray()
var _changed_since_boot: Dictionary = {} # res_path -> String (md5)

var _base_app_stamp: String = ""
var _poll_timer: float = 1.0
var _http_req: HTTPRequest = null
var _http_stage: String = "idle" # idle | manifest | pck | file
var _target_manifest: Dictionary = {}
var _pending_downloads: Array[String] = []
var _pending_all_paths: PackedStringArray = PackedStringArray()
var _downloaded_texts: Dictionary = {} # res_path -> String
var _applied_code_patches: Dictionary = {} # res_path -> String (source code cached for scene reloads)
var _applied_shader_patches: Dictionary = {} # res_path -> String
var _needs_scene_reload: bool = false


func _enter_tree() -> void:
	_base_app_stamp = _compute_app_stamp()
	_mount_persisted_patches_at_boot()


func _ready() -> void:
	if _can_run_dev_server():
		_init_dev_server()
	get_tree().node_added.connect(_on_tree_node_added)


func _exit_tree() -> void:
	if _tcp_server != null:
		_tcp_server.stop()
		_tcp_server = null
	for c in _http_clients:
		var p := c.get("peer", null) as StreamPeerTCP
		if p != null:
			p.disconnect_from_host()
	_http_clients.clear()


func _can_run_dev_server() -> bool:
	if OS.has_feature("android") or OS.has_feature("ios"):
		return false
	if DisplayServer.get_name().to_lower().contains("headless"):
		return false
	var abs_script := ProjectSettings.globalize_path("res://script")
	return not abs_script.is_empty() and DirAccess.dir_exists_absolute(abs_script)


func _compute_app_stamp() -> String:
	if not _base_app_stamp.is_empty():
		return _base_app_stamp
	var exe := OS.get_executable_path()
	var exe_mtime := FileAccess.get_modified_time(exe) if not exe.is_empty() else 0
	var ver := str(ProjectSettings.get_setting("application/config/version", "1"))
	var main_md5 := FileAccess.get_md5("res://scene/main.tscn") if FileAccess.file_exists("res://scene/main.tscn") else ""
	var lp_path := "res://script/core/live_patcher.gdc" if FileAccess.file_exists("res://script/core/live_patcher.gdc") else "res://script/core/live_patcher.gd"
	var lp_md5 := FileAccess.get_md5(lp_path) if FileAccess.file_exists(lp_path) else ""
	return "%s|%d|%s|%s" % [ver, exe_mtime, main_md5, lp_md5]


func _mount_persisted_patches_at_boot() -> void:
	# Editor / unpacked Dev PC reads res:// directly from disk; never shadow disk files with cached user:// patches
	if OS.has_feature("editor"):
		return
	if not FileAccess.file_exists(META_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(META_PATH))
	if not (parsed is Dictionary):
		return
	var meta := parsed as Dictionary
	var saved_stamp := str(meta.get("app_stamp", ""))
	if saved_stamp != _compute_app_stamp():
		# Fresh APK or engine binary was installed; wipe older cached live patches cleanly
		clear_cached_patches()
		return

	if FileAccess.file_exists(LIVE_PATCH_PCK):
		ProjectSettings.load_resource_pack(LIVE_PATCH_PCK, true)

	local_rev = int(meta.get("rev", 0))
	var files_v: Variant = meta.get("files", {})
	if files_v is Dictionary:
		for res_path_v in (files_v as Dictionary).keys():
			var res_path := str(res_path_v)
			var rel := res_path.replace("res://", "")
			var cached_file := LIVE_CACHE_DIR.path_join(rel)
			if FileAccess.file_exists(cached_file):
				var txt := FileAccess.get_file_as_string(cached_file)
				if res_path.ends_with(".gd"):
					_applied_code_patches[res_path] = txt
				elif res_path.ends_with(".gdshader") or res_path.ends_with(".gdshaderinc"):
					_applied_shader_patches[res_path] = txt
				elif res_path.ends_with(".tscn"):
					_needs_scene_reload = true


func clear_cached_patches() -> void:
	local_rev = 0
	_applied_code_patches.clear()
	_applied_shader_patches.clear()
	_needs_scene_reload = false
	if FileAccess.file_exists(LIVE_PATCH_PCK):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(LIVE_PATCH_PCK))
	if FileAccess.file_exists(META_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(META_PATH))


func _on_tree_node_added(node: Node) -> void:
	if _applied_code_patches.is_empty():
		return
	if node == null or not is_instance_valid(node):
		return
	var scr: Variant = node.get_script()
	if scr is Script:
		var spath := str((scr as Script).resource_path)
		if spath.is_empty():
			spath = str(node.get_meta("_live_patch_path", ""))
		if not spath.is_empty() and _applied_code_patches.has(spath) and not (spath in RELOAD_ONLY_SCRIPTS):
			var active_rev := _server_rev if is_server_active else local_rev
			if active_rev > 0 and int(node.get_meta("_live_patch_rev", -1)) != active_rev:
				call_deferred("_reapply_script_to_node_if_needed", node, spath)


func _reapply_script_to_node_if_needed(node: Node, spath: String) -> void:
	if not is_instance_valid(node) or not _applied_code_patches.has(spath):
		return
	var active_rev := _server_rev if is_server_active else local_rev
	if active_rev <= 0 or int(node.get_meta("_live_patch_rev", -1)) == active_rev:
		return
	_swap_node_script(node, str(_applied_code_patches[spath]), spath)


# ---------------------------------------------------------------------------
# Dev PC Patch Server (Watches res:// files -> builds .pck & HTTP manifest)
# ---------------------------------------------------------------------------
func _strip_global_class_name(src: String) -> String:
	var lines := src.split("\n")
	var changed := false
	for i in range(mini(lines.size(), 24)):
		var trimmed := lines[i].strip_edges()
		if trimmed.begins_with("class_name ") or trimmed.begins_with("class_name\t"):
			lines[i] = "# " + lines[i]
			changed = true
	return "\n".join(lines) if changed else src


func _find_newest_apk_mtime() -> int:
	var newest := 0
	var root_abs := ProjectSettings.globalize_path("res://")
	if root_abs.is_empty():
		return 0
	var d := DirAccess.open(root_abs)
	if d == null:
		return 0
	d.list_dir_begin()
	var fname := d.get_next()
	while not fname.is_empty():
		if not d.current_is_dir() and fname.to_lower().ends_with(".apk"):
			var mt := int(FileAccess.get_modified_time(root_abs.path_join(fname)))
			if mt > newest:
				newest = mt
		fname = d.get_next()
	d.list_dir_end()
	return newest


func _load_server_state() -> Dictionary:
	if not FileAccess.file_exists(SERVER_STATE_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SERVER_STATE_PATH))
	return parsed as Dictionary if parsed is Dictionary else {}


func _save_server_state(rev: int, bundle_sig: String) -> void:
	var f := FileAccess.open(SERVER_STATE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"server_rev": rev,
			"bundle_sig": bundle_sig,
		}, "  "))
		f.close()


func _compute_changed_sig() -> String:
	var keys := _changed_since_boot.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k in keys:
		parts.append("%s=%s" % [str(k), str(_changed_since_boot[k])])
	return "|".join(parts)


func _init_dev_server() -> void:
	_scan_all_files_initial()
	_tcp_server = TCPServer.new()
	var err := _tcp_server.listen(PATCH_PORT, "*")
	if err == OK:
		is_server_active = true
		_rebuild_server_bundle()
		print("[LivePatcher] LAN Patch Server listening on port %d (%d tracked, rev=%d, queued=%d)." % [PATCH_PORT, _tracked_hashes.size(), _server_rev, _changed_since_boot.size()])
	else:
		_tcp_server = null
		is_server_active = false
		print("[LivePatcher] Port %d busy (another instance owns dev server); acting as client." % PATCH_PORT)


func _collect_tracked_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for root_dir in SCAN_DIRS:
		_walk_dir_recursive(root_dir, out)
	return out


func _walk_dir_recursive(dir_path: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fname := d.get_next()
	while not fname.is_empty():
		if not fname.begins_with("."):
			var full := dir_path.path_join(fname)
			if d.current_is_dir():
				_walk_dir_recursive(full, out)
			else:
				for ext in TRACKED_EXTS:
					if fname.ends_with(ext):
						out.append(full)
						break
		fname = d.get_next()
	d.list_dir_end()


func _scan_all_files_initial() -> void:
	_tracked_mtimes.clear()
	_tracked_hashes.clear()
	_changed_since_boot.clear()
	_cached_tracked_paths = _collect_tracked_paths()
	_scan_cursor = 0
	var apk_mtime := _find_newest_apk_mtime()
	for p in _cached_tracked_paths:
		var mt := int(FileAccess.get_modified_time(p))
		var h := FileAccess.get_md5(p)
		_tracked_mtimes[p] = mt
		_tracked_hashes[p] = h
		# Include scripts/shaders modified after the latest exported APK so Android stays synced across PC restarts
		if apk_mtime > 0 and mt > apk_mtime + 2 and (p.ends_with(".gd") or p.ends_with(".gdshader") or p.ends_with(".gdshaderinc")):
			_changed_since_boot[p] = h

	var st := _load_server_state()
	var saved_rev := int(st.get("server_rev", 0))
	var saved_sig := str(st.get("bundle_sig", ""))
	if not _changed_since_boot.is_empty():
		var cur_sig := _compute_changed_sig()
		if saved_rev < 10:
			_server_rev = 10
		elif cur_sig != saved_sig:
			_server_rev = saved_rev + 1
		else:
			_server_rev = saved_rev
		_save_server_state(_server_rev, cur_sig)
	elif saved_rev > 0:
		_server_rev = saved_rev


func force_push_scan() -> int:
	if not is_server_active:
		return 0
	return _check_disk_changes(true)


func _check_disk_changes(force_hash_all: bool = false) -> int:
	var paths := _collect_tracked_paths()
	_cached_tracked_paths = paths
	_scan_cursor = 0
	var changed_paths := PackedStringArray()

	for p in paths:
		var mt := FileAccess.get_modified_time(p)
		var prev_mt: int = int(_tracked_mtimes.get(p, -1))
		if force_hash_all or mt != prev_mt:
			_tracked_mtimes[p] = mt
			var h := FileAccess.get_md5(p)
			if h != str(_tracked_hashes.get(p, "")):
				_tracked_hashes[p] = h
				changed_paths.append(p)
				_changed_since_boot[p] = h

	if changed_paths.is_empty():
		return 0

	# Validate non-reloadable GDScripts before bumping revision; strip class_name so dynamic reload never collides with global script classes
	var valid_changed := PackedStringArray()
	for p in changed_paths:
		if p.ends_with(".gd") and not (p in RELOAD_ONLY_SCRIPTS):
			var txt := _strip_global_class_name(FileAccess.get_file_as_string(p))
			var probe := GDScript.new()
			probe.source_code = txt
			var perr := probe.reload(false)
			if perr != OK:
				_notify_console("LivePatch skipped '%s' (GDScript syntax check failed: err=%d)." % [p, perr], true)
				continue
		valid_changed.append(p)

	if valid_changed.is_empty():
		return 0

	_server_rev = maxi(_server_rev + 1, 10)
	_save_server_state(_server_rev, _compute_changed_sig())
	_rebuild_server_bundle()
	var res := _apply_local_patch_list(valid_changed, {})
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null and bool(nm.call("is_mp_host")) and not _server_enet_bytes.is_empty():
		nm.call("send_live_patch_bytes", _server_rev, _server_enet_bytes, 0)
	_notify_console("LivePatch rev %d published (%d file(s)): %s" % [_server_rev, valid_changed.size(), ", ".join(_short_names(valid_changed))], false)
	if bool(res.get("needs_reload", false)):
		_notify_console("Tip: type /patch reload for UI/scene structural updates (~0.5s, no APK/Editor restart).", false)
	emit_signal("patch_applied", _server_rev, valid_changed, bool(res.get("needs_reload", false)))
	return valid_changed.size()


func _rebuild_server_bundle() -> void:
	var file_entries: Array[Dictionary] = []
	var all_paths := PackedStringArray()
	var texts := {}
	var serve_pck_path := "user://live_patch_serve.pck"
	if not _changed_since_boot.is_empty():
		var packer := PCKPacker.new()
		if packer.pck_start(serve_pck_path) == OK:
			for p_v in _changed_since_boot.keys():
				var p := str(p_v)
				var disk_p := ProjectSettings.globalize_path(p)
				if FileAccess.file_exists(disk_p):
					packer.add_file(p, disk_p)
					all_paths.append(p)
					var txt := FileAccess.get_file_as_string(disk_p)
					file_entries.append({
						"path": p,
						"md5": str(_changed_since_boot[p]),
						"size": txt.to_utf8_buffer().size(),
					})
					if p.ends_with(".gd") or p.ends_with(".gdshader") or p.ends_with(".gdshaderinc"):
						texts[p] = txt
			packer.flush(true)
			_server_pck_bytes = FileAccess.get_file_as_bytes(serve_pck_path)
		else:
			_server_pck_bytes = PackedByteArray()
	else:
		_server_pck_bytes = PackedByteArray()

	if not all_paths.is_empty():
		var raw := var_to_bytes({
			"rev": _server_rev,
			"paths": all_paths,
			"pck": _server_pck_bytes,
			"texts": texts,
		})
		_server_enet_bytes = raw.compress(FileAccess.COMPRESSION_DEFLATE)
	else:
		_server_enet_bytes = PackedByteArray()

	_server_manifest_json = JSON.stringify({
		"rev": _server_rev,
		"files": file_entries,
	})


func send_patch_to_peer_via_enet(target_id: int) -> void:
	if not is_server_active or _server_rev <= 0 or _server_enet_bytes.is_empty():
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null and bool(nm.call("is_mp_host")):
		nm.call("send_live_patch_bytes", _server_rev, _server_enet_bytes, target_id)


func _step_dir_walk_slice() -> void:
	if _walk_queue.is_empty():
		for root_dir in SCAN_DIRS:
			_walk_queue.append(root_dir)
		_walk_build.clear()
	var dir_path: String = _walk_queue.pop_back()
	var d := DirAccess.open(dir_path)
	if d != null:
		d.list_dir_begin()
		var fname := d.get_next()
		while not fname.is_empty():
			if not fname.begins_with("."):
				var full := dir_path.path_join(fname)
				if d.current_is_dir():
					_walk_queue.append(full)
				else:
					for ext in TRACKED_EXTS:
						if fname.ends_with(ext):
							_walk_build.append(full)
							break
			fname = d.get_next()
		d.list_dir_end()
	if _walk_queue.is_empty():
		if _walk_build.size() != _cached_tracked_paths.size():
			_cached_tracked_paths = _walk_build.duplicate()
			_scan_cursor = 0
		_walk_build.clear()
		_path_refresh_accum = 0.0


func _process(delta: float) -> void:
	if is_server_active:
		_poll_server_network()
		if auto_sync_enabled:
			_path_refresh_accum += delta
			_scan_timer += delta
			if _scan_timer >= 0.15:
				_scan_timer = 0.0
				if _cached_tracked_paths.is_empty():
					_cached_tracked_paths = _collect_tracked_paths()
					_scan_cursor = 0
				elif not _walk_queue.is_empty() or _path_refresh_accum >= 15.0:
					_step_dir_walk_slice()
				var total := _cached_tracked_paths.size()
				if total > 0:
					var batch := mini(6, total)
					for _i in batch:
						if _scan_cursor >= total:
							_scan_cursor = 0
						var p: String = _cached_tracked_paths[_scan_cursor]
						_scan_cursor = (_scan_cursor + 1) % total
						if FileAccess.file_exists(p) and FileAccess.get_modified_time(p) != int(_tracked_mtimes.get(p, -1)):
							_dirty_pending = true
							_debounce_timer = 0.35
							break
			if _dirty_pending:
				_debounce_timer -= delta
				if _debounce_timer <= 0.0:
					_dirty_pending = false
					_check_disk_changes(false)
	else:
		if auto_sync_enabled and _http_stage == "idle":
			_poll_timer -= delta
			if _poll_timer <= 0.0:
				_poll_timer = 2.5
				var host_ip := resolve_patch_host_ip()
				if not host_ip.is_empty():
					pull_from_host(host_ip, true)


func _poll_server_network() -> void:
	if _tcp_server == null:
		return
	var accepted := 0
	while _tcp_server.is_connection_available() and accepted < 16 and _http_clients.size() < 32:
		accepted += 1
		var peer := _tcp_server.take_connection()
		if peer != null:
			peer.set_no_delay(true)
			_http_clients.append({
				"peer": peer,
				"req_buf": "",
				"resp_bytes": PackedByteArray(),
				"resp_offset": 0,
				"header_done": false,
				"age": 0.0,
			})

	var dt := minf(get_process_delta_time(), 0.25)
	for i in range(_http_clients.size() - 1, -1, -1):
		var c: Dictionary = _http_clients[i]
		var peer := c["peer"] as StreamPeerTCP
		c["age"] = float(c["age"]) + dt
		var age := float(c["age"])
		peer.poll()
		var st := peer.get_status()
		if st == StreamPeerTCP.STATUS_ERROR or st == StreamPeerTCP.STATUS_NONE or age > 4.0 or (st == StreamPeerTCP.STATUS_CONNECTING and age > 2.0):
			peer.disconnect_from_host()
			_http_clients.remove_at(i)
			continue

		if not bool(c["header_done"]):
			var avail := peer.get_available_bytes()
			if avail > 0:
				var chunk := peer.get_utf8_string(mini(avail, 8192))
				c["req_buf"] = str(c["req_buf"]) + chunk
				if str(c["req_buf"]).length() > 8192:
					peer.disconnect_from_host()
					_http_clients.remove_at(i)
					continue
				if "\r\n\r\n" in str(c["req_buf"]) or "\n\n" in str(c["req_buf"]):
					c["header_done"] = true
					c["resp_bytes"] = _build_http_response(str(c["req_buf"]))
					c["resp_offset"] = 0
		else:
			var resp: PackedByteArray = c["resp_bytes"]
			var off: int = int(c["resp_offset"])
			if off < resp.size():
				var slice := resp.slice(off, mini(off + 32768, resp.size()))
				var sent_res := peer.put_partial_data(slice)
				if int(sent_res[0]) != OK:
					peer.disconnect_from_host()
					_http_clients.remove_at(i)
					continue
				c["resp_offset"] = off + int(sent_res[1])
			if int(c["resp_offset"]) >= resp.size():
				peer.disconnect_from_host()
				_http_clients.remove_at(i)


func _build_http_response(raw_req: String) -> PackedByteArray:
	var first_line := raw_req.split("\n", false)[0].strip_edges() if not raw_req.is_empty() else ""
	var parts := first_line.split(" ", false)
	var target := parts[1] if parts.size() >= 2 else "/"

	var status := "200 OK"
	var ctype := "text/plain; charset=utf-8"
	var body := PackedByteArray()

	if target == "/manifest":
		ctype = "application/json"
		body = _server_manifest_json.to_utf8_buffer()
	elif target == "/patch.pck":
		ctype = "application/octet-stream"
		body = _server_pck_bytes
	elif target.begins_with("/file?path="):
		var q_path := target.substr(11).uri_decode()
		if _changed_since_boot.has(q_path) or _tracked_hashes.has(q_path):
			var disk_p := ProjectSettings.globalize_path(q_path)
			if FileAccess.file_exists(disk_p):
				body = FileAccess.get_file_as_string(disk_p).to_utf8_buffer()
			else:
				status = "404 Not Found"
				body = "Missing".to_utf8_buffer()
		else:
			status = "403 Forbidden"
			body = "Untracked".to_utf8_buffer()
	else:
		status = "404 Not Found"
		body = "Not Found".to_utf8_buffer()

	var hdr := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, ctype, body.size()]
	var out := hdr.to_utf8_buffer()
	out.append_array(body)
	return out


# ---------------------------------------------------------------------------
# Client Patch Fetcher (Android APK & Remote PC builds)
# ---------------------------------------------------------------------------
func resolve_patch_host_ip() -> String:
	if not manual_host_ip.strip_edges().is_empty():
		return manual_host_ip.strip_edges()
	var nm := get_node_or_null("/root/NetworkManager")
	if nm != null and nm.has_method("get_remote_host_ip"):
		var ip := str(nm.call("get_remote_host_ip")).strip_edges()
		if not ip.is_empty():
			return ip
	return ""


func pull_from_host(ip_override: String = "", silent_if_current: bool = false) -> bool:
	if not is_inside_tree():
		return false
	if is_server_active:
		if not silent_if_current:
			_notify_console("This PC is the LivePatch Server (rev %d)." % _server_rev, false)
		return false
	if _http_stage != "idle":
		return false
	var target_ip := ip_override.strip_edges() if not ip_override.strip_edges().is_empty() else resolve_patch_host_ip()
	if target_ip.is_empty():
		if not silent_if_current:
			_notify_console("No Host LAN IP found yet. Join a LAN camp or use /patch pull <ip>.", true)
		return false

	manual_host_ip = target_ip
	_ensure_http_req()
	_http_stage = "manifest_silent" if silent_if_current else "manifest_loud"
	var url := "http://%s:%d/manifest" % [target_ip, PATCH_PORT]
	var err := _http_req.request(url)
	if err != OK:
		_http_stage = "idle"
		if not silent_if_current:
			_notify_console("LivePatch failed to reach %s:%d (err=%d)." % [target_ip, PATCH_PORT, err], true)
		return false
	return true


func _ensure_http_req() -> void:
	if _http_req != null and is_instance_valid(_http_req):
		return
	_http_req = HTTPRequest.new()
	_http_req.name = "LivePatchHTTP"
	_http_req.timeout = 4.0
	add_child(_http_req)
	_http_req.request_completed.connect(_on_http_completed)


func _on_http_completed(_result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var stage := _http_stage
	_http_stage = "idle"

	if code != 200:
		if stage == "manifest_loud":
			_notify_console("LivePatch manifest unreachable on %s:%d (HTTP %d)." % [manual_host_ip, PATCH_PORT, code], true)
		elif stage != "manifest_silent":
			_notify_console("LivePatch transfer failed during %s (HTTP %d)." % [stage, code], true)
		return

	if stage == "manifest_silent" or stage == "manifest_loud":
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if not (parsed is Dictionary):
			return
		_target_manifest = parsed as Dictionary
		var srv_rev := int(_target_manifest.get("rev", 0))
		if srv_rev <= local_rev:
			if stage == "manifest_loud":
				_notify_console("Already on latest LivePatch rev %d." % local_rev, false)
			return

		_pending_downloads.clear()
		_pending_all_paths.clear()
		_downloaded_texts.clear()
		for item_v in (_target_manifest.get("files", []) as Array):
			if item_v is Dictionary:
				var p := str((item_v as Dictionary).get("path", ""))
				if not p.is_empty():
					_pending_downloads.append(p)
					_pending_all_paths.append(p)

		_http_stage = "pck"
		_http_req.request("http://%s:%d/patch.pck" % [manual_host_ip, PATCH_PORT])
		return

	if stage == "pck":
		if body.size() > 0:
			var pf := FileAccess.open(LIVE_PATCH_PCK, FileAccess.WRITE)
			if pf != null:
				pf.store_buffer(body)
				pf.close()
			ProjectSettings.load_resource_pack(LIVE_PATCH_PCK, true)
		_fetch_next_source_file()
		return

	if stage.begins_with("file:"):
		var fpath := stage.substr(5)
		var txt := body.get_string_from_utf8()
		_downloaded_texts[fpath] = txt
		_persist_cached_file(fpath, txt)
		_fetch_next_source_file()


func _fetch_next_source_file() -> void:
	while not _pending_downloads.is_empty():
		var nxt: String = _pending_downloads.pop_front()
		if nxt.ends_with(".gd") or nxt.ends_with(".gdshader") or nxt.ends_with(".gdshaderinc"):
			_http_stage = "file:" + nxt
			var url := "http://%s:%d/file?path=%s" % [manual_host_ip, PATCH_PORT, nxt.uri_encode()]
			if _http_req.request(url) == OK:
				return
			break

	# All files downloaded -> persist metadata & apply cleanly!
	var new_rev := int(_target_manifest.get("rev", local_rev))
	local_rev = new_rev
	_save_meta(new_rev)

	var applied_paths := _pending_all_paths.duplicate()
	if applied_paths.is_empty():
		for p in _downloaded_texts.keys():
			applied_paths.append(str(p))
	var res := _apply_local_patch_list(applied_paths, _downloaded_texts)
	_needs_scene_reload = _needs_scene_reload or bool(res.get("needs_reload", false))

	var msg := "LivePatch rev %d synced (%d file(s), %d shaders, %d scripts swapped live)!" % [
		new_rev, applied_paths.size(), int(res.get("shaders", 0)), int(res.get("scripts", 0))
	]
	_notify_console(msg, false)
	if _needs_scene_reload:
		_notify_console("Some UI/scene changes need /patch reload (~0.5s, NO APK rebuild!).", false)
	emit_signal("patch_applied", new_rev, applied_paths, _needs_scene_reload)


func apply_enet_patch_payload(rev: int, compressed_bytes: PackedByteArray) -> bool:
	if is_server_active:
		return false
	if rev <= local_rev or compressed_bytes.is_empty():
		return false

	var raw := compressed_bytes.decompress_dynamic(16 * 1024 * 1024, FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():
		_notify_console("LivePatch ENet decompress failed (rev %d)." % rev, true)
		return false

	var decoded: Variant = bytes_to_var(raw)
	if not (decoded is Dictionary):
		return false
	var payload := decoded as Dictionary

	var pck_v: Variant = payload.get("pck", PackedByteArray())
	if pck_v is PackedByteArray and not (pck_v as PackedByteArray).is_empty():
		var pf := FileAccess.open(LIVE_PATCH_PCK, FileAccess.WRITE)
		if pf != null:
			pf.store_buffer(pck_v as PackedByteArray)
			pf.close()
			ProjectSettings.load_resource_pack(LIVE_PATCH_PCK, true)

	var texts_dict: Dictionary = {}
	var texts_v: Variant = payload.get("texts", {})
	if texts_v is Dictionary:
		for p_v in (texts_v as Dictionary).keys():
			var fpath := str(p_v)
			var txt := str((texts_v as Dictionary)[p_v])
			texts_dict[fpath] = txt
			_downloaded_texts[fpath] = txt
			_persist_cached_file(fpath, txt)

	var applied_paths := PackedStringArray()
	var paths_v: Variant = payload.get("paths", PackedStringArray())
	if paths_v is PackedStringArray or paths_v is Array:
		for pv in paths_v:
			var ps := str(pv)
			if not ps.is_empty() and not (ps in applied_paths):
				applied_paths.append(ps)
	for fpath_v in texts_dict.keys():
		var ps := str(fpath_v)
		if not (ps in applied_paths):
			applied_paths.append(ps)

	local_rev = rev
	_save_meta(rev)

	var res := _apply_local_patch_list(applied_paths, texts_dict)
	_needs_scene_reload = _needs_scene_reload or bool(res.get("needs_reload", false))

	var msg := "LivePatch rev %d synced via ENet (%d file(s), %d shaders, %d scripts swapped live)!" % [
		rev, applied_paths.size(), int(res.get("shaders", 0)), int(res.get("scripts", 0))
	]
	_notify_console(msg, false)
	if _needs_scene_reload:
		_notify_console("Some UI/scene changes need /patch reload (~0.5s, NO APK rebuild!).", false)
	emit_signal("patch_applied", rev, applied_paths, _needs_scene_reload)
	return true


func _persist_cached_file(res_path: String, txt: String) -> void:
	var rel := res_path.replace("res://", "")
	var target := LIVE_CACHE_DIR.path_join(rel)
	var parent_abs := ProjectSettings.globalize_path(target.get_base_dir())
	DirAccess.make_dir_recursive_absolute(parent_abs)
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f != null:
		f.store_string(txt)
		f.close()


func _save_meta(rev: int) -> void:
	var files_dict := {}
	for p_v in _applied_code_patches.keys():
		files_dict[str(p_v)] = true
	for p_v in _applied_shader_patches.keys():
		files_dict[str(p_v)] = true
	for p_v in _downloaded_texts.keys():
		files_dict[str(p_v)] = true
	var f := FileAccess.open(META_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({
			"app_stamp": _compute_app_stamp(),
			"rev": rev,
			"files": files_dict,
		}, "  "))
		f.close()


# ---------------------------------------------------------------------------
# Live Runtime Patch Applicator (Shaders + Live Node Scripts)
# ---------------------------------------------------------------------------
func _apply_local_patch_list(paths: PackedStringArray, text_overrides: Dictionary) -> Dictionary:
	var shaders_updated := 0
	var scripts_swapped := 0
	var needs_reload := false

	var inc_changed := false
	for p in paths:
		var code := str(text_overrides.get(p, ""))
		if code.is_empty() and FileAccess.file_exists(p):
			code = FileAccess.get_file_as_string(p)
		if p.ends_with(".gdshaderinc"):
			inc_changed = true
			_applied_shader_patches[p] = code
		elif p.ends_with(".gdshader"):
			_applied_shader_patches[p] = code
			shaders_updated += _hot_swap_shader_in_scene(p, code)
		elif p.ends_with(".gd"):
			_applied_code_patches[p] = code
			if p in RELOAD_ONLY_SCRIPTS:
				needs_reload = true
			else:
				scripts_swapped += _hot_swap_script_in_scene(p, code)
		elif p.ends_with(".tscn"):
			needs_reload = true

	if inc_changed:
		shaders_updated += _refresh_shaders_referencing_inc()

	return {
		"shaders": shaders_updated,
		"scripts": scripts_swapped,
		"needs_reload": needs_reload,
	}


func _hot_swap_shader_in_scene(shader_path: String, new_code: String) -> int:
	var count := 0
	var seen: Dictionary = {}
	if ResourceLoader.has_cached(shader_path):
		var cur_sh := ResourceLoader.load(shader_path) as Shader
		if cur_sh != null and not new_code.is_empty():
			cur_sh.code = new_code
			seen[cur_sh.get_instance_id()] = true
			count += 1

	var root_n := get_tree().root if get_tree() else null
	if root_n != null:
		count += _walk_swap_shaders(root_n, shader_path, new_code, seen)
	return count


func _collect_node_materials(node: Node) -> Array[Material]:
	var mats: Array[Material] = []
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if gi.material_override != null:
			mats.append(gi.material_override)
		if gi.material_overlay != null:
			mats.append(gi.material_overlay)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for si in range(mi.get_surface_override_material_count()):
			var sm := mi.get_surface_override_material(si)
			if sm != null:
				mats.append(sm)
		if mi.mesh != null:
			for mi_s in range(mi.mesh.get_surface_count()):
				var mm := mi.mesh.surface_get_material(mi_s)
				if mm != null:
					mats.append(mm)
	if node is CanvasItem:
		var ci := node as CanvasItem
		if ci.material != null:
			mats.append(ci.material)
	return mats


func _walk_swap_shaders(node: Node, shader_path: String, new_code: String, seen: Dictionary) -> int:
	var hits := 0
	for m in _collect_node_materials(node):
		if m is ShaderMaterial:
			var sh := (m as ShaderMaterial).shader
			if sh != null and sh.resource_path == shader_path and not seen.has(sh.get_instance_id()):
				if not new_code.is_empty():
					sh.code = new_code
					seen[sh.get_instance_id()] = true
					hits += 1

	for ch in node.get_children():
		hits += _walk_swap_shaders(ch, shader_path, new_code, seen)
	return hits


func _refresh_shaders_referencing_inc() -> int:
	var refreshed := 0
	var seen: Dictionary = {}
	var root_n := get_tree().root if get_tree() else null
	if root_n != null:
		refreshed += _walk_refresh_inc(root_n, seen)
	return refreshed


func _walk_refresh_inc(node: Node, seen: Dictionary) -> int:
	var hits := 0
	for m in _collect_node_materials(node):
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			var sh := (m as ShaderMaterial).shader
			if not seen.has(sh.get_instance_id()) and ".gdshaderinc" in sh.code:
				sh.code = sh.code
				seen[sh.get_instance_id()] = true
				hits += 1
	for ch in node.get_children():
		hits += _walk_refresh_inc(ch, seen)
	return hits


func _hot_swap_script_in_scene(script_path: String, new_code: String) -> int:
	if new_code.is_empty() or get_tree() == null or get_tree().root == null:
		return 0
	var nodes: Array[Node] = []
	_collect_nodes_with_script(get_tree().root, script_path, nodes)
	if nodes.is_empty():
		return 0
	var shared_scr := GDScript.new()
	shared_scr.source_code = _strip_global_class_name(new_code)
	if shared_scr.reload(true) != OK:
		return 0
	var swapped := 0
	for n in nodes:
		if _swap_node_script(n, new_code, script_path, shared_scr):
			swapped += 1
	return swapped


func _collect_nodes_with_script(node: Node, script_path: String, out: Array[Node]) -> void:
	var scr: Variant = node.get_script()
	if scr is Script:
		var sp := str((scr as Script).resource_path)
		if sp.is_empty():
			sp = str(node.get_meta("_live_patch_path", ""))
		if sp == script_path:
			out.append(node)
	for ch in node.get_children():
		_collect_nodes_with_script(ch, script_path, out)


func _swap_node_script(node: Node, new_code: String, script_path: String, precompiled: GDScript = null) -> bool:
	var new_scr := precompiled
	if new_scr == null:
		new_scr = GDScript.new()
		new_scr.source_code = _strip_global_class_name(new_code)
		if new_scr.reload(true) != OK:
			return false

	# Snapshot script member state so player health/sticks/weather/time stay intact!
	var snap: Dictionary = {}
	for p in node.get_property_list():
		var usage := int(p["usage"])
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and (usage & PROPERTY_USAGE_READ_ONLY) == 0:
			var pname: String = str(p["name"])
			snap[pname] = node.get(pname)

	node.set_meta("_live_patch_path", script_path)
	node.set_meta("_live_patch_rev", _server_rev if is_server_active else local_rev)
	node.set_script(new_scr)

	for pname in snap.keys():
		if pname in node:
			node.set(pname, snap[pname])

	if node.has_method("on_hot_reload"):
		node.call("on_hot_reload")
	return true


func soft_reload_scene() -> void:
	_needs_scene_reload = false
	_notify_console("Soft-reloading scene with patched assets...", false)
	if get_tree() != null:
		get_tree().reload_current_scene()


func get_status_summary() -> String:
	if is_server_active:
		return "Server ON (HTTP :%d + ENet UDP :27840) | rev=%d | modified=%d | auto=%s" % [PATCH_PORT, _server_rev, _changed_since_boot.size(), "ON" if auto_sync_enabled else "OFF"]
	var host := resolve_patch_host_ip()
	return "Client | host=%s:%d (ENet+HTTP) | rev=%d | auto=%s | reload_needed=%s" % [
		host if not host.is_empty() else "<none>", PATCH_PORT, local_rev,
		"ON" if auto_sync_enabled else "OFF", "YES" if _needs_scene_reload else "no"
	]


func _short_names(paths: PackedStringArray) -> PackedStringArray:
	var res := PackedStringArray()
	for p in paths:
		res.append(p.get_file())
	return res


func _notify_console(msg: String, is_warn: bool) -> void:
	print("[LivePatcher] " + msg)
	if get_tree() == null or get_tree().root == null:
		return
	var console := get_tree().root.find_child("DevConsole", true, false)
	if console != null:
		if is_warn and console.has_method("log_warn"):
			console.call("log_warn", msg)
		elif console.has_method("log_system"):
			console.call("log_system", msg)
