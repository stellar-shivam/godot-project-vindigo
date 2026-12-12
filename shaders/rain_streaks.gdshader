shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

global uniform vec4 global_ambient_color; // rgb = sky fill | a = night (0..1)
global uniform vec4 global_fog_color;     // rgb = fog color | a = fog_end (m)
global uniform vec4 global_weather;       // r = rain, g = wetness, b = wind_strength, a = overcast
global uniform vec4 global_wind;          // rg = wind_dir.xz, b = wind_phase, a = lightning_flash
global uniform vec4 global_cloud_uv;      // xy = integrated cloud UV offset, z = wind_angle_rad, w = valid

uniform float volume_radius = 9.5;
uniform float volume_height = 11.0;
uniform float flashlight_boost = 0.0;
uniform float max_draw_range = 14.0;

varying float v_alpha;
varying vec3 v_col;

void vertex() {
	float rain = global_weather.r;
	// INSTANCE_CUSTOM: r = seed_x, g = seed_y, b = seed_z, a = density threshold [0..1]
	if (rain < 0.01 || INSTANCE_CUSTOM.a > rain) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
		v_col = vec3(0.0);
	} else {
		float wind_s = global_weather.b;
		float wl2 = dot(global_wind.rg, global_wind.rg);
		vec2 wdir = (wl2 > 0.01) ? (global_wind.rg * inversesqrt(wl2)) : vec2(0.86, 0.51);
		float night = global_ambient_color.a;
		float flash = global_wind.a;

		// Local camera-centered drop position (WeatherRainMMI tracks camera position with Identity basis).
		vec2 drift_uv = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 0.95) : (wdir * (global_wind.b * 0.22));
		float span = volume_radius * 2.0;
		float lx = (fract(INSTANCE_CUSTOM.r + drift_uv.x) - 0.5) * span;
		float lz = (fract(INSTANCE_CUSTOM.b + drift_uv.y) - 0.5) * span;
		float fall_t = fract(INSTANCE_CUSTOM.g + TIME * (1.75 + rain * 0.55));
		float ly = volume_height * 0.65 - fall_t * volume_height;
		vec3 drop_pos = vec3(lx, ly, lz);

		vec3 fall_vel = vec3(wdir.x * wind_s * 6.8, -19.0 - rain * 4.0, wdir.y * wind_s * 6.8);
		vec3 fall_dir = fall_vel * inversesqrt(max(dot(fall_vel, fall_vel), 0.0001));

		// Billboard width perpendicularly toward camera while stretching along fall vector.
		float dist2 = dot(drop_pos, drop_pos);
		if (dist2 > max_draw_range * max_draw_range) {
			VERTEX = vec3(0.0);
			v_alpha = 0.0;
			v_col = vec3(0.0);
		} else {
			float inv_d = inversesqrt(max(dist2, 0.0001));
			float dist = dist2 * inv_d;
			vec3 drop_dir = drop_pos * inv_d;
			vec3 to_cam = -drop_dir;
			vec3 cross_v = cross(fall_dir, to_cam);
			float cross2 = dot(cross_v, cross_v);
			vec3 side_dir = (cross2 > 0.0001) ? (cross_v * inversesqrt(cross2)) : vec3(1.0, 0.0, 0.0);

			float w = mix(0.036, 0.068, rain);
			float h = mix(0.62, 1.18, clamp(rain * 0.7 + wind_s * 0.35, 0.0, 1.0));
			VERTEX = drop_pos + side_dir * (VERTEX.x * w) + fall_dir * (VERTEX.y * h);

			float near_fade = smoothstep(0.85, 2.0, dist);
			float far_max = min(min(volume_radius, max_draw_range), max(global_fog_color.a * 0.65, 6.0));
			float far_fade = 1.0 - smoothstep(far_max * 0.48, far_max, dist);
			float density_vis = smoothstep(INSTANCE_CUSTOM.a, min(INSTANCE_CUSTOM.a + 0.16, 1.0), rain);

			// Subtle forward-view highlight when night flashlight is active (zero pow).
			vec3 fwd_raw = INV_VIEW_MATRIX[2].xyz;
			float fwd2 = dot(fwd_raw, fwd_raw);
			vec3 cam_fwd = (fwd2 > 0.0001) ? (-fwd_raw * inversesqrt(fwd2)) : vec3(0.0, 0.0, -1.0);
			float cd = max(dot(drop_dir, cam_fwd), 0.0);
			float cd2 = cd * cd;
			float cd4 = cd2 * cd2;
			float cone = (cd4 * cd4 * cd2) * (1.0 - smoothstep(4.0, 12.0, dist));

			v_alpha = near_fade * far_fade * density_vis * mix(0.46, 0.76, rain) * (1.0 + cone * flashlight_boost * 1.4);
			vec3 base_c = mix(vec3(0.76, 0.84, 0.94), vec3(0.48, 0.58, 0.72), night);
			v_col = base_c + vec3(0.95, 0.96, 1.0) * (flash * 0.85 + cone * flashlight_boost * 0.75);
		}
	}
}

void fragment() {
	if (v_alpha <= 0.002) {
		discard;
	}
	vec2 d = UV * 2.0 - 1.0;
	float edge = (1.0 - d.x * d.x) * (1.0 - d.y * d.y);
	float a = clamp(edge * v_alpha, 0.0, 0.92);
	if (a <= 0.002) {
		discard;
	}
	ALBEDO = v_col;
	ALPHA = a;
}
