@tool
extends Node3D
## Atmosphere director: cozy golden days, cold dread-filled nights.
##
## Drives the sun/moon light, sky, fog, ambient, shader globals and a vignette.
## It reuses your two existing shader globals and packs extra data in their alpha
## channel, so you do NOT need to add anything to Project Settings:
##   global_ambient_color : rgb = sky-fill colour | a = night factor (0 day .. 1 night)
##   global_fog_color     : rgb = fog colour      | a = fog end distance in metres
##
## Scene requirements (same as before): siblings named "DirectionalLight3D" and
## "WorldEnvironment" (with a Sky using ProceduralSkyMaterial or sky.gdshader).

const MOON_COLOR := Color(0.91, 0.935, 0.992, 1.0)
const WeatherManagerScript = preload("res://script/core/weather_manager.gd")
const VINDIGO_MAX_SHADER := preload("res://shaders/vindigo_max.gdshader")
const VINDIGO_BASE_SHADER := preload("res://shaders/vindigo_base.gdshader")
const VINDIGO_TRIXEL_SHADER := preload("res://shaders/vindigo_trixel.gdshader")
const TERRAIN_MAX_DRY_SHADER := preload("res://shaders/terrain.gdshader")
const TERRAIN_MAX_WET_SHADER := preload("res://shaders/terrain_wet.gdshader")
const TERRAIN_LITE_DRY_SHADER := preload("res://shaders/terrain_lite.gdshader")
const TERRAIN_LITE_WET_SHADER := preload("res://shaders/terrain_lite_wet.gdshader")
const TERRAIN_TRIXEL_DRY_SHADER := preload("res://shaders/terrain_trixel.gdshader")
const TERRAIN_TRIXEL_WET_SHADER := preload("res://shaders/terrain_trixel_wet.gdshader")
const PBR_ATLAS_FULL := preload("res://texture/pbr_atlas_full_2048_mips.res")
const PBR_ATLAS_MOBILE := preload("res://texture/pbr_atlas_galaxy_a12_512_mips.res")
const TRIXEL_ATLAS := preload("res://texture/trixel_pbr_atlas.res")
const SWAYING_GRASS_FULL := preload("res://texture/swaying_grass_pbr_packed_mips.res")
const SWAYING_GRASS_MOBILE := preload("res://texture/swaying_grass_galaxy_a12_256_mips.res")
const TRIXEL_GRASS := preload("res://texture/trixel_grass_pbr.res")
const GRASS_UNSHADED_SHADER := preload("res://shaders/grass.gdshader")
const GRASS_SHADED_SHADER := preload("res://shaders/grass_shaded.gdshader")
const GRASS_TRIXEL_UNSHADED_SHADER := preload("res://shaders/grass_trixel.gdshader")
const GRASS_TRIXEL_SHADED_SHADER := preload("res://shaders/grass_trixel_shaded.gdshader")
const LEAVES_CLASSIC_SHADER := preload("res://shaders/leaves_clipmap.gdshader")
const LEAVES_TRIXEL_SHADER := preload("res://shaders/leaves_clipmap_trixel.gdshader")

enum RenderPipeline { CLASSIC_PBR = 0, TRIXEL = 1 }
const COLLECTABLE_MAT_PATH := "res://shaders/mat_collectable.tres"
const HIGHLIGHT_MODE_NAMES: Array[String] = [
	"Black Ink + Pulse",
]

## The sky gradient steepness, as an exponent (= 1 / sky_curve). The sky uses 1 / this value as its
## sky_curve, and the shaders use this value for the fog gradient, so fog and sky always match.
const SKY_GRADIENT_EXPONENT := 4.0
var _shader_update_timer: float = 0.0
const SHADER_UPDATE_INTERVAL: float = 0.1

const VIGNETTE_SHADER := """
shader_type canvas_item;
uniform float strength = 0.0;
uniform vec3 tint = vec3(0.0);
uniform vec2 sun_screen_uv = vec2(-2.0, -2.0);
uniform float sun_glare = 0.0;
uniform vec3 glare_color = vec3(1.0, 0.82, 0.52);
uniform float aspect = 1.7778;
uniform float dmg_fx = 0.0;
uniform float freeze_fx = 0.0;
uniform float burn_fx = 0.0;
uniform float fx_time = 0.0;
void fragment() {
	vec2 p = UV - 0.5;
	float r2 = dot(p, p);
	// Soft elliptical peripheral vignette simulating camera lens edge focus & fake depth of field
	float vig_a = smoothstep(0.08, 0.48, r2) * strength;
	float veil = 0.0;
	vec3 flare_col = glare_color;
	if (sun_glare > 0.002) {
		vec2 d = UV - sun_screen_uv;
		d.x *= aspect;
		float dist_sun = length(d);

		// 1. Soft golden solar corona halo
		float h_u = clamp(1.0 - dist_sun * 1.35, 0.0, 1.0);
		float h2 = h_u * h_u;
		float halo = h2 * h2 * 0.45;

		// 2. Anamorphic lens flare streak
		float sy = clamp(1.0 - d.y * d.y * 55.0, 0.0, 1.0);
		float sx = clamp(1.0 - d.x * d.x * 0.65, 0.0, 1.0);
		float sy2 = sy * sy;
		float sx2 = sx * sx;
		float streak = (sy2 * sy2) * (sx2 * sx2) * 0.38;

		// 3. Two optical lens flare ghost discs along the center axis (as seen in AI reference)
		vec2 to_sun = sun_screen_uv - vec2(0.5);
		// Ghost 1: warm circular disc opposite sun
		vec2 g1 = UV - (vec2(0.5) - to_sun * 0.42);
		g1.x *= aspect;
		float d1 = length(g1);
		float disc1 = smoothstep(0.075, 0.02, d1) * 0.22;

		// Ghost 2: secondary smaller disc
		vec2 g2 = UV - (vec2(0.5) - to_sun * 0.85);
		g2.x *= aspect;
		float d2 = length(g2);
		float disc2 = smoothstep(0.045, 0.015, d2) * 0.16;

		veil = clamp((halo + streak + disc1 + disc2) * sun_glare, 0.0, 0.42);
		flare_col = mix(glare_color, vec3(1.0, 0.90, 0.62), disc1 * 0.5);
	}
	float raw_a = clamp(vig_a + veil * (1.0 - vig_a * 0.5), 0.0, 0.95);
	vec3 raw_col = mix(tint, flare_col, veil / max(vig_a + veil, 0.0001));

	// Zero-extra-pass survival status screen effects (Damaged / Freezing / Burning)
	float edge_f = smoothstep(0.10, 0.44, r2);
	if (freeze_fx > 0.002) {
		float ice_n = 0.5 + 0.5 * sin(UV.x * 38.0 + sin(UV.y * 29.0) * 1.5) * cos(UV.y * 33.0 - cos(UV.x * 24.0) * 1.3);
		float crystal = smoothstep(0.16, 0.90, ice_n);
		float fa = clamp(edge_f * (0.50 + 0.50 * crystal) * freeze_fx * 0.76, 0.0, 0.78);
		vec3 frost_col = mix(vec3(0.40, 0.78, 1.0), vec3(0.86, 0.97, 1.0), crystal * 0.68);
		raw_col = mix(raw_col, frost_col, clamp(fa / max(raw_a + fa, 0.0001), 0.0, 1.0));
		raw_a = clamp(raw_a + fa * (1.0 - raw_a * 0.45), 0.0, 0.92);
	}
	if (burn_fx > 0.002) {
		float flame_w = 0.5 + 0.5 * sin(UV.x * 22.0 + sin(UV.y * 12.0 + fx_time * 7.2)) * cos((1.0 - UV.y) * 15.0 + fx_time * 9.5);
		float low_bias = clamp((1.0 - UV.y) * 0.85 + 0.42, 0.42, 1.25);
		float ba = clamp(edge_f * low_bias * (0.45 + 0.55 * flame_w) * burn_fx * 0.80, 0.0, 0.82);
		vec3 fire_col = mix(vec3(1.0, 0.24, 0.03), vec3(1.0, 0.76, 0.16), flame_w * 0.65);
		raw_col = mix(raw_col, fire_col, clamp(ba / max(raw_a + ba, 0.0001), 0.0, 1.0));
		raw_a = clamp(raw_a + ba * (1.0 - raw_a * 0.5), 0.0, 0.94);
	}
	if (dmg_fx > 0.002) {
		float pulse = 0.82 + 0.18 * sin(fx_time * 9.5);
		float da = clamp(smoothstep(0.07, 0.41, r2) * dmg_fx * pulse * 0.84, 0.0, 0.86);
		vec3 dmg_col = vec3(0.92, 0.05, 0.04);
		raw_col = mix(raw_col, dmg_col, clamp(da / max(raw_a + da, 0.0001), 0.0, 1.0));
		raw_a = clamp(raw_a + da * (1.0 - raw_a * 0.40), 0.0, 0.94);
	}

	if (raw_a <= 0.002) {
		discard;
	}
	float ign = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float d = ign - 0.5;
	float out_a = clamp(raw_a + d * (1.45 / 255.0), 0.0, 0.95);
	vec3 out_col = clamp(raw_col + vec3(d * (1.1 / 255.0)), vec3(0.0), vec3(1.0));
	COLOR = vec4(out_col, out_a);
}
"""

enum GraphicsPreset { POTATO = 0, BALANCED = 1, HIGH = 2, ULTRA = 3 }

@export var enabled: bool = true
@export var day_duration: float = 1260.0
@export_range(0.3, 2.0, 0.05) var daytime_clock_scale: float = 0.72
@export_range(0.5, 2.5, 0.05) var night_clock_scale: float = 1.25
@export var debug_speed_multiplier: float = 8.0
@export_range(0.0, 1.0) var start_time: float = 0.292 # 0.0 = Midnight, 0.292 = Golden Hour, 0.5 = Noon, 0.75 = Sunset
var total_ingame_days_elapsed: float = 0.0
var _last_2day_respawn_mark: float = 0.0

@export_group("Look")
## Yaw of the sun/moon path. A diagonal angle gives trees and props nicer form shading.
@export_range(-180.0, 180.0) var sun_yaw: float = -165.0
@export_range(-180.0, 180.0) var moon_yaw: float = 70.0
## Moonlight strength. Raise if the night is too dark to play, lower for more dread.
@export_range(0.0, 1.5) var moon_energy: float = 0.22
## 0 = very dark nights, 1 = readable nights (scales night ambient light).
@export_range(0.0, 1.0) var night_visibility: float = 0.5
## Multiplies visibility/fog distance. Lower = closer fog + tighter cull = higher FPS.
@export_range(0.55, 1.45, 0.05) var fog_distance_scale: float = 0.75:
	set(val):
		var clamped := clampf(val, 0.55, 1.45)
		if is_equal_approx(fog_distance_scale, clamped):
			return
		fog_distance_scale = clamped
		if is_inside_tree():
			_apply_time_update(SHADER_UPDATE_INTERVAL)
## Runtime scare hook (0..1). Tween this from gameplay code: fog closes in, colours drain, vignette tightens.
@export_range(0.0, 1.0) var dread: float = 0.0
## If distant terrain looks lighter/darker than the sky horizon, flip this.
@export var globals_srgb_to_linear: bool = true

@export_group("Performance")
## Terrain batch grid size (3 = 3x3 grid / 9 batches, 6 = 6x6 grid / 36 batches).
@export_range(2, 6, 1) var terrain_batch_grid_size: int = 3
## Potato (shadows OFF, tight cull), Balanced (512px Hard 16m), High (1024px Soft 20m), Ultra (2048px Soft 28m).
@export_enum("Potato", "Balanced", "High", "Ultra") var graphics_preset: int = GraphicsPreset.HIGH:
	set(val):
		graphics_preset = clampi(val, 0, 3)
		if is_inside_tree():
			_apply_graphics_preset(graphics_preset)
## One cascade, short distance. Test on the device before enabling.
@export var enable_shadows: bool = true:
	set(val):
		enable_shadows = val
		_shadows_user_enabled = val
		if is_inside_tree():
			_apply_shadow_settings()
@export var shadow_distance: float = 24.0:
	set(val):
		shadow_distance = val
		_base_shadow_distance = val if enable_shadows else 0.0
		if is_inside_tree() and sun != null and enable_shadows:
			sun.directional_shadow_max_distance = maxf(val, 14.0)
@export var use_vignette: bool = true
## How often sky/fog/colours update. 15 is invisible to the eye and much cheaper than every frame.
@export_range(2.0, 60.0) var update_rate_hz: float = 15.0

@onready var sun: DirectionalLight3D = get_node_or_null("../DirectionalLight3D")
@onready var world_env: WorldEnvironment = get_node_or_null("../WorldEnvironment")
@onready var weather_manager: WeatherManagerScript = get_node_or_null("../WeatherManager") as WeatherManagerScript

@export_range(0.0, 1.0, 0.001) var time_of_day: float = 0.25:
	set(val):
		time_of_day = fposmod(val, 1.0)
		if is_inside_tree():
			_apply_time_update(SHADER_UPDATE_INTERVAL)

var is_paused: bool = false

var _keys: Array[Dictionary] = []
var _accum: float = 0.0
var _configured_env: Environment = null
var _vig_rect: _VignetteOverlay = null
var _vig_tex: ImageTexture = null
var _vig_mat: ShaderMaterial = null
var _vig_shader_active: bool = false
var _vig_strength: float = 0.36
var _vig_tint: Vector3 = Vector3(0.06, 0.03, 0.01)
var _last_env_amb: Color = Color(-1, -1, -1, -1)


class _VignetteOverlay extends Control:
	var tex: Texture2D = null
	var shader_active: bool = false

	func _draw() -> void:
		if tex == null:
			return
		var sz := size
		if sz.x <= 1.0 or sz.y <= 1.0:
			return
		if shader_active:
			draw_texture_rect(tex, Rect2(Vector2.ZERO, sz), false)
			return
		var tsz := tex.get_size()
		if tsz.x <= 1.0 or tsz.y <= 1.0:
			return
		# Skip center [0.33 .. 0.67] box where smoothstep(0.06, 0.45, r2) == 0 -> saves center pixel blend/fill
		var u0 := 0.33
		var u1 := 0.67
		var x := [0.0, sz.x * u0, sz.x * u1, sz.x]
		var y := [0.0, sz.y * u0, sz.y * u1, sz.y]
		var sx := [0.0, tsz.x * u0, tsz.x * u1, tsz.x]
		var sy := [0.0, tsz.y * u0, tsz.y * u1, tsz.y]
		for r in 3:
			for c in 3:
				if r == 1 and c == 1:
					continue
				draw_texture_rect_region(
					tex,
					Rect2(x[c], y[r], x[c + 1] - x[c], y[r + 1] - y[r]),
					Rect2(sx[c], sy[r], sx[c + 1] - sx[c], sy[r + 1] - sy[r])
				)
var _sub_grass_mmis: Array[Dictionary] = []
var _sub_tree_mmis: Array[Dictionary] = []
var _sub_scatter_mmis: Array[Dictionary] = []
var _world_batched: bool = false
var _unified_materials: Dictionary = {}
var _base_cull_vec: Vector4 = Vector4(52.0, 78.0, 66.0, 84.0)
var _base_shadow_distance: float = 24.0
var _last_vis_fog_end: float = -1.0
var _last_vis_scale: float = -1.0
var _last_vis_preset: int = -1
var _last_grass_vis_end: float = -1.0
var _last_tree_vis_end: float = -1.0
var _last_cam_far: float = -1.0
var _last_eff_shadow_dist: float = -1.0
var _cur_sun_elev: float = 0.5
var _cur_base_energy: float = 0.85

# Zero-alloc sampled state buffers
var _s_sun_e: float = 0.85
var _s_sun_c: Color = Color.WHITE
var _s_amb: Color = Color.BLACK
var _s_fill: Color = Color.BLACK
var _s_top: Color = Color.BLACK
var _s_hor: Color = Color.BLACK
var _s_fog_end: float = 40.0
var _s_dens: float = 0.003
var _s_night: float = 0.0

# Dirty caches (avoid redundant RenderingServer & sky material uniform uploads)
var _last_g_amb: Color = Color(-1, -1, -1, -1)
var _last_g_fog: Color = Color(-1, -1, -1, -1)
var _last_g_top: Color = Color(-1, -1, -1, -1)
var _last_g_sh_sky: Color = Color(-1, -1, -1, -1)
var _last_g_sh_ground: Color = Color(-1, -1, -1, -1)
var _last_g_sh_dir: Vector4 = Vector4(-9, -9, -9, -9)
var _last_g_sun: Vector4 = Vector4(-9, -9, -9, -9)
var _last_g_sun_col: Vector4 = Vector4(-9, -9, -9, -9)
var _last_g_cull: Vector4 = Vector4(-1, -1, -1, -1)
var _last_sky_top: Color = Color(-1, -1, -1, -1)
var _last_sky_hor: Color = Color(-1, -1, -1, -1)
var _last_sky_day: int = -1
var _last_sky_mat: Material = null

