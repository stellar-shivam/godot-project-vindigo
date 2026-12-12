extends CharacterBody3D

const PlayerSurvivalScript := preload("res://script/player/player_survival.gd")
const PlayerPuppetVisualsScript := preload("res://script/player/player_puppet_visuals.gd")
const WaterSurfaceScript := preload("res://script/world/water_surface.gd")
const BucketItemScript := preload("res://script/items/bucket_item.gd")
const WorldToolPickupScript := preload("res://script/items/world_tool_pickup.gd")
const DROP_SHADOW_SHADER := preload("res://shaders/drop_shadow_ao.gdshader")

const WALK_SPEED := 2.5
const CROUCH_SPEED := 1.55
const SPRINT_MAX_SPEED := 4.0
const SWIM_SPEED := 2.35
const SWIM_SPRINT_SPEED := 3.55
const JUMP_VELOCITY := 6.5
const SWIM_HOP_VELOCITY := 5.4
const SWIM_BUOYANCY_OFFSET := -0.36
const CROUCH_HEIGHT_RATIO := 0.66
const CROUCH_CAM_OFFSET := -0.44
const LIGHT_LAG_SPEED := 12.0
const PLAYER_SOLID_RADIUS := 0.44
const PLAYER_PUSH_DIST := 0.98
const NET_FLAG_FLASHLIGHT := 1
const NET_FLAG_SPRINTING := 2
const NET_FLAG_CROUCHING := 4
const NET_FLAG_SWIMMING := 8
const NET_FLAG_MOVING := 16

var MOUSE_SENSITIVITY := 0.003

@onready var camera: Camera3D = $Camera3D
@onready var spot_light: SpotLight3D = $SpotLight3D
@onready var _col_shape: CollisionShape3D = get_node_or_null("CollisionShape3D") as CollisionShape3D

# Compensated gravity set to 18.0 to remove the floaty feel
var gravity: float = 18.0

var collectable1: int = 0
var maxCollectable1: int = 7

@onready var _hand_sticks_mmi: MultiMeshInstance3D = get_node_or_null("Camera3D/HandStack/HandSticksMMI") as MultiMeshInstance3D

# Head bobbing / wobble settings
const BOB_FREQ_WALK := 10.0
const BOB_FREQ_SPRINT := 16.0
const BOB_AMP_WALK_H := 0.035
const BOB_AMP_WALK_V := 0.05
const BOB_AMP_SPRINT_H := 0.06
const BOB_AMP_SPRINT_V := 0.09
const BOB_TILT_AMOUNT := 0.015

var bob_timer: float = 0.0
var default_camera_pos: Vector3 = Vector3.ZERO
var _stand_capsule_height: float = 2.0
var _crouch_blend: float = 0.0

# Touch / Mobile camera rotation settings
@export var touch_sensitivity: float = 0.003
var touch_look_index: int = -1
var _touch_look_accum: Vector2 = Vector2.ZERO
var _touch_look_vel: Vector2 = Vector2.ZERO

# Smooth camera panning / inertia settings
@export var camera_smooth_speed: float = 16.0
@export var flashlight_beam_enabled: bool = true
var target_yaw: float = 0.0
var target_pitch: float = 0.0

# Controls polishing: Jump buffering & Coyote time
const JUMP_BUFFER_TIME := 0.16
const COYOTE_TIME := 0.12
var _jump_buffer_timer: float = 0.0
var _coyote_timer: float = 0.0
var _was_on_floor: bool = true
var _prev_air_velocity_y: float = 0.0

# Kinematics ("Juice"): Landing impact dip & procedural footstep feedback
var _land_dip_offset: float = 0.0
var _land_dip_pitch: float = 0.0
var _last_step_cycle: int = 0
var _step_is_left: bool = false
var _clipmap_snow_ref: Node = null
var _campfire_snow_ref: Node3D = null

# Third-person cozy survivor inspection view
var third_person_mode: bool = false
var _third_person_distance: float = 2.45
var _third_person_height: float = 1.45

# Fishing mechanics
@export var has_fishing_rod: bool = true
var raw_fish_count: int = 0
var cooked_fish_count: int = 0
var is_fishing: bool = false
var fishing_timer: float = 0.0
var fish_bite: bool = false
var fish_catch_type: int = 0
var _held_fishing_rod_mesh: MeshInstance3D = null
var _fishing_bobber: MeshInstance3D = null
var _fishing_cast_pos: Vector3 = Vector3.ZERO

var speed_multiplier: float = 1.0
var custom_jump_velocity: float = -1.0
var chat_input_locked: bool = false
var _prev_mouse_mode_before_chat: Input.MouseMode = Input.MOUSE_MODE_CAPTURED
var _has_prev_mouse_mode: bool = false
var _beam_mesh: MultiMeshInstance3D = null
var _beam_mat: ShaderMaterial = null
var _saved_spot_energy: float = 18.0
var _prewarm_ticks: int = 2
var _ui_settings_menu: Control = null
var _ui_dev_console: Control = null
var _ui_hotbar: Control = null
var _virtual_joystick: Control = null
var _tree_fruits_mmi: Node = null
var _fruit_poll_accum: float = 0.0
var _last_g_flash_pos: Vector4 = Vector4(0.0, -999.0, 0.0, -1.0)
var _last_g_flash_dir: Vector4 = Vector4(0.0, 0.0, -1.0, -1.0)
var _window_focused: bool = true
var _captured_before_focus_lost: bool = false
var _cam_yaw: float = 0.0
var _cam_pitch: float = 0.0
var _cam_roll: float = 0.0
var _cam_local_offset: Vector3 = Vector3.ZERO
var _drink_cam_offset: Vector3 = Vector3.ZERO
var _drink_cam_pitch: float = 0.0
var _fruit_pickup_meshes: Dictionary = {}

var _nearest_cottage_door: Node3D = null
var _nearest_cottage_win: Node3D = null
var _fishing_line_mesh_inst: MeshInstance3D = null
var _fishing_line_imm: ImmediateMesh = null
var _fishing_line_mat: StandardMaterial3D = null

var _survival := PlayerSurvivalScript.new()
var _water_surface: WaterSurfaceScript = null
var _time_manager: Node = null
var _weather_manager: Node = null

var is_currently_sprinting: bool = false
var is_crouching: bool = false
var is_swimming: bool = false
var can_drink_water: bool = false
var water_depth: float = 0.0
var water_submersion: float = 0.0
var _touch_dive_held: bool = false

var _swim_bob_time: float = 0.0
var _fx_push_accum: float = 0.0
var _is_moving_horiz: bool = false
var _shake_trauma: float = 0.0
var _shake_time: float = 0.0
var _local_shadow: MultiMeshInstance3D = null
var _local_shadow_mat: ShaderMaterial = null
var _shadow_accum: float = 1.0
var _last_shadow_pos: Vector3 = Vector3(9999.0, 9999.0, 9999.0)

# Multiplayer & puppet sync state
var peer_id: int = 1
var player_slot: int = 0
var player_name: String = "Survivor"
var is_local_controlled: bool = true
var remote_flashlight_on: bool = false
var remote_pitch: float = 0.0

var _puppet_visuals: PlayerPuppetVisualsScript = null
var _placeholder_mesh: MeshInstance3D = null
var _hand_stack: Node3D = null
var _net_target_pos: Vector3 = Vector3.ZERO
var _net_target_yaw: float = 0.0
var _net_target_pitch: float = 0.0
var _net_has_snapshot: bool = false
var _net_send_accum: float = 0.0
var _net_heartbeat_accum: float = 0.0
var _last_sent_flags: int = -1
var _last_sent_sticks: int = -1
var _last_sent_pos: Vector3 = Vector3(9999.0, 9999.0, 9999.0)
var _last_sent_yaw: float = 999.0
var _last_sent_pitch: float = 999.0

# Forwarded survival properties so DevConsole / callers using get()/set() work seamlessly
var health: float:
	get: return _survival.health
	set(val): _survival.health = val
var food: float:
	get: return _survival.food
	set(val): _survival.food = val
var water: float:
	get: return _survival.water
	set(val): _survival.water = val
var stamina: float:
	get: return _survival.stamina
	set(val): _survival.stamina = val
var temperature: float:
	get: return _survival.temperature
	set(val): _survival.temperature = val
var temp_override: float:
	get: return _survival.temp_override
	set(val): _survival.temp_override = val
var is_sprint_exhausted: bool:
	get: return _survival.is_sprint_exhausted
var is_sheltered: bool:
	get: return _survival.is_sheltered
var is_warm_by_fire: bool:
	get: return _survival.is_warm_by_fire
var is_freezing: bool:
	get: return _survival.is_freezing
var is_burning: bool:
	get: return _survival.is_burning


func _ready() -> void:
	if name.begins_with("Player_"):
		is_local_controlled = false

	_placeholder_mesh = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if _placeholder_mesh != null:
		_placeholder_mesh.visible = false
	_hand_stack = get_node_or_null("Camera3D/HandStack") as Node3D

	default_camera_pos = camera.position
	_cam_local_offset = default_camera_pos
	if _col_shape != null and _col_shape.shape is CapsuleShape3D:
		_col_shape.shape = _col_shape.shape.duplicate()
		_stand_capsule_height = (_col_shape.shape as CapsuleShape3D).height

	target_yaw = rotation.y
	target_pitch = camera.rotation.x
	_cam_yaw = target_yaw
	_cam_pitch = target_pitch

	floor_snap_length = 0.5
	floor_constant_speed = true
	floor_max_angle = deg_to_rad(55.0)
	floor_stop_on_slope = true

	_apply_camera_interp_setup()

	if spot_light:
		_saved_spot_energy = spot_light.light_energy
		spot_light.light_specular = 0.0
		spot_light.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		spot_light.set_as_top_level(true)
		spot_light.global_transform = camera.global_transform
		if is_local_controlled:
			_setup_flashlight_beam()
			# Silent 2-frame SpotLight + volumetric beam GLES3 shader prewarm so first toggle has zero stutter
			spot_light.light_energy = 0.0001
			spot_light.visible = true
			if _beam_mesh != null:
				_beam_mat.set_shader_parameter("prewarm_alpha", 0.0)
				_beam_mesh.visible = true
		else:
			spot_light.visible = false

	_ui_settings_menu = get_node_or_null("/root/Main/UI/UI/SettingAnchor/SettingsMenu") as Control
	if _ui_settings_menu == null:
		_ui_settings_menu = get_node_or_null("/root/Main/UI/SettingAnchor/SettingsMenu") as Control
	if _ui_settings_menu == null and get_tree() and get_tree().root:
		_ui_settings_menu = get_tree().root.find_child("SettingsMenu", true, false) as Control
	if get_tree() and get_tree().root:
		_ui_dev_console = get_tree().root.find_child("DevConsole", true, false) as Control
		_ui_hotbar = get_tree().root.find_child("Hotbar", true, false) as Control
		_virtual_joystick = get_tree().root.find_child("Virtual Joystick", true, false) as Control
		_water_surface = get_tree().root.find_child("WaterSurface", true, false) as WaterSurfaceScript
		_tree_fruits_mmi = get_tree().root.find_child("TreeFruits", true, false)

	_time_manager = get_node_or_null("/root/Main/TimeManager")
	_weather_manager = get_node_or_null("/root/Main/WeatherManager")
	if _time_manager != null and _time_manager.has_method("register_unified_material") and _hand_sticks_mmi != null:
		if _hand_sticks_mmi.material_override != null:
			_time_manager.register_unified_material(_hand_sticks_mmi.material_override)
		if _hand_sticks_mmi.multimesh != null and _hand_sticks_mmi.multimesh.mesh != null and _hand_sticks_mmi.multimesh.mesh.get_surface_count() > 0:
			var hs_surf_mat: Material = _hand_sticks_mmi.multimesh.mesh.surface_get_material(0)
			_time_manager.register_unified_material(hs_surf_mat)

	configure_network_identity(peer_id, player_slot, player_name, is_local_controlled)
	_update_held_sticks_visuals()
	if is_local_controlled:
		_sync_profile_cache(false)
		_push_flashlight_globals(true)
		if _is_desktop_managed():
			if get_tree() != null and not get_tree().has_meta("_focused_max_fps"):
				get_tree().set_meta("_focused_max_fps", Engine.max_fps if (Engine.max_fps == 0 or Engine.max_fps >= 30) else 144)
			if DisplayServer.has_method("window_is_focused") and not DisplayServer.window_is_focused():
				_handle_focus_lost()


func configure_network_identity(p_id: int, p_slot: int, p_name: String, local: bool) -> void:
	peer_id = p_id
	player_slot = p_slot
	player_name = p_name
	is_local_controlled = local

	if not is_in_group("player"):
		add_to_group("player")

	if is_local_controlled:
		if not is_in_group("local_player"):
			add_to_group("local_player")
		collision_layer = 2
		collision_mask = 3
		_apply_camera_interp_setup()
		if camera:
			camera.current = true
		if _hand_stack:
			_hand_stack.visible = not third_person_mode
		if third_person_mode:
			_ensure_puppet_visuals()
			if _puppet_visuals != null:
				_puppet_visuals.visible = true
		else:
			if _puppet_visuals != null:
				_puppet_visuals.visible = false
		set_process_unhandled_input(true)
		if not chat_input_locked:
			if OS.has_feature("mobile") or OS.has_feature("touchscreen"):
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var net_mgr := get_node_or_null("/root/NetworkManager")
		if net_mgr != null and net_mgr.get("local_name") != null and not net_mgr.is_mp_active():
			player_name = str(net_mgr.get("local_name"))
		_ensure_local_shadow()
		_push_flashlight_globals(true)
	else:
		if is_in_group("local_player"):
			remove_from_group("local_player")
		collision_layer = 2
		collision_mask = 0
		_apply_camera_interp_setup()
		if camera:
			camera.current = false
		if spot_light:
			spot_light.visible = false
		if _beam_mesh != null:
			_beam_mesh.visible = false
		if _hand_stack:
			_hand_stack.visible = false
		if _local_shadow != null:
			_local_shadow.visible = false
		set_process_unhandled_input(false)
		_ensure_puppet_visuals()


func set_player_display_name(p_name: String) -> void:
	player_name = p_name
	if _puppet_visuals != null:
		_puppet_visuals.set_display_name(p_name)


func get_peer_id() -> int:
	return peer_id


func is_remote_flashlight_on() -> bool:
	return is_flashlight_on() if is_local_controlled else remote_flashlight_on


func get_aim_world_pos() -> Vector3:
	if is_local_controlled and spot_light != null:
		return spot_light.global_position
	return global_position + Vector3(0.0, 0.66 * (1.0 - 0.35 * _crouch_blend), 0.0)


func get_aim_world_dir() -> Vector3:
	if is_local_controlled and spot_light != null:
		return (-spot_light.global_basis.z).normalized()
	var basis_aim := global_transform.basis * Basis(Vector3.RIGHT, remote_pitch)
	return (-basis_aim.z).normalized()


func _ensure_puppet_visuals() -> void:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	var col := Color(0.86, 0.65, 0.28, 1.0)
	if net_mgr != null and net_mgr.has_method("get_slot_color"):
		var col_v: Variant = net_mgr.call("get_slot_color", player_slot)
		if col_v is Color:
			col = col_v as Color
	if _puppet_visuals == null:
		_puppet_visuals = PlayerPuppetVisualsScript.new()
		_puppet_visuals.name = "PuppetVisuals"
		add_child(_puppet_visuals)
		_puppet_visuals.build(col, player_name)
	else:
		_puppet_visuals.visible = true
		_puppet_visuals.set_identity_appearance(col, player_name)


func _notification(what: int) -> void:
	if not _is_desktop_managed():
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_handle_focus_lost()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_handle_focus_gained()


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_controlled:
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11 and _is_desktop_managed():
		var cur_mode := DisplayServer.window_get_mode()
		if cur_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or cur_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F5:
		toggle_third_person()
		get_viewport().set_input_as_handled()
		return

	if chat_input_locked or not _window_focused:
		return

	if event.is_action_pressed("ui_accept"):
		_jump_buffer_timer = JUMP_BUFFER_TIME

	if event.is_action_pressed("ui_hamper"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("toggle_flashlight") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F):
		toggleFlashlight()

	if event.is_action_pressed("crouch") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C):
		toggleCrouch()

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		if active_tool_slot == 2 and has_bucket and bucket_fill > 5.0:
			drink_bucket_action()
		elif can_drink_water:
			drink_lake_water()

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		if not pickup_nearby_item():
			if active_tool_slot == 2 and has_bucket and can_drink_water and bucket_fill < 99.0:
				fill_bucket_action()
			elif active_tool_slot in [3, 5, 7, 8]:
				eat_held_food()

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Q:
		drop_active_tool()

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_1:
			_select_hotbar_slot(0)
		elif event.keycode == KEY_2:
			_select_hotbar_slot(1)
		elif event.keycode == KEY_3:
			_select_hotbar_slot(2)
		elif event.keycode == KEY_4:
			_select_hotbar_slot(3)
		elif event.keycode == KEY_5:
			_select_hotbar_slot(4)
		elif event.keycode == KEY_TAB or event.keycode == KEY_I:
			var inv := get_tree().root.find_child("InventoryUI", true, false) if get_tree() and get_tree().root else null
			if inv != null and inv.has_method("toggle_inventory"):
				inv.call("toggle_inventory")

	# Desktop left click triggers use_active_tool() (forbidden on Android)
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _is_desktop_managed() and not OS.has_feature("android"):
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or not _is_touching_ui(event.position):
				use_active_tool()

	# Screen tapping to use onhand tool removed per user request:
	# Tools are now activated cleanly via dedicated hotbar ActionRow buttons above the hotbar.
	if event is InputEventScreenTouch:
		var screen_width = get_viewport().get_visible_rect().size.x
		if event.pressed:
			if event.position.x > screen_width * 0.4 and touch_look_index == -1:
				if not _is_touching_ui(event.position):
					touch_look_index = event.index
					_touch_look_accum = Vector2.ZERO
					_touch_look_vel = Vector2.ZERO
		elif event.index == touch_look_index:
			touch_look_index = -1
			_touch_look_accum = Vector2.ZERO
			_touch_look_vel = Vector2.ZERO

	elif event is InputEventScreenDrag:
		if event.index == touch_look_index:
			_touch_look_accum += event.relative

	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event is InputEventMouseMotion:
		target_yaw -= event.relative.x * MOUSE_SENSITIVITY
		target_pitch -= event.relative.y * MOUSE_SENSITIVITY
		target_pitch = clamp(target_pitch, deg_to_rad(-89), deg_to_rad(89))


