shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

global uniform vec4 global_ambient_color; // rgb = sky fill | a = night (0..1)
global uniform vec4 global_fog_color;     // rgb = fog color | a = fog_end (m)
global uniform vec4 global_weather;       // r = rain, g = wetness, b = wind_strength, a = overcast
global uniform vec4 global_wind;          // rg = wind_dir.xz, b = wind_phase, a = lightning_flash
global uniform vec4 global_sun_dir;       // rgb = dir toward sun, a = sun_glow
global uniform float global_rtx_strength;
global uniform sampler2D global_gi_map : filter_linear, repeat_disable, hint_default_white;
global uniform vec4 global_gi_bounds;     // xy = world_min_xz, zw = inv_world_size_xz
global uniform sampler2D global_refl_map : filter_linear, repeat_disable, hint_default_black;
global uniform sampler2D global_cloud_noise : filter_linear, repeat_enable, hint_default_white;
global uniform vec4 global_cloud_uv;

uniform float volume_radius = 18.0;
uniform float visibility_scale = 1.0;
uniform float beam_opt_mode = 1.0; // 1.0 = optimized fewer wider beams, 0.0 = legacy 30-beam stack

varying float v_alpha;
varying vec3 v_col;
varying float v_qx;
varying float v_qy;
varying float v_seed;
varying float v_terrain_clearance;