var _cached_cam: Camera3D = null
var _sun_dir_w: Vector3 = Vector3(0.4, 0.8, 0.4)
var _glare_base: float = 0.0
var _glare_color: Vector3 = Vector3(1.0, 0.82, 0.52)
var _last_vig_uv: Vector2 = Vector2(-99.0, -99.0)
var _last_vig_glare: float = -1.0
var _last_vig_aspect: float = -1.0
var _last_vig_gcol: Vector3 = Vector3(-1.0, -1.0, -1.0)
var current_night_factor: float = 0.0
var _status_dmg: float = 0.0
var _status_freeze: float = 0.0
var _status_burn: float = 0.0
var _last_vig_dmg: float = -1.0
var _last_vig_freeze: float = -1.0
var _last_vig_burn: float = -1.0
var _fx_time: float = 0.0
var _net_sync_accum: float = 0.0


func _ready() -> void:
	if DisplayServer.has_method("screen_set_orientation"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)
	_build_keys()
	if not Engine.is_editor_hint():
		time_of_day = start_time
		if use_vignette:
			_create_vignette()
		call_deferred("_optimize_world_draw_calls")
	_apply_graphics_preset(graphics_preset)
	_apply_effects_state()
	_apply_time_update(SHADER_UPDATE_INTERVAL)


func set_graphics_preset(preset_id: int) -> void:
	graphics_preset = clampi(preset_id, 0, 3)
	if is_inside_tree():
		_apply_graphics_preset(graphics_preset)
		_apply_time_update(SHADER_UPDATE_INTERVAL)


func get_graphics_preset() -> int:
	return graphics_preset


func get_graphics_preset_name() -> String:
	match graphics_preset:
		GraphicsPreset.POTATO: return "Potato"
		GraphicsPreset.BALANCED: return "Balanced"
		GraphicsPreset.HIGH: return "High"
		GraphicsPreset.ULTRA: return "Ultra"
	return "Balanced"


func cycle_graphics_preset() -> String:
	set_graphics_preset((graphics_preset + 1) % 4)
	return get_graphics_preset_name()


func toggleShadowSettings() -> void:
	set_graphics_preset(GraphicsPreset.BALANCED if graphics_preset == GraphicsPreset.POTATO else GraphicsPreset.POTATO)


func set_visibility_distance_scale(scale_val: float) -> void:
	fog_distance_scale = clampf(scale_val, 0.55, 1.45)


func get_visibility_distance_scale() -> float:
	return clampf(fog_distance_scale, 0.55, 1.45)


func _apply_graphics_preset(preset_id: int) -> void:
	_resolve_nodes()
	if not is_inside_tree():
		return
	var cull_vec := Vector4(52.0, 78.0, 66.0, 84.0)
	var sunbeam_tier := 2
	match preset_id:
		GraphicsPreset.POTATO:
			enable_shadows = false
			_base_shadow_distance = 0.0
			shadow_distance = 0.0
			shadow_atlas_size = 512
			shadow_2splits = false
			shadow_filter_quality = 0
			pbr_atlas_mode = 2
			grass_pbr_mode = 0
			tree_far_vertex_opt = true
			leaves_3d_enabled = false
			cull_vec = Vector4(30.0, 48.0, 42.0, 60.0)
			sunbeam_tier = 0
		GraphicsPreset.BALANCED:
			enable_shadows = _shadows_user_enabled
			_base_shadow_distance = 16.0 if enable_shadows else 0.0
			shadow_distance = _base_shadow_distance
			shadow_atlas_size = 512
			shadow_2splits = false
			shadow_filter_quality = 0
			pbr_atlas_mode = 1
			grass_pbr_mode = 1
			tree_far_vertex_opt = true
			leaves_3d_enabled = false
			cull_vec = Vector4(42.0, 68.0, 56.0, 76.0)
			sunbeam_tier = 1
		GraphicsPreset.HIGH:
			enable_shadows = _shadows_user_enabled
			_base_shadow_distance = 24.0 if enable_shadows else 0.0
			shadow_distance = _base_shadow_distance
			shadow_atlas_size = 1024
			shadow_2splits = true
			shadow_filter_quality = 1
			pbr_atlas_mode = 0
			grass_pbr_mode = 2
			tree_far_vertex_opt = false
			leaves_3d_enabled = true
			cull_vec = Vector4(52.0, 78.0, 66.0, 84.0)
			sunbeam_tier = 2
		GraphicsPreset.ULTRA:
			enable_shadows = _shadows_user_enabled
			_base_shadow_distance = 32.0 if enable_shadows else 0.0
			shadow_distance = _base_shadow_distance
			shadow_atlas_size = 2048
			shadow_2splits = true
			shadow_filter_quality = 2
			pbr_atlas_mode = 0
			grass_pbr_mode = 2
			tree_far_vertex_opt = false
			leaves_3d_enabled = true
			cull_vec = Vector4(58.0, 86.0, 72.0, 92.0)
			sunbeam_tier = 2

	for gitem in _sub_grass_mmis:
		var gmmi := gitem.get("mmi") as MultiMeshInstance3D
		if gmmi != null and is_instance_valid(gmmi):
			gmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_base_cull_vec = cull_vec
	if weather_manager != null and weather_manager.has_method("set_sunbeams_quality"):
		weather_manager.set_sunbeams_quality(sunbeam_tier)

	sync_unified_shader_tier()
	_sync_far_tree_materials()
	_apply_effects_state()
	_apply_shadow_settings()


var _last_cam_pos_shadow: Vector3 = Vector3.INF


func _sync_visibility_distances(fog_end: float, force: bool = false) -> void:
	if not is_inside_tree() or Engine.is_editor_hint():
		return
	var vis_s := clampf(fog_distance_scale, 0.55, 1.45)
	var eff_fog := maxf(fog_end, 12.0)
	var cam := _get_cam()
	var cam_pos: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var cam_moved: bool = (cam_pos.distance_squared_to(_last_cam_pos_shadow) > 16.0)
	if not force and not cam_moved and absf(eff_fog - _last_vis_fog_end) < 0.25 and absf(vis_s - _last_vis_scale) < 0.005 and graphics_preset == _last_vis_preset:
		return
	_last_vis_fog_end = eff_fog
	_last_vis_scale = vis_s
	_last_vis_preset = graphics_preset

	var cull_vec := _base_cull_vec * vis_s
	if not cull_vec.is_equal_approx(_last_g_cull):
		_last_g_cull = cull_vec
		RenderingServer.global_shader_parameter_set("global_cull_params", cull_vec)

	# Keep Camera3D.far just beyond the spherical fog cutoff so edges hit 100% fog before planar clip
	var target_far := clampf(eff_fog + 4.0, 20.0, 120.0)
	if cam != null and (force or absf(cam.far - target_far) > 0.15 or absf(_last_cam_far - target_far) > 0.15):
		cam.far = target_far
		_last_cam_far = target_far

	# Tightly cap directional shadow distance when closer fog hides far geometry
	if sun != null and enable_shadows and _base_shadow_distance > 0.0:
		var eff_shad := clampf(minf(_base_shadow_distance, eff_fog * 0.92), 14.0, _base_shadow_distance)
		if force or absf(sun.directional_shadow_max_distance - eff_shad) > 0.25 or absf(_last_eff_shadow_dist - eff_shad) > 0.25:
			sun.directional_shadow_max_distance = eff_shad
			_last_eff_shadow_dist = eff_shad

	# Dynamic tree shadow distance culling: only tree MMIs within shadow range cast shadows
	if force or cam_moved:
		_last_cam_pos_shadow = cam_pos
		var max_shad_range := maxf(shadow_distance + 4.0, 16.0)
		for titem in _sub_tree_mmis:
			var tmmi := titem.get("mmi") as MultiMeshInstance3D
			if tmmi != null and is_instance_valid(tmmi):
				var can_shad: bool = bool(titem.get("can_shadow", false))
				if can_shad and enable_shadows:
					var dist_to_cam := cam_pos.distance_to(tmmi.global_position)
					tmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if dist_to_cam <= max_shad_range else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				else:
					tmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var eff_grass_end := minf(cull_vec.y, eff_fog + 1.5)
	if force or absf(eff_grass_end - _last_grass_vis_end) > 0.25:
		_last_grass_vis_end = eff_grass_end
		for gitem in _sub_grass_mmis:
			var gmmi := gitem.get("mmi") as MultiMeshInstance3D
			if gmmi != null and is_instance_valid(gmmi):
				if gitem.get("is_final_lod", false):
					gmmi.visibility_range_end = eff_grass_end

	var eff_tree_end := minf(maxf(cull_vec.w, 24.0), eff_fog + 4.5)
	if force or absf(eff_tree_end - _last_tree_vis_end) > 0.25:
		_last_tree_vis_end = eff_tree_end
		for titem in _sub_tree_mmis:
			var tmmi := titem.get("mmi") as MultiMeshInstance3D
			if tmmi != null and is_instance_valid(tmmi):
				if titem.get("is_final_lod", false):
					tmmi.visibility_range_end = eff_tree_end
		var fruits := get_node_or_null("/root/Main/TreeFruits") as MultiMeshInstance3D
		if fruits != null and is_instance_valid(fruits):
			fruits.visibility_range_end = 0.0
			fruits.visibility_range_end_margin = 0.0
			fruits.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr != null and net_mgr.is_mp_client():
		return
	if get_tree() and get_tree().get_meta("dev_console_open", false):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		is_paused = not is_paused
		broadcast_network_sync()


func _process(delta: float) -> void:
	if not enabled:
		return

	var net_mgr := get_node_or_null("/root/NetworkManager")
	var is_client: bool = (net_mgr != null and net_mgr.is_mp_client())
	var is_host: bool = (net_mgr != null and net_mgr.is_mp_host())

	var fast := false
	if not Engine.is_editor_hint():
		var console_open: bool = get_tree() != null and bool(get_tree().get_meta("dev_console_open", false))
		var day_advance := 0.0
		if not is_client and not console_open and Input.is_key_pressed(KEY_BRACKETRIGHT):
			day_advance = (delta / day_duration) * debug_speed_multiplier
			time_of_day += day_advance
			fast = true
		elif not is_client and not console_open and Input.is_key_pressed(KEY_BRACKETLEFT):
			time_of_day -= (delta / day_duration) * debug_speed_multiplier
			fast = true
		elif not is_paused:
			var is_daytime: bool = _s_night < 0.35
			var clock_scale: float = daytime_clock_scale if is_daytime else night_clock_scale
			day_advance = (delta / maxf(day_duration, 10.0)) * clock_scale
			time_of_day += day_advance

		if day_advance > 0.0:
			total_ingame_days_elapsed += day_advance
			if total_ingame_days_elapsed - _last_2day_respawn_mark >= 2.0:
				_last_2day_respawn_mark = total_ingame_days_elapsed
				trigger_2day_respawn()

		if is_host:
			_net_sync_accum += delta
			if fast or _net_sync_accum >= 1.5:
				_net_sync_accum = 0.0
				broadcast_network_sync()

		_accum += delta
		var has_flash: bool = weather_manager != null and weather_manager.lightning_flash > 0.01
		if fast or has_flash or _accum >= 1.0 / maxf(update_rate_hz, 2.0):
			_accum = 0.0
			_apply_time_update(delta)
		if _vig_rect != null:
			_update_sun_glare()
			if _vig_shader_active and _vig_mat != null and (_status_dmg > 0.004 or _status_freeze > 0.004 or _status_burn > 0.004):
				_fx_time = fmod(_fx_time + delta, 1000.0)
				_vig_mat.set_shader_parameter("fx_time", _fx_time)


func trigger_2day_respawn() -> void:
	if not is_inside_tree():
		return
	print("[TimeManager] 2 in-game days reached (day %.1f) -> respawning sticks and fruits!" % total_ingame_days_elapsed)
	var stick_spawner := get_tree().root.find_child("StickSpawner", true, false)
	if stick_spawner != null and stick_spawner.has_method("reset_all_world_sticks"):
		stick_spawner.call("reset_all_world_sticks")
	var tree_fruits := get_tree().root.find_child("TreeFruits", true, false)
	if tree_fruits != null and tree_fruits.has_method("reset_all_fruits"):
		tree_fruits.call("reset_all_fruits")


func broadcast_network_sync(reliable: bool = false) -> void:
	if not is_inside_tree():
		return
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null or not net_mgr.is_mp_host() or multiplayer.get_peers().is_empty():
		return
	if reliable:
		_rpc_apply_time_snapshot.rpc(time_of_day, is_paused, day_duration, dread)
	else:
		_rpc_sync_time.rpc(time_of_day, is_paused, day_duration, dread)


func send_network_snapshot_to(peer_id: int) -> void:
	if not is_inside_tree():
		return
	var net_mgr := get_node_or_null("/root/NetworkManager")
	if net_mgr == null or not net_mgr.is_mp_host():
		return
	_rpc_apply_time_snapshot.rpc_id(peer_id, time_of_day, is_paused, day_duration, dread)


@rpc("authority", "unreliable_ordered", "call_remote")
func _rpc_sync_time(t: float, paused: bool, dur: float, dr: float) -> void:
	is_paused = paused
	day_duration = maxf(dur, 1.0)
	dread = clampf(dr, 0.0, 1.0)
	var ang_cur := time_of_day * TAU
	var ang_tgt := fposmod(t, 1.0) * TAU
	var diff := absf(angle_difference(ang_cur, ang_tgt))
	if diff > 0.14:
		time_of_day = t
	else:
		time_of_day = fposmod(lerp_angle(ang_cur, ang_tgt, 0.45) / TAU, 1.0)
	_apply_time_update(SHADER_UPDATE_INTERVAL)


@rpc("authority", "reliable", "call_remote")
func _rpc_apply_time_snapshot(t: float, paused: bool, dur: float, dr: float) -> void:
	is_paused = paused
	day_duration = maxf(dur, 1.0)
	dread = clampf(dr, 0.0, 1.0)
	time_of_day = fposmod(t, 1.0)
	_apply_time_update(SHADER_UPDATE_INTERVAL)


func set_status_screen_fx(dmg: float, freeze: float, burn: float) -> void:
	_status_dmg = clampf(dmg, 0.0, 1.0)
	_status_freeze = clampf(freeze, 0.0, 1.0)
	_status_burn = clampf(burn, 0.0, 1.0)
	if _vig_mat == null:
		return
	if absf(_status_dmg - _last_vig_dmg) > 0.004:
		_last_vig_dmg = _status_dmg
		_vig_mat.set_shader_parameter("dmg_fx", _status_dmg)
	if absf(_status_freeze - _last_vig_freeze) > 0.004:
		_last_vig_freeze = _status_freeze
		_vig_mat.set_shader_parameter("freeze_fx", _status_freeze)
	if absf(_status_burn - _last_vig_burn) > 0.004:
		_last_vig_burn = _status_burn
		_vig_mat.set_shader_parameter("burn_fx", _status_burn)
	_sync_vignette_mode()


# ---------------------------------------------------------------------------
# Palette
# ---------------------------------------------------------------------------
func _key(t: float, sun_e: float, sun_c: Color, amb: Color, fill: Color, top: Color,
		hor: Color, fog: Color, fog_end: float, dens: float, night: float) -> Dictionary:
	return {
		"t": t, "sun_e": sun_e, "sun_c": sun_c, "amb": amb, "fill": fill,
		"top": top, "hor": hor, "fog": fog, "fog_end": fog_end, "dens": dens, "night": night,
	}


func _build_keys() -> void:
	_keys.clear()
	var white := Color(1, 1, 1)
	var n_amb := Color(0.040, 0.065, 0.110)
	var n_fill := Color(0.065, 0.105, 0.190)
	var n_top := Color(0.012, 0.022, 0.055)
	var n_hor := Color(0.040, 0.075, 0.130)
	var n_fog := Color(0.045, 0.078, 0.125)

	_keys.append(_key(0.00, 0.0, white, n_amb, n_fill, n_top, n_hor, n_fog, 48.0, 0.006, 1.00))
	_keys.append(_key(0.20, 0.0, white, n_amb, n_fill, Color(0.02, 0.03, 0.07), Color(0.08, 0.10, 0.17), Color(0.07, 0.09, 0.14), 50.0, 0.006, 0.95))
	_keys.append(_key(0.25, 0.75, Color(1.00, 0.65, 0.32), Color(0.20, 0.22, 0.35), Color(0.42, 0.42, 0.68), Color(0.20, 0.36, 0.72), Color(1.00, 0.70, 0.52), Color(1.00, 0.74, 0.58), 74.0, 0.0028, 0.40))
	_keys.append(_key(0.285, 1.35, Color(1.00, 0.80, 0.42), Color(0.22, 0.26, 0.42), Color(0.46, 0.50, 0.72), Color(0.20, 0.40, 0.78), Color(1.00, 0.82, 0.52), Color(1.00, 0.84, 0.58), 80.0, 0.0022, 0.0))
	_keys.append(_key(0.34, 1.15, Color(1.00, 0.88, 0.58), Color(0.24, 0.32, 0.44), Color(0.45, 0.65, 0.92), Color(0.18, 0.48, 0.92), Color(0.85, 0.92, 0.94), Color(0.85, 0.92, 0.92), 80.0, 0.0020, 0.0))
	_keys.append(_key(0.42, 1.05, Color(1.00, 0.94, 0.68), Color(0.24, 0.36, 0.44), Color(0.46, 0.70, 1.00), Color(0.14, 0.52, 0.96), Color(0.70, 0.90, 0.98), Color(0.70, 0.90, 0.97), 80.0, 0.0018, 0.0))
	_keys.append(_key(0.50, 1.05, Color(1.00, 0.96, 0.72), Color(0.24, 0.36, 0.44), Color(0.46, 0.70, 1.00), Color(0.14, 0.52, 0.96), Color(0.70, 0.90, 0.98), Color(0.70, 0.90, 0.97), 80.0, 0.0018, 0.0))
	_keys.append(_key(0.60, 1.05, Color(1.00, 0.88, 0.56), Color(0.24, 0.36, 0.44), Color(0.46, 0.70, 1.00), Color(0.14, 0.52, 0.96), Color(0.74, 0.90, 0.96), Color(0.76, 0.90, 0.94), 80.0, 0.0019, 0.0))
	_keys.append(_key(0.70, 1.30, Color(1.00, 0.74, 0.36), Color(0.24, 0.24, 0.40), Color(0.55, 0.48, 0.76), Color(0.20, 0.35, 0.78), Color(1.00, 0.76, 0.44), Color(1.00, 0.78, 0.50), 80.0, 0.0022, 0.0))
	_keys.append(_key(0.75, 0.70, Color(1.00, 0.44, 0.22), Color(0.18, 0.15, 0.26), Color(0.44, 0.32, 0.60), Color(0.18, 0.16, 0.48), Color(0.95, 0.40, 0.36), Color(0.75, 0.35, 0.36), 68.0, 0.0032, 0.35))
	_keys.append(_key(0.80, 0.0, white, Color(0.07, 0.07, 0.12), Color(0.14, 0.14, 0.26), Color(0.05, 0.05, 0.15), Color(0.30, 0.15, 0.26), Color(0.18, 0.13, 0.21), 48.0, 0.0055, 0.75))
	_keys.append(_key(0.87, 0.0, white, n_amb, n_fill, n_top, n_hor, n_fog, 48.0, 0.006, 1.00))
	_keys.append(_key(1.00, 0.0, white, n_amb, n_fill, n_top, n_hor, n_fog, 48.0, 0.006, 1.00))


