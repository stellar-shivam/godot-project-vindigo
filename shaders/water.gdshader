shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

group_uniforms water_look;
uniform vec3 shallow_color : source_color = vec3(0.14, 0.44, 0.42);
uniform vec3 deep_color : source_color = vec3(0.02, 0.09, 0.16);
uniform vec3 foam_color : source_color = vec3(0.86, 0.94, 0.96);
uniform float clarity : hint_range(0.15, 2.0) = 0.45;
uniform float shore_foam_width : hint_range(0.05, 1.0) = 0.36;
group_uniforms;

group_uniforms mist;
uniform float mist_strength : hint_range(0.0, 1.0) = 0.5;
uniform float mist_top_y = 2.0;
uniform float mist_depth = 3.0;
uniform float mist_patchiness : hint_range(0.0, 1.0) = 0.4;
group_uniforms;

varying vec3 v_world_pos;
varying vec3 v_view_rel;
varying float v_depth;
varying vec2 v_flow_uv1;
varying vec2 v_flow_uv2;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float raw_depth = UV2.x;
	v_depth = raw_depth;

	// Gentle wind-driven surface lapping in deeper water (locked to 0 on shore/dry vertices)
	float wind_s = clamp(global_weather.b, 0.0, 2.5);
	float deep_mask = smoothstep(0.12, 0.65, max(raw_depth, 0.0));
	float phase = (global_wind.b > 0.0001) ? (global_wind.b * 4.2) : (TIME * 1.4);
	float wave = sin(wp.x * 1.35 + wp.z * 0.95 + phase) * cos(wp.z * 1.25 - wp.x * 0.60 + phase * 0.72);
	float amp = mix(0.012, 0.028, clamp(wind_s * 0.5, 0.0, 1.0)) * deep_mask;
	wp.y += wave * amp;
	VERTEX.y += wave * amp;

	v_world_pos = wp;
	v_view_rel = wp - MAIN_CAM_INV_VIEW_MATRIX[3].xyz;

	float wl2 = dot(global_wind.rg, global_wind.rg);
	vec2 wdir = (wl2 > 0.01) ? (global_wind.rg * inversesqrt(wl2)) : vec2(0.86, 0.51);
	float speed_k = mix(0.22, 0.62, clamp(wind_s * 0.45, 0.0, 1.0));
	vec2 drift = wdir * (TIME * speed_k);
	v_flow_uv1 = wp.xz * 2.15 + drift;
	v_flow_uv2 = vec2(wp.x * -1.45 + wp.z * 2.35, wp.x * 2.10 + wp.z * 1.30) - drift * 0.78;
}

