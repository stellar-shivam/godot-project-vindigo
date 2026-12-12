shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

varying vec3 world_pos;

void vertex() {
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	float wlen2 = dot(global_wind.rg, global_wind.rg);
	vec2 wdir = (wlen2 > 0.01) ? (global_wind.rg * inversesqrt(wlen2)) : vec2(0.86, 0.51);
	float wstr = clamp(global_weather.b, 0.1, 2.5);

	float drift = h * h * (2.6 + wstr * 2.2);
	// Intensified sway and curl animation
	float sway_phase = TIME * 1.55 + h * 3.8;
	float sway_x = sin(sway_phase) * (0.55 * h * (1.0 + h * 0.8));
	float sway_z = cos(sway_phase * 0.85) * (0.42 * h * (1.0 + h * 0.8));
	float curl_x = sin(TIME * 1.85 - h * 7.2) * (0.48 * h);
	float curl_z = cos(TIME * 1.60 - h * 6.5) * (0.48 * h);
	VERTEX.x += wdir.x * drift + curl_x + sway_x;
	VERTEX.z += wdir.y * drift + curl_z + sway_z;
	// Subtle widening with altitude
	VERTEX.xz *= (0.40 + 2.2 * h);

	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	float x = abs(UV.x - 0.5) * 2.0;
	float radial = clamp(1.0 - x * x, 0.0, 1.0);

	float wisp_a = sin(h * 11.0 - TIME * 1.35 + UV.x * 5.2) * 0.5 + 0.5;
	float wisp_b = cos(h * 19.0 - TIME * 2.10 - UV.x * 7.4) * 0.5 + 0.5;
	float wisp = mix(0.55, 1.0, wisp_a * 0.6 + wisp_b * 0.4);

	float env_y = smoothstep(0.01, 0.08, h) * (1.0 - smoothstep(0.85, 1.0, h));

	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float sl2 = dot(global_sun_dir.rgb, global_sun_dir.rgb);
	vec3 sun_dir = (sl2 > 0.01) ? (global_sun_dir.rgb * inversesqrt(sl2)) : vec3(0.4, 0.8, 0.4);

	vec3 view_rel = world_pos - INV_VIEW_MATRIX[3].xyz;
	float dist2_w = dot(view_rel, view_rel);
	float inv_dw = inversesqrt(max(dist2_w, 0.0001));
	float dist_w = dist2_w * inv_dw;
	float fa = vindigo_fog_amount(dist_w, world_pos, night, 0.5, 2.0, 3.0, 0.4);
	float alpha = radial * radial * env_y * wisp * 0.58 * (1.0 - smoothstep(0.55, 0.98, fa));
	if (alpha < 0.01) {
		discard;
	}

	// Smoke reacts to light intensity but is strictly grayscale / desaturated (no rainbow or beacon tint)
	float sun_elev = clamp(dot(sun_dir, vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	float daylight = (1.0 - night) * (0.35 + 0.65 * sun_elev);
	float smoke_lum = clamp(daylight * 0.52 + 0.08, 0.06, 0.68);
	vec3 smoke_base = vec3(0.24, 0.24, 0.25);
	vec3 smoke_lit = vec3(0.62, 0.62, 0.64);
	vec3 smoke_col = mix(smoke_base * smoke_lum, smoke_lit * smoke_lum, wisp * (1.0 - h * 0.35));

	// Desaturate environmental fog color so smoke remains clean neutral gray
	float fog_lum = dot(global_fog_color.rgb, vec3(0.299, 0.587, 0.114));
	vec3 neutral_fog = vec3(fog_lum);
	vec3 out_col = mix(smoke_col, neutral_fog, clamp(fa * 0.75, 0.0, 0.85));
	out_col += vec3(vindigo_ign_noise(FRAGCOORD.xy) * vindigo_dither_amp(out_col));
	ALBEDO = max(out_col, vec3(0.0));
	ALPHA = alpha;
}