func _sample_into_state(t: float) -> void:
	if _keys.is_empty():
		_build_keys()
	var i := 0
	while i < _keys.size() - 2 and t > float(_keys[i + 1]["t"]):
		i += 1
	var a: Dictionary = _keys[i]
	var b: Dictionary = _keys[i + 1]
	var span: float = float(b["t"]) - float(a["t"])
	var f := smoothstep(0.0, 1.0, clampf((t - float(a["t"])) / span, 0.0, 1.0))

	_s_sun_e = lerpf(float(a["sun_e"]), float(b["sun_e"]), f)
	_s_sun_c = (a["sun_c"] as Color).lerp(b["sun_c"] as Color, f)
	_s_amb = (a["amb"] as Color).lerp(b["amb"] as Color, f)
	_s_fill = (a["fill"] as Color).lerp(b["fill"] as Color, f)
	_s_top = (a["top"] as Color).lerp(b["top"] as Color, f)
	_s_hor = (a["hor"] as Color).lerp(b["hor"] as Color, f)
	_s_fog_end = lerpf(float(a["fog_end"]), float(b["fog_end"]), f)
	_s_dens = lerpf(float(a["dens"]), float(b["dens"]), f)
	_s_night = lerpf(float(a["night"]), float(b["night"]), f)


# ---------------------------------------------------------------------------
# Applying
# ---------------------------------------------------------------------------
func _resolve_nodes() -> bool:
	if not is_inside_tree():
		return false
	if not sun:
		sun = get_node_or_null("../DirectionalLight3D")
	if not world_env:
		world_env = get_node_or_null("../WorldEnvironment")
	if not weather_manager:
		weather_manager = get_node_or_null("../WeatherManager") as WeatherManagerScript
	return sun != null


func _apply_time_update(delta: float) -> void:
	if not _resolve_nodes():
		return
	if world_env and world_env.environment and world_env.environment != _configured_env:
		_setup_environment(world_env.environment)
	_update_lighting(delta)


func _setup_environment(env: Environment) -> void:
	_configured_env = env
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	# Fog is blended inside spatial shaders pre-quantization with IGN dithering to eliminate 8-bit banding
	env.fog_enabled = false
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sky_affect = 0.0
	env.fog_light_energy = 1.0
	if env.sky:
		env.sky.radiance_size = Sky.RADIANCE_SIZE_32


func _scaled(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, 1.0)


func _to_global(c: Color) -> Color:
	return c.srgb_to_linear() if globals_srgb_to_linear else c


func _update_lighting(delta: float) -> void:
	_shader_update_timer += delta
	if _shader_update_timer < SHADER_UPDATE_INTERVAL:
		return
	_shader_update_timer = 0.0  # Reset timer
	_sample_into_state(time_of_day)
	var night: float = _s_night
	var shader_night := clampf(maxf(night, dread * 0.7), 0.0, 1.0)
	current_night_factor = shader_night

	var w_rain: float = weather_manager.rain_intensity if weather_manager != null else 0.0
	var w_overcast: float = weather_manager.overcast if weather_manager != null else 0.0
	var w_flash: float = weather_manager.lightning_flash if weather_manager != null else 0.0
	if weather_manager != null:
		weather_manager.night_factor = shader_night

	var vis_k := lerpf(1.0, lerpf(0.6, 1.5, night_visibility), night)
	var storm_slate := Color(0.24, 0.30, 0.38).lerp(Color(0.05, 0.07, 0.12), night)
	var storm_amb_k := lerpf(1.0, 0.72, w_overcast * 0.7)
	var amb := _scaled(_s_amb, vis_k * storm_amb_k).lerp(storm_slate * 0.65, w_overcast * 0.35)
	var fill := _scaled(_s_fill, vis_k * storm_amb_k).lerp(storm_slate * 1.15, w_overcast * 0.45)
	var hor_c: Color = _s_hor.lerp(storm_slate * 1.28, w_overcast * 0.58)
	var top_c: Color = _s_top.lerp(storm_slate * 0.92, w_overcast * 0.65)

	if w_flash > 0.01:
		var bolt_c := Color(0.76, 0.86, 1.0)
		var fk := clampf(w_flash * 0.42, 0.0, 0.65)
		fill = fill.lerp(bolt_c, fk)
		hor_c = hor_c.lerp(bolt_c * 0.85, fk * 0.55)
		amb = amb.lerp(bolt_c * 0.5, fk * 0.45)

	var weather_fog_scale := lerpf(1.0, 0.64, clampf(w_overcast * 0.45 + w_rain * 0.55, 0.0, 1.0))
	var fog_end: float = _s_fog_end * clampf(fog_distance_scale, 0.55, 1.45) * weather_fog_scale * lerpf(1.0, 0.55, dread)
	_sync_visibility_distances(fog_end, false)

	# --- Shader globals (dirty-checked) ---
	var fill_g := _to_global(fill)
	var fog_g := _to_global(hor_c)
	var top_g := _to_global(top_c)
	var g_amb := Color(fill_g.r, fill_g.g, fill_g.b, shader_night)
	var g_fog := Color(fog_g.r, fog_g.g, fog_g.b, fog_end)
	var g_top := Color(top_g.r, top_g.g, top_g.b, SKY_GRADIENT_EXPONENT)
	if not g_amb.is_equal_approx(_last_g_amb):
		_last_g_amb = g_amb
		RenderingServer.global_shader_parameter_set("global_ambient_color", g_amb)
	if not g_fog.is_equal_approx(_last_g_fog):
		_last_g_fog = g_fog
		RenderingServer.global_shader_parameter_set("global_fog_color", g_fog)
	if not g_top.is_equal_approx(_last_g_top):
		_last_g_top = g_top
		RenderingServer.global_shader_parameter_set("global_sky_top_color", g_top)

	# --- Sun by day, moon by night (one light, swapped at the horizon) ---
	var sun_pitch := (time_of_day - 0.25) * -360.0
	var elev := sin(deg_to_rad(-sun_pitch))
	var base_energy := 0.0
	if elev > 0.0:
		sun.rotation_degrees = Vector3(sun_pitch, sun_yaw, 0.0)
		base_energy = _s_sun_e * smoothstep(0.0, 0.12, elev) * lerpf(1.0, 0.34, w_overcast)
		sun.light_color = _s_sun_c.lerp(Color(0.75, 0.82, 0.92), w_overcast * 0.55)
		sun.light_angular_distance = 2.5
	else:
		sun.rotation_degrees = Vector3(sun_pitch + 180.0, moon_yaw, 0.0)
		var tm := Time.get_ticks_msec() * 0.001
		var cloud := 0.90 + 0.10 * sin(tm * 0.7) * sin(tm * 1.9 + 1.0)
		base_energy = moon_energy * smoothstep(0.0, 0.18, -elev) * cloud * lerpf(1.0, 0.35, w_overcast)
		sun.light_color = MOON_COLOR
		sun.light_angular_distance = 3.5

	if elev <= 0.0 and not night_moon_light_enabled:
		base_energy = 0.0
	var energy: float = base_energy
	if w_flash > 0.02:
		energy = maxf(energy, w_flash * 0.55)
		sun.light_color = sun.light_color.lerp(Color(0.82, 0.90, 1.0), clampf(w_flash * 0.65, 0.0, 1.0))

	sun.light_energy = energy
	var should_vis: bool = energy > 0.01
	if sun.visible != should_vis:
		sun.visible = should_vis
	# Only cast directional shadows from the daytime sun & outside deep night so moon doesn't paint
	# low-res shadow staircases across the player's close-range flashlight cone at night.
	_cur_sun_elev = elev
	_cur_base_energy = base_energy
	var base_shadow_on: bool = enable_shadows and elev > 0.04 and base_energy > 0.04
	if sun.shadow_enabled != base_shadow_on:
		sun.shadow_enabled = base_shadow_on

	var light_dir := sun.global_basis.z.normalized()
	var sun_glow := clampf(elev, 0.0, 1.0) * (1.0 - w_overcast * 0.85)
	if weather_manager != null:
		weather_manager.sun_glow = sun_glow

	# --- Level-1 Spherical Harmonics Ambient Vectors (CPU 15 Hz Evaluation, 0 Texture Fetches) ---
	var sh_sky := top_g.lerp(fill_g, 0.45)
	var sun_col_g := _to_global(sun.light_color)
	var ground_base := Color(0.44, 0.52, 0.66).lerp(fill_g * 0.55 + sun_col_g * (0.26 * sun_glow), 0.42)
	var sh_ground := ground_base * (1.0 - shader_night * 0.78)
	var sun_b_str := clampf(energy * 0.42 * (1.0 - w_overcast * 0.6), 0.0, 0.75)
	var sh_dir := Vector4(-light_dir.x, -light_dir.y, -light_dir.z, sun_b_str)

	if not sh_sky.is_equal_approx(_last_g_sh_sky):
		_last_g_sh_sky = sh_sky
		RenderingServer.global_shader_parameter_set("global_sh_sky", sh_sky)
	if not sh_ground.is_equal_approx(_last_g_sh_ground):
		_last_g_sh_ground = sh_ground
		RenderingServer.global_shader_parameter_set("global_sh_ground", sh_ground)
	if not sh_dir.is_equal_approx(_last_g_sh_dir):
		_last_g_sh_dir = sh_dir
		RenderingServer.global_shader_parameter_set("global_sh_dir", sh_dir)
	var g_sun := Vector4(light_dir.x, light_dir.y, light_dir.z, sun_glow)
	if not g_sun.is_equal_approx(_last_g_sun):
		_last_g_sun = g_sun
		RenderingServer.global_shader_parameter_set("global_sun_dir", g_sun)
	var g_sun_col := Vector4(sun_col_g.r, sun_col_g.g, sun_col_g.b, energy)
	if not g_sun_col.is_equal_approx(_last_g_sun_col):
		_last_g_sun_col = g_sun_col
		RenderingServer.global_shader_parameter_set("global_sun_color", g_sun_col)

	_sun_dir_w = light_dir
	var rtx_on: bool = weather_manager == null or weather_manager.rtx_features_enabled
	if elev > 0.0 and rtx_on and w_overcast < 0.92:
		var glare_elev := clampf(1.0 - elev * 0.45, 0.55, 1.0)
		_glare_base = smoothstep(0.0, 0.08, elev) * (1.0 - w_overcast * 0.90) * glare_elev * 0.14
		var g_col: Color = _s_sun_c.lerp(Color(1.0, 0.82, 0.50), 0.35)
		_glare_color = Vector3(g_col.r, g_col.g, g_col.b)
	else:
		_glare_base = 0.0

	# --- Environment ---
	if world_env and world_env.environment:
		var env := world_env.environment
		if not amb.is_equal_approx(_last_env_amb):
			_last_env_amb = amb
			env.ambient_light_color = amb
		if env.fog_enabled:
			env.fog_light_color = hor_c
			env.fog_density = _s_dens * lerpf(1.0, 1.55, w_rain) * lerpf(1.0, 2.0, dread)
			env.fog_sun_scatter = lerpf(0.12, 0.0, shader_night) * (1.0 - w_overcast * 0.75)
		_update_sky(env, elev, hor_c, top_c)

	# --- Vignette ---
	if _vig_rect != null:
		var strength := lerpf(0.22, 0.70, shader_night) + dread * 0.2
		if shader_night > 0.5:
			strength *= 1.0 + 0.07 * sin(Time.get_ticks_msec() * 0.0012)
		_vig_strength = clampf(strength, 0.0, 0.95)
		_vig_tint = Vector3(0.10, 0.05, 0.0).lerp(Vector3(0.0, 0.005, 0.02), shader_night)
		if _vig_shader_active and _vig_mat != null:
			_vig_mat.set_shader_parameter("strength", _vig_strength)
			_vig_mat.set_shader_parameter("tint", _vig_tint)
		_sync_vignette_mode()


func _update_sky(env: Environment, elev: float, hor: Color, top: Color) -> void:
	if env.sky == null or env.sky.sky_material == null:
		return
	var mat := env.sky.sky_material
	var day_flag: int = 1 if elev > 0.0 else 0
	if mat == _last_sky_mat and day_flag == _last_sky_day and hor.is_equal_approx(_last_sky_hor) and top.is_equal_approx(_last_sky_top):
		return
	_last_sky_mat = mat
	_last_sky_day = day_flag
	_last_sky_hor = hor
	_last_sky_top = top

	var curve := 1.0 / SKY_GRADIENT_EXPONENT
	var day := day_flag == 1
	var glow_deg := 28.0 if day else 9.0
	var glow_curve := 0.12 if day else 0.05
	var ground_bot := hor
	if mat is ProceduralSkyMaterial:
		var sky := mat as ProceduralSkyMaterial
		sky.sky_top_color = top
		sky.sky_horizon_color = hor
		sky.ground_horizon_color = hor
		sky.ground_bottom_color = ground_bot
		sky.sky_curve = curve
		sky.ground_curve = 0.1
		sky.sun_angle_max = glow_deg
		sky.sun_curve = glow_curve
	elif mat is ShaderMaterial:
		var sm := mat as ShaderMaterial
		sm.set_shader_parameter("sky_top_color", top)
		sm.set_shader_parameter("sky_horizon_color", hor)
		sm.set_shader_parameter("ground_horizon_color", hor)
		sm.set_shader_parameter("ground_bottom_color", ground_bot)
		sm.set_shader_parameter("sky_curve", curve)
		sm.set_shader_parameter("ground_curve", 0.1)
		sm.set_shader_parameter("sun_angle_max", deg_to_rad(glow_deg))
		sm.set_shader_parameter("sun_curve", glow_curve)


func _create_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.name = "AtmosphereVignette"
	layer.layer = 0

	var vig_size := 128
	var img := Image.create(vig_size, vig_size, false, Image.FORMAT_RGBA8)
	var bytes := PackedByteArray()
	bytes.resize(vig_size * vig_size * 4)
	var inv_sz := 1.0 / float(vig_size)
	for py in vig_size:
		var v := (float(py) + 0.5) * inv_sz - 0.5
		for px in vig_size:
			var u := (float(px) + 0.5) * inv_sz - 0.5
			var r2 := u * u + v * v
			var a := clampf(smoothstep(0.06, 0.45, r2), 0.0, 0.95)
			var o := (py * vig_size + px) * 4
			bytes[o] = 255
			bytes[o + 1] = 255
			bytes[o + 2] = 255
			bytes[o + 3] = int(roundf(a * 255.0))
	img.set_data(vig_size, vig_size, false, Image.FORMAT_RGBA8, bytes)
	_vig_tex = ImageTexture.create_from_image(img)

	_vig_rect = _VignetteOverlay.new()
	_vig_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vig_rect.tex = _vig_tex
	_vig_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vig_rect.self_modulate = Color(_vig_tint.x, _vig_tint.y, _vig_tint.z, _vig_strength)

	var shader := Shader.new()
	shader.code = VIGNETTE_SHADER
	_vig_mat = ShaderMaterial.new()
	_vig_mat.shader = shader
	_vig_shader_active = false
	layer.add_child(_vig_rect)
	add_child(layer)


