@tool
class_name WeatherManager
extends Node3D
## Unified zero-overhead Weather, Wind, Ambience & Thunderstorm Director.
## Pushes global_weather, global_wind, and global_rtx_strength to RenderingServer
## so Sky, Clouds, Cloud Shadows, Terrain/House Puddles, Grass, Trees, Rain Streaks,
## Day/Night Ambient Motes, and Procedural SFX all move together as one system.

enum WeatherPreset { AUTO, CLEAR, BREEZY, OVERCAST, RAIN, THUNDERSTORM }

const PRESET_NAMES := ["clear", "breezy", "overcast", "rain", "thunderstorm"]
const RAIN_SHADER_PATH := "res://shaders/rain_streaks.gdshader"
const MOTES_SHADER_PATH := "res://shaders/ambient_motes.gdshader"
const SUNBEAMS_SHADER_PATH := "res://shaders/sunbeams.gdshader"
const LEAVES_SHADER_PATH := "res://shaders/falling_leaves.gdshader"

@export var enabled: bool = true
@export var preset: WeatherPreset = WeatherPreset.AUTO:
	set(val):
		preset = val
		if val != WeatherPreset.AUTO:
			use_manual_overrides = false
		_refresh_targets()
		if Engine.is_editor_hint() and is_inside_tree():
			_push_globals(true)

@export var auto_cycle_seconds: float = 120.0
@export var start_preset: WeatherPreset = WeatherPreset.CLEAR
@export var thunderstorms_enabled: bool = true
@export var base_wind_angle_deg: float = 30.7

@export_group("Performance & Visuals")
@export var rtx_features_enabled: bool = true:
	set(val):
		rtx_features_enabled = val
		RenderingServer.global_shader_parameter_set("global_rtx_strength", 1.0 if val else 0.0)
		var tm := get_node_or_null("../TimeManager")
		if tm != null and tm.has_method("sync_unified_shader_tier"):
			tm.call("sync_unified_shader_tier")
@export var rain_streaks_enabled: bool = true
@export_range(32, 180, 4) var rain_streak_count: int = 160
@export var motes_enabled: bool = true
@export_range(16, 128, 4) var motes_count: int = 72
@export var sunbeams_enabled: bool = true
@export_range(12, 64, 4) var sunbeam_count: int = 30
@export var leaves_enabled: bool = false
@export_range(16, 128, 4) var leaves_count: int = 96
@export var procedural_audio_enabled: bool = true
@export var ambience_enabled: bool = true
@export_range(5.0, 60.0) var update_rate_hz: float = 20.0

@export_group("Manual Overrides (Inspector Preview)")
@export var use_manual_overrides: bool = false
@export_range(0.0, 1.0, 0.01) var manual_rain: float = 0.0
@export_range(0.0, 1.0, 0.01) var manual_wetness: float = 0.0
@export_range(0.0, 2.5, 0.02) var manual_wind: float = 0.25
@export_range(0.0, 1.0, 0.01) var manual_overcast: float = 0.0
@export var trigger_test_lightning: bool = false:
	set(val):
		if val and is_inside_tree():
			trigger_lightning(true)
		trigger_test_lightning = false

# Smooth current simulation state
var rain_intensity: float = 0.0
var wetness: float = 0.0
var wind_strength: float = 0.25
var overcast: float = 0.0
var lightning_flash: float = 0.0
var night_factor: float = 0.0
var sun_glow: float = 0.0

var _target_rain: float = 0.0
var _target_wind: float = 0.25
var _target_overcast: float = 0.0
var _wetness_floor: float = -1.0

var _wind_phase: float = 0.0
var _wind_angle_rad: float = 0.5358
var _wind_dir: Vector2 = Vector2(0.86, 0.51)
var _cloud_uv: Vector2 = Vector2.ZERO
var _cycle_timer: float = 0.0
var _gust_time: float = 0.0
var _global_accum: float = 0.0
var _prewarm_frames: int = 2
var _sunbeam_quality: int = 1
var beam_opt_enabled: bool = true
var particle_draw_range: float = 14.0
var _is_wet_terrain_active: bool = false

# Lightning envelope & delayed thunder queue
var _strike_timer: float = 5.0
var _flash_age: float = -1.0
var _flash_peak: float = 1.2
var _thunder_countdown: float = -1.0
var _thunder_gain: float = 0.0

# Ambient one-shot timers
var _bird_timer: float = 2.8
var _owl_timer: float = 14.0
var _creak_timer: float = 5.5

# Dirty caches (zero redundant RenderingServer / uniform updates)
var _last_pushed_weather: Vector4 = Vector4(-999.0, -999.0, -999.0, -999.0)
var _last_pushed_wind: Vector4 = Vector4(-999.0, -999.0, -999.0, -999.0)
var _last_pushed_cloud_uv: Vector4 = Vector4(-999.0, -999.0, -999.0, -999.0)
var _last_flashlight_boost: float = -1.0
var _last_mote_vis: float = -1.0
var _last_sunbeam_vis: float = -1.0
var _last_sunbeam_ground_y: float = -9999.0
var _last_leaves_vis: float = -1.0

# Runtime-only rain / ambient motes / volumetric sunbeams / falling leaves MultiMeshes & procedural audio (never saved in .tscn)
var _rain_mmi: MultiMeshInstance3D = null
var _rain_mat: ShaderMaterial = null
var _motes_mmi: MultiMeshInstance3D = null
var _motes_mat: ShaderMaterial = null
var _mote_seeds: PackedColorArray = PackedColorArray()
var _sunbeams_mmi: MultiMeshInstance3D = null
var _sunbeams_mat: ShaderMaterial = null
var _leaves_mmi: MultiMeshInstance3D = null
var _leaves_mat: ShaderMaterial = null

var _rain_player: AudioStreamPlayer = null
var _thunder_player: AudioStreamPlayer = null
var _wind_player: AudioStreamPlayer = null
var _crickets_player: AudioStreamPlayer = null
var _bird_player: AudioStreamPlayer = null
var _bird_streams: Array[AudioStreamWAV] = []
var _owl_player: AudioStreamPlayer = null
var _creak_player: AudioStreamPlayer = null

var _cached_cam: Camera3D = null
var _player_spotlight: SpotLight3D = null
var _rng := RandomNumberGenerator.new()
var _net_sync_accum: float = 0.0