func _is_touching_ui(pos: Vector2) -> bool:
	if _ui_settings_menu != null and is_instance_valid(_ui_settings_menu) and _ui_settings_menu.visible:
		if _ui_settings_menu.get_global_rect().has_point(pos):
			return true
	if _ui_dev_console != null and is_instance_valid(_ui_dev_console) and _ui_dev_console.has_method("is_point_over_ui"):
		if _ui_dev_console.is_point_over_ui(pos):
			return true
	if _ui_hotbar == null and get_tree() != null and get_tree().root != null:
		_ui_hotbar = get_tree().root.find_child("Hotbar", true, false) as Control
	if _ui_hotbar != null and is_instance_valid(_ui_hotbar) and _ui_hotbar.visible:
		if _ui_hotbar.has_method("is_point_over_hotbar"):
			if bool(_ui_hotbar.call("is_point_over_hotbar", pos)):
				return true
		elif _ui_hotbar.get_global_rect().has_point(pos):
			return true
	return false


func _apply_camera_interp_setup() -> void:
	if spot_light != null:
		spot_light.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if is_local_controlled:
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
		if camera != null:
			camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			camera.set_as_top_level(true)
			_sync_camera_transform()
	else:
		physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		if camera != null:
			camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			camera.set_as_top_level(false)


func _sync_camera_transform() -> void:
	if camera == null or not is_local_controlled or not is_inside_tree():
		return
	var body_origin := get_global_transform_interpolated().origin if is_physics_interpolated_and_enabled() else global_position

	var sh_p := 0.0
	var sh_y := 0.0
	var sh_r := 0.0
	if _shake_trauma > 0.001:
		var sq := _shake_trauma * _shake_trauma
		sh_p = sin(_shake_time * 43.0) * cos(_shake_time * 19.0) * 0.048 * sq
		sh_y = sin(_shake_time * 37.0 + 1.3) * 0.042 * sq
		sh_r = sin(_shake_time * 51.0 + 2.7) * 0.068 * sq

	if third_person_mode:
		var pitch_up := maxf(_cam_pitch, 0.0)
		var up_lift := sin(pitch_up) * 0.58
		var side_shift := sin(pitch_up) * 0.20
		var look_rot := Basis(Vector3.UP, _cam_yaw) * Basis(Vector3.RIGHT, _cam_pitch)
		var pivot_pt := body_origin + Vector3(0.0, 0.55 - 0.25 * _crouch_blend + up_lift * 0.85, 0.0)
		var desired_pos := pivot_pt + look_rot * Vector3(0.35 + side_shift, 0.28 + up_lift * 0.45, _third_person_distance)
		if get_world_3d() != null and get_world_3d().direct_space_state != null:
			var ray := PhysicsRayQueryParameters3D.create(pivot_pt, desired_pos)
			ray.collision_mask = 0b0011 # Terrain and structures
			ray.exclude = [get_rid()]
			var hit := get_world_3d().direct_space_state.intersect_ray(ray)
			if not hit.is_empty():
				var hit_pos: Vector3 = hit.get("position")
				desired_pos = hit_pos + (pivot_pt - hit_pos).normalized() * 0.18
		camera.global_position = desired_pos
		camera.rotation = Vector3(_cam_pitch - 0.08 + sh_p, _cam_yaw + sh_y, sh_r)
	else:
		var cam_pos := body_origin + Basis(Vector3.UP, _cam_yaw) * (_cam_local_offset + _drink_cam_offset + Vector3(0.0, _land_dip_offset, 0.0))
		if _shake_trauma > 0.001:
			var sq := _shake_trauma * _shake_trauma
			cam_pos += Vector3(sin(_shake_time * 47.0), cos(_shake_time * 53.0), 0.0) * (0.045 * sq)
		camera.global_position = cam_pos
		camera.rotation = Vector3(_cam_pitch + _drink_cam_pitch + _land_dip_pitch + sh_p, _cam_yaw + sh_y, _cam_roll + sh_r)


func _process(delta: float) -> void:
	var smooth_dt := minf(delta, 0.05)
	if not is_local_controlled:
		if _net_has_snapshot:
			var p_smooth := clampf(smooth_dt * 16.0, 0.0, 1.0)
			var r_smooth := 1.0 - exp(-18.0 * smooth_dt)
			global_position = global_position.lerp(_net_target_pos, p_smooth)
			rotation.y = lerp_angle(rotation.y, _net_target_yaw, r_smooth)
			remote_pitch = lerp(remote_pitch, _net_target_pitch, r_smooth)
		if _puppet_visuals != null:
			_puppet_visuals.update_pose(
				delta,
				remote_pitch,
				remote_flashlight_on,
				is_crouching,
				is_swimming,
				is_currently_sprinting,
				_is_moving_horiz,
				collectable1
			)
		return

	if _shake_trauma > 0.0005:
		_shake_time += smooth_dt
		_shake_trauma = maxf(0.0, _shake_trauma - smooth_dt * 1.45)
	else:
		_shake_trauma = 0.0

	# Exponential smoothing filter for touch camera look:
	# Removes capacitive digitizer micro-jitter and sudden angular snaps
	if _touch_look_accum.length_squared() > 0.0001 or _touch_look_vel.length_squared() > 0.0001:
		var touch_filter_speed := 28.0
		var filter_t := 1.0 - exp(-touch_filter_speed * smooth_dt)
		_touch_look_vel = _touch_look_vel.lerp(_touch_look_accum, filter_t)
		var applied := _touch_look_vel * filter_t
		_touch_look_accum -= applied
		if _touch_look_accum.length_squared() < 0.001:
			_touch_look_accum = Vector2.ZERO
			_touch_look_vel = Vector2.ZERO
		target_yaw -= applied.x * touch_sensitivity
		target_pitch -= applied.y * touch_sensitivity
		target_pitch = clamp(target_pitch, deg_to_rad(-89), deg_to_rad(89))

	var smooth_factor = 1.0 - exp(-camera_smooth_speed * smooth_dt)
	_cam_yaw = lerp_angle(_cam_yaw, target_yaw, smooth_factor)
	_cam_pitch = lerp(_cam_pitch, target_pitch, smooth_factor)
	_sync_camera_transform()
	_update_local_shadow(smooth_dt)

	if third_person_mode and _puppet_visuals != null and _puppet_visuals.visible:
		_puppet_visuals.update_pose(
			delta,
			_cam_pitch,
			is_flashlight_on(),
			is_crouching,
			is_swimming,
			is_currently_sprinting,
			_is_moving_horiz,
			collectable1
		)
		_puppet_visuals.set_held_item(active_tool_slot)

	_step_fishing(smooth_dt)

	if spot_light:
		if _prewarm_ticks > 0:
			spot_light.global_position = camera.global_position
			spot_light.global_basis = camera.global_basis
			_prewarm_ticks -= 1
			if _prewarm_ticks <= 0:
				spot_light.visible = false
				spot_light.light_energy = _saved_spot_energy
				if _beam_mesh != null:
					_beam_mat.set_shader_parameter("prewarm_alpha", 1.0)
					_beam_mesh.visible = false
				_push_flashlight_globals()
		elif spot_light.visible:
			var light_t := clampf(LIGHT_LAG_SPEED * smooth_dt, 0.0, 1.0)
			spot_light.global_position = spot_light.global_position.lerp(camera.global_position, light_t)
			var current_quat = spot_light.global_basis.orthonormalized().get_rotation_quaternion()
			var target_quat = camera.global_basis.orthonormalized().get_rotation_quaternion()
			spot_light.global_basis = Basis(current_quat.slerp(target_quat, light_t))
			if _beam_mesh != null:
				var want_beam := flashlight_beam_enabled and spot_light.visible
				if _beam_mesh.visible != want_beam:
					_beam_mesh.visible = want_beam
			_push_flashlight_globals()


func _get_virtual_joystick() -> Control:
	if (_virtual_joystick == null or not is_instance_valid(_virtual_joystick)) and get_tree() != null and get_tree().root != null:
		_virtual_joystick = get_tree().root.find_child("Virtual Joystick", true, false) as Control
	return _virtual_joystick


func set_touch_dive(active: bool) -> void:
	_touch_dive_held = active


func _physics_process(delta: float) -> void:
	var step_dt := minf(delta, 0.05)
	if not is_local_controlled:
		_update_crouch_shape(step_dt)
		return

	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(step_dt * camera_smooth_speed, 0.0, 1.0))
	_update_water_state(step_dt)

	var input_blocked: bool = chat_input_locked or (not _window_focused)
	var input_dir: Vector2 = Vector2.ZERO
	var joy_sprint: bool = false
	if not input_blocked:
		var kb_dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
		var joy := _get_virtual_joystick()
		var joy_dir := Vector2.ZERO
		if joy != null:
			var jv: Variant = joy.get("output")
			if jv is Vector2:
				joy_dir = jv as Vector2
			joy_sprint = bool(joy.get("is_sprinting"))
		input_dir = kb_dir + joy_dir
		if input_dir.length_squared() > 1.0:
			input_dir = input_dir.normalized()

	var analog_mag: float = clampf(input_dir.length(), 0.0, 1.0)
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y))
	if direction.length_squared() > 0.0001:
		direction = direction.normalized()
	else:
		direction = Vector3.ZERO
	_is_moving_horiz = analog_mag > 0.06

	var wants_sprint: bool = (not input_blocked) and (Input.is_key_pressed(KEY_SHIFT) or Input.is_action_pressed("sprint") or joy_sprint)
	if wants_sprint and is_crouching and not is_swimming:
		_try_uncrouch()

	var can_sprint: bool = wants_sprint and _is_moving_horiz and (not _survival.is_sprint_exhausted) and _survival.stamina > 0.0 and (not is_crouching or is_swimming)
	is_currently_sprinting = can_sprint
	_survival.step_stamina(step_dt, is_currently_sprinting, _is_moving_horiz, true)

	if (_survival.is_sprint_exhausted or _survival.stamina <= 0.0) and is_local_controlled:
		var vj := get_tree().root.find_child("VirtualJoystick", true, false) if get_tree() and get_tree().root else null
		if vj != null and vj.has_method("cancel_sprint_lock") and bool(vj.get("is_sprint_locked")):
			vj.call("cancel_sprint_lock")

	if is_swimming:
		floor_snap_length = 0.0
		if velocity.y < -3.0:
			velocity.y *= exp(-8.5 * step_dt)
		_swim_bob_time += step_dt * 2.1
		var water_y: float = _water_surface.water_level if _water_surface != null else 0.0
		var swim_target_y: float = water_y + SWIM_BUOYANCY_OFFSET + sin(_swim_bob_time) * 0.045

		var holding_dive := (not input_blocked) and (Input.is_action_pressed("crouch") or Input.is_key_pressed(KEY_C) or _touch_dive_held)
		var pressed_surface := (not input_blocked) and Input.is_action_just_pressed("ui_accept")
		var holding_surface := (not input_blocked) and Input.is_action_pressed("ui_accept")

		if holding_dive:
			velocity.y = move_toward(velocity.y, -2.5, 15.0 * step_dt)
		elif pressed_surface and (water_depth < 1.35 or is_on_wall() or is_on_floor()):
			velocity.y = maxf(velocity.y, SWIM_HOP_VELOCITY)
			if direction != Vector3.ZERO:
				velocity.x = direction.x * SPRINT_MAX_SPEED
				velocity.z = direction.z * SPRINT_MAX_SPEED
		elif holding_surface:
			velocity.y = maxf(velocity.y, 3.1)
			if global_position.y >= water_y - 0.15 and (water_depth < 1.15 or is_on_wall()):
				velocity.y = maxf(velocity.y, SWIM_HOP_VELOCITY)
		else:
			var err_y: float = swim_target_y - global_position.y
			velocity.y += (err_y * 16.0 - velocity.y * 5.2) * step_dt

		var swim_spd := (SWIM_SPRINT_SPEED if is_currently_sprinting else (SWIM_SPEED * clampf(analog_mag, 0.25, 1.0))) * speed_multiplier
		if direction != Vector3.ZERO:
			velocity.x = move_toward(velocity.x, direction.x * swim_spd, 12.0 * step_dt)
			velocity.z = move_toward(velocity.z, direction.z * swim_spd, 12.0 * step_dt)
		else:
			velocity.x = move_toward(velocity.x, 0.0, 8.5 * step_dt)
			velocity.z = move_toward(velocity.z, 0.0, 8.5 * step_dt)
	else:
		floor_snap_length = 0.5
		if _touch_dive_held:
			_touch_dive_held = false

		var on_floor_now := is_on_floor()
		if on_floor_now:
			_coyote_timer = COYOTE_TIME
			if not _was_on_floor:
				# Landing impact detection & camera dip
				if _prev_air_velocity_y < -2.2:
					var impact_t := clampf(absf(_prev_air_velocity_y) / 12.0, 0.0, 1.0)
					_land_dip_offset = -0.042 * impact_t
					_land_dip_pitch = -0.026 * impact_t
					_play_surface_footstep(true)
					if _puppet_visuals != null and _puppet_visuals.has_method("trigger_landing_impact"):
						_puppet_visuals.trigger_landing_impact(impact_t)
		else:
			_prev_air_velocity_y = velocity.y
			_coyote_timer = maxf(0.0, _coyote_timer - step_dt)
			velocity.y -= gravity * step_dt
		_was_on_floor = on_floor_now

		if not input_blocked and Input.is_action_just_pressed("ui_accept"):
			_jump_buffer_timer = JUMP_BUFFER_TIME

		var jump_vel: float = custom_jump_velocity if custom_jump_velocity > 0.0 else JUMP_VELOCITY
		if _jump_buffer_timer > 0.0:
			_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - step_dt)
			if (_coyote_timer > 0.0 or on_floor_now) and not is_swimming:
				_jump_buffer_timer = 0.0
				_coyote_timer = 0.0
				if is_crouching:
					_try_uncrouch()
				velocity.y = jump_vel
				_play_proc_sound("jump")

		var base_speed: float = WALK_SPEED * clampf(analog_mag, 0.25, 1.0)
		if is_crouching:
			base_speed = CROUCH_SPEED * clampf(analog_mag, 0.25, 1.0)
		elif is_currently_sprinting:
			base_speed = SPRINT_MAX_SPEED
		if water_submersion > 0.05:
			base_speed *= lerpf(1.0, 0.78, clampf(water_submersion / 0.70, 0.0, 1.0))
		var current_speed: float = base_speed * speed_multiplier

		if direction != Vector3.ZERO:
			velocity.x = direction.x * current_speed
			velocity.z = direction.z * current_speed
		else:
			velocity.x = move_toward(velocity.x, 0.0, WALK_SPEED * speed_multiplier)
			velocity.z = move_toward(velocity.z, 0.0, WALK_SPEED * speed_multiplier)

	_apply_player_pushing(Vector2(direction.x, direction.z))
	move_and_slide()
	_update_crouch_shape(step_dt)
	_handle_head_bob(step_dt, is_currently_sprinting)
	_step_survival(step_dt)
	_step_fruit_collection(step_dt)
	_step_bucket_preview(step_dt)
	_step_pickup_scan(step_dt)
	_step_network_send(delta)


func _update_water_state(_delta: float) -> void:
	if _water_surface == null or not is_instance_valid(_water_surface):
		if get_tree() and get_tree().root:
			_water_surface = get_tree().root.find_child("WaterSurface", true, false) as WaterSurfaceScript
	if _water_surface == null:
		water_depth = 0.0
		water_submersion = 0.0
		is_swimming = false
		can_drink_water = false
		return

	var water_y: float = _water_surface.water_level
	water_depth = _water_surface.get_water_depth_at(global_position)
	var feet_y: float = global_position.y - 1.0
	water_submersion = clampf(water_y - feet_y, 0.0, 2.0) if water_depth > 0.02 else 0.0

	if not is_swimming:
		if water_depth >= 0.72 and water_submersion >= 0.68:
			is_swimming = true
			if is_crouching:
				is_crouching = false
	else:
		if water_depth < 0.45 or global_position.y > water_y + 0.48:
			is_swimming = false

	# Check whether player can scoop a drink from the lake (in water or standing right at shore edge)
	var drink_ok := false
	if global_position.y <= water_y + 1.85:
		if water_depth >= 0.04:
			drink_ok = true
		else:
			var fwd := -global_basis.z
			fwd.y = 0.0
			if fwd.length_squared() > 0.001:
				fwd = fwd.normalized()
				if _water_surface.get_water_depth_at(global_position + fwd * 1.8) >= 0.04:
					drink_ok = true
	can_drink_water = drink_ok