func _sync_vignette_mode() -> void:
	if _vig_rect == null:
		return
	var need_shader: bool = (_last_vig_glare > 0.002) or (_status_dmg > 0.004) or (_status_freeze > 0.004) or (_status_burn > 0.004)
	if need_shader != _vig_shader_active:
		_vig_shader_active = need_shader
		_vig_rect.shader_active = need_shader
		_vig_rect.queue_redraw()
		if need_shader and _vig_mat != null:
			_vig_rect.material = _vig_mat
			_vig_rect.self_modulate = Color.WHITE
			_vig_mat.set_shader_parameter("strength", _vig_strength)
			_vig_mat.set_shader_parameter("tint", _vig_tint)
		else:
			_vig_rect.material = null
	var should_vis: bool = _vig_shader_active or (_vig_strength > 0.004)
	if _vig_rect.visible != should_vis:
		_vig_rect.visible = should_vis
	if not _vig_shader_active and should_vis:
		var col := Color(_vig_tint.x, _vig_tint.y, _vig_tint.z, _vig_strength)
		if not col.is_equal_approx(_vig_rect.self_modulate):
			_vig_rect.self_modulate = col


func _optimize_world_draw_calls() -> void:
	if _world_batched or Engine.is_editor_hint() or not is_inside_tree():
		return
	_world_batched = true
	var parent_node := get_parent()
	if parent_node == null:
		return
	_batch_terrain_quadrants(parent_node)
	_ensure_clipmap_snow(parent_node)
	_batch_water_surface(parent_node)
	_split_foliage_batches(parent_node)
	_ensure_clipmap_grass(parent_node)
	_ensure_clipmap_leaves(parent_node)
	_spawn_bird_flocks(parent_node)
	_scan_and_register_unified_materials(parent_node)
	_setup_collectable_outlines(parent_node)
	set_collectable_highlight_mode(collectable_highlight_mode)
	sync_unified_shader_tier()
	_sync_far_tree_materials()
	_apply_effects_state()
	var ref_fog := _last_g_fog.a if _last_g_fog.a > 0.0 else _s_fog_end
	_sync_visibility_distances(ref_fog, true)


func get_target_unified_shader() -> Shader:
	if render_pipeline == RenderPipeline.TRIXEL:
		return VINDIGO_TRIXEL_SHADER
	var rtx_on: bool = weather_manager == null or weather_manager.rtx_features_enabled
	if graphics_preset == GraphicsPreset.POTATO or not rtx_on or effects_profile_fast:
		return VINDIGO_BASE_SHADER
	return VINDIGO_MAX_SHADER


func register_unified_material(mat: Material) -> void:
	if not (mat is ShaderMaterial):
		return
	var sm := mat as ShaderMaterial
	if sm.shader != VINDIGO_MAX_SHADER and sm.shader != VINDIGO_BASE_SHADER and sm.shader != VINDIGO_TRIXEL_SHADER:
		return
	var id := sm.get_instance_id()
	if not _unified_materials.has(id):
		_unified_materials[id] = sm
	var target := get_target_unified_shader()
	if sm.shader != target:
		sm.shader = target


func sync_unified_shader_tier() -> void:
	_resolve_nodes()
	sync_terrain_shader()
	var target := get_target_unified_shader()
	var dead: Array[int] = []
	for id_v in _unified_materials.keys():
		var id: int = int(id_v)
		var sm_v: Variant = _unified_materials[id_v]
		if sm_v == null or not is_instance_valid(sm_v):
			dead.append(id)
			continue
		var sm := sm_v as ShaderMaterial
		if sm.shader != target:
			sm.shader = target
	for id in dead:
		_unified_materials.erase(id)
	_sync_far_tree_materials()


var _terrain_material: ShaderMaterial = null
var _last_wet_terrain_active: bool = false
var effects_profile_fast: bool = false
var _grass_material: ShaderMaterial = null
var _active_normal_mapping: float = 1.0


func is_normal_mapping_active() -> bool:
	return _active_normal_mapping > 0.5

var fx_override_normal_mapping: int = -1
var fx_override_dirt_grain: int = -1
var fx_override_cloud_shadows: int = -1
var fx_override_fog: int = -1
var fx_override_mist: int = -1
var fx_override_stone_slope: int = -1
var fx_override_ao: int = -1
var fx_override_sh: int = -1
var fx_override_dyn_light: int = -1
var fx_override_wind: int = -1
var fx_override_wetness: int = -1
var fx_override_dither: int = -1


func is_effects_profile_fast() -> bool:
	return effects_profile_fast


var dynamic_ao_enabled: bool = true
var dynamic_gi_enabled: bool = true
var dynamic_map_size: int = 64
var dyn_light_mode: int = 1 # 0=Classic 32m, 1=Cascaded 64, 2=Polar 64
var ao_strength_scale: float = 1.0
var gi_strength_scale: float = 1.0
var particle_opt_enabled: bool = true
var particle_draw_range: float = 14.0
var grass_lod1_start: float = 8.0
var grass_lod2_start: float = 14.0
var tree_lod1_start: float = 18.0
var tree_lod2_start: float = 36.0
var shadow_atlas_size: int = 1024
var shadow_2splits: bool = true
var shadow_filter_quality: int = 1 # 0=Hard, 1=SoftLow, 2=SoftMed
var pbr_atlas_mode: int = 0 # 0=Full 2048, 1=Mobile 512, 2=Off
var grass_pbr_mode: int = 2 # 0=Off (Fast), 1=<10m, 2=Full
var pbr_detail_distance: float = 999.0
var tree_far_vertex_opt: bool = false
var grass_shaded_enabled: bool = false
var leaves_3d_enabled: bool = true
var night_moon_light_enabled: bool = true
var render_pipeline: int = RenderPipeline.CLASSIC_PBR
var _leaves_material: ShaderMaterial = null
var _clipmap_leaves: Node = null
var _far_tree_mat_cache: Dictionary = {}
var _shadows_user_enabled: bool = true


func set_render_pipeline(mode: int) -> void:
	var target: int = clampi(mode, 0, 1)
	if target == render_pipeline:
		return
	_resolve_nodes()
	render_pipeline = target
	sync_unified_shader_tier()
	_apply_effects_state()
	if is_inside_tree():
		_apply_time_update(SHADER_UPDATE_INTERVAL)


func toggle_render_pipeline() -> int:
	set_render_pipeline(RenderPipeline.TRIXEL if render_pipeline == RenderPipeline.CLASSIC_PBR else RenderPipeline.CLASSIC_PBR)
	return render_pipeline


func get_render_pipeline() -> int:
	return render_pipeline


func is_trixel_pipeline() -> bool:
	return render_pipeline == RenderPipeline.TRIXEL


func get_render_pipeline_label() -> String:
	return "Pipeline: Trixel 3D" if render_pipeline == RenderPipeline.TRIXEL else "Pipeline: Classic PBR"


func set_dynamic_ao_enabled(enabled: bool) -> void:
	dynamic_ao_enabled = enabled
	_apply_effects_state()


func toggle_dynamic_ao() -> bool:
	set_dynamic_ao_enabled(not dynamic_ao_enabled)
	return dynamic_ao_enabled


func is_dynamic_ao_enabled() -> bool:
	return dynamic_ao_enabled


func set_dynamic_gi_enabled(enabled: bool) -> void:
	dynamic_gi_enabled = enabled
	var dlm := get_node_or_null("../DynamicLightMap")
	if dlm != null and dlm.has_method("set_dynamic_gi_enabled"):
		dlm.call("set_dynamic_gi_enabled", enabled)


func toggle_dynamic_gi() -> bool:
	set_dynamic_gi_enabled(not dynamic_gi_enabled)
	return dynamic_gi_enabled


func is_dynamic_gi_enabled() -> bool:
	return dynamic_gi_enabled


func set_dynamic_map_size(new_size: int) -> void:
	dynamic_map_size = clampi(new_size, 32, 256)
	var dlm := get_node_or_null("../DynamicLightMap")
	if dlm != null and dlm.has_method("set_map_size"):
		dlm.call("set_map_size", dynamic_map_size)


func get_dynamic_map_size() -> int:
	return dynamic_map_size


func set_dyn_light_mode(mode_idx: int) -> void:
	dyn_light_mode = clampi(mode_idx, 0, 2)
	var dlm := get_node_or_null("../DynamicLightMap")
	if dlm != null and dlm.has_method("set_dyn_mode"):
		dlm.call("set_dyn_mode", dyn_light_mode)


func cycle_dyn_light_mode() -> int:
	set_dyn_light_mode((dyn_light_mode + 1) % 3)
	return dyn_light_mode


func get_dyn_light_mode() -> int:
	return dyn_light_mode


func get_dyn_light_mode_label() -> String:
	match dyn_light_mode:
		0: return "Dyn Light: Classic 32m"
		1: return "Dyn Light: Cascaded 64"
		2: return "Dyn Light: Polar 64"
	return "Dyn Light: Cascaded 64"


func set_ao_strength_scale(val: float) -> void:
	ao_strength_scale = clampf(val, 0.0, 2.0)
	var dlm := get_node_or_null("../DynamicLightMap")
	if dlm != null and dlm.has_method("set_dynamic_ao_strength"):
		dlm.call("set_dynamic_ao_strength", ao_strength_scale)
	_apply_effects_state()


func get_ao_strength_scale() -> float:
	return ao_strength_scale


func set_gi_strength_scale(val: float) -> void:
	gi_strength_scale = clampf(val, 0.0, 3.0)
	var dlm := get_node_or_null("../DynamicLightMap")
	if dlm != null and dlm.has_method("set_dynamic_gi_strength"):
		dlm.call("set_dynamic_gi_strength", gi_strength_scale)


func get_gi_strength_scale() -> float:
	return gi_strength_scale


func set_particle_opt_enabled(enable: bool) -> void:
	particle_opt_enabled = enable
	if weather_manager != null and weather_manager.has_method("set_beam_opt_enabled"):
		weather_manager.call("set_beam_opt_enabled", enable)
	var sp := get_node_or_null("../StickSpawner")
	if sp != null and sp.has_method("set_firefly_opt_enabled"):
		sp.call("set_firefly_opt_enabled", enable)


func toggle_particle_opt_enabled() -> bool:
	set_particle_opt_enabled(not particle_opt_enabled)
	return particle_opt_enabled


func is_particle_opt_enabled() -> bool:
	return particle_opt_enabled


func set_particle_draw_range(range_m: float) -> void:
	particle_draw_range = clampf(range_m, 6.0, 24.0)
	if weather_manager != null and weather_manager.has_method("set_particle_draw_range"):
		weather_manager.call("set_particle_draw_range", particle_draw_range)


func get_particle_draw_range() -> float:
	return particle_draw_range


func _apply_shadow_settings() -> void:
	if is_inside_tree():
		var atlas_sz: int = shadow_atlas_size if enable_shadows else 256
		RenderingServer.directional_shadow_atlas_set_size(atlas_sz, false)
		var rs_qual: int = RenderingServer.SHADOW_QUALITY_HARD
		if enable_shadows:
			if shadow_filter_quality == 1:
				rs_qual = RenderingServer.SHADOW_QUALITY_SOFT_LOW
			elif shadow_filter_quality >= 2:
				rs_qual = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
		RenderingServer.directional_soft_shadow_filter_set_quality(rs_qual)
	if sun != null:
		if enable_shadows:
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if shadow_2splits else DirectionalLight3D.SHADOW_ORTHOGONAL
			sun.directional_shadow_split_1 = 0.28
			sun.directional_shadow_blend_splits = shadow_2splits
			sun.directional_shadow_fade_start = 0.80
			sun.shadow_bias = 0.04
			sun.shadow_normal_bias = 1.2
			sun.directional_shadow_max_distance = shadow_distance
			sun.shadow_enabled = (_cur_sun_elev > 0.04 and _cur_base_energy > 0.04)
		else:
			sun.shadow_enabled = false
	var ref_fog := _last_g_fog.a if _last_g_fog.a > 0.0 else _s_fog_end
	_sync_visibility_distances(ref_fog, true)


func _sync_tmu_opt_global() -> void:
	var g_dist: float = 999.0
	if grass_pbr_mode == 0:
		g_dist = 0.0
	elif grass_pbr_mode == 1:
		g_dist = 10.0
	var opt_v := Vector4(0.0, g_dist, pbr_detail_distance, 0.0)
	RenderingServer.global_shader_parameter_set("global_tmu_opt", opt_v)


func _sync_far_tree_materials() -> void:
	var target_base: Shader = VINDIGO_BASE_SHADER
	for item in _sub_tree_mmis:
		if int(item.get("lod_level", -1)) < 1:
			continue
		var tmmi := item.get("mmi") as MultiMeshInstance3D
		if tmmi == null or not is_instance_valid(tmmi):
			continue
		if not item.has("mat_orig"):
			var surf_mat: Material = null
			if tmmi.material_override != null:
				surf_mat = tmmi.material_override
			elif tmmi.multimesh != null and tmmi.multimesh.mesh != null and tmmi.multimesh.mesh.get_surface_count() > 0:
				surf_mat = tmmi.multimesh.mesh.surface_get_material(0)
			item["mat_orig"] = surf_mat
		var orig_mat := item.get("mat_orig") as Material
		if orig_mat == null:
			continue
		if tree_far_vertex_opt and orig_mat is ShaderMaterial:
			var orig_id: int = orig_mat.get_instance_id()
			var far_sm := _far_tree_mat_cache.get(orig_id) as ShaderMaterial
			if far_sm == null:
				far_sm = (orig_mat as ShaderMaterial).duplicate() as ShaderMaterial
				far_sm.shader = target_base
				_far_tree_mat_cache[orig_id] = far_sm
			tmmi.material_override = far_sm
		else:
			tmmi.material_override = orig_mat


func set_shadows_enabled(enable: bool) -> void:
	_shadows_user_enabled = enable
	if graphics_preset == GraphicsPreset.POTATO and enable:
		set_graphics_preset(GraphicsPreset.HIGH)
	else:
		enable_shadows = _shadows_user_enabled and graphics_preset != GraphicsPreset.POTATO
		_base_shadow_distance = shadow_distance if enable_shadows else 0.0
		_apply_shadow_settings()
		if is_inside_tree():
			_apply_time_update(SHADER_UPDATE_INTERVAL)


func toggle_shadows_enabled() -> bool:
	set_shadows_enabled(not is_shadows_enabled())
	return is_shadows_enabled()


func is_shadows_enabled() -> bool:
	return enable_shadows and graphics_preset != GraphicsPreset.POTATO


func set_shadow_atlas_size(sz: int) -> void:
	if sz <= 512:
		shadow_atlas_size = 512
	elif sz <= 1024:
		shadow_atlas_size = 1024
	else:
		shadow_atlas_size = 2048
	_apply_shadow_settings()


func cycle_shadow_atlas_size() -> int:
	var nxt: int = 1024 if shadow_atlas_size <= 512 else (2048 if shadow_atlas_size <= 1024 else 512)
	set_shadow_atlas_size(nxt)
	return shadow_atlas_size


func get_shadow_atlas_size() -> int:
	return shadow_atlas_size


func set_shadow_2splits(enable: bool) -> void:
	shadow_2splits = enable
	_apply_shadow_settings()


func toggle_shadow_splits() -> bool:
	set_shadow_2splits(not shadow_2splits)
	return shadow_2splits


func is_shadow_2splits() -> bool:
	return shadow_2splits


func set_shadow_filter_quality(qual: int) -> void:
	shadow_filter_quality = clampi(qual, 0, 2)
	_apply_shadow_settings()


func cycle_shadow_filter_quality() -> int:
	set_shadow_filter_quality((shadow_filter_quality + 1) % 3)
	return shadow_filter_quality


func get_shadow_filter_quality() -> int:
	return shadow_filter_quality


func get_shadow_filter_label() -> String:
	match shadow_filter_quality:
		0: return "Filter: Hard (Fast)"
		1: return "Filter: Soft Low"
		2: return "Filter: Soft Med"
	return "Filter: Soft Low"


func set_shadow_range(range_m: float) -> void:
	var clamped: float = clampf(range_m, 14.0, 48.0)
	_base_shadow_distance = clamped if enable_shadows else 0.0
	shadow_distance = clamped if enable_shadows else 0.0
	_apply_shadow_settings()


func cycle_shadow_range() -> float:
	var nxt: float = 24.0 if shadow_distance < 20.0 else (32.0 if shadow_distance < 28.0 else 16.0)
	set_shadow_range(nxt)
	return shadow_distance


func get_shadow_range() -> float:
	return shadow_distance


func set_night_moon_light_enabled(enable: bool) -> void:
	night_moon_light_enabled = enable
	if is_inside_tree():
		_apply_time_update(SHADER_UPDATE_INTERVAL)


func toggle_night_moon_light() -> bool:
	set_night_moon_light_enabled(not night_moon_light_enabled)
	return night_moon_light_enabled


func is_night_moon_light_enabled() -> bool:
	return night_moon_light_enabled


func set_pbr_atlas_mode(mode_idx: int) -> void:
	pbr_atlas_mode = clampi(mode_idx, 0, 2)
	_apply_effects_state()


func cycle_pbr_atlas_mode() -> int:
	set_pbr_atlas_mode((pbr_atlas_mode + 1) % 3)
	return pbr_atlas_mode


func get_pbr_atlas_mode() -> int:
	return pbr_atlas_mode


func get_pbr_atlas_mode_label() -> String:
	match pbr_atlas_mode:
		0: return "PBR Atlas: Full 2048"
		1: return "PBR Atlas: Mobile 512"
		2: return "PBR Atlas: Off (Fast)"
	return "PBR Atlas: Full 2048"


