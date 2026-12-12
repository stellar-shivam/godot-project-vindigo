shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

uniform float volume_radius = 9.5;
uniform float volume_height = 7.5;
uniform float visibility_scale = 1.0;
uniform float max_draw_range = 14.0;

varying vec3 v_col;
varying float v_active;

void vertex() {
	float rain = clamp(global_weather.r, 0.0, 1.0);
	float rain_fade = 1.0 - smoothstep(0.45, 0.88, rain);
	if (rain_fade <= 0.01 || visibility_scale <= 0.01) {
		VERTEX = vec3(0.0);
		v_col = vec3(0.0);
		v_active = 0.0;
	} else {
		float night = clamp(global_ambient_color.a, 0.0, 1.0);
		float rtx = clamp(global_rtx_strength, 0.0, 1.0);
		float overcast = clamp(global_weather.a, 0.0, 1.0);
		float wind_s = clamp(global_weather.b, 0.0, 2.5);
		float flash = max(global_wind.a, 0.0);
		float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
		vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);
		float sun_glow = clamp(global_sun_dir.a, 0.0, 1.0);
		vec2 wdir = (dot(global_wind.rg, global_wind.rg) > 0.001) ? normalize(global_wind.rg) : vec2(0.86, 0.51);

		float s0 = INSTANCE_CUSTOM.r;
		float s1 = INSTANCE_CUSTOM.g;
		float s2 = INSTANCE_CUSTOM.b;
		float s3 = INSTANCE_CUSTOM.a;

		vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
		float span_xz = volume_radius * 2.0;

		float drift_t = TIME * mix(0.45, 1.25, clamp(wind_s * 0.55, 0.0, 1.0));
		vec2 wind_travel = (global_cloud_uv.w > 0.5)
			? (global_cloud_uv.xy * 18.0 + wdir * (drift_t * 0.35))
			: (wdir * (global_wind.b * 3.8 + drift_t * 0.35));

		float sway_ph = TIME * (1.8 + s3 * 1.4) + s0 * 31.0;
		float wx = s0 * span_xz + wind_travel.x + sin(sway_ph) * 0.55 * (-wdir.y);
		float wz = s2 * span_xz + wind_travel.y + sin(sway_ph) * 0.55 * wdir.x;

		float rel_x = mod(wx - cam_pos.x + volume_radius, span_xz) - volume_radius;
		float rel_z = mod(wz - cam_pos.z + volume_radius, span_xz) - volume_radius;

		float fall_spd = mix(0.42, 0.82, s3) * (1.0 + wind_s * 0.18);
		float h_mod = mod(s1 * volume_height - TIME * fall_spd, volume_height);
		float rel_y = h_mod - 1.2;

		vec3 world_center = cam_pos + vec3(rel_x, rel_y, rel_z);

		// Gate leaves under forest canopy / near trees & strictly above lake water (y > 0.15)
		vec2 gi_uv = clamp((world_center.xz - global_gi_bounds.xy) * global_gi_bounds.zw, vec2(0.002), vec2(0.998));
		vec4 gi = textureLod(global_gi_map, gi_uv, 0.0);
		float canopy_mask = 1.0 - smoothstep(0.80, 0.98, min(gi.r * 1.08, gi.g));
		float water_mask = smoothstep(0.15, 0.55, world_center.y);

		float hdist = length(vec2(rel_x, rel_z));
		float near_fade = smoothstep(0.65, 1.65, hdist);
		float eff_r = min(volume_radius, max_draw_range);
		float far_fade = 1.0 - smoothstep(eff_r * 0.62, eff_r, hdist);
		float h_fade = smoothstep(0.0, 0.70, h_mod) * (1.0 - smoothstep(volume_height - 1.0, volume_height, h_mod));
		float scale_k = canopy_mask * water_mask * near_fade * far_fade * h_fade * rain_fade * visibility_scale;

		if (hdist >= max_draw_range || scale_k <= 0.05) {
			VERTEX = vec3(0.0);
			v_col = vec3(0.0);
			v_active = 0.0;
		} else {
			// Tumble leaf quad smoothly in 3D space
			float a1 = TIME * (1.9 + s2 * 2.1) + s0 * 41.0;
			float a2 = TIME * (1.4 + s3 * 1.7) + s1 * 29.0;
			float ca1 = cos(a1);
			float sa1 = sin(a1);
			float ca2 = cos(a2);
			float sa2 = sin(a2);

			vec3 ax_u = vec3(ca1 * ca2, sa2, sa1 * ca2);
			vec3 ax_v = normalize(cross(ax_u, vec3(-sa1 * 0.7, ca2 + 0.35, ca1 * 0.7)));
			vec3 wn = normalize(cross(ax_u, ax_v));

			float sz = mix(0.14, 0.23, s3) * mix(0.75, 1.0, scale_k);
			vec3 local_off = ax_u * (VERTEX.x * sz) + ax_v * (VERTEX.y * sz);
			vec3 wp = world_center + local_off;
			vec3 center_local = world_center - MODEL_MATRIX[3].xyz;
			VERTEX = center_local + local_off;

			// Rich legible leaf palette: sunlit olive-green, spring moss, warm autumn gold/amber
			vec3 leaf_green = vec3(0.30, 0.50, 0.14);
			vec3 leaf_olive = vec3(0.54, 0.55, 0.16);
			vec3 leaf_gold = vec3(0.78, 0.48, 0.14);
			float tone_u = fract(s3 * 5.73 + s0 * 1.37);
			vec3 base_col = (tone_u < 0.45)
				? mix(leaf_green, leaf_olive, tone_u / 0.45)
				: mix(leaf_olive, leaf_gold, (tone_u - 0.45) / 0.55);
			base_col *= mix(0.84, 1.12, s1);

			float sun_fac = abs(dot(wn, sun_dir)) * 0.65 + 0.35;
			float dapple = mix(1.0, mix(0.65, 1.25, gi.r), rtx);
			vec3 amb_l = global_ambient_color.rgb * mix(0.90, 1.32, gi.g) * (0.72 + 0.28 * (wn.y * 0.5 + 0.5));
			vec3 sun_l = global_sun_color.rgb * (global_sun_color.a * sun_fac * dapple * (1.0 - overcast * 0.58) * 1.15);
			vec3 translu = base_col * global_sun_color.rgb * (sun_glow * (1.0 - overcast * 0.65) * 0.32 * rtx);
			vec3 bolt_l = vec3(0.62, 0.74, 0.95) * (flash * 0.30);
			vec3 flash_l = vindigo_flashlight_gi(wp, rtx) * 1.75;
			vec3 dyn_l = vindigo_dyn_light(gi_uv, rtx) * 1.35;

			vec3 lit = base_col * (amb_l + sun_l + bolt_l + flash_l + dyn_l) + translu;
			lit = lit / (1.0 + lit * (0.28 * rtx));

			vec3 view_rel = wp - cam_pos;
			float dist_w = length(view_rel);
			vec3 view_dir_w = view_rel / max(dist_w, 0.0001);
			float fa = vindigo_fog_amount(dist_w, wp, night, 0.5, 2.0, 3.0, 0.4);
			vec3 fc = (fa > 0.002) ? vindigo_fog_color_eval(view_dir_w, sun_dir, sun_glow, rtx, flash) : global_fog_color.rgb;
			v_col = mix(lit, fc, fa);
			v_active = 1.0;
		}
	}
}

void fragment() {
	if (v_active <= 0.5) {
		discard;
	}
	vec2 p = UV * 2.0 - 1.0;
	float ay = abs(p.y);
	if (ay >= 0.96) {
		discard;
	}
	float half_w = (1.0 - p.y * p.y) * (0.48 - 0.10 * p.y);
	if (abs(p.x) > half_w) {
		discard;
	}
	float vein = 1.0 - (1.0 - smoothstep(0.0, 0.09, abs(p.x))) * 0.16;
	float d_noise = vindigo_ign_noise(FRAGCOORD.xy);
	vec3 out_col = v_col * vein;
	ALBEDO = max(out_col + vec3(d_noise * vindigo_dither_amp(out_col)), vec3(0.0));
}