func _ready() -> void:
	_rng.randomize()
	_wind_angle_rad = deg_to_rad(base_wind_angle_deg)
	_wind_dir = Vector2(cos(_wind_angle_rad), sin(_wind_angle_rad)).normalized()

	RenderingServer.global_shader_parameter_set("global_rtx_strength", 1.0 if rtx_features_enabled else 0.0)
	var tm := get_node_or_null("../TimeManager")
	if tm != null and tm.has_method("sync_unified_shader_tier"):
		tm.call("sync_unified_shader_tier")

	if preset == WeatherPreset.AUTO:
		_apply_preset_targets(start_preset, true)
		match start_preset:
			WeatherPreset.BREEZY: _cycle_timer = auto_cycle_seconds * 0.28
			WeatherPreset.OVERCAST: _cycle_timer = auto_cycle_seconds * 0.48
			WeatherPreset.RAIN: _cycle_timer = auto_cycle_seconds * 0.62
			WeatherPreset.THUNDERSTORM: _cycle_timer = auto_cycle_seconds * 0.78
			_: _cycle_timer = 0.0
	else:
		_apply_preset_targets(preset, true)

	if not Engine.is_editor_hint():
		_setup_rain_mmi()
		_setup_motes_mmi()
		_setup_sunbeams_mmi()
		_setup_leaves_mmi()
		set_particle_draw_range(particle_draw_range)
		if procedural_audio_enabled:
			_setup_procedural_audio()

	_push_globals(true)


func _process(delta: float) -> void:
	if not enabled:
		return

	var dt: float = clampf(delta, 0.0, 0.1)
	_gust_time += dt

	if not Engine.is_editor_hint() or preset != WeatherPreset.AUTO or use_manual_overrides:
		_step_simulation(dt)

	if not Engine.is_editor_hint():
		_update_rain_mmi()
		_update_motes_mmi()
		_update_sunbeams_mmi()
		_update_leaves_mmi()
		if _prewarm_frames > 0:
			_prewarm_frames -= 1

	# Throttle global shader UBO pushes cleanly (~20 Hz normally, every frame during lightning bolts)
	_global_accum += dt
	if lightning_flash > 0.005 or _global_accum >= 1.0 / maxf(update_rate_hz, 5.0):
		_global_accum = 0.0
		_push_globals(false)

	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_host():
		_net_sync_accum += dt
		if _net_sync_accum >= 1.0:
			_net_sync_accum = 0.0
			broadcast_network_sync()


func _step_simulation(dt: float) -> void:
	if use_manual_overrides:
		_target_rain = clampf(manual_rain, 0.0, 1.0)
		_target_wind = clampf(manual_wind, 0.0, 2.5)
		_target_overcast = clampf(manual_overcast, 0.0, 1.0)
		wetness = move_toward(wetness, clampf(manual_wetness, 0.0, 1.0), dt * 0.35)
		rain_intensity = move_toward(rain_intensity, _target_rain, dt * 1.4)
		overcast = move_toward(overcast, _target_overcast, dt * 1.4)
		wind_strength = lerpf(wind_strength, _target_wind, clampf(dt * 3.0, 0.0, 1.0))
	else:
		if preset == WeatherPreset.AUTO and not Engine.is_editor_hint():
			_cycle_timer = fposmod(_cycle_timer + dt, maxf(auto_cycle_seconds, 20.0))
			_apply_auto_cycle(_cycle_timer / maxf(auto_cycle_seconds, 20.0))
		else:
			_refresh_targets()

		overcast = move_toward(overcast, _target_overcast, dt * 0.085)
		rain_intensity = move_toward(rain_intensity, _target_rain, dt * 0.11)

		var target_wet: float = rain_intensity
		if _wetness_floor >= 0.0:
			target_wet = maxf(target_wet, _wetness_floor)
			_wetness_floor = maxf(-1.0, _wetness_floor - dt * 0.025)
		var wet_rate: float = 0.06 if target_wet > wetness else 0.022
		wetness = move_toward(wetness, clampf(target_wet, 0.0, 1.0), dt * wet_rate)

		var gust_wave: float = 0.5 + 0.5 * sin(_gust_time * 0.37) * cos(_gust_time * 0.19 + 0.8)
		var w_target: float = _target_wind * lerpf(0.76, 1.38, gust_wave)
		wind_strength = lerpf(wind_strength, w_target, clampf(dt * 1.6, 0.0, 1.0))

	# Gently veer wind direction with gusts so storms sway organically (smooth lerp_angle prevents jumps)
	var angle_sway: float = sin(_gust_time * 0.08) * deg_to_rad(7.0 * clampf(wind_strength, 0.0, 1.5))
	var target_ang: float = deg_to_rad(base_wind_angle_deg) + angle_sway
	_wind_angle_rad = lerp_angle(_wind_angle_rad, target_ang, clampf(dt * 0.85, 0.0, 1.0))
	_wind_dir = Vector2(cos(_wind_angle_rad), sin(_wind_angle_rad)).normalized()

	# Integrate continuous 2D cloud UV drift incrementally (direction changes steer velocity smoothly, never whip clouds!)
	var cloud_speed_uv: float = lerpf(0.020, 0.068, clampf(wind_strength / 1.65, 0.0, 1.0))
	_cloud_uv += _wind_dir * (cloud_speed_uv * dt)

	# Smoothly accumulate grass/tree sway phase
	var sway_rate: float = 0.14 + clampf(wind_strength, 0.0, 2.5) * 0.16
	_wind_phase += dt * sway_rate

	_step_lightning(dt)
	if not Engine.is_editor_hint():
		_step_audio(dt)


func _apply_auto_cycle(u: float) -> void:
	if u < 0.25:
		_apply_preset_targets(WeatherPreset.CLEAR, false)
	elif u < 0.45:
		_apply_preset_targets(WeatherPreset.BREEZY, false)
	elif u < 0.60:
		_apply_preset_targets(WeatherPreset.OVERCAST, false)
	elif u < 0.74:
		_apply_preset_targets(WeatherPreset.RAIN, false)
	elif u < 0.88:
		_apply_preset_targets(WeatherPreset.THUNDERSTORM, false)
	else:
		_apply_preset_targets(WeatherPreset.CLEAR, false)


func _refresh_targets() -> void:
	if preset != WeatherPreset.AUTO:
		_apply_preset_targets(preset, false)