func set_grass_pbr_mode(mode_idx: int) -> void:
	grass_pbr_mode = clampi(mode_idx, 0, 2)
	_sync_tmu_opt_global()


func cycle_grass_pbr_mode() -> int:
	# Cycle order: 2 (Full) -> 1 (<10m) -> 0 (Off) -> 2
	var next_m: int = 1 if grass_pbr_mode == 2 else (0 if grass_pbr_mode == 1 else 2)
	set_grass_pbr_mode(next_m)
	return grass_pbr_mode


func get_grass_pbr_mode_label() -> String:
	match grass_pbr_mode:
		0: return "Grass PBR: Off (Fast)"
		1: return "Grass PBR: <10m"
		2: return "Grass PBR: Full"
	return "Grass PBR: Full"


func set_tree_far_vertex_opt(enable: bool) -> void:
	tree_far_vertex_opt = enable
	_sync_far_tree_materials()


func toggle_tree_far_vertex_opt() -> bool:
	set_tree_far_vertex_opt(not tree_far_vertex_opt)
	return tree_far_vertex_opt


func is_tree_far_vertex_opt() -> bool:
	return tree_far_vertex_opt


func set_grass_shaded_enabled(enable: bool) -> void:
	grass_shaded_enabled = enable
	_apply_effects_state()


func toggle_grass_shaded() -> bool:
	set_grass_shaded_enabled(not grass_shaded_enabled)
	return grass_shaded_enabled


func is_grass_shaded_enabled() -> bool:
	return grass_shaded_enabled


func set_leaves_3d_enabled(enable: bool) -> void:
	leaves_3d_enabled = enable
	if _clipmap_leaves != null and is_instance_valid(_clipmap_leaves) and _clipmap_leaves.has_method("set_leaves_enabled"):
		_clipmap_leaves.call("set_leaves_enabled", enable)


func toggle_leaves_3d() -> bool:
	set_leaves_3d_enabled(not leaves_3d_enabled)
	return leaves_3d_enabled


func is_leaves_3d_enabled() -> bool:
	return leaves_3d_enabled


func set_grass_lod1_start(val: float) -> void:
	grass_lod1_start = clampf(val, 2.0, 20.0)
	if grass_lod2_start < grass_lod1_start + 0.5:
		grass_lod2_start = clampf(grass_lod1_start + 0.5, 4.0, 22.0)
	_apply_grass_lod_ranges()


func get_grass_lod1_start() -> float:
	return grass_lod1_start


func set_grass_lod2_start(val: float) -> void:
	grass_lod2_start = clampf(maxf(val, grass_lod1_start + 0.5), 4.0, 22.0)
	_apply_grass_lod_ranges()


func get_grass_lod2_start() -> float:
	return grass_lod2_start


func _apply_grass_lod_ranges() -> void:
	var cg := get_node_or_null("../ClipmapGrass")
	if cg != null and cg.has_method("set_lod_ranges"):
		cg.call("set_lod_ranges", grass_lod1_start, grass_lod2_start)


func set_tree_lod1_start(val: float) -> void:
	tree_lod1_start = clampf(val, 6.0, 48.0)
	if tree_lod2_start < tree_lod1_start + 2.0:
		tree_lod2_start = clampf(tree_lod1_start + 2.0, 12.0, 72.0)
	_apply_tree_lod_ranges()


func get_tree_lod1_start() -> float:
	return tree_lod1_start


func set_tree_lod2_start(val: float) -> void:
	tree_lod2_start = clampf(maxf(val, tree_lod1_start + 2.0), 12.0, 72.0)
	_apply_tree_lod_ranges()


func get_tree_lod2_start() -> float:
	return tree_lod2_start


func _apply_tree_lod_ranges() -> void:
	var tree_mgr := get_node_or_null("../TreeManager")
	if tree_mgr != null:
		if "lod1_distance" in tree_mgr:
			tree_mgr.set("lod1_distance", tree_lod1_start)
		if "lod2_distance" in tree_mgr:
			tree_mgr.set("lod2_distance", tree_lod2_start)
	var eff_tree_end := maxf(_last_g_cull.w, tree_lod2_start + 4.0)
	for item in _sub_tree_mmis:
		var mmi := item.get("mmi") as MultiMeshInstance3D
		if mmi == null or not is_instance_valid(mmi):
			continue
		var pad := float(item.get("pad", 0.0))
		var lvl := int(item.get("lod_level", -1))
		var has_l1 := bool(item.get("has_lod1", false))
		var has_l2 := bool(item.get("has_lod2", false))
		if lvl == 0:
			if has_l1:
				mmi.visibility_range_end = tree_lod1_start
			elif has_l2:
				mmi.visibility_range_end = tree_lod2_start
			else:
				mmi.visibility_range_end = eff_tree_end + pad
		elif lvl == 1:
			mmi.visibility_range_begin = tree_lod1_start
			mmi.visibility_range_end = tree_lod2_start if has_l2 else (eff_tree_end + pad)
		elif lvl == 2:
			mmi.visibility_range_begin = tree_lod2_start if has_l1 else tree_lod1_start
			mmi.visibility_range_end = eff_tree_end + pad


func set_effects_profile(is_fast: bool) -> void:
	effects_profile_fast = is_fast
	_apply_effects_state()
	sync_unified_shader_tier()


func toggle_effects_profile() -> bool:
	set_effects_profile(not effects_profile_fast)
	return effects_profile_fast


func set_granular_effect(fx_key: String, enable: bool) -> void:
	match fx_key:
		"normal", "parallax": fx_override_normal_mapping = 1 if enable else 0
		"dirt", "grain": fx_override_dirt_grain = 1 if enable else 0
		"clouds", "cloud": fx_override_cloud_shadows = 1 if enable else 0
		"fog": fx_override_fog = 1 if enable else 0
		"mist": fx_override_mist = 1 if enable else 0
		"stone", "rock", "cliff": fx_override_stone_slope = 1 if enable else 0
		"ao": fx_override_ao = 1 if enable else 0
		"sh": fx_override_sh = 1 if enable else 0
		"dynlight", "flashlight": fx_override_dyn_light = 1 if enable else 0
		"wind": fx_override_wind = 1 if enable else 0
		"wet", "puddle", "puddles": fx_override_wetness = 1 if enable else 0
		"dither": fx_override_dither = 1 if enable else 0
	_apply_effects_state()


func reset_granular_effects() -> void:
	fx_override_normal_mapping = -1
	fx_override_dirt_grain = -1
	fx_override_cloud_shadows = -1
	fx_override_fog = -1
	fx_override_mist = -1
	fx_override_stone_slope = -1
	fx_override_ao = -1
	fx_override_sh = -1
	fx_override_dyn_light = -1
	fx_override_wind = -1
	fx_override_wetness = -1
	fx_override_dither = -1
	_apply_effects_state()


func _resolve_grass_material() -> void:
	if _grass_material != null and is_instance_valid(_grass_material):
		return
	var parent_c := get_parent()
	if parent_c != null:
		var cg := parent_c.get_node_or_null("ClipmapGrass")
		if cg != null and cg.has_method("get_grass_material"):
			var cm := cg.call("get_grass_material") as Material
			if cm is ShaderMaterial:
				_grass_material = cm as ShaderMaterial
				return
	for gitem in _sub_grass_mmis:
		var gmmi := gitem.get("mmi") as MultiMeshInstance3D
		if gmmi != null and is_instance_valid(gmmi):
			var mat: Material = gmmi.material_override if gmmi.material_override != null else (gmmi.multimesh.mesh.surface_get_material(0) if gmmi.multimesh and gmmi.multimesh.mesh else null)
			if mat is ShaderMaterial:
				_grass_material = mat as ShaderMaterial
				return
	var parent := get_parent()
	if parent != null:
		var fb := parent.get_node_or_null("FoliageBatches")
		if fb != null:
			for ch in fb.get_children():
				if ch is MultiMeshInstance3D and ch.name.begins_with("MacroGrass_"):
					var mmi := ch as MultiMeshInstance3D
					var mat: Material = mmi.material_override if mmi.material_override != null else (mmi.multimesh.mesh.surface_get_material(0) if mmi.multimesh and mmi.multimesh.mesh else null)
					if mat is ShaderMaterial:
						_grass_material = mat as ShaderMaterial
						return


func _resolve_leaves_material() -> void:
	if _leaves_material != null and is_instance_valid(_leaves_material):
		return
	if _clipmap_leaves == null or not is_instance_valid(_clipmap_leaves):
		var parent := get_parent()
		if parent != null:
			_clipmap_leaves = parent.get_node_or_null("ClipmapLeaves")
	if _clipmap_leaves != null and is_instance_valid(_clipmap_leaves) and _clipmap_leaves.has_method("get_leaves_material"):
		var lm := _clipmap_leaves.call("get_leaves_material") as Material
		if lm is ShaderMaterial:
			_leaves_material = lm as ShaderMaterial


func get_target_grass_shader() -> Shader:
	if render_pipeline == RenderPipeline.TRIXEL:
		return GRASS_TRIXEL_SHADED_SHADER if grass_shaded_enabled else GRASS_TRIXEL_UNSHADED_SHADER
	return GRASS_SHADED_SHADER if grass_shaded_enabled else GRASS_UNSHADED_SHADER


func get_target_leaves_shader() -> Shader:
	return LEAVES_TRIXEL_SHADER if render_pipeline == RenderPipeline.TRIXEL else LEAVES_CLASSIC_SHADER


func get_target_pbr_atlas() -> Texture2D:
	if render_pipeline == RenderPipeline.TRIXEL:
		return TRIXEL_ATLAS
	var use_mobile_atlas: bool = (pbr_atlas_mode == 1) or effects_profile_fast
	return PBR_ATLAS_MOBILE if use_mobile_atlas else PBR_ATLAS_FULL


func get_target_grass_pbr_texture() -> Texture2D:
	if render_pipeline == RenderPipeline.TRIXEL:
		return TRIXEL_GRASS
	var use_mobile_atlas: bool = (pbr_atlas_mode == 1) or effects_profile_fast
	return SWAYING_GRASS_MOBILE if use_mobile_atlas else SWAYING_GRASS_FULL


func _sync_pbr_atlas_tier() -> void:
	var atlas_tex: Texture2D = get_target_pbr_atlas()
	var sway_tex: Texture2D = get_target_grass_pbr_texture()
	RenderingServer.global_shader_parameter_set("global_models_normal_height", atlas_tex)
	RenderingServer.global_shader_parameter_set("global_terrain_normal_height", atlas_tex)
	RenderingServer.global_shader_parameter_set("global_swaying_grass_pbr", sway_tex)


func _apply_effects_state() -> void:
	_resolve_terrain_material()
	_resolve_grass_material()
	_resolve_leaves_material()
	_sync_pbr_atlas_tier()

	# Effect #7: 1-Tap Enhanced AO, Roughness & Normal Mapping
	var normal_on: bool = (fx_override_normal_mapping == 1) if fx_override_normal_mapping != -1 else (render_pipeline == RenderPipeline.TRIXEL or (not effects_profile_fast and graphics_preset != GraphicsPreset.POTATO and pbr_atlas_mode != 2))
	_active_normal_mapping = 1.0 if normal_on else 0.0
	RenderingServer.global_shader_parameter_set("global_normal_mapping_active", _active_normal_mapping)

	# Effect #4: Dirt Grain Detail Noise (tr_n2 secondary noise fetch)
	var dirt_on: bool = (fx_override_dirt_grain == 1) if fx_override_dirt_grain != -1 else (not effects_profile_fast)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("dirt_grain_contrast", 0.42 if dirt_on else 0.0)

	# Effect #10: Cloud Shadowing (softened in Fast mode to 0.40)
	var cloud_val: float = 0.62 if not effects_profile_fast else 0.40
	if fx_override_cloud_shadows == 0:
		cloud_val = 0.0
	elif fx_override_cloud_shadows == 1:
		cloud_val = 0.62
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("cloud_shadow_strength", cloud_val)
	if _grass_material != null:
		_grass_material.set_shader_parameter("cloud_shadow_strength", cloud_val)
		var target_gs: Shader = get_target_grass_shader()
		if _grass_material.shader != target_gs:
			_grass_material.shader = target_gs

	# Effect #3: Slope-Based Material Transition (steep crags)
	var stone_on: bool = (fx_override_stone_slope != 0)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("stone_slope_threshold", 0.74 if stone_on else 1.05)

	# Effect #5: Ambient Occlusion (AO)
	# Effect #5 & #6: Ambient Occlusion (Dynamic clipmap AO vs Old Baked AO)
	var ao_val: float = (0.92 * ao_strength_scale) if fx_override_ao != 0 else 0.0
	var dyn_ao_val: float = 1.0 if (dynamic_ao_enabled and fx_override_ao != 0) else 0.0
	RenderingServer.global_shader_parameter_set("global_dyn_ao_active", dyn_ao_val)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("ao_strength", ao_val)

	# Effect #8 & #9: Volumetric Fog & Mist Patchiness
	var mist_val: float = 0.50 if fx_override_fog != 0 else 0.0
	var mist_patch: float = 0.40 if (fx_override_mist != 0 and not effects_profile_fast) else 0.0
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("mist_strength", mist_val)
		_terrain_material.set_shader_parameter("mist_patchiness", mist_patch)
	if _grass_material != null:
		_grass_material.set_shader_parameter("mist_strength", mist_val)
		_grass_material.set_shader_parameter("mist_patchiness", mist_patch)
	if _leaves_material != null:
		var target_ls: Shader = get_target_leaves_shader()
		if _leaves_material.shader != target_ls:
			_leaves_material.shader = target_ls
		_leaves_material.set_shader_parameter("cloud_shadow_strength", cloud_val)
		_leaves_material.set_shader_parameter("mist_strength", mist_val)
		_leaves_material.set_shader_parameter("mist_patchiness", mist_patch)
	if _clipmap_leaves != null and is_instance_valid(_clipmap_leaves) and _clipmap_leaves.has_method("set_leaves_enabled"):
		_clipmap_leaves.call("set_leaves_enabled", leaves_3d_enabled)
	_sync_tmu_opt_global()

	# Effect #14 & #19: Dynamic GI Light Clipmap & Flashlight GI
	var dlm_node := get_node_or_null("../DynamicLightMap")
	if dlm_node != null and dlm_node.has_method("set_dyn_mode") and dlm_node.has_method("get_dyn_mode"):
		if int(dlm_node.call("get_dyn_mode")) != dyn_light_mode:
			dlm_node.call("set_dyn_mode", dyn_light_mode)
	if fx_override_dyn_light != -1:
		RenderingServer.global_shader_parameter_set("global_dyn_light_active", 1.0 if fx_override_dyn_light == 1 else 0.0)

	# Effect #18: Spherical Harmonics
	if fx_override_sh == 0:
		RenderingServer.global_shader_parameter_set("global_sh_dir", Vector4(0, 1, 0, 0))

	# Effect #25: Wind Sway
	if fx_override_wind == 0:
		RenderingServer.global_shader_parameter_set("global_wind", Vector4(0, 0, 0, 0))

	# Effect #1: Layered Material Blending (Always active core)
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("dirt_path_strength", 1.0)
		_terrain_material.set_shader_parameter("verge_wear_strength", 0.78)

	# Effect #30: Color Saturation Control
	if _terrain_material != null:
		_terrain_material.set_shader_parameter("saturation_day", 1.45)
		_terrain_material.set_shader_parameter("saturation_night", 0.6)
	if _grass_material != null:
		_grass_material.set_shader_parameter("saturation_day", 1.15)
		_grass_material.set_shader_parameter("saturation_night", 0.6)