func toggleCrouch() -> void:
	if is_swimming:
		velocity.y = minf(velocity.y, -2.1)
		return
	if is_crouching:
		_try_uncrouch()
	else:
		is_crouching = true


func _try_uncrouch() -> bool:
	if not is_crouching:
		return true
	if get_world_3d() != null and get_world_3d().direct_space_state != null:
		var space := get_world_3d().direct_space_state
		var feet_world := global_position + Vector3(0.0, -0.7, 0.0)
		var q := PhysicsRayQueryParameters3D.create(feet_world, feet_world + Vector3(0.0, 1.75, 0.0))
		q.exclude = [get_rid()]
		q.collide_with_areas = false
		q.collide_with_bodies = true
		if not space.intersect_ray(q).is_empty():
			return false
	is_crouching = false
	return true


func _update_crouch_shape(delta: float) -> void:
	var target_blend := 1.0 if (is_crouching and not is_swimming) else 0.0
	_crouch_blend = move_toward(_crouch_blend, target_blend, delta * 9.0)
	if _col_shape != null and _col_shape.shape is CapsuleShape3D:
		var cap := _col_shape.shape as CapsuleShape3D
		var crouched_h := _stand_capsule_height * CROUCH_HEIGHT_RATIO
		var cur_h := lerpf(_stand_capsule_height, crouched_h, _crouch_blend)
		if absf(cap.height - cur_h) > 0.002:
			cap.height = cur_h
		_col_shape.position.y = -(_stand_capsule_height - cur_h) * 0.5