void fragment() {
	float depth = max(v_depth, 0.0);
	// Feather right at true shoreline contour to prevent any hard polygon edge or dry bleed
	float shore_alpha = smoothstep(0.0, 0.14, v_depth);
	if (shore_alpha <= 0.002) {
		discard;
	}

	float night = global_ambient_color.a;
	float rtx = clamp(global_rtx_strength, 0.0, 1.0);
	float rain = clamp(global_weather.r, 0.0, 1.0);
	float overcast = clamp(global_weather.a, 0.0, 1.0);
	float wind_s = clamp(global_weather.b, 0.0, 2.5);
	float flash = max(global_wind.a, 0.0);
	float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
	vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
	float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);

	float dist2_w = dot(v_view_rel, v_view_rel);
	float inv_dw = inversesqrt(max(dist2_w, 0.0001));
	float dist_w = dist2_w * inv_dw;
	vec3 view_dir_w = v_view_rel * inv_dw;

	// Beer-Lambert water absorption from crystal shallow teal to deep cold midnight blue
	float absorb = 1.0 - exp(-depth * clarity);
	vec3 body_col = mix(shallow_color, deep_color, clamp(absorb, 0.0, 1.0));
	vec2 gi_uv = clamp((v_world_pos.xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
	vec3 dyn_l = vindigo_dyn_light(gi_uv, rtx);
	// Darken deeper water cleanly by ambient + sun + real-time campfire/firefly probe lighting
	vec3 water_illumination = global_ambient_color.rgb * 1.35 + global_sun_color.rgb * (global_sun_color.a * 0.48) + vec3(0.62, 0.74, 0.95) * (flash * 0.40) + dyn_l * 0.90;
	body_col *= water_illumination;

	// Cheap 2-tap normal ripples within 28m, falling back smoothly to calm tilt far away
	vec3 n_w = vec3(0.0, 1.0, 0.0);
	if (dist2_w < 784.0) {
		float ripple_fade = (1.0 - smoothstep(14.0, 28.0, dist_w)) * mix(0.65, 1.0, rtx);
		float n1 = vindigo_cloud_noise_lut(v_flow_uv1) - 0.5;
		float n2 = vindigo_cloud_noise_lut(v_flow_uv2) - 0.5;
		float chop = mix(0.06, 0.16, clamp(wind_s * 0.45 + rain * 0.45, 0.0, 1.0)) * ripple_fade;
		n_w = normalize(vec3((n1 + n2 * 0.75) * chop, 1.0, (n1 - n2 * 0.75) * chop));
	}

	// Concentric falling raindrop ripple rings near player when raining
	if (rain > 0.05 && dist2_w < 225.0) {
		vec2 rp = v_world_pos.xz * 1.55;
		vec2 cell = floor(rp);
		vec2 f = fract(rp) - 0.5;
		float seed = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.54);
		float ring_t = fract(TIME * 2.1 + seed);
		float d2_r = dot(f, f);
		float inv_r = inversesqrt(max(d2_r, 0.0001));
		float len_r = d2_r * inv_r;
		float pulse = max(1.0 - abs(len_r - ring_t * 0.44) * 24.0, 0.0);
		float ring = (pulse * pulse) * (1.0 - ring_t) * rain * (1.0 - smoothstep(8.0, 15.0, dist_w));
		vec2 r_grad = f * (inv_r * ring * 0.22);
		n_w = normalize(n_w + vec3(r_grad.x, 0.0, r_grad.y));
	}

	// RTX planar-like sky + scrolling cloud + lightning mirror reflection using Schlick Fresnel
	vec3 refl_dir = reflect(view_dir_w, n_w);
	float ry = max(refl_dir.y, 0.02);
	vec3 refl_col = vindigo_fog_tint(ry);

	if (rtx > 0.02 && dist2_w < 1600.0) {
		vec2 cloud_move = (global_cloud_uv.w > 0.5) ? (global_cloud_uv.xy * 1.1) : (vec2(0.86, 0.51) * (TIME * 0.02));
		vec2 cuv_r = refl_dir.xz / (ry + 0.24) * 2.2 + cloud_move;
		float c_val = vindigo_cloud_noise_lut(cuv_r * 1.35 + vec2(3.1, -2.7));
		float c_cov = mix(0.45, 0.88, overcast);
		float c_edge = mix(0.74, 0.28, c_cov);
		float c_mask = smoothstep(c_edge, c_edge + 0.14, c_val) * smoothstep(0.02, 0.22, ry);
		vec3 day_cloud = mix(global_ambient_color.rgb * 1.45, vec3(0.95, 0.96, 1.0), smoothstep(c_edge, c_edge + 0.22, c_val)) * mix(1.0, 0.45, overcast);
		vec3 night_cloud = mix(global_fog_color.rgb * 0.9, vec3(0.14, 0.18, 0.26), overcast * 0.5) + vec3(0.75, 0.86, 1.0) * (flash * 0.65);
		vec3 cloud_col = mix(day_cloud, night_cloud, night);
		refl_col = mix(refl_col, cloud_col, c_mask * 0.72 * rtx);
	}
	refl_col += vec3(0.70, 0.82, 1.0) * (flash * 0.52);
	float refl_occ = 0.0;
	if (rtx > 0.05 && dist2_w < 1764.0) {
		vec4 baked_refl = vindigo_baked_reflection(v_world_pos, refl_dir, sun_glow, flash, overcast, rtx);
		refl_occ = clamp(baked_refl.a * 0.94, 0.0, 0.94);
		refl_col = mix(refl_col, baked_refl.rgb, refl_occ);
	}
	refl_col += dyn_l * (0.28 * rtx);

	// Crisp sun / moon specular sparkles + soft golden sheen across ripples
	float rg = max(dot(refl_dir, sun_dir), 0.0);
	float rg2 = rg * rg;
	float rg4 = rg2 * rg2;
	float rg8 = rg4 * rg4;
	float rg32 = rg8 * rg8 * rg8 * rg8;
	float rg64 = rg32 * rg32;
	float spec_strength = (rg64 * 1.55 + rg8 * (0.20 * rtx)) * (1.0 - overcast * 0.78) * max(sun_glow, (1.0 - sun_glow) * night * 0.35);
	vec3 spec_col = mix(global_sun_color.rgb, vec3(1.0, 0.96, 0.86), 0.35) * (spec_strength * max(global_sun_color.a, 0.25) * (1.0 - refl_occ * 0.80));

	// Flashlight cone specular glint across water when player aims flashlight at lake
	vec3 flash_spec = vec3(0.0);
	if (global_flashlight_pos.w > 0.01 && dist2_w < 324.0) {
		vec3 fp = v_world_pos - global_flashlight_pos.xyz;
		float fd2 = dot(fp, fp);
		if (fd2 < 225.0) {
			float f_inv = inversesqrt(max(fd2, 0.0001));
			vec3 f_dir_p = fp * f_inv;
			float f_cos = dot(f_dir_p, global_flashlight_dir.xyz);
			if (f_cos > 0.82) {
				float f_rad = max(1.0 - (fd2 * f_inv) * global_flashlight_dir.w, 0.0);
				float f_cone = smoothstep(0.84, 0.97, f_cos);
				vec3 f_refl_h = normalize(-f_dir_p - view_dir_w);
				float f_ndh = max(dot(n_w, f_refl_h), 0.0);
				float fn4 = f_ndh * f_ndh;
				fn4 *= fn4;
				float f_glint = (fn4 * fn4 * 1.15 + 0.14) * f_rad * f_cone * global_flashlight_pos.w * 0.16;
				flash_spec = vec3(1.0, 0.94, 0.82) * f_glint;
			}
		}
	}

	float ndotv = max(dot(n_w, -view_dir_w), 0.03);
	float omv = max(1.0 - ndotv, 0.0);
	float omv2 = omv * omv;
	float fresnel = mix(0.14, 0.96, omv2 * omv * sqrt(omv)) * mix(0.45, 1.0, rtx);

	// Delicate animated lacy lapping foam right against the shoreline (0..shore_foam_width)
	float foam = 0.0;
	if (depth < shore_foam_width * 1.4 && dist2_w < 900.0) {
		float foam_band = 1.0 - smoothstep(0.05, shore_foam_width, depth);
		float lap = sin(depth * 24.0 - TIME * 2.4 + vindigo_cloud_noise_lut(v_world_pos.xz * 2.6) * 4.5);
		float noise_f = vindigo_cloud_noise_lut(v_world_pos.xz * 5.2 + vec2(TIME * 0.08, -TIME * 0.06));
		foam = foam_band * smoothstep(0.32, 0.72, noise_f + lap * 0.24) * 0.72;
	}
	vec3 foam_lit = foam_color * clamp(water_illumination * 1.15 + vec3(0.08), vec3(0.06), vec3(1.2));

	vec3 water_col = mix(body_col, refl_col, fresnel) + spec_col + flash_spec;
	water_col = mix(water_col, foam_lit, foam);
	water_col = water_col / (1.0 + water_col * (0.22 * rtx));

	// Depth-based alpha: crystal clear in knee-deep shallows, richer opaque at center
	float alpha = clamp(mix(0.46, 0.92, clamp(absorb + fresnel * 0.55 + foam * 0.65, 0.0, 1.0)) * shore_alpha, 0.0, 0.96);

	float fa = vindigo_fog_amount(dist_w, v_world_pos, night, mist_strength, mist_top_y, mist_depth, mist_patchiness);
	vec3 fc = global_fog_color.rgb;
	if (fa > 0.002) {
		fc = vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash);
	}
	vec3 out_col = mix(water_col, fc, fa);
	float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
	ALBEDO = max(out_col + vec3(d_noise * vindigo_dither_amp(out_col)), vec3(0.0));
	float fog_opaque = smoothstep(0.25, 0.85, fa);
	ALPHA = clamp(mix(alpha, 1.0, fog_opaque * fog_opaque), 0.0, 1.0);
}