func get_effects_status() -> Array[Dictionary]:
	_resolve_terrain_material()
	_resolve_grass_material()
	var normal_on: bool = (fx_override_normal_mapping == 1) if fx_override_normal_mapping != -1 else (render_pipeline == RenderPipeline.TRIXEL or (not effects_profile_fast and graphics_preset != GraphicsPreset.POTATO and pbr_atlas_mode != 2))
	var dirt_on: bool = (fx_override_dirt_grain == 1) if fx_override_dirt_grain != -1 else (not effects_profile_fast)
	var rtx_active: bool = (weather_manager == null or weather_manager.rtx_features_enabled) and not effects_profile_fast and graphics_preset != GraphicsPreset.POTATO
	var cloud_on: bool = fx_override_cloud_shadows != 0
	var mist_on: bool = fx_override_fog != 0
	var stone_on: bool = fx_override_stone_slope != 0
	var ao_on: bool = fx_override_ao != 0
	var sh_on: bool = fx_override_sh != 0
	var dynlight_on: bool = fx_override_dyn_light != 0
	var wind_on: bool = fx_override_wind != 0
	var dither_on: bool = fx_override_dither != 0
	var wet_active: bool = _last_wet_terrain_active or (weather_manager != null and weather_manager.wetness > 0.01)

	var list: Array[Dictionary] = [
		{"id": 1, "name": "Layered Material Blending", "group": "I. Terrain Materiality", "tier": "core", "state": "ACTIVE", "note": "Grass / dirt path / soil blending"},
		{"id": 2, "name": "Wear & Tear Simulation", "group": "I. Terrain Materiality", "tier": "core", "state": "ACTIVE", "note": "Dynamic trail verges via world_map"},
		{"id": 3, "name": "Slope Material Transition", "group": "I. Terrain Materiality", "tier": "core", "state": ("ACTIVE" if stone_on else "DISABLED"), "note": "Procedural rock crags on steep slopes"},
		{"id": 4, "name": "Dirt Grain Detail Noise", "group": "I. Terrain Materiality", "tier": "luxury", "state": ("ACTIVE" if dirt_on else "DISABLED"), "note": ("Dual-freq noise" if dirt_on else "Saves 1 texture read/px")},
		{"id": 5, "name": "Ambient Occlusion (AO)", "group": "I. Terrain Materiality", "tier": "core", "state": ("ACTIVE" if ao_on else "DISABLED"), "note": "Crevice ground shadows via wm.a"},
		{"id": 6, "name": "Contact Shadowing", "group": "I. Terrain Materiality", "tier": "luxury", "state": ("ACTIVE" if rtx_active else "DISABLED"), "note": ("Crisp contact core under props" if rtx_active else "Bypassed in Fast profile")},
		{"id": 7, "name": "2-Step Contact Parallax & Normals", "group": "I. Terrain Materiality", "tier": "luxury", "state": ("ACTIVE" if normal_on else "DISABLED"), "note": ("Active relief normals" if normal_on else "Saves 2 texture reads & raymath/px")},

		{"id": 8, "name": "Volumetric Fog / Mist", "group": "II. Atmosphere & Sky", "tier": "core", "state": ("ACTIVE" if mist_on else "DISABLED"), "note": "Atmospheric depth & distance culling"},
		{"id": 9, "name": "Procedural Mist Patchiness", "group": "II. Atmosphere & Sky", "tier": "luxury", "state": ("ACTIVE" if not effects_profile_fast and mist_on else "TUNED"), "note": "Natural mist patches (vertex varying)"},
		{"id": 10, "name": "Cloud Shadowing", "group": "II. Atmosphere & Sky", "tier": "core", "state": ("ACTIVE" if not effects_profile_fast and cloud_on else ("TUNED" if cloud_on else "DISABLED")), "note": ("0.62 coverage" if not effects_profile_fast else "0.40 softened")},
		{"id": 11, "name": "Aerial Perspective", "group": "II. Atmosphere & Sky", "tier": "core", "state": "ACTIVE", "note": "Rayleigh sky-blue scattering on shadows"},
		{"id": 12, "name": "GI Sky/Ground Bounce", "group": "II. Atmosphere & Sky", "tier": "core", "state": "ACTIVE", "note": "Two-hemisphere ambient fill lighting"},
		{"id": 13, "name": "Baked GI Integration", "group": "II. Atmosphere & Sky", "tier": "luxury", "state": ("ACTIVE" if rtx_active else "DISABLED"), "note": ("256x256 lightmap texture" if rtx_active else "Saves 1 texture read/px (Lite Shader)")},
		{"id": 14, "name": "Dynamic GI Integration", "group": "II. Atmosphere & Sky", "tier": "core", "state": ("ACTIVE" if dynlight_on else "DISABLED"), "note": "32x32m moving player light clipmap"},

		{"id": 15, "name": "Sun Glint / Specular", "group": "III. Lighting & Reflections", "tier": "core", "state": "ACTIVE", "note": "Grazing solar reflections and sheen"},
		{"id": 16, "name": "Sky Reflection", "group": "III. Lighting & Reflections", "tier": "core", "state": "ACTIVE", "note": "Sky & cloud reflections in wetness"},
		{"id": 17, "name": "Baked Reflection Integration", "group": "III. Lighting & Reflections", "tier": "luxury", "state": ("ACTIVE" if rtx_active else "DISABLED"), "note": ("512x512 reflection map" if rtx_active else "Saves 1 texture read/px (Lite Shader)")},
		{"id": 18, "name": "Spherical Harmonics Lighting", "group": "III. Lighting & Reflections", "tier": "core", "state": ("ACTIVE" if sh_on else "DISABLED"), "note": "Zero-texture 3-MAD L1 ambient field"},
		{"id": 19, "name": "Flashlight GI Simulation", "group": "III. Lighting & Reflections", "tier": "core", "state": ("ACTIVE" if dynlight_on else "DISABLED"), "note": "Real-time indirect flashlight bounce"},

		{"id": 20, "name": "Wet Surface Darkening", "group": "IV. Wetness & Puddles", "tier": "core", "state": ("ACTIVE" if wet_active else "IDLE"), "note": "Soil moisture soaking during rain"},
		{"id": 21, "name": "Thin-Film Sheen", "group": "IV. Wetness & Puddles", "tier": "luxury", "state": ("ACTIVE" if (wet_active and not effects_profile_fast) else "IDLE"), "note": "Continuous damp sheen on slopes"},
		{"id": 22, "name": "Puddle Basin Detection", "group": "IV. Wetness & Puddles", "tier": "core", "state": ("ACTIVE" if wet_active else "IDLE"), "note": "Flat terrain water accumulation"},
		{"id": 23, "name": "Dynamic Puddle Ripples", "group": "IV. Wetness & Puddles", "tier": "luxury", "state": ("ACTIVE" if (wet_active and not effects_profile_fast) else "DISABLED"), "note": ("Raindrop ripple rings in basins" if not effects_profile_fast else "Saves hash & sqrt per pixel")},
		{"id": 24, "name": "Fresnel Effect (Water)", "group": "IV. Wetness & Puddles", "tier": "core", "state": ("ACTIVE" if wet_active else "IDLE"), "note": "Viewing-angle water reflectivity"},

		{"id": 25, "name": "Wind Simulation & Sway", "group": "V. Dynamic & Engine", "tier": "core", "state": ("ACTIVE" if wind_on else "DISABLED"), "note": "Cohesive traveling-wave foliage sway"},
		{"id": 26, "name": "Time-Based Animation", "group": "V. Dynamic & Engine", "tier": "core", "state": ("ACTIVE" if not is_paused else "PAUSED"), "note": "Dynamic environmental movement"},
		{"id": 27, "name": "Vertex Pre-Warping", "group": "V. Dynamic & Engine", "tier": "core", "state": "ACTIVE", "note": "Transcendental ALU offload to vertex"},
		{"id": 28, "name": "Material State Switching", "group": "V. Dynamic & Engine", "tier": "core", "state": "ACTIVE", "note": "Dry vs Wet register-free shader swaps"},
		{"id": 29, "name": "Light Attenuation", "group": "V. Dynamic & Engine", "tier": "core", "state": "ACTIVE", "note": "Distance-squared light falloff"},
		{"id": 30, "name": "Color Saturation Control", "group": "V. Dynamic & Engine", "tier": "core", "state": "ACTIVE", "note": "Perceptual day vs night grading"},
		{"id": 31, "name": "Dithering Anti-Aliasing", "group": "V. Dynamic & Engine", "tier": "core", "state": ("ACTIVE" if dither_on else "DISABLED"), "note": "Interleaved gradient noise anti-banding"}
	]
	return list


func get_effects_status_text() -> String:
	var prof_name: String = "FAST (Optimized)" if effects_profile_fast else "FULL (AAA Engine)"
	var prof_color: String = "#88e898" if effects_profile_fast else "#ffd76a"
	var out: PackedStringArray = PackedStringArray()
	out.append("[b][color=%s]=== Active Effects Profile: %s ===[/color][/b]" % [prof_color, prof_name])
	out.append("[color=#a0a8b4]31 Shaders Effects Suite: 10 Core (Always Preserved) | 21 Luxury/Engine[/color]")

	var status_list := get_effects_status()
	var current_grp := ""
	for item in status_list:
		var grp: String = item.get("group", "")
		if grp != current_grp:
			current_grp = grp
			out.append("[b][color=#87ceeb]--- %s ---[/color][/b]" % current_grp)
		var id: int = int(item.get("id", 0))
		var name: String = str(item.get("name", ""))
		var tier: String = str(item.get("tier", "core")).to_upper()
		var state: String = str(item.get("state", "ACTIVE")).to_upper()
		var note: String = str(item.get("note", ""))
		var state_col: String = "#88e898" if state == "ACTIVE" else ("#ffb86c" if state in ["TUNED", "IDLE", "PAUSED"] else "#ff6b6b")
		var tier_tag: String = "[CORE]" if tier == "CORE" else "[LUXURY]"
		out.append("#%2d %-32s %-8s [color=%s]%-8s[/color] %s" % [id, name, tier_tag, state_col, state, note])
	return "\n".join(out)


func _resolve_terrain_material() -> void:
	if _terrain_material != null and is_instance_valid(_terrain_material):
		return
	var parent := get_parent()
	if parent == null:
		return
	var tr := parent.get_node_or_null("terrain12x12") as Node3D
	if tr == null:
		return
	var batches := tr.get_node_or_null("TerrainVisualBatches")
	if batches != null:
		for ch in batches.get_children():
			if ch is MeshInstance3D and ch.material_override is ShaderMaterial:
				_terrain_material = ch.material_override as ShaderMaterial
				return
	for ch in tr.get_children():
		if ch is MeshInstance3D and ch.material_override is ShaderMaterial:
			_terrain_material = ch.material_override as ShaderMaterial
			return


func get_target_terrain_shader(wet_active: bool = false) -> Shader:
	if render_pipeline == RenderPipeline.TRIXEL:
		return TERRAIN_TRIXEL_WET_SHADER if wet_active else TERRAIN_TRIXEL_DRY_SHADER
	var rtx_on: bool = weather_manager == null or weather_manager.rtx_features_enabled
	var is_potato: bool = graphics_preset == GraphicsPreset.POTATO or not rtx_on or effects_profile_fast
	if is_potato:
		return TERRAIN_LITE_WET_SHADER if wet_active else TERRAIN_LITE_DRY_SHADER
	else:
		return TERRAIN_MAX_WET_SHADER if wet_active else TERRAIN_MAX_DRY_SHADER


func sync_terrain_shader(wet_active: Variant = null) -> void:
	if wet_active != null:
		_last_wet_terrain_active = bool(wet_active)
	if _terrain_material == null or not is_instance_valid(_terrain_material):
		_resolve_terrain_material()
	if _terrain_material == null:
		return
	var target := get_target_terrain_shader(_last_wet_terrain_active)
	if _terrain_material.shader != target:
		_terrain_material.shader = target


var collectable_highlight_mode: int = 6
var _collectable_outline_nodes: Array[Node3D] = []
var _collectable_outline_mat: StandardMaterial3D = null


func get_collectable_highlight_mode() -> int:
	return collectable_highlight_mode


func get_collectable_highlight_label() -> String:
	var idx := clampi(collectable_highlight_mode, 0, HIGHLIGHT_MODE_NAMES.size() - 1)
	return "[%d] %s" % [idx, HIGHLIGHT_MODE_NAMES[idx]]


func cycle_collectable_highlight_mode() -> String:
	return set_collectable_highlight_mode((collectable_highlight_mode + 1) % HIGHLIGHT_MODE_NAMES.size())


func _is_ink_mode(_mode: int = -1) -> bool:
	return true


func set_collectable_highlight_mode(mode: int = 0) -> String:
	collectable_highlight_mode = 0
	var col_mat := load(COLLECTABLE_MAT_PATH) as ShaderMaterial
	if col_mat != null:
		register_unified_material(col_mat)
		col_mat.set_shader_parameter("highlight_mode", 5) # Fast Pulse
	var om := _get_or_create_outline_material()
	om.albedo_color = Color(0.055, 0.045, 0.04, 1.0) # Black Ink
	if _collectable_outline_nodes.is_empty() and get_parent() != null:
		_setup_collectable_outlines(get_parent())
	for node in _collectable_outline_nodes:
		if node != null and is_instance_valid(node):
			node.visible = true
	return get_collectable_highlight_label()


func _get_or_create_outline_material() -> StandardMaterial3D:
	if _collectable_outline_mat != null:
		return _collectable_outline_mat
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.cull_mode = BaseMaterial3D.CULL_FRONT
	om.albedo_color = Color(0.055, 0.045, 0.04, 1.0)
	om.grow = true
	om.grow_amount = 0.022
	om.disable_receive_shadows = true
	_collectable_outline_mat = om
	return om


func register_collectable_outline(target_node: Node) -> void:
	if target_node == null:
		return
	var pmesh := target_node as MeshInstance3D
	if pmesh == null:
		pmesh = target_node.get_node_or_null("MeshInstance3D") as MeshInstance3D
	if pmesh == null or pmesh.mesh == null:
		return
	var mat := _get_or_create_outline_material()
	var out_mesh := pmesh.get_node_or_null("OutlineMesh") as MeshInstance3D
	if out_mesh == null:
		out_mesh = MeshInstance3D.new()
		out_mesh.name = "OutlineMesh"
		out_mesh.mesh = pmesh.mesh
		out_mesh.material_override = mat
		out_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out_mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		out_mesh.visibility_range_end = 3.5
		out_mesh.visibility_range_end_margin = 0.5
		out_mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		pmesh.add_child(out_mesh)
	out_mesh.visible = _is_ink_mode()
	if not _collectable_outline_nodes.has(out_mesh):
		_collectable_outline_nodes.append(out_mesh)


func unregister_collectable_outline(target_node: Node) -> void:
	if target_node == null:
		return
	var pmesh := target_node as MeshInstance3D
	if pmesh == null:
		pmesh = target_node.get_node_or_null("MeshInstance3D") as MeshInstance3D
	if pmesh != null:
		var out_mesh := pmesh.get_node_or_null("OutlineMesh") as Node3D
		if out_mesh != null:
			_collectable_outline_nodes.erase(out_mesh)
			out_mesh.queue_free()
	var cleaned: Array[Node3D] = []
	for n in _collectable_outline_nodes:
		if n != null and is_instance_valid(n):
			cleaned.append(n)
	_collectable_outline_nodes = cleaned


func _setup_collectable_outlines(parent_node: Node) -> void:
	if parent_node == null:
		return
	for pickup_name in ["HarvestPolePickup", "BucketPickup"]:
		var pnode := parent_node.find_child(pickup_name, true, false)
		if pnode != null:
			register_collectable_outline(pnode)
		if pnode != null:
			register_collectable_outline(pnode)
	if is_inside_tree() and get_tree() != null:
		for wp in get_tree().get_nodes_in_group("world_pickup"):
			if wp != null and is_instance_valid(wp):
				register_collectable_outline(wp)


func _scan_and_register_unified_materials(node: Node) -> void:
	if node == null:
		return
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if gi.material_override != null:
			register_unified_material(gi.material_override)
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var surf_mat: Material = mi.mesh.surface_get_material(s)
					register_unified_material(surf_mat)
		elif node is MultiMeshInstance3D:
			var mmi := node as MultiMeshInstance3D
			if mmi.multimesh != null and mmi.multimesh.mesh != null:
				for s in mmi.multimesh.mesh.get_surface_count():
					var surf_mat: Material = mmi.multimesh.mesh.surface_get_material(s)
					register_unified_material(surf_mat)
	for child in node.get_children():
		_scan_and_register_unified_materials(child)


func compute_fog_at(world_pos: Vector3, cam_pos: Vector3) -> Color:
	var rel := world_pos - cam_pos
	var dist := rel.length()
	var fend := maxf(_last_g_fog.a if _last_g_fog.a > 0.0 else _s_fog_end, 1.0)
	var night := clampf(current_night_factor, 0.0, 1.0)
	var wet := clampf(weather_manager.wetness, 0.0, 1.0) if weather_manager != null else 0.0
	var overcast := clampf(weather_manager.overcast, 0.0, 1.0) if weather_manager != null else 0.0
	var flash := maxf(weather_manager.lightning_flash, 0.0) if weather_manager != null else 0.0
	var rtx := 1.0 if (weather_manager == null or weather_manager.rtx_features_enabled) else 0.0

	var mist_near := smoothstep(4.5, 22.0, dist)
	var f := smoothstep(fend * 0.38, fend, dist)
	var fa := 0.0
	if f > 0.0005 or mist_near > 0.0005:
		var height_factor := smoothstep(0.0, 1.0, clampf((2.0 - world_pos.y) / 3.0, 0.0, 1.0))
		var patch := sin(world_pos.x * 0.12) * cos(world_pos.z * 0.12) * 0.5 + 0.5
		var mist_boost := 1.0 + wet * 0.35
		var strength := 0.5 * mist_boost * lerpf(0.6, 1.4, patch)
		var mist := height_factor * strength * lerpf(0.18, 0.85, maxf(night, overcast * 0.45)) * mist_near
		fa = 1.0 - (1.0 - f) * (1.0 - clampf(mist, 0.0, 1.0))

	var base_fog := Color(_last_g_fog.r, _last_g_fog.g, _last_g_fog.b) if _last_g_fog.r >= 0.0 else _to_global(_s_hor)
	var top_fog := Color(_last_g_top.r, _last_g_top.g, _last_g_top.b) if _last_g_top.r >= 0.0 else _to_global(_s_top)
	var view_dir_w := (rel / dist) if dist > 0.0001 else Vector3(0.0, 0.0, -1.0)
	var c := clampf(view_dir_w.y, 0.0, 1.0) * 0.6366
	var omc := clampf(1.0 - c, 0.0001, 1.0)
	var exp_k := maxf(_last_g_top.a if _last_g_top.a > 0.0 else SKY_GRADIENT_EXPONENT, 1.0)
	var pw := pow(omc, exp_k)
	var fc := base_fog.lerp(top_fog, 1.0 - pw)
	if fa > 0.002:
		var sun_dir := Vector3(_last_g_sun.x, _last_g_sun.y, _last_g_sun.z) if _last_g_sun.w >= 0.0 else _sun_dir_w
		var sl2 := sun_dir.length_squared()
		sun_dir = (sun_dir / sqrt(sl2)) if sl2 > 0.01 else Vector3(0.4, 0.8, 0.4)
		var sun_glow := clampf(_last_g_sun.w, 0.0, 1.0) if _last_g_sun.w >= 0.0 else 0.0
		var ss1 := maxf(view_dir_w.dot(sun_dir), 0.0)
		var ss2 := ss1 * ss1
		var sun_shaft := clampf((ss2 * ss2 * ss1 * 0.44 + ss2 * 0.14) * sun_glow * rtx, 0.0, 0.65)
		fc = fc.lerp(Color(1.0, 0.86, 0.60), sun_shaft)
		fc = Color(fc.r + 0.55 * flash * 0.35, fc.g + 0.68 * flash * 0.35, fc.b + 0.92 * flash * 0.35, 1.0)
	if globals_srgb_to_linear:
		fc = Color(maxf(fc.r, 0.0), maxf(fc.g, 0.0), maxf(fc.b, 0.0)).linear_to_srgb()
	return Color(clampf(fc.r, 0.0, 1.0), clampf(fc.g, 0.0, 1.0), clampf(fc.b, 0.0, 1.0), clampf(fa, 0.0, 1.0))