func drink_lake_water() -> bool:
	if not can_drink_water:
		return false
	_survival.drink_from_water(35.0)
	_play_proc_sound("drink")
	var dtw := create_tween()
	# Smooth organic scoop down to the lake surface:
	dtw.tween_property(self, "_drink_cam_offset", Vector3(0.0, -0.16, -0.06), 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	dtw.parallel().tween_property(self, "_drink_cam_pitch", -0.12, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	dtw.tween_interval(0.14)
	dtw.tween_property(self, "_drink_cam_offset", Vector3.ZERO, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	dtw.parallel().tween_property(self, "_drink_cam_pitch", 0.0, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	return true


func _handle_head_bob(delta: float, is_sprinting: bool) -> void:
	# Smooth landing impact dip recovery
	_land_dip_offset = move_toward(_land_dip_offset, 0.0, delta * 0.35)
	_land_dip_pitch = move_toward(_land_dip_pitch, 0.0, delta * 0.22)

	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var base_cam := default_camera_pos + Vector3(0.0, CROUCH_CAM_OFFSET * _crouch_blend, 0.0)

	if is_swimming and horizontal_speed > 0.1:
		bob_timer += delta * 6.5
		var target_swim := base_cam + Vector3(cos(bob_timer) * 0.025, sin(bob_timer * 2.0) * 0.03, 0.0)
		_cam_local_offset = _cam_local_offset.lerp(target_swim, delta * 9.0)
		_cam_roll = lerp(_cam_roll, -cos(bob_timer) * 0.014, delta * 8.0)
		var cur_cycle := int(floor(bob_timer / PI))
		if cur_cycle != _last_step_cycle:
			_last_step_cycle = cur_cycle
			_play_surface_footstep(false)
	elif is_on_floor() and horizontal_speed > 0.1:
		var freq := BOB_FREQ_SPRINT if is_sprinting else (BOB_FREQ_WALK * (0.78 if is_crouching else 1.0))
		var scale_k := 0.55 if is_crouching else 1.0
		var amp_h := (BOB_AMP_SPRINT_H if is_sprinting else BOB_AMP_WALK_H) * scale_k
		var amp_v := (BOB_AMP_SPRINT_V if is_sprinting else BOB_AMP_WALK_V) * scale_k

		bob_timer += delta * freq
		var cur_cycle := int(floor(bob_timer / PI))
		if cur_cycle != _last_step_cycle:
			_last_step_cycle = cur_cycle
			_play_surface_footstep(false)

		var target_pos := base_cam + Vector3(
			cos(bob_timer) * amp_h,
			sin(bob_timer * 2.0) * amp_v,
			sin(bob_timer) * amp_h * 0.35
		)
		_cam_local_offset = _cam_local_offset.lerp(target_pos, delta * 12.0)
		_cam_roll = lerp(_cam_roll, -cos(bob_timer) * BOB_TILT_AMOUNT * (1.5 if is_sprinting else 1.0) * scale_k, delta * 10.0)
	else:
		bob_timer = 0.0
		_cam_local_offset = _cam_local_offset.lerp(base_cam, delta * 10.0)
		_cam_roll = lerp(_cam_roll, 0.0, delta * 10.0)


func toggleFlashlight() -> void:
	if spot_light:
		var turning_on: bool = true if _prewarm_ticks > 0 else (not spot_light.visible)
		_prewarm_ticks = 0
		spot_light.light_energy = _saved_spot_energy
		spot_light.visible = turning_on
		if turning_on:
			spot_light.global_position = camera.global_position
			spot_light.global_basis = camera.global_basis
		if _beam_mesh != null:
			_beam_mat.set_shader_parameter("prewarm_alpha", 1.0)
			_beam_mesh.visible = flashlight_beam_enabled and spot_light.visible
		_push_flashlight_globals(true)
		if is_local_controlled:
			send_network_state_now(true)


func is_flashlight_on() -> bool:
	return spot_light != null and spot_light.visible and _prewarm_ticks <= 0


func _push_flashlight_globals(force: bool = false) -> void:
	var active: bool = is_flashlight_on()
	var p_vec: Vector4
	var d_vec: Vector4
	if active:
		var pos := spot_light.global_position
		var fwd := (-spot_light.global_basis.z).normalized()
		var inv_r := 1.0 / maxf(spot_light.spot_range, 1.0)
		p_vec = Vector4(pos.x, pos.y, pos.z, spot_light.light_energy)
		d_vec = Vector4(fwd.x, fwd.y, fwd.z, inv_r)
	else:
		p_vec = Vector4(0.0, -100.0, 0.0, 0.0)
		d_vec = Vector4(0.0, 0.0, -1.0, 0.08244)

	if force or not p_vec.is_equal_approx(_last_g_flash_pos):
		_last_g_flash_pos = p_vec
		RenderingServer.global_shader_parameter_set("global_flashlight_pos", p_vec)
	if force or not d_vec.is_equal_approx(_last_g_flash_dir):
		_last_g_flash_dir = d_vec
		RenderingServer.global_shader_parameter_set("global_flashlight_dir", d_vec)


func set_chat_open(is_open: bool) -> void:
	if is_open:
		if not chat_input_locked:
			_prev_mouse_mode_before_chat = Input.mouse_mode
			_has_prev_mouse_mode = true
		chat_input_locked = true
		touch_look_index = -1
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		chat_input_locked = false
		if OS.has_feature("mobile") or OS.has_feature("touchscreen"):
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif _has_prev_mouse_mode:
			Input.mouse_mode = _prev_mouse_mode_before_chat
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_stick_count(count: int) -> void:
	collectable1 = clampi(count, 0, maxCollectable1)
	_update_held_sticks_visuals()
	if _puppet_visuals != null:
		_puppet_visuals.update_pose(0.0, remote_pitch, remote_flashlight_on, is_crouching, is_swimming, is_currently_sprinting, _is_moving_horiz, collectable1)
	if is_local_controlled:
		send_network_state_now(true)


func _setup_flashlight_beam() -> void:
	if spot_light == null or _beam_mesh != null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 10
	var z_near: float = -0.55
	var z_far: float = -12.0
	var r_near: float = 0.16
	var r_far: float = 3.8
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var n0 := Vector3(c0, s0, 0.35).normalized()
		var n1 := Vector3(c1, s1, 0.35).normalized()
		var p0 := Vector3(c0 * r_near, s0 * r_near, z_near)
		var p1 := Vector3(c1 * r_near, s1 * r_near, z_near)
		var p2 := Vector3(c0 * r_far, s0 * r_far, z_far)
		var p3 := Vector3(c1 * r_far, s1 * r_far, z_far)

		st.set_normal(n0)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(p0)
		st.set_normal(n0)
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(p2)
		st.set_normal(n1)
		st.set_uv(Vector2(1.0, 0.0))
		st.add_vertex(p1)

		st.set_normal(n1)
		st.set_uv(Vector2(1.0, 0.0))
		st.add_vertex(p1)
		st.set_normal(n0)
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(p2)
		st.set_normal(n1)
		st.set_uv(Vector2(1.0, 1.0))
		st.add_vertex(p3)

	var beam_shader := Shader.new()
	beam_shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_front, unshaded, fog_disabled;
global uniform vec4 global_ambient_color;
global uniform vec4 global_fog_color;
global uniform vec4 global_weather;
global uniform float global_rtx_strength;
uniform float prewarm_alpha = 1.0;
void fragment() {
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float mist = clamp(global_weather.r * 0.8 + global_weather.g * 0.45, 0.0, 1.0);
	float omv = clamp(1.0 - UV.y, 0.0, 1.0);
	float axial = smoothstep(0.0, 0.16, UV.y) * (omv * omv);
	float nv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float rim = smoothstep(0.05, 0.35, nv);
	float strength = mix(0.032, 0.105, max(night, mist * 0.85)) * rtx * prewarm_alpha;
	float fend = max(global_fog_color.a, 1.0);
	float fog_fade = 1.0 - smoothstep(fend * 0.45, fend, length(VERTEX));
	ALBEDO = vec3(1.0, 0.94, 0.82) * (axial * rim * strength * fog_fade);
}
"""
	_beam_mat = ShaderMaterial.new()
	_beam_mat.shader = beam_shader
	_beam_mat.set_shader_parameter("prewarm_alpha", 1.0)

	var beam_mesh_res := st.commit()
	var beam_mm := MultiMesh.new()
	beam_mm.transform_format = MultiMesh.TRANSFORM_3D
	beam_mm.mesh = beam_mesh_res
	beam_mm.instance_count = 1
	beam_mm.set_instance_transform(0, Transform3D.IDENTITY)

	_beam_mesh = MultiMeshInstance3D.new()
	_beam_mesh.name = "_FlashlightVolumetricBeam"
	_beam_mesh.multimesh = beam_mm
	_beam_mesh.custom_aabb = beam_mesh_res.get_aabb()
	_beam_mesh.material_override = _beam_mat
	_beam_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_beam_mesh.visible = false
	spot_light.add_child(_beam_mesh)


func collect_stick() -> bool:
	if collectable1 < maxCollectable1:
		collectable1 += 1
		_update_held_sticks_visuals()
		if _puppet_visuals != null:
			_puppet_visuals.update_pose(0.0, remote_pitch, remote_flashlight_on, is_crouching, is_swimming, is_currently_sprinting, _is_moving_horiz, collectable1)
		if is_local_controlled:
			send_network_state_now(true)
		return true
	return false


var fruit_count: int = 0
var cooked_fruit_count: int = 0
const MAX_FRUITS: int = 16

var _sfx_player: AudioStreamPlayer = null
var _sfx_cache: Dictionary = {}

func _play_proc_sound(kind: String) -> void:
	if _sfx_player == null:
		_sfx_player = AudioStreamPlayer.new()
		_sfx_player.name = "ProcSfxPlayer"
		_sfx_player.volume_db = -5.0
		add_child(_sfx_player)
	var stream: AudioStreamWAV = _sfx_cache.get(kind, null) as AudioStreamWAV
	if stream == null:
		stream = _bake_procedural_sfx(kind)
		_sfx_cache[kind] = stream
	if stream != null and is_inside_tree():
		_sfx_player.stream = stream
		_sfx_player.pitch_scale = randf_range(0.93, 1.07)
		_sfx_player.play()

func _bake_procedural_sfx(kind: String) -> AudioStreamWAV:
	var rate := 22050
	var dur := 0.05
	match kind:
		"pop": dur = 0.055
		"drop": dur = 0.06
		"eat": dur = 0.07
		"drink": dur = 0.08
		"jump": dur = 0.05
		"land": dur = 0.08
		"swing": dur = 0.08
		"step_snow": dur = 0.085
		"step_grass": dur = 0.038
		"step_wood": dur = 0.045
		"step_stone": dur = 0.035
		"step_wade": dur = 0.06
		"step_water": dur = 0.07
	var count := int(rate * dur)
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in count:
		var t := float(i) / float(rate)
		var norm_t := float(i) / float(count)
		var sample := 0.0
		match kind:
			"pop":
				var freq: float = 523.25 if norm_t < 0.42 else 783.99
				var env := exp(-norm_t * 7.0) * minf(1.0, norm_t * 32.0)
				sample = (sin(TAU * freq * t) * 0.58 + sin(TAU * freq * 2.01 * t) * 0.28 + sin(TAU * freq * 3.01 * t) * 0.14) * env * 0.85
			"drop":
				var freq_d := lerpf(180.0, 75.0, norm_t)
				sample = sin(TAU * freq_d * t) * (1.0 - norm_t * norm_t) * 0.55
			"eat":
				var noise := randf_range(-1.0, 1.0)
				sample = (sin(TAU * 520.0 * t) * 0.35 + noise * 0.45) * (1.0 - norm_t) * 0.4
			"drink":
				var freq_w := lerpf(480.0, 320.0, norm_t)
				sample = sin(TAU * freq_w * t) * sin(norm_t * PI) * 0.4
			"jump":
				var freq_j := lerpf(160.0, 310.0, norm_t)
				sample = (sin(TAU * freq_j * t) * 0.45 + randf_range(-0.15, 0.15)) * sin(norm_t * PI) * 0.38
			"land":
				var freq_l := lerpf(95.0, 52.0, norm_t)
				sample = (sin(TAU * freq_l * t) * 0.65 + randf_range(-0.25, 0.25) * (1.0 - norm_t)) * exp(-norm_t * 9.0) * 0.52
			"swing":
				var freq_sw := lerpf(360.0, 170.0, norm_t)
				sample = (sin(TAU * freq_sw * t) * 0.35 + randf_range(-0.35, 0.35)) * sin(norm_t * PI) * 0.40
			"step_snow":
				var crunch_env := sin(norm_t * PI) * (0.62 + 0.38 * sin(norm_t * TAU * 4.5))
				var grit := sin(TAU * 135.0 * t) * 0.18 + randf_range(-0.68, 0.68) * minf(1.0, (1.0 - norm_t) * 1.4)
				sample = grit * crunch_env * 0.36
			"step_grass":
				sample = (sin(TAU * 85.0 * t) * 0.35 + randf_range(-0.30, 0.30)) * exp(-norm_t * 8.5) * 0.28
			"step_wood":
				sample = (sin(TAU * 190.0 * t) * 0.50 + sin(TAU * 380.0 * t) * 0.30 + randf_range(-0.1, 0.1)) * exp(-norm_t * 11.0) * 0.38
			"step_stone":
				sample = (sin(TAU * 320.0 * t) * 0.55 + sin(TAU * 640.0 * t) * 0.25 + randf_range(-0.2, 0.2)) * exp(-norm_t * 14.0) * 0.34
			"step_wade":
				var freq_wd := lerpf(260.0, 140.0, norm_t)
				sample = (sin(TAU * freq_wd * t) * 0.45 + randf_range(-0.25, 0.25)) * sin(norm_t * PI) * 0.35
			"step_water":
				var freq_wt := lerpf(340.0, 180.0, norm_t)
				sample = sin(TAU * freq_wt * t) * sin(norm_t * PI) * 0.38
		var s16 := clampi(int(round(sample * 32767.0)), -32767, 32767)
		pcm.encode_s16(i * 2, s16)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = pcm
	return wav

func _detect_ground_surface() -> String:
	if is_swimming:
		return "water"
	if water_submersion > 0.08:
		return "wade"
	if get_world_3d() != null and get_world_3d().direct_space_state != null:
		var space := get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0.0, 0.2, 0.0), global_position + Vector3(0.0, -1.8, 0.0))
		q.exclude = [get_rid()]
		q.collision_mask = 0b0111
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var col_obj: Object = hit.get("collider")
			var norm: Vector3 = hit.get("normal", Vector3.UP)
			if col_obj != null:
				var col_name: String = ""
				var parent_name: String = ""
				if col_obj is Node:
					var c_node := col_obj as Node
					col_name = c_node.name
					if c_node.get_parent() != null:
						parent_name = c_node.get_parent().name
				if "Floor" in col_name or "Floor" in parent_name or "Plank" in col_name or "Plank" in parent_name or "Cottage" in col_name or "Cottage" in parent_name or "Bridge" in col_name or "Bridge" in parent_name:
					return "wood"
				if "Rock" in col_name or "Stone" in col_name or "Boulder" in col_name:
					return "stone"
			if norm.y < 0.72:
				return "stone"
	# Check if standing inside the campfire's thawed soil radius (0 RenderingServer readback)
	if _campfire_snow_ref == null or not is_instance_valid(_campfire_snow_ref):
		var p := get_parent()
		_campfire_snow_ref = p.get_node_or_null("Campfire") as Node3D if p != null else null
	if _campfire_snow_ref != null:
		var mr_v: Variant = _campfire_snow_ref.get("_melt_radius")
		var mr: float = float(mr_v) if mr_v != null else 0.0
		if mr > 0.25:
			var dx: float = global_position.x - _campfire_snow_ref.global_position.x
			var dz: float = global_position.z - _campfire_snow_ref.global_position.z
			if (dx * dx + dz * dz) < (mr * 0.78) * (mr * 0.78):
				return "grass"
	return "snow"

func _stamp_snow_footprint(is_left: bool, strength: float = 1.0) -> void:
	if _clipmap_snow_ref == null or not is_instance_valid(_clipmap_snow_ref):
		var p := get_parent()
		_clipmap_snow_ref = p.get_node_or_null("ClipmapSnow") if p != null else null
	if _clipmap_snow_ref != null and _clipmap_snow_ref.has_method("stamp_footstep"):
		var fwd := Vector2(-global_transform.basis.z.x, -global_transform.basis.z.z)
		_clipmap_snow_ref.call("stamp_footstep", global_position, fwd, is_left, strength)

func _play_surface_footstep(is_landing: bool = false) -> void:
	var surf := _detect_ground_surface()
	if is_landing:
		_play_proc_sound("land")
		if surf == "snow":
			_stamp_snow_footprint(true, 1.0)
			_stamp_snow_footprint(false, 1.0)
		return
	match surf:
		"wood": _play_proc_sound("step_wood")
		"stone": _play_proc_sound("step_stone")
		"wade": _play_proc_sound("step_wade")
		"water": _play_proc_sound("step_water")
		"grass": _play_proc_sound("step_grass")
		_:
			_step_is_left = not _step_is_left
			_stamp_snow_footprint(_step_is_left, 0.85 if is_crouching else 1.0)
			_play_proc_sound("step_snow")

func toggle_third_person() -> bool:
	third_person_mode = not third_person_mode
	if _hand_stack != null:
		_hand_stack.visible = not third_person_mode
	if third_person_mode:
		_ensure_puppet_visuals()
		if _puppet_visuals != null:
			_puppet_visuals.visible = true
	else:
		if _puppet_visuals != null and is_local_controlled:
			_puppet_visuals.visible = false
	return third_person_mode

func collect_fruit() -> bool:
	if fruit_count < MAX_FRUITS:
		fruit_count += 1
		var hotbar := get_tree().root.find_child("Hotbar", true, false)
		if hotbar != null and hotbar.has_method("refresh_fruit_count"):
			hotbar.call("refresh_fruit_count", fruit_count)
		return true
	return false

func eat_fruit() -> bool:
	if cooked_fruit_count > 0:
		return eat_cooked_fruit()
	if fruit_count > 0:
		fruit_count -= 1
		add_food(30.0)
		_play_proc_sound("eat")
		_play_eat_hand_animation(false)
		var hotbar := get_tree().root.find_child("Hotbar", true, false)
		if hotbar != null and hotbar.has_method("refresh_fruit_count"):
			hotbar.call("refresh_fruit_count", fruit_count)
		return true
	return false

func collect_cooked_fruit() -> bool:
	if cooked_fruit_count < MAX_FRUITS:
		cooked_fruit_count += 1
		_show_hotbar_msg("Collected Roasted Fruit (+65 Food)")
		_play_proc_sound("pop")
		return true
	return false

func eat_cooked_fruit() -> bool:
	if cooked_fruit_count > 0:
		cooked_fruit_count -= 1
		add_food(65.0)
		health = minf(100.0, health + 15.0)
		_play_proc_sound("eat")
		_play_eat_hand_animation(true)
		_show_hotbar_msg("Ate Roasted Fruit (+65 Food, +15 HP)")
		return true
	return false

func _play_eat_hand_animation(is_roasted: bool = false) -> void:
	if _hand_stack == null:
		return
	var eat_mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.08
	sphere.height = 0.16
	sphere.radial_segments = 6
	sphere.rings = 4
	eat_mesh.mesh = sphere
	eat_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eat_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.albedo_color = Color(0.72, 0.42, 0.16) if is_roasted else Color(0.96, 0.44, 0.18)
	eat_mesh.material_override = mat
	eat_mesh.position = Vector3(0.18, -0.22, -0.28)
	eat_mesh.scale = Vector3(0.1, 0.1, 0.1)
	_hand_stack.add_child(eat_mesh)

	var tw := create_tween()
	tw.tween_property(eat_mesh, "position", Vector3(0.08, -0.06, -0.20), 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(eat_mesh, "scale", Vector3(1.0, 1.0, 1.0), 0.14)
	tw.tween_property(eat_mesh, "scale", Vector3(0.75, 0.75, 0.75), 0.10)
	tw.tween_interval(0.08)
	tw.tween_property(eat_mesh, "scale", Vector3.ZERO, 0.10)
	tw.tween_callback(eat_mesh.queue_free)

var active_tool_slot: int = 0 # 0=Stick, 1=HarvestPole, 2=Bucket, 3=Fruit
var has_pole: bool = true
var has_bucket: bool = true
var bucket_state: int = BucketItemScript.BucketState.EMPTY
var bucket_fill: float = 0.0
var world_bucket: BucketItemScript = null

var _held_pole_mesh: MeshInstance3D = null
var _held_bucket_mesh: MeshInstance3D = null
var _held_bucket_water: MeshInstance3D = null
var _held_bucket_water_mat: StandardMaterial3D = null
var _bucket_preview: MeshInstance3D = null
var _bucket_place_valid: bool = false
var _bucket_place_pos: Vector3 = Vector3.ZERO
var _bucket_place_norm: Vector3 = Vector3.UP
var _bucket_preview_accum: float = 0.0
var _pickup_candidate: Node3D = null
var _nearest_stick_idx: int = -1
var _nearest_stick_spawner: Node = null
var _nearest_fruit_idx: int = -1
var _nearest_fruit_node: Node = null
var _nearest_campfire: Node = null
var _pickup_scan_accum: float = 0.0
var _pole_swing_t: float = 0.0


func _select_hotbar_slot(slot: int) -> void:
	if _ui_hotbar == null and get_tree() != null and get_tree().root != null:
		_ui_hotbar = get_tree().root.find_child("Hotbar", true, false) as Control
	if _ui_hotbar != null and _ui_hotbar.has_method("select_slot"):
		_ui_hotbar.call("select_slot", slot)
	else:
		set_active_tool_slot(slot)


func _step_fruit_collection(_delta: float) -> void:
	# Autopickup removed per user request: collection is now strictly manual via E / UI action button.
	return


func _ensure_held_tools_visuals() -> void:
	if _hand_stack == null:
		return
	var shared_hand_mat: Material = null
	if _hand_sticks_mmi != null:
		shared_hand_mat = _hand_sticks_mmi.material_override
		if shared_hand_mat == null and _hand_sticks_mmi.multimesh != null and _hand_sticks_mmi.multimesh.mesh != null:
			shared_hand_mat = _hand_sticks_mmi.multimesh.mesh.surface_get_material(0)

	if _held_pole_mesh == null:
		var pole_mesh_res: Mesh = load("res://models/game_ready/harvest_pole.tres") as Mesh
		_held_pole_mesh = MeshInstance3D.new()
		_held_pole_mesh.name = "HeldPole"
		_held_pole_mesh.mesh = pole_mesh_res
		_held_pole_mesh.material_override = shared_hand_mat
		_held_pole_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_held_pole_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_held_pole_mesh.scale = Vector3(1.0, 1.0, 1.0)
		_held_pole_mesh.position = Vector3(0.24, -0.20, -0.45)
		_held_pole_mesh.rotation_degrees = Vector3(-62.0, 14.0, -10.0)
		_held_pole_mesh.visible = false
		_hand_stack.add_child(_held_pole_mesh)

	if _held_bucket_mesh == null:
		_held_bucket_mesh = MeshInstance3D.new()
		_held_bucket_mesh.name = "HeldBucket"
		_held_bucket_mesh.mesh = BucketItemScript.get_hand_bucket_mesh()
		_held_bucket_mesh.material_override = shared_hand_mat
		_held_bucket_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_held_bucket_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_held_bucket_mesh.position = Vector3(0.26, -0.23, -0.52)
		_held_bucket_mesh.rotation_degrees = Vector3(-10.0, 12.0, 0.0)
		_held_bucket_mesh.visible = false
		_hand_stack.add_child(_held_bucket_mesh)

		_held_bucket_water_mat = BucketItemScript.create_water_material()
		_held_bucket_water = MeshInstance3D.new()
		_held_bucket_water.name = "HeldBucketWater"
		_held_bucket_water.mesh = BucketItemScript.get_hand_water_mesh()
		_held_bucket_water.material_override = _held_bucket_water_mat
		_held_bucket_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_held_bucket_water.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_held_bucket_water.visible = false
		_held_bucket_mesh.add_child(_held_bucket_water)

	if _held_fishing_rod_mesh == null:
		var rod_mesh_res: Mesh = load("res://models/game_ready/fishing_rod.tres") as Mesh
		_held_fishing_rod_mesh = MeshInstance3D.new()
		_held_fishing_rod_mesh.name = "HeldFishingRod"
		_held_fishing_rod_mesh.mesh = rod_mesh_res
		_held_fishing_rod_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_held_fishing_rod_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_held_fishing_rod_mesh.position = Vector3(0.24, -0.22, -0.42)
		_held_fishing_rod_mesh.rotation_degrees = Vector3(-45.0, 15.0, -10.0)
		_held_fishing_rod_mesh.visible = false
		_hand_stack.add_child(_held_fishing_rod_mesh)


func _ensure_bucket_preview() -> void:
	if _bucket_preview != null or not is_inside_tree():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 18
	var r_in: float = 0.36
	var r_out: float = 0.45
	for i in segs:
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var p_i0 := Vector3(c0 * r_in, 0.0, s0 * r_in)
		var p_i1 := Vector3(c1 * r_in, 0.0, s1 * r_in)
		var p_o0 := Vector3(c0 * r_out, 0.0, s0 * r_out)
		var p_o1 := Vector3(c1 * r_out, 0.0, s1 * r_out)
		for v in [p_i0, p_o0, p_o1, p_i0, p_o1, p_i1]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	st.index()

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.55, 0.94, 0.58, 0.78)
	mat.no_depth_test = false

	_bucket_preview = MeshInstance3D.new()
	_bucket_preview.name = "BucketPlacementIndicator"
	_bucket_preview.mesh = st.commit()
	_bucket_preview.material_override = mat
	_bucket_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bucket_preview.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_bucket_preview.top_level = true
	_bucket_preview.visible = false
	add_child(_bucket_preview)


func _update_held_bucket_water_visual() -> void:
	if _held_bucket_water == null:
		return
	var frac := clampf(bucket_fill / 100.0, 0.0, 1.0)
	if bucket_state == BucketItemScript.BucketState.EMPTY or frac <= 0.01:
		_held_bucket_water.visible = false
		return
	_held_bucket_water.visible = true
	_held_bucket_water.position = Vector3(0.0, lerpf(-0.075, 0.092, frac), 0.0)
	var rs := lerpf(0.73, 1.0, frac)
	_held_bucket_water.scale = Vector3(rs, 1.0, rs)
	if _held_bucket_water_mat != null:
		_held_bucket_water_mat.albedo_color = Color(0.24, 0.68, 0.92, 0.88) if bucket_state == BucketItemScript.BucketState.LAKEWATER else Color(0.46, 0.74, 0.92, 0.84)


func set_active_tool_slot(slot: int) -> void:
	active_tool_slot = clampi(slot, 0, 8)
	_ensure_held_tools_visuals()
	_update_held_sticks_visuals()


func _update_held_sticks_visuals() -> void:
	_ensure_held_tools_visuals()
	# Stick slot (0)
	if _hand_sticks_mmi != null:
		_hand_sticks_mmi.visible = (active_tool_slot == 0)
		if _hand_sticks_mmi.multimesh != null:
			_hand_sticks_mmi.multimesh.visible_instance_count = clampi(collectable1, 0, maxCollectable1) if active_tool_slot == 0 else 0

	# Pole slot (1)
	if _held_pole_mesh != null:
		_held_pole_mesh.visible = (active_tool_slot == 1 and has_pole)

	# Bucket slot (2)
	if _held_bucket_mesh != null:
		_held_bucket_mesh.visible = (active_tool_slot == 2 and has_bucket)
		_update_held_bucket_water_visual()

	# Fishing Rod slot (3 or 6)
	if _held_fishing_rod_mesh != null:
		_held_fishing_rod_mesh.visible = (has_fishing_rod and (active_tool_slot == 6 or (active_tool_slot == 3 and fruit_count <= 0)))

	if _bucket_preview != null and (active_tool_slot != 2 or not has_bucket):
		_bucket_preview.visible = false
		_bucket_place_valid = false


func _raycast_bucket_placement() -> Dictionary:
	if camera == null or not is_inside_tree():
		return {}
	var w3d := get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return {}
	var cam_xf := camera.global_transform
	var from_p := cam_xf.origin
	var forward := -cam_xf.basis.z
	var q := PhysicsRayQueryParameters3D.create(from_p, from_p + forward * 5.8)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.collision_mask = 1
	var ex: Array = [get_rid()]
	if world_bucket != null and is_instance_valid(world_bucket):
		var b_rid := world_bucket.get_physics_body_rid()
		if b_rid.is_valid():
			ex.append(b_rid)
	q.exclude = ex
	var hit := w3d.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var hit_norm: Vector3 = hit.get("normal", Vector3.UP)
	if hit_norm.y < 0.45:
		return {}
	return hit


func _step_bucket_preview(delta: float) -> void:
	if active_tool_slot != 2 or not has_bucket or camera == null or _has_modal_ui_open():
		_bucket_place_valid = false
		if _bucket_preview != null and _bucket_preview.visible:
			_bucket_preview.visible = false
		return
	_ensure_bucket_preview()
	_bucket_preview_accum += delta
	if _bucket_preview_accum < 0.04:
		return
	_bucket_preview_accum = 0.0

	var hit := _raycast_bucket_placement()
	if hit.is_empty():
		_bucket_place_valid = false
		if _bucket_preview != null:
			_bucket_preview.visible = false
		return

	_bucket_place_valid = true
	_bucket_place_pos = hit.get("position") as Vector3
	_bucket_place_norm = (hit.get("normal", Vector3.UP) as Vector3).normalized()
	if _bucket_preview != null:
		_bucket_preview.visible = true
		_bucket_preview.global_position = _bucket_place_pos + _bucket_place_norm * 0.03
		_bucket_preview.global_basis = Basis(Quaternion(Vector3.UP, _bucket_place_norm))


func _step_pickup_scan(delta: float) -> void:
	_pickup_scan_accum += delta
	if _pickup_scan_accum < 0.10:
		return
	_pickup_scan_accum = 0.0

	var cam_pos := camera.global_position if camera != null else global_position
	var cam_fwd := -camera.global_basis.z if camera != null else -global_basis.z

	# 1. World pickups (placed bucket, dropped tools)
	_pickup_candidate = _find_nearest_pickup()

	# 2. Campfire workstation (only when looking at campfire)
	_nearest_campfire = null
	if get_tree() != null:
		var fires := get_tree().get_nodes_in_group("campfire_workstation")
		for f in fires:
			var n3 := f as Node3D
			if n3 != null and is_instance_valid(n3) and global_position.distance_squared_to(n3.global_position) <= 9.6: # ~3.1m
				var to_fire := (n3.global_position + Vector3(0.0, 0.25, 0.0) - cam_pos).normalized()
				if cam_fwd.dot(to_fire) > 0.90: # Looking at campfire
					_nearest_campfire = n3
					break

	# 3. Ground / falling fruits (manual pickup - within forward interaction cone)
	_nearest_fruit_idx = -1
	_nearest_fruit_node = null
	if _tree_fruits_mmi == null and get_tree() != null and get_tree().root != null:
		_tree_fruits_mmi = get_tree().root.find_child("TreeFruits", true, false)
	if _tree_fruits_mmi != null and is_instance_valid(_tree_fruits_mmi) and _tree_fruits_mmi.has_method("find_nearest_ground_fruit"):
		var f_idx: int = int(_tree_fruits_mmi.call("find_nearest_ground_fruit", global_position, 2.8))
		if f_idx >= 0:
			var f_pos: Vector3 = _tree_fruits_mmi.call("get_fruit_position", f_idx) if _tree_fruits_mmi.has_method("get_fruit_position") else global_position
			var to_f := (f_pos - cam_pos)
			var to_f_xz := Vector2(to_f.x, to_f.z)
			var f_len_xz := to_f_xz.length()
			var cam_fwd_xz := Vector2(cam_fwd.x, cam_fwd.z)
			var fwd_len_xz := cam_fwd_xz.length()
			var horiz_f := 1.0
			if f_len_xz > 0.05 and fwd_len_xz > 0.05:
				horiz_f = (to_f_xz / f_len_xz).dot(cam_fwd_xz / fwd_len_xz)
			var f_dist := global_position.distance_to(f_pos)
			var min_f := 0.35 if f_dist < 2.0 else 0.65
			if to_f.dot(cam_fwd) > -0.10 and horiz_f > min_f:
				_nearest_fruit_idx = f_idx
				_nearest_fruit_node = _tree_fruits_mmi

	# 4. Ground sticks (manual pickup - within forward interaction cone)
	_nearest_stick_idx = -1
	_nearest_stick_spawner = null
	if get_tree() != null and get_tree().root != null:
		var spawner := get_tree().root.find_child("StickSpawner", true, false)
		if spawner != null and is_instance_valid(spawner) and spawner.has_method("find_nearest_stick"):
			var s_idx: int = int(spawner.call("find_nearest_stick", global_position, 2.8))
			if s_idx >= 0:
				var s_pos: Vector3 = spawner.call("get_stick_position", s_idx) if spawner.has_method("get_stick_position") else global_position
				var to_s := (s_pos - cam_pos)
				var to_s_xz := Vector2(to_s.x, to_s.z)
				var s_len_xz := to_s_xz.length()
				var cam_fwd_xz := Vector2(cam_fwd.x, cam_fwd.z)
				var fwd_len_xz := cam_fwd_xz.length()
				var horiz_s := 1.0
				if s_len_xz > 0.05 and fwd_len_xz > 0.05:
					horiz_s = (to_s_xz / s_len_xz).dot(cam_fwd_xz / fwd_len_xz)
				var s_dist := global_position.distance_to(s_pos)
				var min_s := 0.35 if s_dist < 2.0 else 0.65
				if to_s.dot(cam_fwd) > -0.10 and horiz_s > min_s:
					_nearest_stick_idx = s_idx
					_nearest_stick_spawner = spawner

	# 5. Cottage doors and windows
	_nearest_cottage_door = null
	_nearest_cottage_win = null
	if get_tree() != null:
		var doors := get_tree().get_nodes_in_group("cottage_door")
		for d in doors:
			var cd := d as Node3D
			if cd != null and is_instance_valid(cd) and global_position.distance_squared_to(cd.global_position) <= 12.0:
				var prompt_p: Vector3 = cd.call("get_prompt_position") if cd.has_method("get_prompt_position") else cd.global_position
				var to_d := (prompt_p - cam_pos).normalized()
				if cam_fwd.dot(to_d) > 0.25:
					_nearest_cottage_door = cd
					break

		var wins := get_tree().get_nodes_in_group("cottage_window")
		for w in wins:
			var cw := w as Node3D
			if cw != null and is_instance_valid(cw) and global_position.distance_squared_to(cw.global_position) <= 8.5:
				var prompt_pw: Vector3 = cw.call("get_prompt_position") if cw.has_method("get_prompt_position") else cw.global_position
				var to_w := (prompt_pw - cam_pos).normalized()
				if cam_fwd.dot(to_w) > 0.25:
					_nearest_cottage_win = cw
					break


func _find_nearest_pickup(max_dist: float = 3.25) -> Node3D:
	if get_tree() == null:
		return null
	var pickups := get_tree().get_nodes_in_group("world_pickup")
	if pickups.is_empty():
		return null
	var best: Node3D = null
	var best_score: float = INF
	var cam_pos := camera.global_position if camera != null else global_position
	var cam_fwd := -camera.global_basis.z if camera != null else -global_basis.z
	var max_d2 := max_dist * max_dist
	for p in pickups:
		if not is_instance_valid(p) or not (p is Node3D):
			continue
		var n3 := p as Node3D
		if n3 is BucketItemScript and not (n3 as BucketItemScript).is_placed:
			continue
		var target_pt := n3.global_position + Vector3(0.0, 0.15, 0.0)
		var d2 := global_position.distance_squared_to(target_pt)
		if d2 > max_d2:
			continue
		var to_p := (target_pt - cam_pos)
		var p_len := to_p.length()
		if p_len < 0.001:
			continue
		if to_p.dot(cam_fwd) < -0.25: # Don't pick up items behind the player's view
			continue
		var to_p_xz := Vector2(to_p.x, to_p.z)
		var len_xz := to_p_xz.length()
		var cam_fwd_xz := Vector2(cam_fwd.x, cam_fwd.z)
		var fwd_len_xz := cam_fwd_xz.length()
		var horiz_align := 1.0
		if len_xz > 0.05 and fwd_len_xz > 0.05:
			horiz_align = (to_p_xz / len_xz).dot(cam_fwd_xz / fwd_len_xz)
		var dist_3d := sqrt(maxf(d2, 0.0001))
		var min_horiz := 0.15 if dist_3d < 2.2 else 0.45
		if horiz_align < min_horiz:
			continue
		var align_3d := (to_p / p_len).dot(cam_fwd)
		var score := dist_3d - horiz_align * 1.5 - maxf(align_3d, 0.0) * 0.5
		if score < best_score:
			best_score = score
			best = n3
	return best


func _raycast_ground_ahead(dist_ahead: float = 1.25) -> Vector3:
	var fwd := -global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0.0, 0.0, -1.0)
	else:
		fwd = fwd.normalized()
	var probe := global_position + fwd * dist_ahead
	var w3d := get_world_3d()
	if w3d != null and w3d.direct_space_state != null:
		var ray_top := Vector3(probe.x, global_position.y + 0.6, probe.z)
		var ray_bot := Vector3(probe.x, global_position.y - 2.8, probe.z)
		var q := PhysicsRayQueryParameters3D.create(ray_top, ray_bot)
		q.collide_with_areas = false
		q.collide_with_bodies = true
		q.collision_mask = 0b1111 # Layer 1 (terrain), 2 (buildings/structures), 3 (props), 4
		q.exclude = [get_rid()]
		var hit := w3d.direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var hp: Vector3 = hit.get("position") as Vector3
			var min_y := global_position.y - (_stand_capsule_height * 0.5 + 0.35)
			if hp.y < min_y:
				hp.y = min_y
			return hp
	return Vector3(probe.x, global_position.y - _stand_capsule_height * 0.5, probe.z)


func _show_hotbar_msg(msg: String) -> void:
	if _ui_hotbar != null and is_instance_valid(_ui_hotbar) and _ui_hotbar.has_method("_show_tool_popup"):
		_ui_hotbar.call("_show_tool_popup", msg)


func use_harvest_pole() -> bool:
	if active_tool_slot != 1 or not has_pole or camera == null:
		return false
	_play_proc_sound("swing")
	if _held_pole_mesh != null:
		var tw := create_tween()
		_held_pole_mesh.rotation_degrees = Vector3(-88.0, 16.0, -14.0)
		tw.tween_property(_held_pole_mesh, "rotation_degrees", Vector3(-54.0, 10.0, -6.0), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(_held_pole_mesh, "rotation_degrees", Vector3(-62.0, 14.0, -10.0), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	if _tree_fruits_mmi == null and get_tree() != null and get_tree().root != null:
		_tree_fruits_mmi = get_tree().root.find_child("TreeFruits", true, false)
	if _tree_fruits_mmi != null and _tree_fruits_mmi.has_method("try_dislodge_along_ray"):
		var hits: int = int(_tree_fruits_mmi.call("try_dislodge_along_ray", camera.global_position, -camera.global_basis.z, 8.2))
		if hits > 0:
			_play_proc_sound("pop")
		return hits > 0
	return false


func use_active_tool() -> bool:
	if active_tool_slot == 1:
		return use_harvest_pole()
	elif active_tool_slot == 2:
		if has_bucket:
			if _bucket_place_valid:
				return place_held_bucket()
			elif can_drink_water and bucket_fill < 99.0:
				return fill_bucket_action()
			elif bucket_fill > 5.0:
				return drink_bucket_action()
		return false
	elif active_tool_slot == 3:
		return eat_fruit()
	elif active_tool_slot == 4:
		toggleFlashlight()
		return true
	elif active_tool_slot == 5:
		return eat_cooked_fruit()
	else:
		if pickup_nearby_item():
			return true
	return false


func place_held_bucket() -> bool:
	if active_tool_slot != 2 or camera == null:
		return false
	if not has_bucket:
		_show_hotbar_msg("Bucket already placed (Pick it up first)")
		return false
	var hit := _raycast_bucket_placement()
	if hit.is_empty():
		return false
	var hit_pos: Vector3 = hit.get("position")
	var hit_norm: Vector3 = hit.get("normal", Vector3.UP)
	return _spawn_world_bucket(hit_pos, hit_norm)


func _spawn_world_bucket(hit_pos: Vector3, hit_norm: Vector3) -> bool:
	var nm := get_node_or_null("/root/NetworkManager")
	var new_bkt: BucketItemScript = null
	var spawn_pos := hit_pos + Vector3(0.0, 0.36, 0.0)
	if nm != null and nm.has_method("sync_spawn_placed_bucket"):
		var net_id: String = nm.call("sync_spawn_placed_bucket", spawn_pos, hit_norm, bucket_fill, bucket_state)
		new_bkt = nm.call("get_world_item", net_id) as BucketItemScript
	if new_bkt == null:
		var bkt_scn: PackedScene = load("res://scene/items/bucket.tscn") as PackedScene
		if bkt_scn == null:
			return false
		new_bkt = bkt_scn.instantiate() as BucketItemScript
		if new_bkt == null:
			return false
		get_parent().add_child(new_bkt)
		new_bkt.global_position = spawn_pos
		var up_dir := hit_norm.lerp(Vector3.UP, 0.70).normalized()
		if up_dir.length_squared() > 0.01:
			new_bkt.global_basis = Basis(Quaternion(Vector3.UP, up_dir))
		new_bkt.state = bucket_state as BucketItemScript.BucketState
		new_bkt.fill_amount = bucket_fill
		new_bkt.is_placed = true
		new_bkt.sync_physics_transform()
	world_bucket = new_bkt
	has_bucket = false
	_bucket_place_valid = false
	if _bucket_preview != null:
		_bucket_preview.visible = false
	if _time_manager != null and _time_manager.has_method("register_unified_material"):
		var bkt_mi := new_bkt.get_node_or_null("MeshInstance3D") as MeshInstance3D
		if bkt_mi != null and bkt_mi.material_override != null:
			_time_manager.register_unified_material(bkt_mi.material_override)
	if _time_manager != null and _time_manager.has_method("register_collectable_outline"):
		_time_manager.register_collectable_outline(new_bkt)
	_update_held_sticks_visuals()
	_show_hotbar_msg("Bucket placed")
	_play_proc_sound("drop")
	return true


func drop_active_tool() -> bool:
	if not is_inside_tree() or get_parent() == null:
		return false
	if active_tool_slot == 0:
		if collectable1 <= 0:
			return false
		set_stick_count(collectable1 - 1)
		var gpos := _raycast_ground_ahead(1.25)
		var xf := Transform3D(Basis(Vector3.UP, target_yaw), gpos)
		var nm := get_node_or_null("/root/NetworkManager")
		var drop: WorldToolPickupScript = null
		if nm != null and nm.has_method("sync_spawn_dropped_item"):
			var net_id: String = nm.call("sync_spawn_dropped_item", WorldToolPickupScript.DropKind.STICK, xf)
			drop = nm.call("get_world_item", net_id) as WorldToolPickupScript
		if drop == null:
			drop = WorldToolPickupScript.new()
			drop.name = "DroppedStickPickup"
			get_parent().add_child(drop)
			drop.setup(WorldToolPickupScript.DropKind.STICK, xf)
		drop.scale = Vector3(0.2, 0.2, 0.2)
		drop.position = gpos + Vector3(0.0, 0.40, 0.0)
		var dtw := create_tween()
		dtw.tween_property(drop, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		dtw.parallel().tween_property(drop, "position", gpos, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_play_proc_sound("drop")
		if _time_manager != null and _time_manager.has_method("register_collectable_outline"):
			_time_manager.register_collectable_outline(drop)
		_show_hotbar_msg("Dropped Stick (%d left)" % collectable1)
		return true
	elif active_tool_slot == 1:
		if not has_pole:
			return false
		has_pole = false
		var gpos_p := _raycast_ground_ahead(1.35)
		var xf_p := Transform3D(Basis(Vector3.UP, target_yaw + 0.35), gpos_p)
		var nm_p := get_node_or_null("/root/NetworkManager")
		var drop_p: WorldToolPickupScript = null
		if nm_p != null and nm_p.has_method("sync_spawn_dropped_item"):
			var net_id_p: String = nm_p.call("sync_spawn_dropped_item", WorldToolPickupScript.DropKind.POLE, xf_p)
			drop_p = nm_p.call("get_world_item", net_id_p) as WorldToolPickupScript
		if drop_p == null:
			drop_p = WorldToolPickupScript.new()
			drop_p.name = "DroppedPolePickup"
			get_parent().add_child(drop_p)
			drop_p.setup(WorldToolPickupScript.DropKind.POLE, xf_p)
		drop_p.scale = Vector3(0.2, 0.2, 0.2)
		drop_p.position = gpos_p + Vector3(0.0, 0.45, 0.0)
		var dtw_p := create_tween()
		dtw_p.tween_property(drop_p, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		dtw_p.parallel().tween_property(drop_p, "position", gpos_p, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_play_proc_sound("drop")
		if _time_manager != null and _time_manager.has_method("register_collectable_outline"):
			_time_manager.register_collectable_outline(drop_p)
		_update_held_sticks_visuals()
		_show_hotbar_msg("Dropped Harvest Pole")
		return true
	elif active_tool_slot == 2:
		if not has_bucket:
			return false
		var gp := _bucket_place_pos if _bucket_place_valid else _raycast_ground_ahead(1.15)
		var gn := _bucket_place_norm if _bucket_place_valid else Vector3.UP
		return _spawn_world_bucket(gp, gn)
	elif active_tool_slot == 3: # Fruit
		if fruit_count <= 0:
			return false
		fruit_count -= 1
		_spawn_and_sync_drop(WorldToolPickupScript.DropKind.FRUIT)
		_show_hotbar_msg("Dropped Fruit (%d left)" % fruit_count)
		return true
	elif active_tool_slot == 5: # Cooked Fruit
		if cooked_fruit_count <= 0:
			return false
		cooked_fruit_count -= 1
		_spawn_and_sync_drop(WorldToolPickupScript.DropKind.COOKED_FRUIT)
		_show_hotbar_msg("Dropped Roasted Fruit (%d left)" % cooked_fruit_count)
		return true
	elif active_tool_slot == 6: # Fishing Rod
		_show_hotbar_msg("Cannot drop Fishing Rod")
		return false
	elif active_tool_slot == 7: # Raw Fish
		if raw_fish_count <= 0:
			return false
		raw_fish_count -= 1
		_spawn_and_sync_drop(WorldToolPickupScript.DropKind.RAW_FISH)
		_show_hotbar_msg("Dropped Raw Fish (%d left)" % raw_fish_count)
		return true
	elif active_tool_slot == 8: # Cooked Fish
		if cooked_fish_count <= 0:
			return false
		cooked_fish_count -= 1
		_spawn_and_sync_drop(WorldToolPickupScript.DropKind.COOKED_FISH)
		_show_hotbar_msg("Dropped Cooked Fish (%d left)" % cooked_fish_count)
		return true
	return false


func _spawn_and_sync_drop(drop_kind: int) -> void:
	var gpos := _raycast_ground_ahead(1.25)
	var xf := Transform3D(Basis(Vector3.UP, target_yaw), gpos)
	var nm := get_node_or_null("/root/NetworkManager")
	var drop: WorldToolPickupScript = null
	if nm != null and nm.has_method("sync_spawn_dropped_item"):
		var net_id: String = nm.call("sync_spawn_dropped_item", drop_kind, xf)
		drop = nm.call("get_world_item", net_id) as WorldToolPickupScript
	if drop == null:
		drop = WorldToolPickupScript.new()
		drop.name = "DroppedItemPickup"
		get_parent().add_child(drop)
		drop.setup(drop_kind as WorldToolPickupScript.DropKind, xf)
	drop.scale = Vector3(0.2, 0.2, 0.2)
	drop.position = gpos + Vector3(0.0, 0.40, 0.0)
	var dtw := create_tween()
	dtw.tween_property(drop, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	dtw.parallel().tween_property(drop, "position", gpos, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_play_proc_sound("drop")
	if _time_manager != null and _time_manager.has_method("register_collectable_outline"):
		_time_manager.register_collectable_outline(drop)


func pickup_nearby_item() -> bool:
	# 0. Cottage door & window interaction
	if _nearest_cottage_door != null and is_instance_valid(_nearest_cottage_door):
		if _nearest_cottage_door.has_method("interact"):
			var txt: String = _nearest_cottage_door.call("get_interaction_text") if _nearest_cottage_door.has_method("get_interaction_text") else ""
			_nearest_cottage_door.call("interact", self)
			_show_hotbar_msg(txt.replace(" (E)", ""))
			return true
	if _nearest_cottage_win != null and is_instance_valid(_nearest_cottage_win):
		if _nearest_cottage_win.has_method("interact"):
			var txt_w: String = _nearest_cottage_win.call("get_interaction_text") if _nearest_cottage_win.has_method("get_interaction_text") else ""
			_nearest_cottage_win.call("interact", self)
			_show_hotbar_msg(txt_w.replace(" (E)", ""))
			return true

	# 1. Campfire workstation interaction
	if _nearest_campfire != null and is_instance_valid(_nearest_campfire):
		var fire := _nearest_campfire
		if fire.has_method("try_take_cooked") and bool(fire.call("try_take_cooked", self)):
			_play_pickup_feedback()
			return true
		if fire.has_method("try_add_food"):
			if raw_fish_count > 0 and bool(fire.call("try_add_food", self)):
				_play_pickup_feedback()
				_show_hotbar_msg("Placed Raw Fish to Cook on Campfire")
				return true
			elif fruit_count > 0 and bool(fire.call("try_add_food", self)):
				_play_pickup_feedback()
				_show_hotbar_msg("Placed Fruit to Roast on Campfire")
				return true
		elif fire.has_method("try_add_fruit") and fruit_count > 0 and bool(fire.call("try_add_fruit", self)):
			_play_pickup_feedback()
			_show_hotbar_msg("Placed Fruit to Roast on Campfire")
			return true
		if fire.has_method("try_add_stick_fuel") and collectable1 > 0 and bool(fire.call("try_add_stick_fuel", self)):
			_play_pickup_feedback()
			_show_hotbar_msg("Added Stick Fuel (+45s fire)")
			return true

	# 2. Ground fruit manual pickup (flies to player)
	if _nearest_fruit_node != null and is_instance_valid(_nearest_fruit_node) and _nearest_fruit_idx >= 0:
		if fruit_count >= MAX_FRUITS:
			_show_hotbar_msg("Fruit pouch full (16 / 16)")
			return false
		var f_idx := _nearest_fruit_idx
		var f_node := _nearest_fruit_node
		var f_pos: Vector3 = f_node.call("get_fruit_position", f_idx) if f_node.has_method("get_fruit_position") else global_position
		var f_swatch: Vector2 = f_node.call("get_fruit_swatch", f_idx) if f_node.has_method("get_fruit_swatch") else Vector2(0.8281, 0.2812)
		_nearest_fruit_idx = -1
		_nearest_fruit_node = null
		var ok: bool = bool(f_node.call("collect_fruit_by_index", f_idx, null))
		if ok:
			collect_fruit()
			_play_pickup_feedback()
			_show_hotbar_msg("Picked up Fruit (%d / 16)" % fruit_count)
			_animate_flying_pickup(f_pos, "fruit", Callable(), f_swatch)
			return true

	# 3. Ground stick manual pickup (flies to player)
	if _nearest_stick_spawner != null and is_instance_valid(_nearest_stick_spawner) and _nearest_stick_idx >= 0:
		if collectable1 >= maxCollectable1:
			_show_hotbar_msg("Bundle full (7 / 7 sticks)")
			return false
		var s_idx := _nearest_stick_idx
		var spawner := _nearest_stick_spawner
		var s_pos: Vector3 = spawner.call("get_stick_position", s_idx) if spawner.has_method("get_stick_position") else global_position
		_nearest_stick_idx = -1
		_nearest_stick_spawner = null
		var ok_s: bool = bool(spawner.call("collect_stick_by_index", s_idx, self))
		if ok_s:
			collect_stick()
			_play_pickup_feedback()
			_show_hotbar_msg("Picked up Stick (%d / 7)" % collectable1)
			_animate_flying_pickup(s_pos, "stick", Callable())
			return true

	# 4. Placed bucket or dropped tool pickup (flies to player)
	var target := _pickup_candidate
	if target == null or not is_instance_valid(target):
		target = _find_nearest_pickup()
	if target == null:
		return false

	if target is BucketItemScript:
		var bkt := target as BucketItemScript
		var b_net_id: String = str(bkt.get("net_id"))
		var b_fill := bkt.fill_amount
		var b_st := int(bkt.state)
		var b_pos := bkt.global_position

		bkt.is_placed = false
		bkt.clear_physics_body()
		bkt.remove_from_group("world_pickup")
		if _time_manager != null and _time_manager.has_method("unregister_collectable_outline"):
			_time_manager.unregister_collectable_outline(bkt)
		world_bucket = null
		_pickup_candidate = null

		bucket_state = b_st
		bucket_fill = b_fill
		has_bucket = true

		var nm := get_node_or_null("/root/NetworkManager")
		if nm != null and nm.has_method("sync_despawn_item") and not b_net_id.is_empty():
			nm.call("sync_despawn_item", b_net_id)
		elif is_instance_valid(bkt):
			bkt.queue_free()

		_update_held_sticks_visuals()
		_play_pickup_feedback()
		_show_hotbar_msg("Picked up Bucket (%.0f%%)" % bucket_fill if bucket_fill > 1.0 else "Picked up Bucket")
		_animate_flying_pickup(b_pos, "bucket", Callable())
		return true

	elif target is WorldToolPickupScript:
		var item := target as WorldToolPickupScript
		var item_kind := item.kind
		var start_pos := item.global_position
		var t_net_id: String = str(item.get("net_id"))

		# Capacity check first
		if item_kind == WorldToolPickupScript.DropKind.POLE:
			if has_pole:
				_show_hotbar_msg("Already carrying Harvest Pole")
				return false
		elif item_kind == WorldToolPickupScript.DropKind.STICK:
			if collectable1 >= maxCollectable1:
				_show_hotbar_msg("Bundle full (7 / 7 sticks)")
				return false
		elif item_kind == WorldToolPickupScript.DropKind.FRUIT:
			if fruit_count >= MAX_FRUITS:
				_show_hotbar_msg("Fruit pouch full (16 / 16)")
				return false
		elif item_kind == WorldToolPickupScript.DropKind.RAW_FISH:
			if raw_fish_count >= 16:
				_show_hotbar_msg("Fish pouch full (16 / 16)")
				return false
		elif item_kind == WorldToolPickupScript.DropKind.COOKED_FISH:
			if cooked_fish_count >= 16:
				_show_hotbar_msg("Cooked fish pouch full (16 / 16)")
				return false
		elif item_kind == WorldToolPickupScript.DropKind.COOKED_FRUIT:
			if cooked_fruit_count >= 16:
				_show_hotbar_msg("Pouch full (16 / 16)")
				return false

		# Immediately award to player
		var fly_kind := "stick"
		if item_kind == WorldToolPickupScript.DropKind.POLE:
			has_pole = true
			fly_kind = "pole"
			_show_hotbar_msg("Picked up Harvest Pole")
		elif item_kind == WorldToolPickupScript.DropKind.STICK:
			collect_stick()
			fly_kind = "stick"
			_show_hotbar_msg("Picked up Stick (%d / 7)" % collectable1)
		elif item_kind == WorldToolPickupScript.DropKind.FRUIT:
			fruit_count += 1
			fly_kind = "fruit"
			_show_hotbar_msg("Picked up Fruit (%d / 16)" % fruit_count)
		elif item_kind == WorldToolPickupScript.DropKind.RAW_FISH:
			raw_fish_count += 1
			fly_kind = "raw_fish"
			_show_hotbar_msg("Picked up Raw Fish (%d)" % raw_fish_count)
		elif item_kind == WorldToolPickupScript.DropKind.COOKED_FISH:
			cooked_fish_count += 1
			fly_kind = "cooked_fish"
			_show_hotbar_msg("Picked up Cooked Fish (%d)" % cooked_fish_count)
		elif item_kind == WorldToolPickupScript.DropKind.COOKED_FRUIT:
			cooked_fruit_count += 1
			fly_kind = "fruit"
			_show_hotbar_msg("Picked up Roasted Fruit (%d)" % cooked_fruit_count)

		# Despawn world node
		item.clear_physics_body()
		item.remove_from_group("world_pickup")
		if _time_manager != null and _time_manager.has_method("unregister_collectable_outline"):
			_time_manager.unregister_collectable_outline(item)
		_pickup_candidate = null

		var nm := get_node_or_null("/root/NetworkManager")
		if nm != null and nm.has_method("sync_despawn_item") and not t_net_id.is_empty():
			nm.call("sync_despawn_item", t_net_id)
		elif is_instance_valid(item):
			item.queue_free()

		_update_held_sticks_visuals()
		_play_pickup_feedback()
		_animate_flying_pickup(start_pos, fly_kind, Callable())
		return true
	return false


func _get_fruit_pickup_mesh(swatch: Vector2 = Vector2(0.8281, 0.2812)) -> ArrayMesh:
	var key: String = "%.3f_%.3f" % [swatch.x, swatch.y]
	if _fruit_pickup_meshes.has(key):
		return _fruit_pickup_meshes[key] as ArrayMesh
	var sph := SphereMesh.new()
	sph.radius = 0.34
	sph.height = 0.68
	sph.radial_segments = 8
	sph.rings = 4
	var arrays := sph.get_mesh_arrays()
	var uvs := PackedVector2Array()
	var vert_count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	uvs.resize(vert_count)
	uvs.fill(swatch)
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_fruit_pickup_meshes[key] = am
	return am


func _animate_flying_pickup(start_pos: Vector3, kind: String, on_complete: Callable, swatch: Vector2 = Vector2(0.8281, 0.2812)) -> void:
	if not is_inside_tree() or get_parent() == null:
		if on_complete.is_valid():
			on_complete.call()
		return
	var fly_mesh := MeshInstance3D.new()
	fly_mesh.name = "FlyPickupMesh"
	fly_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fly_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	var start_scale := Vector3.ONE
	var start_rot := Vector3.ZERO

	if kind == "stick":
		var sm := load("res://models/game_ready/stick_onhand.tres") as Mesh
		fly_mesh.mesh = sm
		fly_mesh.material_override = load("res://shaders/mat_collectable.tres") as Material
		start_scale = Vector3(1.0, 1.0, 1.0)
		start_rot = Vector3(0.0, randf_range(-180.0, 180.0), 0.0)
	elif kind == "fruit":
		fly_mesh.mesh = _get_fruit_pickup_mesh(swatch)
		fly_mesh.material_override = load("res://shaders/mat_collectable.tres") as Material
		start_scale = Vector3(0.85, 0.85, 0.85)
		start_rot = Vector3(randf_range(-30.0, 30.0), randf_range(-180.0, 180.0), 0.0)

	get_parent().add_child(fly_mesh)
	fly_mesh.global_position = start_pos
	fly_mesh.scale = start_scale
	fly_mesh.rotation_degrees = start_rot

	_execute_smooth_pickup_tween(fly_mesh, start_pos, start_scale, on_complete)


func _animate_flying_node(node: Node3D, on_complete: Callable) -> void:
	if not is_inside_tree() or node == null or not is_instance_valid(node):
		if on_complete.is_valid():
			on_complete.call()
		return
	var start_pos := node.global_position
	var start_scale := node.scale
	_execute_smooth_pickup_tween(node, start_pos, start_scale, on_complete)


func _execute_smooth_pickup_tween(node: Node3D, start_pos: Vector3, start_scale: Vector3, on_complete: Callable) -> void:
	var cam_node := camera if (camera != null and is_instance_valid(camera)) else null
	var target_pos := (cam_node.global_position + (-cam_node.global_basis.z * 0.42) + (cam_node.global_basis.x * 0.16) + Vector3(0.0, -0.20, 0.0)) if cam_node != null else (global_position + Vector3(0.0, 0.9, 0.0))
	var mid_pos := (start_pos + target_pos) * 0.5 + Vector3(0.0, 0.42, 0.0)
	var rot_spin := Vector3(randf_range(-1.5, 1.5), randf_range(2.0, 4.0), randf_range(-1.5, 1.5))
	var start_rot := node.rotation

	var tw := create_tween()
	tw.tween_method(func(t: float):
		if not is_instance_valid(node):
			return
		# Quadratic Bezier arc for organic curved trajectory
		var inv_t := 1.0 - t
		var curr_p := inv_t * inv_t * start_pos + 2.0 * inv_t * t * mid_pos + t * t * target_pos
		node.global_position = curr_p
		# Smooth continuous shrink: preserves ~85% scale through mid-flight, collapses into player hand at end
		var shrink_k := 1.0 - (t * t * t * 0.96)
		node.scale = start_scale * maxf(shrink_k, 0.04)
		# Smooth rotation transition
		node.rotation = start_rot + rot_spin * t
	, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	tw.chain().tween_callback(func():
		if is_instance_valid(node):
			if node.name.begins_with("FlyPickupMesh"):
				node.queue_free()
		if on_complete.is_valid():
			on_complete.call()
	)


func _play_pickup_feedback() -> void:
	_play_proc_sound("pop")


func fill_bucket_action() -> bool:
	if not can_drink_water:
		return false
	if has_bucket and active_tool_slot == 2:
		bucket_state = BucketItemScript.BucketState.LAKEWATER
		bucket_fill = 100.0
		_update_held_bucket_water_visual()
		_play_proc_sound("drink")
		_show_hotbar_msg("Filled Bucket with Lake Water")
		return true
	if world_bucket != null and is_instance_valid(world_bucket) and global_position.distance_squared_to(world_bucket.global_position) <= 10.5:
		world_bucket.fill_from_lake()
		var b_net_id: String = str(world_bucket.get("net_id"))
		var nm := get_node_or_null("/root/NetworkManager")
		if nm != null and nm.has_method("sync_update_bucket") and not b_net_id.is_empty():
			nm.call("sync_update_bucket", b_net_id, world_bucket.fill_amount, int(world_bucket.state))
		_play_proc_sound("drink")
		_show_hotbar_msg("Filled Placed Bucket")
		return true
	return false


func drink_bucket_action() -> bool:
	if has_bucket and active_tool_slot == 2 and bucket_fill > 5.0:
		var drank := minf(bucket_fill, 40.0)
		bucket_fill = maxf(0.0, bucket_fill - drank)
		if bucket_fill <= 0.5:
			bucket_fill = 0.0
			bucket_state = BucketItemScript.BucketState.EMPTY
		add_water(drank)
		_play_proc_sound("drink")
		if _held_bucket_mesh != null:
			var btw := create_tween()
			btw.tween_property(_held_bucket_mesh, "rotation_degrees:x", -36.0, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			btw.parallel().tween_property(_held_bucket_mesh, "position", Vector3(0.24, -0.06, -0.22), 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			btw.parallel().tween_property(self, "_drink_cam_pitch", -0.05, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			btw.tween_interval(0.16)
			btw.tween_property(_held_bucket_mesh, "rotation_degrees:x", -10.0, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
			btw.parallel().tween_property(_held_bucket_mesh, "position", Vector3(0.26, -0.23, -0.52), 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
			btw.parallel().tween_property(self, "_drink_cam_pitch", 0.0, 0.26).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_update_held_bucket_water_visual()
		_show_hotbar_msg("Drank from Bucket (%.0f%% left)" % bucket_fill)
		return true
	if world_bucket != null and is_instance_valid(world_bucket) and world_bucket.fill_amount > 5.0:
		if global_position.distance_squared_to(world_bucket.global_position) <= 10.5:
			var d := world_bucket.drink(self)
			if d > 0.0:
				_play_proc_sound("drink")
				_show_hotbar_msg("Drank from Placed Bucket (%.0f%% left)" % world_bucket.fill_amount)
				return true
	return false


func get_tool_action_state() -> Dictionary:
	var near_pickup := (_pickup_candidate != null and is_instance_valid(_pickup_candidate))
	var pickup_lbl := "Pickup (E)"
	var can_drink_bkt := false
	var can_fill_bkt := false

	if _nearest_campfire != null and is_instance_valid(_nearest_campfire):
		near_pickup = true
		var cstat: Dictionary = _nearest_campfire.call("get_campfire_status") if _nearest_campfire.has_method("get_campfire_status") else {}
		if int(cstat.get("cooked_count", 0)) > 0:
			pickup_lbl = "Take Cooked (E)"
		elif (raw_fish_count > 0 or fruit_count > 0) and int(cstat.get("empty_count", 0)) > 0:
			pickup_lbl = "Cook Fish (E)" if raw_fish_count > 0 else "Roast Fruit (E)"
		elif collectable1 > 0:
			pickup_lbl = "Add Fuel (E)"
		else:
			pickup_lbl = "Campfire"
	elif _nearest_fruit_node != null and _nearest_fruit_idx >= 0:
		near_pickup = true
		pickup_lbl = "Pickup Fruit (E)"
	elif _nearest_stick_spawner != null and _nearest_stick_idx >= 0:
		near_pickup = true
		pickup_lbl = "Pickup Stick (E)"
	elif near_pickup:
		if _pickup_candidate is BucketItemScript:
			pickup_lbl = "Pickup Bucket (E)"
		elif _pickup_candidate is WorldToolPickupScript:
			pickup_lbl = "Pickup Pole (E)" if (_pickup_candidate as WorldToolPickupScript).kind == WorldToolPickupScript.DropKind.POLE else "Pickup Stick (E)"

	if has_bucket and active_tool_slot == 2:
		if can_drink_water and bucket_fill < 99.0:
			can_fill_bkt = true
		if bucket_fill > 5.0:
			can_drink_bkt = true
	elif world_bucket != null and is_instance_valid(world_bucket) and global_position.distance_squared_to(world_bucket.global_position) <= 10.5:
		if world_bucket.fill_amount > 5.0:
			can_drink_bkt = true

	var can_drop := false
	if active_tool_slot == 0:
		can_drop = collectable1 > 0
	elif active_tool_slot == 1:
		can_drop = has_pole
	elif active_tool_slot == 2:
		can_drop = has_bucket
	elif active_tool_slot == 3:
		can_drop = fruit_count > 0
	elif active_tool_slot == 5:
		can_drop = cooked_fruit_count > 0
	elif active_tool_slot == 7:
		can_drop = raw_fish_count > 0
	elif active_tool_slot == 8:
		can_drop = cooked_fish_count > 0

	var can_eat := false
	if active_tool_slot == 3 and fruit_count > 0:
		can_eat = true
	elif active_tool_slot == 5 and cooked_fruit_count > 0:
		can_eat = true
	elif active_tool_slot == 7 and raw_fish_count > 0:
		can_eat = true
	elif active_tool_slot == 8 and cooked_fish_count > 0:
		can_eat = true

	var can_use_pole := (active_tool_slot == 1 and has_pole)
	var can_fish := (has_fishing_rod and (active_tool_slot == 6 or active_tool_slot == 3) and is_near_water())

	return {
		"active_slot": active_tool_slot,
		"has_pole": has_pole,
		"has_bucket": has_bucket,
		"bucket_fill": bucket_fill,
		"can_place": (active_tool_slot == 2 and has_bucket and _bucket_place_valid),
		"can_drop": can_drop,
		"can_eat": can_eat,
		"can_pickup": near_pickup,
		"pickup_label": pickup_lbl,
		"can_fill_bucket": can_fill_bkt,
		"can_drink_bucket": can_drink_bkt,
		"can_use_pole": can_use_pole,
		"can_fish": can_fish,
		"is_fishing": is_fishing,
		"fish_bite": fish_bite,
		"raw_fish_count": raw_fish_count,
		"cooked_fish_count": cooked_fish_count,
	}


func eat_held_food() -> bool:
	match active_tool_slot:
		3:
			if fruit_count > 0:
				eat_fruit()
				return true
		5:
			if cooked_fruit_count > 0:
				eat_cooked_fruit()
				return true
		7:
			if raw_fish_count > 0:
				return eat_raw_fish()
		8:
			if cooked_fish_count > 0:
				return eat_cooked_fish()
	return false


func get_world_interaction_prompt() -> Dictionary:
	# 1. Cottage Door (prompt above door handle)
	if _nearest_cottage_door != null and is_instance_valid(_nearest_cottage_door):
		var is_open: bool = bool(_nearest_cottage_door.get("is_open")) if ("is_open" in _nearest_cottage_door) else false
		var p_pos: Vector3 = _nearest_cottage_door.call("get_prompt_position") if _nearest_cottage_door.has_method("get_prompt_position") else _nearest_cottage_door.global_position + Vector3(0.0, 1.05, 0.0)
		return {
			"world_pos": p_pos,
			"text": "Close Door [E]" if is_open else "Open Door [E]",
			"action": "door"
		}

	# 2. Cottage Window (prompt above window sill)
	if _nearest_cottage_win != null and is_instance_valid(_nearest_cottage_win):
		var is_open: bool = bool(_nearest_cottage_win.get("is_open")) if ("is_open" in _nearest_cottage_win) else false
		var p_pos: Vector3 = _nearest_cottage_win.call("get_prompt_position") if _nearest_cottage_win.has_method("get_prompt_position") else _nearest_cottage_win.global_position + Vector3(0.0, 0.75, 0.0)
		return {
			"world_pos": p_pos,
			"text": "Close Window [E]" if is_open else "Open Window [E]",
			"action": "window"
		}

	# 3. Ground / Dropped Item Candidate
	if _pickup_candidate != null and is_instance_valid(_pickup_candidate):
		var prompt_txt: String = "Pick Up [E]"
		if _pickup_candidate.has_method("get_pickup_prompt"):
			prompt_txt = str(_pickup_candidate.call("get_pickup_prompt"))
		elif _pickup_candidate.name.begins_with("Stick"):
			prompt_txt = "Pick Up Stick [E]"
		elif _pickup_candidate.name.begins_with("Pole"):
			prompt_txt = "Pick Up Harvest Pole [E]"
		elif _pickup_candidate.name.begins_with("Fruit"):
			prompt_txt = "Pick Up Apple [E]"
		elif _pickup_candidate.name.begins_with("RawFish"):
			prompt_txt = "Pick Up Raw Fish [E]"
		elif _pickup_candidate.name.begins_with("CookedFish"):
			prompt_txt = "Pick Up Cooked Fish [E]"
		elif _pickup_candidate.name.begins_with("CookedFruit"):
			prompt_txt = "Pick Up Roasted Fruit [E]"
		elif _pickup_candidate is BucketItemScript:
			var b := _pickup_candidate as BucketItemScript
			prompt_txt = "Drink Water [G]" if b.bucket_fill > 5.0 else "Pick Up Bucket [E]"
		return {
			"world_pos": _pickup_candidate.global_position + Vector3(0.0, 0.35, 0.0),
			"text": prompt_txt,
			"action": "pickup"
		}

	# 4. Campfire Hearth
	if _nearest_campfire != null and is_instance_valid(_nearest_campfire):
		var cf_text := "Campfire Hearth"
		if active_tool_slot == 7 and raw_fish_count > 0:
			cf_text = "Cook Raw Fish [E]"
		elif active_tool_slot == 3 and fruit_count > 0:
			cf_text = "Roast Fruit [E]"
		elif collectable1 > 0:
			cf_text = "Fuel Fire (+45s) [E]"
		return {
			"world_pos": _nearest_campfire.global_position + Vector3(0.0, 0.55, 0.0),
			"text": cf_text,
			"action": "campfire"
		}

	# 5. Tree Fruits
	if _nearest_fruit_node != null and is_instance_valid(_nearest_fruit_node) and _nearest_fruit_idx >= 0:
		var f_pos: Vector3 = _nearest_fruit_node.call("get_fruit_position", _nearest_fruit_idx) if _nearest_fruit_node.has_method("get_fruit_position") else global_position
		return {
			"world_pos": f_pos + Vector3(0.0, 0.25, 0.0),
			"text": "Harvest Apple [E]",
			"action": "fruit"
		}

	# 6. Ground Sticks
	if _nearest_stick_spawner != null and is_instance_valid(_nearest_stick_spawner) and _nearest_stick_idx >= 0:
		var s_pos: Vector3 = _nearest_stick_spawner.call("get_stick_position", _nearest_stick_idx) if _nearest_stick_spawner.has_method("get_stick_position") else global_position
		return {
			"world_pos": s_pos + Vector3(0.0, 0.28, 0.0),
			"text": "Pick Up Stick [E]",
			"action": "stick"
		}

	return {}


func is_near_water() -> bool:
	if _water_surface == null or not is_instance_valid(_water_surface):
		_water_surface = get_tree().root.find_child("WaterSurface", true, false) as WaterSurfaceScript
	if _water_surface == null:
		return false
	var water_y: float = _water_surface.water_level
	if global_position.y <= water_y + 2.5:
		if water_depth >= 0.04 or is_swimming:
			return true
		var fwd := -global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.001:
			fwd = fwd.normalized()
			for d in [1.5, 3.0, 4.5]:
				if _water_surface.get_water_depth_at(global_position + fwd * d) >= 0.04:
					return true
	return false


func _ensure_fishing_bobber() -> void:
	if _fishing_bobber != null or not is_inside_tree():
		return
	var sphere := SphereMesh.new()
	sphere.radius = 0.075
	sphere.height = 0.15
	sphere.radial_segments = 6
	sphere.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.albedo_color = Color(0.96, 0.22, 0.18)
	_fishing_bobber = MeshInstance3D.new()
	_fishing_bobber.name = "FishingBobber"
	_fishing_bobber.mesh = sphere
	_fishing_bobber.material_override = mat
	_fishing_bobber.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fishing_bobber.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_fishing_bobber.top_level = true
	_fishing_bobber.visible = false
	add_child(_fishing_bobber)


func _ensure_fishing_line() -> void:
	if _fishing_line_mesh_inst != null and is_instance_valid(_fishing_line_mesh_inst):
		return
	_fishing_line_mesh_inst = MeshInstance3D.new()
	_fishing_line_mesh_inst.name = "FishingLineMesh"
	_fishing_line_mesh_inst.top_level = true
	_fishing_line_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fishing_line_mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_fishing_line_imm = ImmediateMesh.new()
	_fishing_line_mesh_inst.mesh = _fishing_line_imm
	_fishing_line_mat = StandardMaterial3D.new()
	_fishing_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fishing_line_mat.albedo_color = Color(0.92, 0.94, 0.98, 0.85)
	_fishing_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fishing_line_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fishing_line_mesh_inst.material_override = _fishing_line_mat
	_fishing_line_mesh_inst.visible = false
	add_child(_fishing_line_mesh_inst)


func start_fishing() -> bool:
	if is_fishing:
		return false
	if not has_fishing_rod:
		_show_hotbar_msg("You need a Fishing Rod! 🎣")
		return false
	if not is_near_water():
		_show_hotbar_msg("Find a body of water to fish! 🌊")
		return false

	is_fishing = true
	fish_bite = false
	fishing_timer = randf_range(2.8, 5.0)
	fish_catch_type = randi() % 2

	var water_y: float = _water_surface.water_level if _water_surface != null else global_position.y
	var fwd := -global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	_fishing_cast_pos = global_position + fwd * 3.6
	_fishing_cast_pos.y = water_y

	_ensure_fishing_bobber()
	if _fishing_bobber != null:
		_fishing_bobber.global_position = _fishing_cast_pos
		_fishing_bobber.visible = true

	_ensure_fishing_line()
	_play_proc_sound("swing")
	_show_hotbar_msg("Cast line... Waiting for a bite 🎣")
	return true


func reel_in_fish() -> bool:
	if not is_fishing:
		return false
	if _fishing_line_mesh_inst != null:
		_fishing_line_mesh_inst.visible = false
	if fish_bite:
		raw_fish_count += 1
		is_fishing = false
		fish_bite = false
		if _fishing_bobber != null:
			_fishing_bobber.visible = false
		_play_proc_sound("pop")
		var fish_name := "River Trout" if fish_catch_type == 0 else "Golden Perch"
		_show_hotbar_msg("Caught a %s! 🐟 (+1 Raw Fish)" % fish_name)
		_play_fish_catch_animation(fish_catch_type)
		return true
	else:
		cancel_fishing()
		_show_hotbar_msg("Reeled in too early! No fish. 🌊")
		return false


func cancel_fishing() -> void:
	is_fishing = false
	fish_bite = false
	fishing_timer = 0.0
	if _fishing_bobber != null:
		_fishing_bobber.visible = false
	if _fishing_line_mesh_inst != null:
		_fishing_line_mesh_inst.visible = false


func _step_fishing(delta: float) -> void:
	if not is_fishing:
		if _fishing_line_mesh_inst != null and _fishing_line_mesh_inst.visible:
			_fishing_line_mesh_inst.visible = false
		return
	if velocity.length_squared() > 1.2:
		cancel_fishing()
		_show_hotbar_msg("Fishing cancelled (moved)")
		return
	if not is_near_water():
		cancel_fishing()
		return

	var water_y: float = _water_surface.water_level if _water_surface != null else global_position.y
	_fishing_cast_pos.y = water_y

	if not fish_bite:
		fishing_timer -= delta
		if _fishing_bobber != null:
			var bob_y := sin(float(Time.get_ticks_msec()) * 0.003) * 0.02
			_fishing_bobber.global_position = _fishing_cast_pos + Vector3(0.0, bob_y, 0.0)
		if fishing_timer <= 0.0:
			fish_bite = true
			fishing_timer = 4.2
			_play_proc_sound("pop")
			_show_hotbar_msg("FISH ON THE LINE! Tap REEL IN! 🐟")
	else:
		fishing_timer -= delta
		if _fishing_bobber != null:
			var twitch_y := sin(float(Time.get_ticks_msec()) * 0.025) * 0.07 - 0.04
			_fishing_bobber.global_position = _fishing_cast_pos + Vector3(0.0, twitch_y, 0.0)
		if fishing_timer <= 0.0:
			cancel_fishing()
			_show_hotbar_msg("The fish got away! 🌊")

	# Render procedural ultra-lite fishing line
	_ensure_fishing_line()
	var rod_tip: Vector3 = global_position + Vector3(0.3, 1.2, 0.0)
	if _held_fishing_rod_mesh != null and _held_fishing_rod_mesh.is_inside_tree() and _held_fishing_rod_mesh.visible:
		rod_tip = _held_fishing_rod_mesh.global_transform * Vector3(0.0, 1.82, 0.0)
	elif camera != null and camera.is_inside_tree():
		rod_tip = camera.global_position + (-camera.global_basis.z * 0.40) + Vector3(0.25, -0.20, 0.0)
	var bobber_p: Vector3 = _fishing_bobber.global_position + Vector3(0.0, 0.10, 0.0) if _fishing_bobber != null else _fishing_cast_pos

	if _fishing_line_imm != null:
		_fishing_line_imm.clear_surfaces()
		_fishing_line_imm.surface_begin(Mesh.PRIMITIVE_LINES, _fishing_line_mat)
		_fishing_line_imm.surface_add_vertex(rod_tip)
		_fishing_line_imm.surface_add_vertex(bobber_p)
		_fishing_line_imm.surface_end()
		_fishing_line_mesh_inst.visible = true


func _play_fish_catch_animation(fish_type: int) -> void:
	var mesh_path := "res://models/game_ready/fish_trout.tres" if fish_type == 0 else "res://models/game_ready/fish_perch.tres"
	var fish_mesh_res := load(mesh_path) as Mesh
	if fish_mesh_res == null or get_parent() == null:
		return
	var f_node := MeshInstance3D.new()
	f_node.mesh = fish_mesh_res
	f_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f_node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	get_parent().add_child(f_node)
	var start_pos := _fishing_cast_pos + Vector3(0.0, 0.1, 0.0)
	f_node.global_position = start_pos

	var target_hand := global_position + Vector3(0.0, 1.15, 0.0) + (-global_basis.z * 0.45)
	if camera != null and camera.is_inside_tree():
		target_hand = camera.global_position + (-camera.global_basis.z * 0.50) + Vector3(0.0, -0.15, 0.0)
	var mid_apex := (start_pos + target_hand) * 0.5 + Vector3(0.0, 2.3, 0.0)

	var tw := create_tween()
	tw.tween_method(func(t: float):
		if not is_instance_valid(f_node):
			return
		var one_minus_t := 1.0 - t
		var pos := one_minus_t * one_minus_t * start_pos + 2.0 * one_minus_t * t * mid_apex + t * t * target_hand
		f_node.global_position = pos
		f_node.rotation.x = t * 10.0
		f_node.rotation.y = t * 6.0
		var sc := 1.0 - t * 0.65
		f_node.scale = Vector3(sc, sc, sc)
	, 0.0, 1.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(f_node.queue_free)


func eat_raw_fish() -> bool:
	if raw_fish_count > 0:
		raw_fish_count -= 1
		add_food(22.0)
		health = minf(100.0, health + 5.0)
		_play_proc_sound("eat")
		_show_hotbar_msg("Ate Raw Fish (+22 Food, +5 HP)")
		return true
	return false


func collect_cooked_fish() -> bool:
	cooked_fish_count += 1
	_play_proc_sound("pop")
	_show_hotbar_msg("Collected Cooked Fish (+60 Food, +25 HP)")
	return true


func eat_cooked_fish() -> bool:
	if cooked_fish_count > 0:
		cooked_fish_count -= 1
		add_food(60.0)
		health = minf(100.0, health + 25.0)
		_play_proc_sound("eat")
		_show_hotbar_msg("Ate Cooked Fish (+60 Food, +25 HP)")
		return true
	return false


func get_hunger() -> float:
	return _survival.get_hunger()


func get_temperature_label() -> String:
	return _survival.get_temperature_label()


func reset_vitals() -> void:
	_survival.reset_vitals()
	_shake_trauma = 0.0
	if _time_manager != null and _time_manager.has_method("set_status_screen_fx"):
		_time_manager.set_status_screen_fx(0.0, 0.0, 0.0)


func apply_damage(amount: float, reason: String = "") -> void:
	if _survival.apply_damage(amount, reason):
		_on_player_died()
	if _survival.shake_impulse > 0.001 and _survival.freeze_fx < 0.25:
		_shake_trauma = clampf(_shake_trauma + _survival.shake_impulse, 0.0, 1.0)
	_survival.shake_impulse = 0.0


func heal(amount: float) -> void:
	_survival.heal(amount)


func add_food(amount: float) -> void:
	_survival.add_food(amount)


func add_water(amount: float) -> void:
	_survival.add_water(amount)


func set_temperature_manual(val: float) -> void:
	_survival.set_temperature_manual(val)


func set_stamina(val: float) -> void:
	_survival.set_stamina(val)


func _on_player_died() -> void:
	velocity = Vector3.ZERO
	set_physics_process(false)
	var hud := get_tree().root.find_child("SurvivalHUD", true, false) if get_tree() and get_tree().root else null
	if hud != null and hud.has_method("show_death_screen"):
		hud.call("show_death_screen", _survival.last_death_cause, _survival.last_death_tip)


func respawn_at_campfire() -> void:
	_survival.prepare_respawn()
	global_position = PlayerSurvivalScript.SPAWN_SAFE_POS
	velocity = Vector3.ZERO
	is_swimming = false
	is_crouching = false
	_crouch_blend = 0.0
	set_physics_process(true)
	if is_local_controlled:
		send_network_state_now(true)


func _apply_player_pushing(desired_dir_xz: Vector2) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var players := tree.get_nodes_in_group("player")
	if players.size() <= 1:
		return

	var push_vx: float = 0.0
	var push_vz: float = 0.0
	var max_r2: float = PLAYER_PUSH_DIST * PLAYER_PUSH_DIST

	for node in players:
		if node == self or not is_instance_valid(node) or not (node is Node3D):
			continue
		var other := node as Node3D
		var dy: float = global_position.y - other.global_position.y
		var dx: float = global_position.x - other.global_position.x
		var dz: float = global_position.z - other.global_position.z
		var dist_sq: float = dx * dx + dz * dz

		var nx: float
		var nz: float
		var d: float = sqrt(dist_sq)
		if d > 0.0005:
			nx = dx / d
			nz = dz / d
		else:
			var seed_ang: float = float((peer_id * 73 + int(other.get_instance_id()) % 17) % 12) * (TAU / 12.0)
			nx = cos(seed_ang)
			nz = sin(seed_ang)

		# Slide cleanly off teammates' shoulders/heads instead of stacking vertically
		if dy > 0.85 and dy < 2.35 and dist_sq < 0.85:
			push_vx += nx * 3.6
			push_vz += nz * 3.6
		elif absf(dy) < 1.55 and dist_sq < max_r2:
			var depth: float = clampf((PLAYER_PUSH_DIST - d) / 0.14, 0.0, 1.35)
			var pushing_into: bool = desired_dir_xz.dot(Vector2(-nx, -nz)) > 0.25
			var spd: float = depth * (1.1 if pushing_into else 4.2)
			push_vx += nx * spd
			push_vz += nz * spd

	var push_mag_sq: float = push_vx * push_vx + push_vz * push_vz
	if push_mag_sq > 0.0001:
		if push_mag_sq > 20.25: # Clamp max push impulse at 4.5 m/s
			var inv_s := 4.5 / sqrt(push_mag_sq)
			push_vx *= inv_s
			push_vz *= inv_s
		velocity.x += push_vx
		velocity.z += push_vz


func _get_state_flags() -> int:
	var f: int = 0
	if is_flashlight_on():
		f |= NET_FLAG_FLASHLIGHT
	if is_currently_sprinting:
		f |= NET_FLAG_SPRINTING
	if is_crouching:
		f |= NET_FLAG_CROUCHING
	if is_swimming:
		f |= NET_FLAG_SWIMMING
	if _is_moving_horiz:
		f |= NET_FLAG_MOVING
	f |= ((active_tool_slot & 0x7) << 5)
	return f


func _step_network_send(delta: float) -> void:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null or not net_mgr.is_mp_active():
		return
	var flags := _get_state_flags()
	if flags != _last_sent_flags or collectable1 != _last_sent_sticks:
		send_network_state_now(true)
		return

	_net_send_accum += delta
	_net_heartbeat_accum += delta
	if _net_send_accum >= 0.05:
		_net_send_accum = 0.0
		var moved: bool = global_position.distance_squared_to(_last_sent_pos) > 0.0004
		var rotated: bool = absf(angle_difference(rotation.y, _last_sent_yaw)) > 0.015 or absf(camera.rotation.x - _last_sent_pitch) > 0.015
		if moved or rotated or _net_heartbeat_accum >= 0.50:
			_net_heartbeat_accum = 0.0
			send_network_state_now(false)


func send_network_state_now(reliable: bool = false) -> void:
	if not is_local_controlled:
		return
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null or not net_mgr.is_mp_active():
		return
	var flags := _get_state_flags()
	var pitch := camera.rotation.x if camera != null else 0.0
	_last_sent_flags = flags
	_last_sent_sticks = collectable1
	_last_sent_pos = global_position
	_last_sent_yaw = rotation.y
	_last_sent_pitch = pitch
	net_mgr.call("send_local_player_state", global_position, rotation.y, pitch, flags, collectable1, reliable)


func apply_network_snapshot(pos: Vector3, yaw: float, pitch: float, flags: int, sticks: int, snap: bool = false) -> void:
	_net_target_pos = pos
	_net_target_yaw = yaw
	_net_target_pitch = pitch
	remote_flashlight_on = (flags & NET_FLAG_FLASHLIGHT) != 0
	is_currently_sprinting = (flags & NET_FLAG_SPRINTING) != 0
	is_crouching = (flags & NET_FLAG_CROUCHING) != 0
	is_swimming = (flags & NET_FLAG_SWIMMING) != 0
	_is_moving_horiz = (flags & NET_FLAG_MOVING) != 0
	collectable1 = clampi(sticks, 0, maxCollectable1)
	var held_item: int = (flags >> 5) & 0x7
	if _puppet_visuals != null and is_instance_valid(_puppet_visuals) and _puppet_visuals.has_method("set_held_item"):
		_puppet_visuals.call("set_held_item", held_item)

	if snap or not _net_has_snapshot or global_position.distance_squared_to(pos) > 42.0:
		global_position = pos
		rotation.y = yaw
		remote_pitch = pitch
	_net_has_snapshot = true


func get_network_snapshot() -> Dictionary:
	return {
		"pos": global_position,
		"yaw": rotation.y,
		"pitch": camera.rotation.x if (is_local_controlled and camera != null) else remote_pitch,
		"flags": _get_state_flags() if is_local_controlled else (
			(NET_FLAG_FLASHLIGHT if remote_flashlight_on else 0)
			| (NET_FLAG_SPRINTING if is_currently_sprinting else 0)
			| (NET_FLAG_CROUCHING if is_crouching else 0)
			| (NET_FLAG_SWIMMING if is_swimming else 0)
			| (NET_FLAG_MOVING if _is_moving_horiz else 0)
		),
		"sticks": collectable1,
	}


func _step_survival(delta: float) -> void:
	if _weather_manager == null or not is_instance_valid(_weather_manager):
		_weather_manager = get_node_or_null("/root/Main/WeatherManager")
	if _time_manager == null or not is_instance_valid(_time_manager):
		_time_manager = get_node_or_null("/root/Main/TimeManager")

	var subm_factor := clampf(water_submersion, 0.0, 1.0)
	var res := _survival.step_frame(
		delta,
		global_position,
		get_tree(),
		_weather_manager,
		_time_manager,
		_is_moving_horiz,
		is_currently_sprinting,
		subm_factor
	)
	if bool(res["respawned"]):
		_on_player_died()

	var dmg_out: float = float(res["dmg_out"])
	var freeze_fx: float = float(res["freeze_fx"])
	var burn_fx: float = float(res["burn_fx"])

	var s_imp: float = float(res.get("shake_impulse", 0.0))
	if s_imp > 0.001 and freeze_fx < 0.25:
		_shake_trauma = clampf(_shake_trauma + s_imp, 0.0, 1.0)
	elif freeze_fx >= 0.25:
		_shake_trauma = 0.0
	_fx_push_accum += delta
	if _fx_push_accum >= 0.033 or dmg_out > 0.01 or freeze_fx > 0.01 or burn_fx > 0.01:
		_fx_push_accum = 0.0
		if _time_manager != null and _time_manager.has_method("set_status_screen_fx"):
			_time_manager.set_status_screen_fx(dmg_out, freeze_fx, burn_fx)


func _ensure_local_shadow() -> void:
	if not is_local_controlled or _local_shadow != null:
		return
	var sh_mesh := QuadMesh.new()
	sh_mesh.size = Vector2(1.18, 1.18)
	var sh_mm := MultiMesh.new()
	sh_mm.transform_format = MultiMesh.TRANSFORM_3D
	sh_mm.mesh = sh_mesh
	sh_mm.instance_count = 1
	sh_mm.set_instance_transform(0, Transform3D.IDENTITY)

	_local_shadow_mat = ShaderMaterial.new()
	_local_shadow_mat.shader = DROP_SHADOW_SHADER
	_local_shadow_mat.set_shader_parameter("shadow_alpha", 0.72)

	_local_shadow = MultiMeshInstance3D.new()
	_local_shadow.name = "LocalDropShadow"
	_local_shadow.multimesh = sh_mm
	_local_shadow.custom_aabb = sh_mesh.get_aabb().grow(0.02)
	_local_shadow.material_override = _local_shadow_mat
	_local_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_local_shadow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_local_shadow.top_level = true
	_local_shadow.rotation.x = -PI * 0.5
	_local_shadow.visible = false
	add_child(_local_shadow)
	_shadow_accum = 1.0
	_last_shadow_pos = Vector3(9999.0, 9999.0, 9999.0)


func _update_local_shadow(delta: float) -> void:
	if _local_shadow == null or not is_instance_valid(_local_shadow):
		return
	if is_swimming or not is_inside_tree():
		if _local_shadow.visible:
			_local_shadow.visible = false
		return
	var cur_pos := global_position
	_shadow_accum += delta
	if _shadow_accum < 0.04 and cur_pos.distance_squared_to(_last_shadow_pos) < 0.0004:
		return
	_shadow_accum = 0.0
	_last_shadow_pos = cur_pos

	var w3d := get_world_3d()
	if w3d == null:
		return
	var ss := w3d.direct_space_state
	if ss == null:
		return
	var q := PhysicsRayQueryParameters3D.create(cur_pos + Vector3(0.0, 0.25, 0.0), cur_pos + Vector3(0.0, -4.5, 0.0))
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.collision_mask = 1
	q.exclude = [get_rid()]
	var hit := ss.intersect_ray(q)
	if hit.is_empty():
		if _local_shadow.visible:
			_local_shadow.visible = false
		return

	var hit_pos: Vector3 = hit["position"]
	var hit_norm: Vector3 = hit.get("normal", Vector3.UP)
	var feet_y := cur_pos.y - _stand_capsule_height * 0.5
	var height_above := maxf(0.0, feet_y - hit_pos.y)
	if height_above >= 3.2:
		if _local_shadow.visible:
			_local_shadow.visible = false
		return

	var h_fade := clampf(1.0 - height_above / 3.2, 0.0, 1.0)
	h_fade *= h_fade
	var n := hit_norm.normalized() if hit_norm.y > 0.35 else Vector3.UP
	var bx := Vector3(1.0, 0.0, 0.0)
	var by := n.cross(bx).normalized()
	bx = by.cross(n).normalized()
	var s := lerpf(1.0, 0.72, height_above / 3.2)
	_local_shadow.global_position = hit_pos + n * 0.025
	_local_shadow.global_basis = Basis(bx, by, n) * Basis.from_scale(Vector3(s, s, 1.0))
	if _local_shadow_mat != null:
		_local_shadow_mat.set_shader_parameter("shadow_alpha", 0.72 * h_fade)
	_local_shadow.visible = true


func get_vitals_snapshot() -> Dictionary:
	return _survival.get_snapshot(can_drink_water, is_swimming, is_crouching)


func on_hot_reload() -> void:
	if is_local_controlled:
		if camera != null and not camera.is_set_as_top_level():
			_cam_yaw = rotation.y
			_cam_pitch = camera.rotation.x
			_cam_roll = camera.rotation.z
			_cam_local_offset = default_camera_pos + Vector3(0.0, CROUCH_CAM_OFFSET * _crouch_blend, 0.0)
		_apply_camera_interp_setup()
		_sync_profile_cache(true)
		if _is_desktop_managed():
			var tree := get_tree()
			if tree != null and not tree.has_meta("_focused_max_fps"):
				tree.set_meta("_focused_max_fps", Engine.max_fps if (Engine.max_fps == 0 or Engine.max_fps >= 30) else 144)
			if DisplayServer.has_method("window_is_focused"):
				if DisplayServer.window_is_focused():
					_handle_focus_gained()
				else:
					_handle_focus_lost()
	else:
		_apply_camera_interp_setup()


func _is_desktop_managed() -> bool:
	return is_local_controlled and (not OS.has_feature("android")) and (not OS.has_feature("ios")) and (not OS.has_feature("mobile")) and (not DisplayServer.get_name().to_lower().contains("headless"))


func _has_modal_ui_open() -> bool:
	if chat_input_locked:
		return true
	if _ui_settings_menu != null and is_instance_valid(_ui_settings_menu) and _ui_settings_menu.visible:
		return true
	if _ui_dev_console != null and is_instance_valid(_ui_dev_console) and bool(_ui_dev_console.get("is_open")):
		return true
	return false


func _release_stuck_movement_inputs() -> void:
	for act in ["ui_left", "ui_right", "ui_up", "ui_down", "sprint", "ui_accept", "crouch"]:
		if Input.is_action_pressed(act):
			Input.action_release(act)
	touch_look_index = -1
	velocity.x = 0.0
	velocity.z = 0.0


func _handle_focus_lost() -> void:
	if not _window_focused:
		return
	_window_focused = false
	var tree := get_tree()
	if tree != null:
		if not bool(tree.get_meta("_window_unfocused", false)) and (Engine.max_fps == 0 or Engine.max_fps >= 30):
			tree.set_meta("_focused_max_fps", Engine.max_fps)
		tree.set_meta("_window_unfocused", true)
	Engine.max_fps = 24
	_captured_before_focus_lost = (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED) or (chat_input_locked and _has_prev_mouse_mode and _prev_mouse_mode_before_chat == Input.MOUSE_MODE_CAPTURED)
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_release_stuck_movement_inputs()


func _handle_focus_gained() -> void:
	if _window_focused:
		return
	_window_focused = true
	var tree := get_tree()
	if tree != null:
		tree.set_meta("_window_unfocused", false)
		var restore_fps := int(tree.get_meta("_focused_max_fps", 144))
		Engine.max_fps = restore_fps if (restore_fps == 0 or restore_fps >= 30) else 144
	if is_inside_tree():
		call_deferred("_restore_focus_mouse_deferred")


func _restore_focus_mouse_deferred() -> void:
	if not _window_focused or not _is_desktop_managed():
		return
	if not _has_modal_ui_open() and _captured_before_focus_lost:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _profile_cache_allowed() -> bool:
	return is_local_controlled and not DisplayServer.get_name().to_lower().contains("headless")


func _is_auto_survivor_name(raw_name: String) -> bool:
	if not raw_name.begins_with("Survivor-") or raw_name.length() != 11:
		return false
	return raw_name.substr(9).is_valid_int()


func _read_profile_cache() -> Dictionary:
	if not FileAccess.file_exists("user://player_profile.json"):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://player_profile.json"))
	return parsed as Dictionary if parsed is Dictionary else {}


func _write_profile_cache(data: Dictionary) -> void:
	if not _profile_cache_allowed():
		return
	var f := FileAccess.open("user://player_profile.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))
		f.close()


func _sync_profile_cache(from_hot_reload: bool) -> void:
	if not _profile_cache_allowed():
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm == null:
		return
	if nm.has_signal("roster_updated") and not nm.is_connected("roster_updated", _on_nm_profile_changed):
		nm.connect("roster_updated", _on_nm_profile_changed)
	if nm.has_signal("room_state_changed") and not nm.is_connected("room_state_changed", _on_nm_profile_changed):
		nm.connect("room_state_changed", _on_nm_profile_changed)

	var cache := _read_profile_cache()
	var cached_name := str(cache.get("name", "")).strip_edges()
	var cur_name := str(nm.get("local_name")).strip_edges()

	if cached_name.is_empty():
		if not cur_name.is_empty() and not _is_auto_survivor_name(cur_name):
			_save_nm_profile_to_disk(nm, cache)
	else:
		if _is_auto_survivor_name(cur_name) and not _is_auto_survivor_name(cached_name):
			nm.call("set_local_name", cached_name)
			cur_name = str(nm.get("local_name")).strip_edges()
			player_name = cur_name
			var rname := str(nm.get("room_name"))
			if rname.begins_with("Survivor-") and rname.ends_with("'s Camp"):
				nm.set("room_name", "%s's Camp" % cur_name)
		elif from_hot_reload and not _is_auto_survivor_name(cur_name) and cur_name != cached_name:
			player_name = cur_name
			_save_nm_profile_to_disk(nm, cache)

	var cached_ip := str(cache.get("last_direct_ip", "")).strip_edges()
	if not cached_ip.is_empty() and str(nm.get("last_host_ip")).is_empty():
		nm.set("last_host_ip", cached_ip)

	_sync_mp_ui_fields(nm, cache)


func _save_nm_profile_to_disk(nm: Node, prev_cache: Dictionary) -> void:
	var clean_name := str(nm.get("local_name")).strip_edges()
	if clean_name.is_empty():
		return
	var cur_ip := str(nm.get("last_host_ip")).strip_edges()
	var save_ip := str(prev_cache.get("last_direct_ip", "")).strip_edges()
	if not cur_ip.is_empty() and cur_ip != "127.0.0.1" and cur_ip != "localhost":
		save_ip = cur_ip
	var save_port := int(nm.get("active_port")) if int(nm.get("active_port")) >= 1024 else int(prev_cache.get("last_direct_port", 27840))
	var save_room := str(prev_cache.get("room_name", "")).strip_edges()
	var data := {
		"name": clean_name,
		"room_name": save_room,
		"last_direct_ip": save_ip,
		"last_direct_port": save_port,
	}
	_write_profile_cache(data)


func _on_nm_profile_changed() -> void:
	if not _profile_cache_allowed():
		return
	var nm := get_node_or_null("/root/NetworkManager")
	if nm == null:
		return
	var cache := _read_profile_cache()
	var cur_name := str(nm.get("local_name")).strip_edges()
	var cached_name := str(cache.get("name", "")).strip_edges()
	if not cur_name.is_empty() and (not _is_auto_survivor_name(cur_name) or cached_name.is_empty()):
		_save_nm_profile_to_disk(nm, cache)
		var rname := str(nm.get("room_name"))
		if rname.begins_with("Survivor-") and rname.ends_with("'s Camp"):
			nm.set("room_name", "%s's Camp" % cur_name)
	_sync_mp_ui_fields(nm, _read_profile_cache())


func _sync_mp_ui_fields(nm: Node, cache: Dictionary) -> void:
	var root_n := get_tree().root if get_tree() else null
	if root_n == null:
		return
	var sm := _ui_settings_menu if (_ui_settings_menu != null and is_instance_valid(_ui_settings_menu)) else root_n.find_child("SettingsMenu", true, false)
	if sm == null:
		return
	var mp_ui: Variant = sm.get("_mp_ui")
	if not (mp_ui is Node) or not is_instance_valid(mp_ui):
		return
	var mp_node := mp_ui as Node
	if mp_node.has_method("_sync_profile_fields"):
		mp_node.call("_sync_profile_fields")
	var name_ed: Variant = mp_node.get("_name_edit")
	if name_ed is LineEdit and not (name_ed as LineEdit).has_focus():
		(name_ed as LineEdit).text = str(nm.get("local_name"))
	var room_ed: Variant = mp_node.get("_room_name_edit")
	if room_ed is LineEdit:
		(room_ed as LineEdit).placeholder_text = "%s's Camp" % str(nm.get("local_name"))
	var ip_ed: Variant = mp_node.get("_direct_ip_edit")
	var saved_ip := str(cache.get("last_direct_ip", "")).strip_edges()
	if ip_ed is LineEdit and not saved_ip.is_empty() and (ip_ed as LineEdit).text.is_empty() and not (ip_ed as LineEdit).has_focus():
		(ip_ed as LineEdit).text = saved_ip