void vertex() {
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
	float overcast = clamp(global_weather.a, 0.0, 1.0);
	float clear_sky = 1.0 - smoothstep(0.30, 0.90, overcast);
	float night = global_ambient_color.a;
	float is_night_shaft = step(0.35, night);
	float beam_glow = mix(sun_glow, 0.21 * (1.0 - overcast * 0.70), is_night_shaft);

	if (beam_glow <= 0.01 || clear_sky <= 0.01 || visibility_scale <= 0.01) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
		v_col = vec3(0.0);
		v_qx = 0.0;
		v_qy = 0.0;
		v_seed = 0.0;
	} else {
		float s0 = INSTANCE_CUSTOM.r;
		float s1 = INSTANCE_CUSTOM.g;
		float s2 = INSTANCE_CUSTOM.b;
		float s3 = INSTANCE_CUSTOM.a;

		vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
		float span_xz = volume_radius * 2.0;
		float rel_x = mod(s0 * span_xz - cam_pos.x + volume_radius, span_xz) - volume_radius;
		float rel_z = mod(s2 * span_xz - cam_pos.z + volume_radius, span_xz) - volume_radius;
		float rel_y = mix(0.2, 2.8, s1);

		float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
		vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
		// Keep beams slanted downward at a graceful forest angle even right at the horizon
		vec3 beam_axis = normalize(vec3(sun_dir.x, max(sun_dir.y, 0.24), sun_dir.z));

		// Tree canopy occlusion: only pour through open gaps in canopy and open sky (blocked by solid trees)
		vec2 shaft_base_xz = cam_pos.xz + vec2(rel_x, rel_z);
		vec2 ray_xz = shaft_base_xz + beam_axis.xz * 6.5;
		vec2 gi_uv = clamp((ray_xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
		vec4 gi = textureLod(global_gi_map, gi_uv, 0.0);
		float tree_pass = smoothstep(0.36, 0.88, gi.g) * smoothstep(0.24, 0.72, gi.r);

		// Cloud shadow occlusion: don't pass through dense overcast cloud decks
		vec2 cloud_uv = (shaft_base_xz + beam_axis.xz * 22.0) * 0.026 + global_cloud_uv.xy * 1.8;
		float cloud_n = textureLod(global_cloud_noise, cloud_uv, 0.0).r;
		float cloud_pass = 1.0 - smoothstep(0.38, 0.70, cloud_n + overcast * 0.40);

		// Terrain height check: prevent god rays from originating inside terrain / hills
		vec2 center_uv = clamp((shaft_base_xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
		float center_terrain_h = textureLod(global_refl_map, center_uv, 0.0).a * 48.0 - 8.0;
		float shaft_origin_y = cam_pos.y + rel_y;
		float origin_terrain_pass = smoothstep(center_terrain_h, center_terrain_h + 1.6, shaft_origin_y);

		float horiz_d2 = rel_x * rel_x + rel_z * rel_z;
		float inv_hd = inversesqrt(max(horiz_d2, 0.001));
		float hdist = horiz_d2 * inv_hd;

		float near_fade = smoothstep(1.5, 4.0, hdist);
		float far_lim = min(volume_radius, max(global_fog_color.a * mix(0.92, 0.80, beam_opt_mode), 16.0));
		float far_fade = 1.0 - smoothstep(far_lim * 0.48, far_lim * 0.96, hdist);

		vec3 to_beam = vec3(rel_x, rel_y, rel_z);
		vec3 view_dir = to_beam * inversesqrt(max(dot(to_beam, to_beam), 0.001));
		// Hide cards seen strictly needle-on toward sun, while keeping forward sun cones vivid
		float axis_fade = smoothstep(mix(0.994, 0.955, beam_opt_mode), mix(0.65, 0.58, beam_opt_mode), abs(dot(view_dir, beam_axis)));
		float fwd = dot(view_dir, sun_dir);
		float mie = mix(0.55, 1.65, smoothstep(-0.35, 0.85, fwd));

		float shimmer = 0.78 + 0.22 * sin(TIME * (0.65 + s3 * 0.55) + global_wind.b * 2.1 + s0 * 27.0);
		// Strongest during golden morning/evening hours and inside sunlit forest openings
		float golden_boost = mix(1.45, 0.95, smoothstep(0.15, 0.68, sun_dir.y));
		float glow_env = smoothstep(0.02, 0.20, beam_glow);

		float alpha = origin_terrain_pass * tree_pass * cloud_pass * near_fade * far_fade * axis_fade * mie * shimmer * golden_boost
		            * glow_env * clear_sky * mix(0.70, 1.0, rtx) * visibility_scale * mix(0.58, 0.21, is_night_shaft);

		if (alpha <= 0.003) {
			VERTEX = vec3(0.0);
			v_alpha = 0.0;
			v_col = vec3(0.0);
			v_qx = 0.0;
			v_qy = 0.0;
			v_seed = 0.0;
			v_terrain_clearance = 0.0;
		} else {
			v_qx = VERTEX.x * 2.0;
			v_qy = VERTEX.y + 0.5;
			v_seed = s3;

			vec3 side_raw = cross(beam_axis, to_beam);
			vec3 side_dir = side_raw * inversesqrt(max(dot(side_raw, side_raw), 0.0001));
			float width = mix(1.45, 2.55, s3) * mix(1.0, 1.32, beam_opt_mode);
			float length_m = mix(16.0, 22.0, s1);

			vec3 center_local = to_beam + (cam_pos - MODEL_MATRIX[3].xyz);
			VERTEX = center_local + side_dir * (VERTEX.x * width) + beam_axis * (VERTEX.y * length_m);

			// Check terrain clearance for each vertex in world space to avoid clipping/penetration
			vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
			vec2 vert_uv = clamp((world_pos.xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
			float vert_terrain_h = textureLod(global_refl_map, vert_uv, 0.0).a * 48.0 - 8.0;
			v_terrain_clearance = world_pos.y - vert_terrain_h;

			vec3 low_gold = vec3(1.00, 0.82, 0.44);
			vec3 high_sun = vec3(1.00, 0.94, 0.76);
			vec3 moon_shaft = vec3(0.65, 0.80, 1.00);
			vec3 day_col = mix(low_gold, high_sun, smoothstep(0.08, 0.52, sun_dir.y));
			v_col = mix(day_col, moon_shaft, night);
			v_alpha = alpha;
		}
	}
}

void fragment() {
	if (v_alpha <= 0.002) {
		discard;
	}
	// Avoid passing through terrain: dissolve smoothly right above terrain surface
	float terrain_fade = smoothstep(0.12, 1.35, v_terrain_clearance);
	if (terrain_fade <= 0.002) {
		discard;
	}
	float edge_x = 1.0 - v_qx * v_qx;
	if (edge_x <= 0.002) {
		discard;
	}
	float vert = smoothstep(0.0, 0.12, v_qy) * (1.0 - smoothstep(0.66, 1.0, v_qy));
	float strands = 0.65 + 0.35 * sin(v_qx * 5.2 + v_seed * 19.0) * sin(v_qx * 9.3 - v_seed * 11.0);
	float dust = 0.80 + 0.20 * sin(v_qy * 14.0 - TIME * 0.42 + v_seed * 23.0);
	float a = clamp((edge_x * edge_x) * vert * strands * dust * v_alpha * terrain_fade, 0.0, 0.92);
	if (a <= 0.002) {
		discard;
	}
	// In blend_add, hardware evaluates ALBEDO * ALPHA; avoid squaring a!
	ALBEDO = v_col;
	ALPHA = a;
}