func _batch_terrain_quadrants(parent_node: Node) -> void:
	var terrain_root := parent_node.get_node_or_null("terrain12x12") as Node3D
	if terrain_root == null:
		return

	# Ensure LandmarkNavigation (and all landmark signs/colliders) are preserved
	# by moving out of Chunk_0_0 to parent_node before clearing chunk visual meshes.
	var lnav := terrain_root.find_child("LandmarkNavigation", true, false) as Node3D
	if lnav != null and lnav.get_parent() != parent_node:
		lnav.reparent(parent_node, true)

	var chunks: Array[MeshInstance3D] = []
	_gather_named_meshes(terrain_root, "Chunk_", chunks)
	if chunks.size() <= 4:
		return

	var grid_n := clampi(terrain_batch_grid_size, 2, 6)
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	var shared_mat: Material = null
	var root_inv := terrain_root.global_transform.affine_inverse()
	var valid_chunks: Array[Dictionary] = []

	for ch in chunks:
		if ch.mesh == null or ch.mesh.get_surface_count() == 0:
			continue
		if shared_mat == null:
			shared_mat = ch.material_override if ch.material_override != null else ch.mesh.surface_get_material(0)
			if shared_mat is ShaderMaterial:
				_terrain_material = shared_mat as ShaderMaterial
				sync_terrain_shader()
		var rel_xf: Transform3D = root_inv * ch.global_transform
		var local_aabb := ch.get_aabb()
		if local_aabb.size.length_squared() < 0.0001 and ch.mesh != null:
			local_aabb = ch.mesh.get_aabb()
		var rel_aabb: AABB = rel_xf * local_aabb
		var cpos: Vector3 = rel_aabb.get_center()
		min_x = minf(min_x, cpos.x)
		max_x = maxf(max_x, cpos.x)
		min_z = minf(min_z, cpos.z)
		max_z = maxf(max_z, cpos.z)
		valid_chunks.append({
			"ch": ch,
			"rel_xf": rel_xf,
			"rel_aabb": rel_aabb,
			"cpos": cpos,
		})

	if valid_chunks.is_empty() or not is_finite(min_x):
		return

	var span_x := maxf(max_x - min_x, 1.0)
	var span_z := maxf(max_z - min_z, 1.0)
	var buckets: Dictionary = {} # "bx_bz" -> {"bx", "bz", "items", "box"}

	for entry in valid_chunks:
		var cpos: Vector3 = entry["cpos"]
		var rel_aabb: AABB = entry["rel_aabb"]
		var bx: int = clampi(floori(((cpos.x - min_x) / span_x) * float(grid_n)), 0, grid_n - 1)
		var bz: int = clampi(floori(((cpos.z - min_z) / span_z) * float(grid_n)), 0, grid_n - 1)

		var bkey := "%d_%d" % [bx, bz]
		if not buckets.has(bkey):
			buckets[bkey] = {
				"bx": bx,
				"bz": bz,
				"items": [entry],
				"box": rel_aabb,
			}
		else:
			var b: Dictionary = buckets[bkey]
			(b["items"] as Array).append(entry)
			b["box"] = (b["box"] as AABB).merge(rel_aabb)

	var batch_holder := Node3D.new()
	batch_holder.name = "TerrainVisualBatches"
	terrain_root.add_child(batch_holder)

	for b in buckets.values():
		var items: Array = b["items"]
		if items.is_empty():
			continue
		var box: AABB = b["box"]
		var origin := box.get_center()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var built := false
		for entry in items:
			var ch := entry["ch"] as MeshInstance3D
			var rel_xf: Transform3D = entry["rel_xf"]
			var local_xf := Transform3D(rel_xf.basis, rel_xf.origin - origin)
			if _append_mesh_to_st(ch.mesh, local_xf, st, false, false, false):
				built = true
			ch.mesh = null
		if not built:
			continue
		st.index()
		var bmi := MeshInstance3D.new()
		bmi.name = "TerrainBatch_%d_%d" % [int(b["bx"]), int(b["bz"])]
		bmi.position = origin
		bmi.mesh = st.commit()
		bmi.material_override = shared_mat
		bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		bmi.custom_aabb = AABB(box.position - origin, box.size)
		bmi.visibility_range_end = 0.0
		bmi.visibility_range_end_margin = 0.0
		bmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		batch_holder.add_child(bmi)


func _spawn_bird_flocks(parent_node: Node) -> void:
	if parent_node.get_node_or_null("BirdFlock") != null:
		return
	var bird_scene: Script = load("res://script/world/bird_flock.gd") as Script
	var bird_shader: Shader = load("res://shaders/birds.gdshader") as Shader
	if bird_scene == null or bird_shader == null:
		return
	var sm := ShaderMaterial.new()
	sm.shader = bird_shader
	var bf: MultiMeshInstance3D = bird_scene.new() as MultiMeshInstance3D
	bf.name = "BirdFlock"
	bf.material_override = sm
	bf.position = Vector3(0.0, 0.0, 0.0)
	parent_node.add_child(bf)


func _batch_water_surface(parent_node: Node) -> void:
	var ws := parent_node.get_node_or_null("WaterSurface") as Node3D
	if ws == null:
		return
	if ws.has_method("_collect_existing_water_aabbs"):
		ws.call("_collect_existing_water_aabbs")

	var tiles: Array[MeshInstance3D] = []
	var water_mat: Material = ws.get("water_material") as Material
	for child in ws.get_children():
		if child is MeshInstance3D and child.name.begins_with("Water_") and (child as MeshInstance3D).mesh != null:
			var mi := child as MeshInstance3D
			tiles.append(mi)
			if water_mat == null:
				water_mat = mi.material_override if mi.material_override != null else mi.mesh.surface_get_material(0)
	if tiles.is_empty():
		return

	const WATER_CELL := 200.0
	var ws_inv := ws.global_transform.affine_inverse()
	var buckets: Dictionary = {} # "wx_wz" -> {"wx", "wz", "items", "box"}
	for mi in tiles:
		var rel_xf := ws_inv * mi.global_transform
		var local_aabb := mi.get_aabb()
		if local_aabb.size.length_squared() < 0.0001 and mi.mesh != null:
			local_aabb = mi.mesh.get_aabb()
		var rel_aabb: AABB = rel_xf * local_aabb
		var cpos := rel_aabb.get_center()
		var wx := floori(cpos.x / WATER_CELL)
		var wz := floori(cpos.z / WATER_CELL)
		var wkey := "%d_%d" % [wx, wz]
		var entry := {"mi": mi, "rel_xf": rel_xf}
		if not buckets.has(wkey):
			buckets[wkey] = {
				"wx": wx,
				"wz": wz,
				"items": [entry],
				"box": rel_aabb,
			}
		else:
			var b: Dictionary = buckets[wkey]
			(b["items"] as Array).append(entry)
			b["box"] = (b["box"] as AABB).merge(rel_aabb)

	for b in buckets.values():
		var items: Array = b["items"]
		if items.is_empty():
			continue
		var box: AABB = b["box"]
		var origin := box.get_center()
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var built := false
		for entry in items:
			var mi := entry["mi"] as MeshInstance3D
			var rel_xf: Transform3D = entry["rel_xf"]
			var local_xf := Transform3D(rel_xf.basis, rel_xf.origin - origin)
			if _append_mesh_to_st(mi.mesh, local_xf, st, true, true, false):
				built = true
			mi.layers = 0
		if not built:
			continue
		st.index()
		var wbatch := MeshInstance3D.new()
		wbatch.name = "WaterBatch_%d_%d" % [int(b["wx"]), int(b["wz"])]
		wbatch.position = origin
		wbatch.mesh = st.commit()
		wbatch.material_override = water_mat
		wbatch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wbatch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		wbatch.visibility_range_end = 0.0
		ws.add_child(wbatch)


func _mm_buf_stride(mm: MultiMesh, buf: PackedFloat32Array) -> int:
	if mm == null or mm.instance_count <= 0 or buf.is_empty():
		return 0
	if mm.transform_format != MultiMesh.TRANSFORM_3D:
		return 0
	var expected: int = 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
	if buf.size() >= mm.instance_count * expected:
		return expected
	return 0


func _mm_read_transform(mm: MultiMesh, buf: PackedFloat32Array, stride: int, idx: int) -> Transform3D:
	if stride >= 12:
		var o: int = idx * stride
		if o + 11 < buf.size():
			return Transform3D(
				Basis(
					Vector3(buf[o], buf[o + 4], buf[o + 8]),
					Vector3(buf[o + 1], buf[o + 5], buf[o + 9]),
					Vector3(buf[o + 2], buf[o + 6], buf[o + 10])
				),
				Vector3(buf[o + 3], buf[o + 7], buf[o + 11])
			)
	return mm.get_instance_transform(idx)


func _ensure_clipmap_snow(parent_node: Node) -> void:
	if parent_node == null:
		return
	var cs := parent_node.get_node_or_null("ClipmapSnow")
	if cs == null:
		var cs_script := load("res://script/world/clipmap_snow.gd") as Script
		if cs_script != null:
			cs = cs_script.new()
			cs.name = "ClipmapSnow"
			parent_node.add_child(cs)
	if cs != null and cs.has_method("setup"):
		var hn := parent_node.get_node_or_null("House") as Node3D
		var fn := parent_node.get_node_or_null("Campfire") as Node3D
		cs.call("setup", _terrain_material, hn, fn)


func _ensure_clipmap_grass(parent_node: Node) -> void:
	if parent_node == null:
		return
	var cg := parent_node.get_node_or_null("ClipmapGrass")
	if cg == null:
		var cg_script := load("res://script/world/clipmap_grass.gd") as Script
		if cg_script != null:
			cg = cg_script.new()
			cg.name = "ClipmapGrass"
			parent_node.add_child(cg)
	if cg != null and cg.has_method("get_grass_material"):
		var gm := cg.call("get_grass_material") as Material
		if gm is ShaderMaterial:
			_grass_material = gm as ShaderMaterial


func _ensure_clipmap_leaves(parent_node: Node) -> void:
	if parent_node == null:
		return
	var cl := parent_node.get_node_or_null("ClipmapLeaves")
	if cl == null:
		var cl_script := load("res://script/world/clipmap_leaves.gd") as Script
		if cl_script != null:
			cl = cl_script.new()
			cl.name = "ClipmapLeaves"
			parent_node.add_child(cl)
	_clipmap_leaves = cl
	if cl != null:
		if cl.has_method("rebuild_from_world"):
			cl.call("rebuild_from_world", parent_node, _sub_tree_mmis)
		if cl.has_method("get_leaves_material"):
			var lm := cl.call("get_leaves_material") as Material
			if lm is ShaderMaterial:
				_leaves_material = lm as ShaderMaterial
				var target_ls: Shader = get_target_leaves_shader()
				if _leaves_material.shader != target_ls:
					_leaves_material.shader = target_ls
		if cl.has_method("set_leaves_enabled"):
			cl.call("set_leaves_enabled", leaves_3d_enabled)


func _split_foliage_batches(parent_node: Node) -> void:
	# Hide flat summer flower mats under snowy taiga terrain
	var terrain_root := parent_node.get_node_or_null("terrain12x12") as Node3D
	if terrain_root != null:
		for chunk in terrain_root.get_children():
			for sub in chunk.get_children():
				if sub is MultiMeshInstance3D and sub.name.begins_with("ChunkTree_"):
					var cm := (sub as MultiMeshInstance3D).multimesh
					if cm != null and cm.mesh != null and cm.mesh.resource_path.to_lower().contains("flower"):
						(sub as MultiMeshInstance3D).visible = false
						(sub as MultiMeshInstance3D).layers = 0

	var fb := parent_node.get_node_or_null("FoliageBatches") as Node3D
	if fb == null:
		return

	var tree_mgr := parent_node.get_node_or_null("TreeManager") as ChunkTreeSpawner
	var grass_mgr := parent_node.get_node_or_null("GrassManager") as ChunkGrassSpawner

	var grass_sources: Array[MultiMeshInstance3D] = []
	var small_scatter_sources: Array[MultiMeshInstance3D] = []
	var tree_sources: Array[MultiMeshInstance3D] = []
	_sub_tree_mmis.clear()
	_sub_grass_mmis.clear()
	_sub_scatter_mmis.clear()
	for child in fb.get_children():
		if not (child is MultiMeshInstance3D):
			continue
		var mmi := child as MultiMeshInstance3D
		if mmi.multimesh == null or mmi.multimesh.transform_format != MultiMesh.TRANSFORM_3D or mmi.multimesh.mesh == null:
			continue
		if mmi.name.begins_with("MacroGrass_"):
			mmi.visible = false
			mmi.layers = 0
		elif mmi.name.begins_with("MacroTree_"):
			var rpath := mmi.multimesh.mesh.resource_path.to_lower()
			if rpath.contains("flower"):
				# Snowy taiga: suppress flat summer flower mats cleanly
				mmi.visible = false
				mmi.layers = 0
			elif rpath.contains("bush"):
				small_scatter_sources.append(mmi)
			else:
				tree_sources.append(mmi)

	var fb_inv := fb.global_transform.affine_inverse()
	if not grass_sources.is_empty():
		_split_mmi_sources_to_grid(fb, fb_inv, grass_sources, 18.0, "SubGrass", &"chunk_grass", _last_g_cull.y, 2.0, false, _sub_grass_mmis, grass_mgr, tree_mgr)
	if not small_scatter_sources.is_empty():
		_split_mmi_sources_to_grid(fb, fb_inv, small_scatter_sources, 48.0, "SubScatter", &"chunk_scatter", 36.0, 3.0, true, _sub_scatter_mmis, grass_mgr, tree_mgr)
	if not tree_sources.is_empty():
		_split_mmi_sources_to_grid(fb, fb_inv, tree_sources, 32.0, "SubTree", &"chunk_tree", _last_g_cull.w, 3.0, true, _sub_tree_mmis, grass_mgr, tree_mgr)