func _apply_preset_targets(p: WeatherPreset, instant: bool) -> void:
	match p:
		WeatherPreset.CLEAR:
			_target_rain = 0.0
			_target_wind = 0.28
			_target_overcast = 0.05
		WeatherPreset.BREEZY:
			_target_rain = 0.0
			_target_wind = 0.78
			_target_overcast = 0.34
		WeatherPreset.OVERCAST:
			_target_rain = 0.0
			_target_wind = 0.90
			_target_overcast = 0.80
		WeatherPreset.RAIN:
			_target_rain = 0.68
			_target_wind = 1.05
			_target_overcast = 0.88
		WeatherPreset.THUNDERSTORM:
			_target_rain = 1.0
			_target_wind = 1.65
			_target_overcast = 0.98
		_:
			pass

	if instant:
		rain_intensity = _target_rain
		wind_strength = _target_wind
		overcast = _target_overcast
		wetness = 0.85 if _target_rain > 0.5 else (_target_rain)
		_wetness_floor = wetness


func _step_lightning(dt: float) -> void:
	var net_mgr := get_node_or_null("/root/NetworkManager")
	var is_client: bool = (net_mgr != null and net_mgr.is_mp_client())
	var storm_active: bool = (not is_client) and thunderstorms_enabled and (rain_intensity > 0.58 or preset == WeatherPreset.THUNDERSTORM)
	if storm_active and _flash_age < 0.0:
		_strike_timer -= dt
		if _strike_timer <= 0.0:
			trigger_lightning(true)
			var freq_scale: float = clampf(1.3 - rain_intensity * 0.45, 0.6, 1.3)
			_strike_timer = _rng.randf_range(4.0, 10.5) * freq_scale

	if _flash_age >= 0.0:
		_flash_age += dt
		var e1: float = exp(-_flash_age * 16.0)
		var dt2: float = maxf(0.0, _flash_age - 0.11)
		var e2: float = (0.78 * exp(-dt2 * 8.5)) if _flash_age >= 0.11 else 0.0
		lightning_flash = _flash_peak * clampf(maxf(e1, e2), 0.0, 1.35)
		if _flash_age > 0.65:
			_flash_age = -1.0
			lightning_flash = 0.0
	else:
		lightning_flash = 0.0

	if _thunder_countdown > 0.0:
		_thunder_countdown -= dt
		if _thunder_countdown <= 0.0:
			_thunder_countdown = -1.0
			_play_thunder(_thunder_gain)


func _push_globals(force: bool = false) -> void:
	# Clamp weather values on the CPU before uploading them.
	var safe_rain := clampf(rain_intensity, 0.0, 1.0)
	var safe_wetness := clampf(wetness, 0.0, 1.0)
	var safe_overcast := clampf(overcast, 0.0, 1.0)

	# RTX is already binary: enabled = 1, disabled = 0.
	var rtx := 1.0 if rtx_features_enabled else 0.0

	# Precompute wetness × RTX.
	var wet_rtx := safe_wetness * rtx

	var w_vec := Vector4(safe_rain, safe_wetness, wind_strength, safe_overcast)
	var wd_vec := Vector4(_wind_dir.x, _wind_dir.y, _wind_phase, lightning_flash)
	var cuv_vec := Vector4(_cloud_uv.x, _cloud_uv.y, _wind_angle_rad, 1.0)

	# Upload precomputed wetness × RTX.
	RenderingServer.global_shader_parameter_set("global_wet_rtx", wet_rtx)

	var target_wet_active := _is_wet_terrain_active
	if not target_wet_active and wet_rtx > 0.02:
		target_wet_active = true
	elif target_wet_active and wet_rtx < 0.005:
		target_wet_active = false

	if force or target_wet_active != _is_wet_terrain_active:
		_is_wet_terrain_active = target_wet_active
		var tm := get_node_or_null("../TimeManager")
		if tm != null and tm.has_method("sync_terrain_shader"):
			tm.call("sync_terrain_shader", _is_wet_terrain_active)

	if force or not w_vec.is_equal_approx(_last_pushed_weather):
		_last_pushed_weather = w_vec
		RenderingServer.global_shader_parameter_set("global_weather", w_vec)

	if force or not wd_vec.is_equal_approx(_last_pushed_wind):
		_last_pushed_wind = wd_vec
		RenderingServer.global_shader_parameter_set("global_wind", wd_vec)

	if force or not cuv_vec.is_equal_approx(_last_pushed_cloud_uv):
		_last_pushed_cloud_uv = cuv_vec
		RenderingServer.global_shader_parameter_set("global_cloud_uv", cuv_vec)


# ---------------------------------------------------------------------------
# Public API (used by DevConsole & TimeManager)
# ---------------------------------------------------------------------------
func set_weather_preset(name_or_preset: Variant, instant: bool = true) -> String:
	var p := WeatherPreset.AUTO
	if typeof(name_or_preset) == TYPE_INT:
		p = clampi(int(name_or_preset), 0, 5) as WeatherPreset
	else:
		var s := str(name_or_preset).strip_edges().to_lower()
		match s:
			"auto", "cycle": p = WeatherPreset.AUTO
			"clear", "sunny", "sun": p = WeatherPreset.CLEAR
			"breezy", "wind", "windy": p = WeatherPreset.BREEZY
			"overcast", "cloudy", "clouds": p = WeatherPreset.OVERCAST
			"rain", "drizzle", "wet": p = WeatherPreset.RAIN
			"storm", "thunder", "thunderstorm", "lightning": p = WeatherPreset.THUNDERSTORM
			_: return ""

	use_manual_overrides = false
	preset = p
	if p != WeatherPreset.AUTO:
		_apply_preset_targets(p, instant)
	else:
		_apply_auto_cycle(_cycle_timer / maxf(auto_cycle_seconds, 20.0))
	if p == WeatherPreset.THUNDERSTORM and instant:
		_strike_timer = 0.6
	_push_globals(true)
	broadcast_network_sync(true)
	return get_preset_name()


func trigger_lightning(with_thunder: bool = true) -> void:
	_flash_age = 0.0
	_flash_peak = _rng.randf_range(0.95, 1.45)
	lightning_flash = _flash_peak
	var t_delay: float = -1.0
	var t_gain: float = 0.0
	if with_thunder:
		t_delay = _rng.randf_range(0.45, 1.45)
		t_gain = _rng.randf_range(-4.0, 1.5)
		_thunder_countdown = t_delay
		_thunder_gain = t_gain
	_push_globals(true)
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_host() and not multiplayer.get_peers().is_empty():
		_rpc_trigger_lightning.rpc(_flash_peak, t_delay, t_gain)


