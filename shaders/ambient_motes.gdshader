shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

global uniform vec4 global_ambient_color; // rgb = sky fill | a = night (0..1)
global uniform vec4 global_weather;       // r = rain, g = wetness, b = wind_strength, a = overcast
global uniform vec4 global_wind;          // rg = wind_dir.xz, b = wind_phase, a = lightning_flash
global uniform vec4 global_sun_dir;       // rgb = sun dir, a = sun_glow
global uniform float global_rtx_strength;
global uniform vec4 global_cloud_uv;      // xy = integrated cloud UV offset, z = wind_angle_rad, w = valid

uniform float volume_radius = 13.0;
uniform float volume_height = 5.5;
uniform float visibility_scale = 1.0;
uniform float max_draw_range = 14.0;

varying float v_alpha;
varying vec3 v_col;

void vertex() {
	float rain = clamp(global_weather.r, 0.0, 1.0);
	float rain_fade = 1.0 - smoothstep(0.05, 0.42, rain);
	if (rain_fade <= 0.01 || visibility_scale <= 0.01) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
		v_col = vec3(0.0);
	} else {
		float night = clamp(global_ambient_color.a, 0.0, 1.0);
		float overcast = clamp(global_weather.a, 0.0, 1.0);
		float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
		vec2 wdir = (dot(global_wind.rg, global_wind.rg) > 0.001) ? global_wind.rg : vec2(0.86, 0.51);

		// INSTANCE_CUSTOM: r = seed_x, g = seed_y, b = seed_z, a = personality/phase seed
		float s0 = INSTANCE_CUSTOM.r;
		float s1 = INSTANCE_CUSTOM.g;
		float s2 = INSTANCE_CUSTOM.b;
		float s3 = INSTANCE_CUSTOM.a;

		vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
		float span_xz = volume_radius * 2.0;

		// Drift horizontally on wind (daytime pollen) and meander slowly vertically/laterally (night fireflies)
		float wander_spd = mix(0.65, 1.15, s3);
		vec2 drift_base = (global_cloud_uv.w > 0.5)
			? (global_cloud_uv.xy * mix(10.0, 3.6, night))
			: (wdir * (global_wind.b * mix(2.2, 0.8, night)));
		float drift_x = drift_base.x + sin(TIME * 0.55 * wander_spd + s1 * 19.0) * 1.1;
		float drift_z = drift_base.y + cos(TIME * 0.48 * wander_spd + s0 * 23.0) * 1.1;

		float wx = s0 * span_xz + drift_x;
		float wz = s2 * span_xz + drift_z;
		float rel_x = mod(wx - cam_pos.x + volume_radius, span_xz) - volume_radius;
		float rel_z = mod(wz - cam_pos.z + volume_radius, span_xz) - volume_radius;
		float rel_y = mix(-1.4, volume_height - 1.4, s1) + sin(TIME * (0.8 + s3 * 0.6) + s2 * 15.0) * 0.45;

		// Keep anchored in true world space relative to node origin (= cam_pos)
		vec3 center_local = vec3(rel_x, rel_y, rel_z) + (vec3(cam_pos.x, cam_pos.y, cam_pos.z) - MODEL_MATRIX[3].xyz);

		// Extract camera right & up axes from VIEW_MATRIX rows (no extra INV_VIEW_MATRIX work)
		vec3 cam_right = vec3(VIEW_MATRIX[0][0], VIEW_MATRIX[1][0], VIEW_MATRIX[2][0]);
		vec3 cam_up = vec3(VIEW_MATRIX[0][1], VIEW_MATRIX[1][1], VIEW_MATRIX[2][1]);

		float day_sz = mix(0.045, 0.082, s3);
		float firefly_sz = mix(0.11, 0.19, s3);
		float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		float sz = mix(day_sz, firefly_sz, night) * mix(1.0, 1.45, rtx);
		VERTEX = center_local + cam_right * (VERTEX.x * sz) + cam_up * (VERTEX.y * sz);

		float d2 = rel_x * rel_x + rel_y * rel_y + rel_z * rel_z;
		if (d2 > max_draw_range * max_draw_range) {
			VERTEX = vec3(0.0);
			v_alpha = 0.0;
			v_col = vec3(0.0);
		} else {
			float inv_d = inversesqrt(max(d2, 0.001));
			float dist = d2 * inv_d;
			float near_fade = smoothstep(0.8, 2.0, dist);
			float eff_r = min(volume_radius, max_draw_range);
			float far_fade = 1.0 - smoothstep(eff_r * 0.55, eff_r, dist);

			// Daytime sunlit pollen shimmer vs Nighttime slow rhythmic firefly pulse
			float day_vis = (0.55 + 0.85 * sun_glow) * (1.0 - overcast * 0.55) * (0.65 + 0.35 * sin(TIME * 1.8 + s0 * 30.0));
			float ff_wave = sin(TIME * (1.1 + s3 * 0.9) + s1 * 47.0) * 0.5 + 0.5;
			float ff_p = ff_wave * ff_wave;
			float night_vis = 0.14 + 0.86 * (ff_p * ff_p);

			float vis = mix(day_vis * 0.72, night_vis * 1.25, night);
			v_alpha = near_fade * far_fade * vis * rain_fade * visibility_scale;

			vec3 pollen_col = vec3(1.00, 0.88, 0.52);
			vec3 firefly_col = mix(vec3(0.76, 1.00, 0.28), vec3(1.00, 0.86, 0.30), s3);
			v_col = mix(pollen_col, firefly_col, night);
		}
	}
}

void fragment() {
	if (v_alpha <= 0.002) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	float r2 = dot(p, p);
	if (r2 >= 1.0) {
		discard;
	}
	float soft = 1.0 - r2;
	float soft2 = soft * soft;
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float core = soft2 * soft2 * soft2;
	float bloom_skirt = soft2 * (0.70 * rtx);
	float glow = mix(soft2, core * 1.55 + bloom_skirt, rtx);
	// Avoid squaring additive glow (blend_add multiplies ALBEDO * ALPHA)
	ALBEDO = v_col;
	ALPHA = clamp(glow * v_alpha, 0.0, 1.0);
}