func _split_mmi_sources_to_grid(
	fb: Node3D,
	fb_inv: Transform3D,
	sources: Array[MultiMeshInstance3D],
	cell_size: float,
	name_prefix: String,
	scatter_tag: StringName,
	base_vis_end: float,
	vis_margin: float,
	tight_mesh_aabb: bool,
	out_list: Array[Dictionary],
	grass_mgr: ChunkGrassSpawner = null,
	tree_mgr: ChunkTreeSpawner = null
) -> void:
	var buckets: Dictionary = {}
	for src in sources:
		var mm := src.multimesh
		var src_rel := fb_inv * src.global_transform
		var count: int = mm.instance_count if mm.visible_instance_count < 0 else mini(mm.instance_count, mm.visible_instance_count)
		var g_mesh: Mesh = mm.mesh
		var mesh_aabb := g_mesh.get_aabb()
		if mesh_aabb.size.length_squared() < 0.0001:
			mesh_aabb = AABB(Vector3(-1.5, 0.0, -1.5), Vector3(3.0, 8.0, 3.0))
		var g_mat: Material = src.material_override if src.material_override != null else g_mesh.surface_get_material(0)
		var use_col: bool = mm.use_colors
		var use_cust: bool = mm.use_custom_data
		var shad_mode: GeometryInstance3D.ShadowCastingSetting = src.cast_shadow
		var rpath := g_mesh.resource_path.to_lower() if g_mesh != null else ""
		if rpath.contains("flower") or rpath.contains("bush") or rpath.contains("stone"):
			shad_mode = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			# Major trees: enable dynamic shadow casting on LOD 0 batches within shadow distance
			shad_mode = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var src_v_num := -1
		if src.name.begins_with("MacroTree_"):
			var sp := src.name.split("_")
			if sp.size() >= 2:
				src_v_num = int(sp[1])
		var mm_buf := mm.buffer
		var mm_stride := _mm_buf_stride(mm, mm_buf)
		var base_key := "%d_%d_%d_%d" % [g_mesh.get_instance_id(), g_mat.get_instance_id() if g_mat != null else 0, int(shad_mode), src_v_num]
		for i in count:
			var xf := src_rel * _mm_read_transform(mm, mm_buf, mm_stride, i)
			var cx := floori(xf.origin.x / cell_size)
			var cz := floori(xf.origin.z / cell_size)
			var bkey := "%s_%d_%d" % [base_key, cx, cz]
			var inst_box: AABB = (xf * mesh_aabb) if tight_mesh_aabb else AABB(xf.origin - Vector3(0.6, 0.25, 0.6), Vector3(1.2, 2.2, 1.2))
			var b: Dictionary
			if buckets.has(bkey):
				b = buckets[bkey]
				b["box"] = (b["box"] as AABB).merge(inst_box)
			else:
				b = {
					"gx": cx, "gz": cz,
					"mesh": g_mesh, "mat": g_mat,
					"shad": shad_mode,
					"v_num": src_v_num,
					"use_colors": use_col, "use_custom": use_cust,
					"xfs": [], "cols": [], "cust": [],
					"min": xf.origin, "max": xf.origin,
					"box": inst_box,
				}
				buckets[bkey] = b
			(b["xfs"] as Array).append(xf)
			if use_col:
				var c_val: Color
				if mm_stride >= 16:
					var co := i * mm_stride + 12
					c_val = Color(mm_buf[co], mm_buf[co + 1], mm_buf[co + 2], mm_buf[co + 3])
				else:
					c_val = mm.get_instance_color(i)
				(b["cols"] as Array).append(c_val)
			if use_cust:
				var d_val: Color
				var cust_off := 16 if use_col else 12
				if mm_stride >= cust_off + 4:
					var doff := i * mm_stride + cust_off
					d_val = Color(mm_buf[doff], mm_buf[doff + 1], mm_buf[doff + 2], mm_buf[doff + 3])
				else:
					d_val = mm.get_instance_custom_data(i)
				(b["cust"] as Array).append(d_val)
			var bmin: Vector3 = b["min"]
			var bmax: Vector3 = b["max"]
			b["min"] = Vector3(minf(bmin.x, xf.origin.x), minf(bmin.y, xf.origin.y), minf(bmin.z, xf.origin.z))
			b["max"] = Vector3(maxf(bmax.x, xf.origin.x), maxf(bmax.y, xf.origin.y), maxf(bmax.z, xf.origin.z))

		src.visible = false
		src.layers = 0
		src.multimesh = null

	var is_grass: bool = (scatter_tag == &"chunk_grass")
	var is_tree: bool = (scatter_tag == &"chunk_tree")
	var sub_idx := 0

	for b in buckets.values():
		var xfs: Array = b["xfs"]
		if xfs.is_empty():
			continue
		var bmin: Vector3 = b["min"]
		var bmax: Vector3 = b["max"]
		var origin := Vector3((bmin.x + bmax.x) * 0.5, bmin.y, (bmin.z + bmax.z) * 0.5)

		var lod0_mesh: Mesh = b["mesh"] as Mesh
		var lod1_mesh: Mesh = null
		var lod2_mesh: Mesh = null
		var dist1: float = 32.0
		var dist2: float = 56.0
		var margin: float = vis_margin

		if is_grass:
			if grass_mgr != null:
				if grass_mgr.grass_mesh != null:
					lod0_mesh = grass_mgr.grass_mesh
				lod1_mesh = grass_mgr.grass_mesh_lod1
				lod2_mesh = grass_mgr.grass_mesh_lod2
				dist1 = grass_mgr.lod1_distance
				dist2 = grass_mgr.lod2_distance
				margin = grass_mgr.lod_margin
			else:
				dist1 = 16.0
				dist2 = 36.0
				margin = 2.0
		elif is_tree:
			var v_num: int = int(b.get("v_num", -1))
			if tree_mgr != null:
				if v_num <= 0:
					v_num = tree_mgr.find_variant_for_mesh(lod0_mesh)
				if v_num > 0:
					var m0 := tree_mgr.get_lod_mesh(v_num, 0)
					if m0 != null:
						lod0_mesh = m0
					lod1_mesh = tree_mgr.get_lod_mesh(v_num, 1)
					lod2_mesh = tree_mgr.get_lod_mesh(v_num, 2)
				dist1 = tree_mgr.lod1_distance
				dist2 = tree_mgr.lod2_distance
				margin = tree_mgr.lod_margin

		var sub_mm := MultiMesh.new()
		sub_mm.transform_format = MultiMesh.TRANSFORM_3D
		sub_mm.use_colors = bool(b["use_colors"])
		sub_mm.use_custom_data = bool(b["use_custom"])
		sub_mm.mesh = lod0_mesh
		sub_mm.instance_count = xfs.size()

		var cols: Array = b["cols"]
		var cust: Array = b["cust"]
		var stride_out: int = 12 + (4 if sub_mm.use_colors else 0) + (4 if sub_mm.use_custom_data else 0)
		var out_buf := PackedFloat32Array()
		out_buf.resize(xfs.size() * stride_out)
		for i in xfs.size():
			var xf: Transform3D = xfs[i]
			var lx := xf.origin.x - origin.x
			var ly := xf.origin.y - origin.y
			var lz := xf.origin.z - origin.z
			var o := i * stride_out
			out_buf[o + 0] = xf.basis.x.x
			out_buf[o + 1] = xf.basis.y.x
			out_buf[o + 2] = xf.basis.z.x
			out_buf[o + 3] = lx
			out_buf[o + 4] = xf.basis.x.y
			out_buf[o + 5] = xf.basis.y.y
			out_buf[o + 6] = xf.basis.z.y
			out_buf[o + 7] = ly
			out_buf[o + 8] = xf.basis.x.z
			out_buf[o + 9] = xf.basis.y.z
			out_buf[o + 10] = xf.basis.z.z
			out_buf[o + 11] = lz
			var cur_o := o + 12
			if sub_mm.use_colors:
				var cc: Color = cols[i] as Color
				out_buf[cur_o] = cc.r; out_buf[cur_o + 1] = cc.g; out_buf[cur_o + 2] = cc.b; out_buf[cur_o + 3] = cc.a
				cur_o += 4
			if sub_mm.use_custom_data:
				var cd: Color = cust[i] as Color
				out_buf[cur_o] = cd.r; out_buf[cur_o + 1] = cd.g; out_buf[cur_o + 2] = cd.b; out_buf[cur_o + 3] = cd.a
		sub_mm.buffer = out_buf

		var batch_aabb: AABB
		if tight_mesh_aabb:
			var wbox := (b["box"] as AABB).grow(1.5 if is_tree else 0.5)
			batch_aabb = AABB(wbox.position - origin, wbox.size)
		else:
			batch_aabb = AABB(
				Vector3(bmin.x - origin.x - 0.6, -0.25, bmin.z - origin.z - 0.6),
				Vector3((bmax.x - bmin.x) + 1.2, (bmax.y - bmin.y) + 2.2, (bmax.z - bmin.z) + 1.2)
			)
		var pad := Vector2(bmax.x - bmin.x, bmax.z - bmin.z).length() * 0.5 + (3.0 if tight_mesh_aabb else 2.0)

		# LOD 0:
		var sub := MultiMeshInstance3D.new()
		sub.name = "%s_%d_%d_%d" % [name_prefix, int(b["gx"]), int(b["gz"]), sub_idx]
		sub_idx += 1
		sub.position = origin
		sub.multimesh = sub_mm
		sub.material_override = b["mat"] as Material
		sub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if is_grass else b["shad"]
		sub.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		sub.set_meta(&"scatter_tag", scatter_tag)
		sub.custom_aabb = batch_aabb

		sub.visibility_range_begin = 0.0
		var has_next_lod := (lod1_mesh != null or lod2_mesh != null)
		if lod1_mesh != null:
			sub.visibility_range_end = dist1
			sub.visibility_range_end_margin = margin
			sub.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		elif lod2_mesh != null:
			sub.visibility_range_end = dist2
			sub.visibility_range_end_margin = margin
			sub.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		else:
			sub.visibility_range_end = base_vis_end
			sub.visibility_range_end_margin = vis_margin
			sub.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if is_grass else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

		fb.add_child(sub)
		out_list.append({"mmi": sub, "pad": pad, "is_final_lod": not has_next_lod, "is_lod0": true, "lod_level": 0, "has_lod1": (lod1_mesh != null), "has_lod2": (lod2_mesh != null), "can_shadow": (b["shad"] != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)})

		# LOD 1 (if assigned):
		if lod1_mesh != null:
			var sub_mm1 := MultiMesh.new()
			sub_mm1.transform_format = MultiMesh.TRANSFORM_3D
			sub_mm1.use_colors = sub_mm.use_colors
			sub_mm1.use_custom_data = sub_mm.use_custom_data
			sub_mm1.mesh = lod1_mesh
			sub_mm1.instance_count = xfs.size()
			sub_mm1.buffer = out_buf

			var sub1 := MultiMeshInstance3D.new()
			sub1.name = "%s_LOD1_%d_%d_%d" % [name_prefix, int(b["gx"]), int(b["gz"]), sub_idx]
			sub_idx += 1
			sub1.position = origin
			sub1.multimesh = sub_mm1
			sub1.material_override = b["mat"] as Material
			sub1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sub1.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			sub1.custom_aabb = batch_aabb
			sub1.set_meta(&"scatter_tag", scatter_tag)

			sub1.visibility_range_begin = dist1
			sub1.visibility_range_begin_margin = margin
			if lod2_mesh != null:
				sub1.visibility_range_end = dist2
				sub1.visibility_range_end_margin = margin
			else:
				sub1.visibility_range_end = base_vis_end
				sub1.visibility_range_end_margin = vis_margin
			sub1.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

			fb.add_child(sub1)
			out_list.append({"mmi": sub1, "pad": pad, "is_final_lod": (lod2_mesh == null), "is_lod0": false, "lod_level": 1, "has_lod1": true, "has_lod2": (lod2_mesh != null), "can_shadow": false})

		# LOD 2 (if assigned):
		if lod2_mesh != null:
			var sub_mm2 := MultiMesh.new()
			sub_mm2.transform_format = MultiMesh.TRANSFORM_3D
			sub_mm2.use_colors = sub_mm.use_colors
			sub_mm2.use_custom_data = sub_mm.use_custom_data
			sub_mm2.mesh = lod2_mesh
			sub_mm2.instance_count = xfs.size()
			sub_mm2.buffer = out_buf

			var sub2 := MultiMeshInstance3D.new()
			sub2.name = "%s_LOD2_%d_%d_%d" % [name_prefix, int(b["gx"]), int(b["gz"]), sub_idx]
			sub_idx += 1
			sub2.position = origin
			sub2.multimesh = sub_mm2
			sub2.material_override = b["mat"] as Material
			sub2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sub2.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			sub2.custom_aabb = batch_aabb
			sub2.set_meta(&"scatter_tag", scatter_tag)

			sub2.visibility_range_begin = dist2 if lod1_mesh != null else dist1
			sub2.visibility_range_begin_margin = margin
			sub2.visibility_range_end = base_vis_end
			sub2.visibility_range_end_margin = vis_margin
			sub2.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF

			fb.add_child(sub2)
			out_list.append({"mmi": sub2, "pad": pad, "is_final_lod": true, "is_lod0": false, "lod_level": 2, "has_lod1": (lod1_mesh != null), "has_lod2": true, "can_shadow": false})


func _gather_named_meshes(node: Node, prefix: String, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and child.name.begins_with(prefix):
			out.append(child as MeshInstance3D)
		elif child is Node3D and not (child is MultiMeshInstance3D):
			_gather_named_meshes(child, prefix, out)


func _append_mesh_to_st(
	mesh: Mesh,
	xf: Transform3D,
	st: SurfaceTool,
	include_uv2: bool,
	include_uv: bool = true,
	include_color: bool = false
) -> bool:
	var n_basis := xf.basis
	var appended := false
	for surf in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surf)
		if arrays.is_empty():
			continue
		var v_raw: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not (v_raw is PackedVector3Array):
			continue
		var verts := v_raw as PackedVector3Array
		if verts.is_empty():
			continue
		var n_raw: Variant = arrays[Mesh.ARRAY_NORMAL]
		var normals: PackedVector3Array = n_raw as PackedVector3Array if n_raw is PackedVector3Array else PackedVector3Array()
		var uv_raw: Variant = arrays[Mesh.ARRAY_TEX_UV]
		var uvs: PackedVector2Array = uv_raw as PackedVector2Array if (include_uv and uv_raw is PackedVector2Array) else PackedVector2Array()
		var uv2_raw: Variant = arrays[Mesh.ARRAY_TEX_UV2]
		var uv2s: PackedVector2Array = uv2_raw as PackedVector2Array if (include_uv2 and uv2_raw is PackedVector2Array) else PackedVector2Array()
		var col_raw: Variant = arrays[Mesh.ARRAY_COLOR]
		var cols: PackedColorArray = col_raw as PackedColorArray if (include_color and col_raw is PackedColorArray) else PackedColorArray()
		var idx_raw: Variant = arrays[Mesh.ARRAY_INDEX]
		var indices: PackedInt32Array = idx_raw as PackedInt32Array if idx_raw is PackedInt32Array else PackedInt32Array()
		var has_n := normals.size() == verts.size()
		var has_uv := include_uv and uvs.size() == verts.size()
		var has_uv2 := include_uv2 and uv2s.size() == verts.size()
		var has_col := include_color and cols.size() == verts.size()
		if indices.is_empty():
			for vi in verts.size():
				if has_n:
					st.set_normal((n_basis * normals[vi]).normalized())
				if has_uv:
					st.set_uv(uvs[vi])
				if has_uv2:
					st.set_uv2(uv2s[vi])
				if has_col:
					st.set_color(cols[vi])
				st.add_vertex(xf * verts[vi])
		else:
			for ii in indices.size():
				var vi: int = indices[ii]
				if has_n:
					st.set_normal((n_basis * normals[vi]).normalized())
				if has_uv:
					st.set_uv(uvs[vi])
				if has_uv2:
					st.set_uv2(uv2s[vi])
				if has_col:
					st.set_color(cols[vi])
				st.add_vertex(xf * verts[vi])
		appended = true
	return appended


func _get_cam() -> Camera3D:
	if _cached_cam == null or not is_instance_valid(_cached_cam) or not _cached_cam.current:
		_cached_cam = get_viewport().get_camera_3d() if get_viewport() else null
	return _cached_cam


func _update_sun_glare() -> void:
	if _vig_mat == null:
		return
	var rtx_on: bool = weather_manager == null or weather_manager.rtx_features_enabled
	if _glare_base <= 0.002 or not rtx_on:
		if _last_vig_glare > 0.0:
			_last_vig_glare = 0.0
			_vig_mat.set_shader_parameter("sun_glare", 0.0)
			_sync_vignette_mode()
		return

	var cam := _get_cam()
	var vp := get_viewport()
	if cam == null or vp == null:
		return
	var cam_fwd := -cam.global_basis.z
	var facing := clampf(cam_fwd.dot(_sun_dir_w), 0.0, 1.0)
	if facing <= 0.15:
		if _last_vig_glare > 0.0:
			_last_vig_glare = 0.0
			_vig_mat.set_shader_parameter("sun_glare", 0.0)
			_sync_vignette_mode()
		return

	var sun_world := cam.global_position + _sun_dir_w * 500.0
	if cam.is_position_behind(sun_world):
		if _last_vig_glare > 0.0:
			_last_vig_glare = 0.0
			_vig_mat.set_shader_parameter("sun_glare", 0.0)
			_sync_vignette_mode()
		return

	var vp_sz := vp.get_visible_rect().size
	if vp_sz.x <= 1.0 or vp_sz.y <= 1.0:
		return
	var screen_pt := cam.unproject_position(sun_world)
	var uv := Vector2(screen_pt.x / vp_sz.x, screen_pt.y / vp_sz.y)
	var edge_x := clampf(1.0 - maxf(0.0, absf(uv.x - 0.5) - 0.50) * 3.0, 0.0, 1.0)
	var edge_y := clampf(1.0 - maxf(0.0, absf(uv.y - 0.5) - 0.50) * 3.0, 0.0, 1.0)
	var final_glare := _glare_base * (facing * facing) * edge_x * edge_y

	var asp := vp_sz.x / vp_sz.y
	if absf(asp - _last_vig_aspect) > 0.01:
		_last_vig_aspect = asp
		_vig_mat.set_shader_parameter("aspect", asp)
	if not _glare_color.is_equal_approx(_last_vig_gcol):
		_last_vig_gcol = _glare_color
		_vig_mat.set_shader_parameter("glare_color", _glare_color)
	if uv.distance_squared_to(_last_vig_uv) > 0.00001:
		_last_vig_uv = uv
		_vig_mat.set_shader_parameter("sun_screen_uv", uv)
	if absf(final_glare - _last_vig_glare) > 0.001:
		_last_vig_glare = final_glare
		_vig_mat.set_shader_parameter("sun_glare", final_glare)
		_sync_vignette_mode()
