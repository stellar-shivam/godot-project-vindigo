shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

#include "res://shaders/inc/vindigo_env.gdshaderinc"

uniform float flame_intensity : hint_range(0.2, 3.0) = 1.35;

varying vec3 v_world_p;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	float sway_x = sin(TIME * 4.8 + MODEL_MATRIX[3].x * 2.0 + h * 3.2) * (0.065 * h * h);
	float sway_z = cos(TIME * 3.9 + MODEL_MATRIX[3].z * 2.0 + h * 2.6) * (0.055 * h * h);
	VERTEX.x += sway_x;
	VERTEX.z += sway_z;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_p = wp.xyz;
}

void fragment() {
	// UV.y = 1 at bottom base, 0 at top of flame quad
	float y = clamp(1.0 - UV.y, 0.0, 1.0);
	float x = (UV.x - 0.5) * 2.0;

	// Tapered flame silhouette with upward-scrolling turbulence
	float n1 = vnoise(vec2(x * 3.2, y * 4.5 - TIME * 4.6));
	float n2 = vnoise(vec2(x * 6.4 + 3.1, y * 8.0 - TIME * 7.4));
	float turb = (n1 * 0.65 + n2 * 0.35) - 0.5;

	float half_w = mix(0.56, 0.06, pow(y, 0.82)) + turb * 0.24 * (0.3 + 0.7 * y);
	float d = abs(x + turb * 0.20 * y) / max(half_w, 0.02);
	float shape = clamp(1.0 - d * d, 0.0, 1.0) * smoothstep(0.0, 0.16, y) * (1.0 - smoothstep(0.56, 0.94, y));
	shape = shape * shape;

	// Rising embers in the upper half of the quad (0 extra draw calls)
	vec2 spark_uv = vec2(x * 5.0 + sin(TIME * 2.2 + y * 5.0) * 0.35, y * 7.5 - TIME * 3.1);
	vec2 scell = floor(spark_uv);
	vec2 sf = fract(spark_uv) - 0.5;
	float sh = hash21(scell);
	float spark = 0.0;
	if (sh > 0.78) {
		float pulse = 0.45 + 0.55 * sin(TIME * 9.0 + sh * 40.0);
		float sd = dot(sf, sf);
		spark = max(1.0 - sd * 24.0, 0.0) * smoothstep(0.18, 0.52, y) * (1.0 - y) * pulse * 1.4;
	}

	float hot_core = shape * (1.0 - y * 0.72);
	vec3 outer_col = vec3(1.0, 0.28, 0.03);
	vec3 mid_col = vec3(1.0, 0.56, 0.10);
	vec3 core_col = vec3(1.0, 0.84, 0.42);
	vec3 fire_col = mix(outer_col, mid_col, smoothstep(0.15, 0.65, shape));
	fire_col = mix(fire_col, core_col, smoothstep(0.58, 0.94, hot_core));
	fire_col += vec3(1.0, 0.68, 0.18) * spark;

	float glow = (shape * 0.88 + spark * 0.60) * flame_intensity;
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	glow *= mix(0.45, 1.30, night);

	float dist_w = length(v_world_p - INV_VIEW_MATRIX[3].xyz);
	float fa = vindigo_fog_amount(dist_w, v_world_p, night, 0.5, 2.0, 3.0, 0.4);
	ALBEDO = fire_col * (glow * (1.0 - fa * 0.85));
}