func set_manual_param(param: String, value: float) -> bool:
	use_manual_overrides = true
	if is_zero_approx(manual_wind) and wind_strength > 0.01:
		manual_wind = wind_strength
	manual_overcast = overcast
	manual_rain = rain_intensity
	manual_wetness = wetness

	match param:
		"rain":
			manual_rain = clampf(value, 0.0, 1.0)
			rain_intensity = manual_rain
			if value > 0.2 and manual_overcast < 0.6:
				manual_overcast = clampf(0.45 + value * 0.52, 0.0, 1.0)
				overcast = manual_overcast
		"wet", "wetness", "puddles":
			manual_wetness = clampf(value, 0.0, 1.0)
			wetness = manual_wetness
		"wind":
			manual_wind = clampf(value, 0.0, 2.5)
			wind_strength = manual_wind
		"overcast", "clouds":
			manual_overcast = clampf(value, 0.0, 1.0)
			overcast = manual_overcast
		"winddir":
			base_wind_angle_deg = fposmod(value, 360.0)
		_:
			return false
	_push_globals(true)
	broadcast_network_sync(true)
	return true


func broadcast_network_sync(reliable: bool = false) -> void:
	if not is_inside_tree():
		return
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null or not net_mgr.is_mp_host() or multiplayer.get_peers().is_empty():
		return
	if reliable:
		_rpc_apply_weather_state_reliable.rpc(_pack_network_state())
	else:
		_rpc_apply_weather_state.rpc(_pack_network_state())


func send_network_snapshot_to(peer_id: int) -> void:
	if not is_inside_tree():
		return
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null or not net_mgr.is_mp_host():
		return
	_rpc_apply_weather_state_reliable.rpc_id(peer_id, _pack_network_state())


func _pack_network_state() -> Dictionary:
	return {
		"preset": int(preset),
		"manual": use_manual_overrides,
		"rain": rain_intensity,
		"wet": wetness,
		"wind": wind_strength,
		"overcast": overcast,
		"m_rain": manual_rain,
		"m_wet": manual_wetness,
		"m_wind": manual_wind,
		"m_over": manual_overcast,
		"wind_deg": base_wind_angle_deg,
		"cloud_uv": _cloud_uv,
		"wind_phase": _wind_phase,
		"cycle": _cycle_timer,
	}


@rpc("authority", "unreliable_ordered", "call_remote")
func _rpc_apply_weather_state(d: Dictionary) -> void:
	_apply_network_state_dict(d)


@rpc("authority", "reliable", "call_remote")
func _rpc_apply_weather_state_reliable(d: Dictionary) -> void:
	_apply_network_state_dict(d)


func _apply_network_state_dict(d: Dictionary) -> void:
	preset = clampi(int(d.get("preset", 0)), 0, 5) as WeatherPreset
	use_manual_overrides = bool(d.get("manual", false))
	rain_intensity = float(d.get("rain", 0.0))
	wetness = float(d.get("wet", 0.0))
	wind_strength = float(d.get("wind", 0.25))
	overcast = float(d.get("overcast", 0.0))
	manual_rain = float(d.get("m_rain", rain_intensity))
	manual_wetness = float(d.get("m_wet", wetness))
	manual_wind = float(d.get("m_wind", wind_strength))
	manual_overcast = float(d.get("m_over", overcast))
	base_wind_angle_deg = float(d.get("wind_deg", base_wind_angle_deg))
	var cuv: Variant = d.get("cloud_uv", _cloud_uv)
	if cuv is Vector2:
		_cloud_uv = _cloud_uv.lerp(cuv as Vector2, 0.35)
	_wind_phase = float(d.get("wind_phase", _wind_phase))
	_cycle_timer = float(d.get("cycle", _cycle_timer))
	_push_globals(true)


@rpc("authority", "reliable", "call_remote")
func _rpc_trigger_lightning(peak: float, thunder_delay: float, thunder_gain: float) -> void:
	_flash_age = 0.0
	_flash_peak = peak
	lightning_flash = peak
	_thunder_countdown = thunder_delay
	_thunder_gain = thunder_gain
	_push_globals(true)


func set_rtx_enabled(enable: bool) -> void:
	rtx_features_enabled = enable


func set_sunbeams_enabled(enable: bool) -> void:
	sunbeams_enabled = enable
	if enable and _sunbeam_quality <= 0:
		_sunbeam_quality = 1
	_apply_sunbeams_instance_count()
	if not Engine.is_editor_hint():
		_update_sunbeams_mmi()


func set_sunbeams_quality(tier: int) -> void:
	_sunbeam_quality = clampi(tier, 0, 2)
	sunbeams_enabled = _sunbeam_quality > 0
	_apply_sunbeams_instance_count()
	if not Engine.is_editor_hint():
		_update_sunbeams_mmi()


func _apply_sunbeams_instance_count() -> void:
	if _sunbeams_mmi == null or not is_instance_valid(_sunbeams_mmi) or _sunbeams_mmi.multimesh == null:
		return
	var mm := _sunbeams_mmi.multimesh
	if _sunbeam_quality == 1:
		mm.visible_instance_count = mini(10 if beam_opt_enabled else 20, mm.instance_count)
	elif _sunbeam_quality >= 2:
		mm.visible_instance_count = mini(15 if beam_opt_enabled else 30, mm.instance_count)
	if _sunbeams_mat != null:
		_sunbeams_mat.set_shader_parameter("beam_opt_mode", 1.0 if beam_opt_enabled else 0.0)


func set_beam_opt_enabled(enable: bool) -> void:
	beam_opt_enabled = enable
	_apply_sunbeams_instance_count()


func set_particle_draw_range(range_m: float) -> void:
	particle_draw_range = clampf(range_m, 6.0, 24.0)
	if _leaves_mat != null:
		_leaves_mat.set_shader_parameter("max_draw_range", particle_draw_range)
	if _rain_mat != null:
		_rain_mat.set_shader_parameter("max_draw_range", particle_draw_range)
	if _motes_mat != null:
		_motes_mat.set_shader_parameter("max_draw_range", particle_draw_range)


func set_leaves_enabled(enable: bool) -> void:
	leaves_enabled = enable
	if not Engine.is_editor_hint():
		_update_leaves_mmi()


func get_mote_seeds() -> PackedColorArray:
	return _mote_seeds


func get_cloud_uv() -> Vector2:
	return _cloud_uv


func get_wind_dir() -> Vector2:
	return _wind_dir


func get_wind_phase() -> float:
	return _wind_phase


func set_ambience_enabled(enable: bool) -> void:
	ambience_enabled = enable
	if not ambience_enabled:
		if _wind_player != null and _wind_player.playing:
			_wind_player.stop()
		if _crickets_player != null and _crickets_player.playing:
			_crickets_player.stop()


func get_preset_name() -> String:
	match preset:
		WeatherPreset.AUTO: return "auto"
		WeatherPreset.CLEAR: return "clear"
		WeatherPreset.BREEZY: return "breezy"
		WeatherPreset.OVERCAST: return "overcast"
		WeatherPreset.RAIN: return "rain"
		WeatherPreset.THUNDERSTORM: return "thunderstorm"
	return "unknown"


func get_weather_state() -> Dictionary:
	return {
		"preset": get_preset_name(),
		"rain": rain_intensity,
		"wetness": wetness,
		"wind": wind_strength,
		"overcast": overcast,
		"lightning": lightning_flash,
		"rtx": rtx_features_enabled,
		"sunbeams": sunbeams_enabled,
		"leaves": leaves_enabled,
		"ambience": ambience_enabled,
	}


func _get_cam() -> Camera3D:
	if _cached_cam == null or not is_instance_valid(_cached_cam):
		_cached_cam = get_viewport().get_camera_3d() if get_viewport() else null
	return _cached_cam


# ---------------------------------------------------------------------------
# 1-Draw-Call Camera-Following Rain MultiMesh + Ambient Pollen/Fireflies MMI
# ---------------------------------------------------------------------------
func _setup_rain_mmi() -> void:
	if _rain_mmi != null and is_instance_valid(_rain_mmi):
		return
	var sh := load(RAIN_SHADER_PATH) as Shader
	if sh == null:
		return

	_rain_mat = ShaderMaterial.new()
	_rain_mat.shader = sh
	_rain_mat.set_shader_parameter("volume_radius", 9.5)
	_rain_mat.set_shader_parameter("volume_height", 11.0)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = maxi(rain_streak_count, 32)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_custom_data(i, Color(
			_rng.randf(),
			_rng.randf(),
			_rng.randf(),
			float(i) / float(mm.instance_count)
		))

	_rain_mmi = MultiMeshInstance3D.new()
	_rain_mmi.name = "_WeatherRainMMI"
	_rain_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_rain_mmi.extra_cull_margin = 16.0
	_rain_mmi.material_override = _rain_mat
	_rain_mmi.multimesh = mm
	# Keep visible during initial prewarm frames so GLES3 compiles rain shader at startup
	_rain_mmi.visible = true
	add_child(_rain_mmi) # owner intentionally null (never saved to .tscn)


func _setup_motes_mmi() -> void:
	if _motes_mmi != null and is_instance_valid(_motes_mmi):
		return
	var sh := load(MOTES_SHADER_PATH) as Shader
	if sh == null:
		return

	_motes_mat = ShaderMaterial.new()
	_motes_mat.shader = sh
	_motes_mat.set_shader_parameter("volume_radius", 13.0)
	_motes_mat.set_shader_parameter("volume_height", 5.5)
	_motes_mat.set_shader_parameter("visibility_scale", 0.0)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = maxi(motes_count, 16)
	_mote_seeds.resize(mm.instance_count)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		var sd := Color(
			_rng.randf(),
			_rng.randf(),
			_rng.randf(),
			_rng.randf()
		)
		_mote_seeds[i] = sd
		mm.set_instance_custom_data(i, sd)

	_motes_mmi = MultiMeshInstance3D.new()
	_motes_mmi.name = "_WeatherMotesMMI"
	_motes_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_motes_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_motes_mmi.extra_cull_margin = 20.0
	_motes_mmi.material_override = _motes_mat
	_motes_mmi.multimesh = mm
	_motes_mmi.visible = true
	add_child(_motes_mmi)


func _update_rain_mmi() -> void:
	if _rain_mmi == null or not is_instance_valid(_rain_mmi):
		return
	var show_rain: bool = (_prewarm_frames > 0) or (rain_streaks_enabled and (rain_intensity > 0.015))
	if _rain_mmi.visible != show_rain:
		_rain_mmi.visible = show_rain
	if not show_rain:
		return

	var cam := _get_cam()
	if cam != null:
		_rain_mmi.global_position = cam.global_position

	if _player_spotlight == null or not is_instance_valid(_player_spotlight):
		var local_players := get_tree().get_nodes_in_group("local_player")
		var players := local_players if not local_players.is_empty() else get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			_player_spotlight = players[0].get_node_or_null("SpotLight3D") as SpotLight3D
	if _rain_mat != null and _player_spotlight != null:
		var boost: float = 1.0 if _player_spotlight.visible else 0.0
		if not is_equal_approx(boost, _last_flashlight_boost):
			_last_flashlight_boost = boost
			_rain_mat.set_shader_parameter("flashlight_boost", boost)


func _update_motes_mmi() -> void:
	if _motes_mmi == null or not is_instance_valid(_motes_mmi):
		return
	var show_motes: bool = (_prewarm_frames > 0) or (motes_enabled and rain_intensity < 0.44)
	if _motes_mmi.visible != show_motes:
		_motes_mmi.visible = show_motes
	if not show_motes:
		return

	var cam := _get_cam()
	if cam != null:
		_motes_mmi.global_position = cam.global_position

	var target_vis: float = 0.0 if _prewarm_frames > 0 else (1.0 if motes_enabled else 0.0)
	if _motes_mat != null and not is_equal_approx(target_vis, _last_mote_vis):
		_last_mote_vis = target_vis
		_motes_mat.set_shader_parameter("visibility_scale", target_vis)


func _setup_sunbeams_mmi() -> void:
	if _sunbeams_mmi != null and is_instance_valid(_sunbeams_mmi):
		return
	var sh := load(SUNBEAMS_SHADER_PATH) as Shader
	if sh == null:
		return

	_sunbeams_mat = ShaderMaterial.new()
	_sunbeams_mat.shader = sh
	_sunbeams_mat.set_shader_parameter("volume_radius", 18.0)
	_sunbeams_mat.set_shader_parameter("visibility_scale", 0.0)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = maxi(sunbeam_count, 12)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_custom_data(i, Color(
			_rng.randf(),
			_rng.randf(),
			_rng.randf(),
			_rng.randf()
		))

	_sunbeams_mmi = MultiMeshInstance3D.new()
	_sunbeams_mmi.name = "_WeatherSunbeamsMMI"
	_sunbeams_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sunbeams_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_sunbeams_mmi.extra_cull_margin = 28.0
	_sunbeams_mmi.material_override = _sunbeams_mat
	_sunbeams_mmi.multimesh = mm
	_sunbeams_mmi.visible = true # Keep visible during prewarm frames so GLES3 compiles on startup
	add_child(_sunbeams_mmi)
	_apply_sunbeams_instance_count()


func _update_sunbeams_mmi() -> void:
	if _sunbeams_mmi == null or not is_instance_valid(_sunbeams_mmi):
		return
	var is_night_beams: bool = (night_factor > 0.45) and (overcast < 0.85)
	var want_beams: bool = sunbeams_enabled and rtx_features_enabled and (
		(overcast < 0.88 and sun_glow > 0.02) or is_night_beams
	)
	var show_beams: bool = (_prewarm_frames > 0) or want_beams
	if _sunbeams_mmi.visible != show_beams:
		_sunbeams_mmi.visible = show_beams
	if not show_beams:
		return

	var cam := _get_cam()
	if cam != null:
		_sunbeams_mmi.global_position.x = cam.global_position.x
		_sunbeams_mmi.global_position.z = cam.global_position.z
		if _last_sunbeam_ground_y < -999.0:
			_last_sunbeam_ground_y = cam.global_position.y
		else:
			var dy := cam.global_position.y - _last_sunbeam_ground_y
			if absf(dy) < 2.5:
				_last_sunbeam_ground_y = lerpf(_last_sunbeam_ground_y, cam.global_position.y, 0.03)
			else:
				_last_sunbeam_ground_y = cam.global_position.y
		_sunbeams_mmi.global_position.y = _last_sunbeam_ground_y

	var target_vis: float = 0.0 if _prewarm_frames > 0 else (1.0 if want_beams else 0.0)
	if _sunbeams_mat != null and not is_equal_approx(target_vis, _last_sunbeam_vis):
		_last_sunbeam_vis = target_vis
		_sunbeams_mat.set_shader_parameter("visibility_scale", target_vis)


func _setup_leaves_mmi() -> void:
	if _leaves_mmi != null and is_instance_valid(_leaves_mmi):
		return
	var sh := load(LEAVES_SHADER_PATH) as Shader
	if sh == null:
		return

	_leaves_mat = ShaderMaterial.new()
	_leaves_mat.shader = sh
	_leaves_mat.set_shader_parameter("volume_radius", 9.5)
	_leaves_mat.set_shader_parameter("volume_height", 7.5)
	_leaves_mat.set_shader_parameter("visibility_scale", 0.0)
	_last_leaves_vis = 0.0

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = maxi(leaves_count, 16)
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		mm.set_instance_custom_data(i, Color(
			_rng.randf(),
			_rng.randf(),
			_rng.randf(),
			_rng.randf()
		))

	_leaves_mmi = MultiMeshInstance3D.new()
	_leaves_mmi.name = "_WeatherLeavesMMI"
	_leaves_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leaves_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_leaves_mmi.extra_cull_margin = 20.0
	_leaves_mmi.material_override = _leaves_mat
	_leaves_mmi.multimesh = mm
	_leaves_mmi.visible = true
	add_child(_leaves_mmi)


func _update_leaves_mmi() -> void:
	if _leaves_mmi == null or not is_instance_valid(_leaves_mmi):
		return
	var want_leaves: bool = leaves_enabled and rain_intensity < 0.88
	var show_leaves: bool = (_prewarm_frames > 0) or want_leaves
	if _leaves_mmi.visible != show_leaves:
		_leaves_mmi.visible = show_leaves
	if not show_leaves:
		return

	var cam := _get_cam()
	if cam != null:
		_leaves_mmi.global_position = cam.global_position

	var target_vis: float = 0.0 if _prewarm_frames > 0 else (1.0 if want_leaves else 0.0)
	if _leaves_mat != null and not is_equal_approx(target_vis, _last_leaves_vis):
		_last_leaves_vis = target_vis
		_leaves_mat.set_shader_parameter("visibility_scale", target_vis)


# ---------------------------------------------------------------------------
# Zero-Asset 6-Layer Procedural Audio (baked once at _ready -> ~0% CPU loop)
# ---------------------------------------------------------------------------
func _make_crossfaded_wav(raw: PackedFloat32Array, rate: int, xfade: int, gain_scale: float, loop: bool) -> AudioStreamWAV:
	var n: int = raw.size()
	if loop and xfade > 0 and n > xfade * 2:
		for i in xfade:
			var t: float = float(i) / float(xfade)
			raw[i] = lerpf(raw[n - xfade + i], raw[i], t)

	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in n:
		var s16: int = clampi(int(raw[i] * gain_scale), -32768, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n - xfade
	else:
		wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	return wav


func _setup_procedural_audio() -> void:
	var rate_hi: int = 18000
	var rate_mid: int = 16000
	var rate_lo: int = 11025
	var xfade_hi: int = 768
	var xfade_mid: int = 720
	var xfade_lo: int = 512

	# 1. 1.25s seamless filtered rain hiss + droplet sparkles
	var rain_samples: int = int(rate_mid * 1.25)
	var rain_raw := PackedFloat32Array()
	rain_raw.resize(rain_samples)
	var lp: float = 0.0
	var hp_prev: float = 0.0
	var lp2: float = 0.0
	for i in rain_samples:
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lp * 0.84 + white * 0.16
		var hp: float = white - hp_prev * 0.65
		hp_prev = white
		lp2 = lp2 * 0.60 + (lp * 0.65 + hp * 0.35) * 0.40
		var drop: float = 0.18 * white if _rng.randf() < 0.002 else 0.0
		rain_raw[i] = clampf(lp2 * 1.85 + drop, -0.95, 0.95)
	_rain_player = AudioStreamPlayer.new()
	_rain_player.name = "_WeatherRainAudio"
	_rain_player.stream = _make_crossfaded_wav(rain_raw, rate_mid, xfade_mid, 24000.0, true)
	_rain_player.volume_db = -60.0
	add_child(_rain_player)

	# 2. 2.1s rolling thunder boom
	var th_samples: int = int(rate_lo * 2.1)
	var th_raw := PackedFloat32Array()
	th_raw.resize(th_samples)
	var th_lp: float = 0.0
	var th_lp2: float = 0.0
	for i in th_samples:
		var t_sec: float = float(i) / float(rate_lo)
		var white: float = _rng.randf_range(-1.0, 1.0)
		var env: float = exp(-t_sec * 1.35) * (0.72 + 0.28 * sin(t_sec * 11.0 + 0.5))
		var crack: float = white * exp(-t_sec * 14.0) * 0.55
		th_lp = th_lp * 0.95 + white * 0.05
		th_lp2 = th_lp2 * 0.91 + th_lp * 0.09
		var sub: float = sin(t_sec * TAU * 48.0) * exp(-t_sec * 2.2) * 0.22
		th_raw[i] = clampf((th_lp2 * 7.5 + sub) * env + crack, -0.98, 0.98)
	_thunder_player = AudioStreamPlayer.new()
	_thunder_player.name = "_WeatherThunderAudio"
	_thunder_player.stream = _make_crossfaded_wav(th_raw, rate_lo, 0, 28000.0, false)
	add_child(_thunder_player)

	# 3. 1.8s seamless forest wind & pine rustle loop
	var wind_samples: int = int(rate_lo * 1.8)
	var wind_raw := PackedFloat32Array()
	wind_raw.resize(wind_samples)
	var wlp1: float = 0.0
	var wlp2: float = 0.0
	var whp_prev: float = 0.0
	var wleaf: float = 0.0
	for i in wind_samples:
		var white: float = _rng.randf_range(-1.0, 1.0)
		wlp1 = wlp1 * 0.89 + white * 0.11
		wlp2 = wlp2 * 0.83 + wlp1 * 0.17
		var leaf_hp: float = white - whp_prev * 0.55
		whp_prev = white
		wleaf = wleaf * 0.70 + leaf_hp * 0.30
		var t_norm: float = float(i) / float(wind_samples - xfade_lo)
		var breath: float = 0.78 + 0.22 * sin(t_norm * TAU * 2.0)
		wind_raw[i] = clampf((wlp2 * 3.1 + wleaf * 0.26) * breath, -0.92, 0.92)
	_wind_player = AudioStreamPlayer.new()
	_wind_player.name = "_WeatherWindAudio"
	_wind_player.stream = _make_crossfaded_wav(wind_raw, rate_lo, xfade_lo, 23000.0, true)
	_wind_player.volume_db = -42.0
	add_child(_wind_player)

	# 4. 1.35s seamless night cricket chorus loop (two interleaved forest cricket rhythms)
	var cr_samples: int = int(rate_hi * 1.35)
	var cr_raw := PackedFloat32Array()
	cr_raw.resize(cr_samples)
	var phase_a: float = 0.0
	var phase_b: float = 0.0
	for i in cr_samples:
		var t_sec: float = float(i) / float(rate_hi)
		phase_a += TAU * 4050.0 / float(rate_hi)
		phase_b += TAU * 3680.0 / float(rate_hi)

		var ca: float = fposmod(t_sec, 0.64)
		var env_a: float = 0.0
		if ca < 0.22:
			var win_a: float = sin(PI * ca / 0.22)
			var pulse_a: float = maxf(0.0, sin(PI * ca * 26.0))
			env_a = win_a * (pulse_a * pulse_a)

		var cb: float = fposmod(t_sec + 0.28, 0.72)
		var env_b: float = 0.0
		if cb < 0.19:
			var win_b: float = sin(PI * cb / 0.19)
			var pulse_b: float = maxf(0.0, sin(PI * cb * 22.0))
			env_b = win_b * (pulse_b * pulse_b)

		var sig: float = (sin(phase_a) * 0.8 + sin(phase_a * 2.0) * 0.16) * env_a * 0.42
		sig += (sin(phase_b) * 0.8 + sin(phase_b * 2.0) * 0.14) * env_b * 0.34
		cr_raw[i] = clampf(sig, -0.9, 0.9)
	_crickets_player = AudioStreamPlayer.new()
	_crickets_player.name = "_WeatherCricketsAudio"
	_crickets_player.stream = _make_crossfaded_wav(cr_raw, rate_hi, xfade_hi, 17000.0, true)
	_crickets_player.volume_db = -55.0
	add_child(_crickets_player)

	# 5. 3 Daytime birdsong phrases (musical FM flute warbles, zero clicks)
	_bird_streams.clear()
	_bird_streams.append(_synth_bird_phrase(rate_hi, 0.52, 2350.0, 3150.0, 3))
	_bird_streams.append(_synth_bird_phrase(rate_hi, 0.60, 2850.0, 2400.0, 2))
	_bird_streams.append(_synth_bird_phrase(rate_hi, 0.44, 3050.0, 3850.0, 4))
	_bird_player = AudioStreamPlayer.new()
	_bird_player.name = "_WeatherBirdAudio"
	_bird_player.volume_db = -14.0
	add_child(_bird_player)

	# 6. Distant Night Owl hoot ("hoo... hoo-oo", 1.25s @ 11025 Hz)
	var owl_samples: int = int(rate_lo * 1.25)
	var owl_raw := PackedFloat32Array()
	owl_raw.resize(owl_samples)
	var owl_ph: float = 0.0
	var owl_lp: float = 0.0
	for i in owl_samples:
		var t_sec: float = float(i) / float(rate_lo)
		var env: float = 0.0
		var freq: float = 395.0
		if t_sec > 0.04 and t_sec < 0.34:
			var u1: float = (t_sec - 0.04) / 0.30
			env = sin(PI * u1)
			env *= env
			freq = lerpf(420.0, 385.0, u1)
		elif t_sec > 0.48 and t_sec < 1.18:
			var u2: float = (t_sec - 0.48) / 0.70
			env = sin(PI * u2)
			env = sqrt(maxf(env, 0.0)) * (1.0 - u2 * 0.25)
			freq = lerpf(405.0, 345.0, u2)
		owl_ph += TAU * freq / float(rate_lo)
		var breath: float = _rng.randf_range(-1.0, 1.0)
		owl_lp = owl_lp * 0.85 + breath * 0.15
		var tone: float = sin(owl_ph) * 0.72 + sin(owl_ph * 2.0) * 0.08 + owl_lp * 0.14
		owl_raw[i] = clampf(tone * env, -0.9, 0.9)
	_owl_player = AudioStreamPlayer.new()
	_owl_player.name = "_WeatherOwlAudio"
	_owl_player.stream = _make_crossfaded_wav(owl_raw, rate_lo, 0, 18000.0, false)
	add_child(_owl_player)

	# 7. High-wind timber creak / tree groan (0.80s @ 11025 Hz)
	var crk_samples: int = int(rate_lo * 0.80)
	var crk_raw := PackedFloat32Array()
	crk_raw.resize(crk_samples)
	var cph: float = 0.0
	var clp: float = 0.0
	for i in crk_samples:
		var t_sec: float = float(i) / float(rate_lo)
		var u: float = t_sec / 0.80
		var env: float = sin(PI * u)
		env = env * env
		var freq: float = lerpf(118.0, 84.0, u) + sin(t_sec * 18.0) * 11.0
		cph += TAU * freq / float(rate_lo)
		var w_c: float = _rng.randf_range(-1.0, 1.0)
		clp = clp * 0.82 + w_c * 0.18
		var groan: float = (sin(cph) * 0.45 + sin(cph * 2.15) * 0.28 + sin(cph * 3.4) * 0.12 + clp * 0.35) * env
		crk_raw[i] = clampf(groan, -0.9, 0.9)
	_creak_player = AudioStreamPlayer.new()
	_creak_player.name = "_WeatherCreakAudio"
	_creak_player.stream = _make_crossfaded_wav(crk_raw, rate_lo, 0, 18000.0, false)
	add_child(_creak_player)


func _synth_bird_phrase(rate: int, duration: float, f_start: float, f_end: float, notes: int) -> AudioStreamWAV:
	var n: int = int(float(rate) * duration)
	var raw := PackedFloat32Array()
	raw.resize(n)
	var ph: float = 0.0
	var note_len: float = duration / float(maxi(notes, 1))
	for i in n:
		var t_sec: float = float(i) / float(rate)
		var local_t: float = fposmod(t_sec, note_len)
		var u_note: float = local_t / note_len
		var u_all: float = t_sec / duration
		var note_idx: int = int(t_sec / note_len)
		if u_note > 0.78:
			raw[i] = 0.0
			continue
		var env_u: float = u_note / 0.78
		var env: float = sin(PI * env_u)
		env *= env
		var step_f: float = lerpf(f_start, f_end, float(note_idx) / float(maxi(notes - 1, 1)))
		var glide: float = step_f * (1.0 + 0.18 * sin(PI * env_u) + 0.03 * sin(t_sec * 165.0))
		ph += TAU * glide / float(rate)
		var fade_all: float = sin(PI * u_all)
		raw[i] = clampf((sin(ph) * 0.78 + sin(ph * 2.0) * 0.14) * env * clampf(fade_all * 2.2, 0.0, 1.0) * 0.65, -0.9, 0.9)
	return _make_crossfaded_wav(raw, rate, 0, 19000.0, false)


func _step_audio(dt: float) -> void:
	if not procedural_audio_enabled:
		if _rain_player and _rain_player.playing: _rain_player.stop()
		if _wind_player and _wind_player.playing: _wind_player.stop()
		if _crickets_player and _crickets_player.playing: _crickets_player.stop()
		return

	# Rain loop
	if _rain_player != null:
		if rain_intensity > 0.02:
			if not _rain_player.playing:
				_rain_player.play()
			var target_db: float = lerpf(-34.0, -7.0, clampf(rain_intensity, 0.0, 1.0))
			_rain_player.volume_db = lerpf(_rain_player.volume_db, target_db, clampf(dt * 4.5, 0.0, 1.0))
		elif _rain_player.playing:
			_rain_player.stop()

	if not ambience_enabled:
		if _wind_player and _wind_player.playing: _wind_player.stop()
		if _crickets_player and _crickets_player.playing: _crickets_player.stop()
		return

	# Continuous wind & leaf rustle layer scaled dynamically by wind_strength + slow gusts
	if _wind_player != null:
		var wind_u: float = clampf((wind_strength - 0.05) / 1.75, 0.0, 1.0)
		if wind_u > 0.01:
			if not _wind_player.playing:
				_wind_player.play()
			var gust_db: float = sin(_gust_time * 0.62) * 2.4
			var target_wdb: float = lerpf(-31.0, -10.0, wind_u) + gust_db
			_wind_player.volume_db = lerpf(_wind_player.volume_db, target_wdb, clampf(dt * 3.0, 0.0, 1.0))
			_wind_player.pitch_scale = lerpf(0.84, 1.24, wind_u)
		elif _wind_player.playing:
			_wind_player.stop()

	# Night cricket chorus (ducks quietly when raining)
	if _crickets_player != null:
		var cricket_amt: float = clampf((night_factor - 0.30) / 0.45, 0.0, 1.0) * clampf(1.0 - rain_intensity * 1.45, 0.0, 1.0)
		if cricket_amt > 0.04:
			if not _crickets_player.playing:
				_crickets_player.play()
			var target_cdb: float = lerpf(-36.0, -15.5, cricket_amt)
			_crickets_player.volume_db = lerpf(_crickets_player.volume_db, target_cdb, clampf(dt * 2.5, 0.0, 1.0))
		elif _crickets_player.playing:
			_crickets_player.stop()

	# Daytime birdsong warbles
	if _bird_player != null and not _bird_streams.is_empty():
		var bird_ok: bool = night_factor < 0.48 and rain_intensity < 0.25 and overcast < 0.85
		if bird_ok:
			_bird_timer -= dt
			if _bird_timer <= 0.0:
				var clear_bonus: float = lerpf(1.25, 0.72, (1.0 - night_factor) * (1.0 - overcast))
				_bird_timer = _rng.randf_range(4.2, 10.5) * clear_bonus
				if not _bird_player.playing:
					_bird_player.stream = _bird_streams[_rng.randi_range(0, _bird_streams.size() - 1)]
					_bird_player.pitch_scale = _rng.randf_range(0.90, 1.14)
					_bird_player.volume_db = _rng.randf_range(-17.5, -11.0)
					_bird_player.play()

	# Distant night owl
	if _owl_player != null and night_factor > 0.62 and rain_intensity < 0.35:
		_owl_timer -= dt
		if _owl_timer <= 0.0:
			_owl_timer = _rng.randf_range(16.0, 34.0)
			if not _owl_player.playing:
				_owl_player.pitch_scale = _rng.randf_range(0.92, 1.08)
				_owl_player.volume_db = _rng.randf_range(-19.5, -14.0)
				_owl_player.play()

	# High-wind timber creaks during storms
	if _creak_player != null and wind_strength > 1.05:
		_creak_timer -= dt
		if _creak_timer <= 0.0:
			_creak_timer = _rng.randf_range(7.0, 15.0)
			if not _creak_player.playing:
				_creak_player.pitch_scale = _rng.randf_range(0.86, 1.12)
				_creak_player.volume_db = _rng.randf_range(-21.0, -15.5)
				_creak_player.play()


func _play_thunder(gain_db: float) -> void:
	if _thunder_player == null or not procedural_audio_enabled:
		return
	_thunder_player.pitch_scale = _rng.randf_range(0.80, 1.15)
	_thunder_player.volume_db = gain_db - 2.0
	_thunder_player.play()
