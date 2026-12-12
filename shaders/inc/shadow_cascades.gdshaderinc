// Cascaded 2-level SubViewport RG16 shadow sampling helpers for gl_compatibility (PowerVR GE8320).
// Stage-agnostic safe when using world-space / passed fragcoord parameters.

global uniform sampler2D shadow_near_tex : filter_nearest, repeat_disable, hint_default_white;
global uniform sampler2D shadow_far_tex : filter_nearest, repeat_disable, hint_default_white;
global uniform mat4 shadow_near_vp;
global uniform mat4 shadow_far_vp;
global uniform vec4 shadow_params; // x=near_inv_res, y=far_inv_res, z=active_strength (0..1), w=max_range

highp float _sc_unpack_rg16(vec2 rg) {
	highp float hi = rg.r * 255.0 - 68.0;
	highp float lo = rg.g * 255.0 - 68.0;
	return clamp((hi * 185.0 + lo) / 33484.0, 0.0, 1.0);
}

highp float _sc_depth_from_clip_z(highp float clip_z, highp float clip_w) {
	return (clip_z / max(clip_w, 0.0001)) * 0.5 + 0.5;
}

// Orthographic projection helpers for vertex() — zero matrix multiply in fragment()/light().
highp vec3 sc_project_near_uvz(highp vec3 world_pos, vec3 world_normal) {
	highp vec4 c = shadow_near_vp * vec4(world_pos + world_normal * 0.055, 1.0);
	return vec3(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5, c.z * 0.5 + 0.5);
}

highp vec3 sc_project_far_uvz(highp vec3 world_pos, vec3 world_normal) {
	highp vec4 c = shadow_far_vp * vec4(world_pos + world_normal * 0.16, 1.0);
	return vec3(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5, c.z * 0.5 + 0.5);
}

// Branchless 0-trig triangle-wave IGN direction vector (eliminates cos/sin in fragment/light).
vec2 _sc_rot_from_ign(mediump float ign) {
	mediump float q = fract(ign + 0.25);
	return vec2(abs(ign * 4.0 - 2.0) - 1.0, abs(q * 4.0 - 2.0) - 1.0);
}

mediump float _sc_compare_near(highp vec2 uv, highp float ref_depth) {
	highp float d = _sc_unpack_rg16(textureLod(shadow_near_tex, uv, 0.0).rg);
	return step(ref_depth, d + 0.00001);
}

mediump float _sc_compare_far(highp vec2 uv, highp float ref_depth) {
	highp float d = _sc_unpack_rg16(textureLod(shadow_far_tex, uv, 0.0).rg);
	return step(ref_depth, d + 0.00001);
}

mediump float _sc_sample_near_pcf2(highp vec2 uv, highp float ref_depth, highp float texel_uv, vec2 rot_xy) {
	highp vec2 o1 = rot_xy * (texel_uv * 0.80);
	highp vec2 o2 = vec2(-rot_xy.y, rot_xy.x) * (texel_uv * 0.80);
	mediump float s0 = _sc_compare_near(uv + o1, ref_depth);
	mediump float s1 = _sc_compare_near(uv - o2, ref_depth);
	return (s0 + s1) * 0.5;
}

mediump float _sc_sample_far_pcf2(highp vec2 uv, highp float ref_depth, highp float texel_uv, vec2 rot_xy) {
	highp vec2 o1 = rot_xy * (texel_uv * 0.80);
	highp vec2 o2 = vec2(-rot_xy.y, rot_xy.x) * (texel_uv * 0.80);
	mediump float s0 = _sc_compare_far(uv + o1, ref_depth);
	mediump float s1 = _sc_compare_far(uv - o2, ref_depth);
	return (s0 + s1) * 0.5;
}

// Fast vertex-interpolated shadow lookup: ZERO mat4*vec4 and ZERO trig in fragment()/light().
mediump float sample_cascaded_shadow_uvz_screen(highp vec3 uvz_n, highp vec3 uvz_f, mediump float abs_ndl, vec2 frag_xy) {
	if (shadow_params.z <= 0.001) {
		return 1.0;
	}
	mediump float slope = 1.0 - abs_ndl;
	mediump float ign = fract(52.9829189 * fract(dot(frag_xy, vec2(0.06711056, 0.00583715))));
	vec2 rot_xy = _sc_rot_from_ign(ign);

	highp vec2 uv_n = uvz_n.xy;
	highp float edge_dist = max(abs(uv_n.x - 0.5), abs(uv_n.y - 0.5));

	// Fast 1-tap IGN jittered mode (strictly 1 texture fetch/pixel via IGN cascade edge dither)
	if (shadow_params.x < 0.0) {
		highp float n_texel = abs(shadow_params.x);
		if (edge_dist < mix(0.41, 0.47, ign)) {
			highp float ref_n = uvz_n.z - (0.0011 + slope * 0.0015);
			return mix(1.0, _sc_compare_near(uv_n + rot_xy * (n_texel * 0.60), ref_n), shadow_params.z);
		}
		highp vec2 uv_f_1 = uvz_f.xy;
		highp float far_edge_1 = max(abs(uv_f_1.x - 0.5), abs(uv_f_1.y - 0.5));
		if (far_edge_1 < 0.49) {
			highp float ref_f_1 = uvz_f.z - (0.0024 + slope * 0.0030);
			mediump float s_f = _sc_compare_far(uv_f_1 + rot_xy * (shadow_params.y * 0.60), ref_f_1);
			mediump float fade_f = smoothstep(0.49, 0.39, far_edge_1);
			return mix(1.0, mix(1.0, s_f, fade_f), shadow_params.z);
		}
		return 1.0;
	}

	mediump float near_shad = 1.0;
	if (edge_dist < 0.47) {
		highp float ref_n = uvz_n.z - (0.0011 + slope * 0.0015);
		near_shad = _sc_sample_near_pcf2(uv_n, ref_n, shadow_params.x, rot_xy);
		if (edge_dist < 0.41) {
			return mix(1.0, near_shad, shadow_params.z);
		}
	}

	highp vec2 uv_f = uvz_f.xy;
	highp float far_edge = max(abs(uv_f.x - 0.5), abs(uv_f.y - 0.5));
	mediump float far_shad = 1.0;
	if (far_edge < 0.49) {
		highp float ref_f = uvz_f.z - (0.0024 + slope * 0.0030);
		far_shad = _sc_sample_far_pcf2(uv_f, ref_f, shadow_params.y, rot_xy);
		mediump float edge_fade = smoothstep(0.49, 0.39, far_edge);
		far_shad = mix(1.0, far_shad, edge_fade);
	}

	mediump float casc_blend = smoothstep(0.41, 0.47, edge_dist);
	return mix(1.0, mix(near_shad, far_shad, casc_blend), shadow_params.z);
}

// Strictly 1-tap hard shadow from vertex-projected Near+Far UVs (for vindigo_base).
mediump float sample_cascaded_shadow_uvz_hard(highp vec3 uvz_n, highp vec3 uvz_f) {
	if (shadow_params.z <= 0.001) {
		return 1.0;
	}
	highp float edge_n = max(abs(uvz_n.x - 0.5), abs(uvz_n.y - 0.5));
	if (edge_n < 0.47) {
		return mix(1.0, _sc_compare_near(uvz_n.xy, uvz_n.z - 0.0014), shadow_params.z);
	}
	highp float edge_f = max(abs(uvz_f.x - 0.5), abs(uvz_f.y - 0.5));
	if (edge_f < 0.48) {
		mediump float s_f = _sc_compare_far(uvz_f.xy, uvz_f.z - 0.0028);
		mediump float fade_f = smoothstep(0.48, 0.39, edge_f);
		return mix(1.0, mix(1.0, s_f, fade_f), shadow_params.z);
	}
	return 1.0;
}

// Ultra-lean Near-only 1-tap hard shadow for high-overdraw grass (0 Far lookups, 0 mat4).
mediump float sample_cascaded_shadow_uvz_near_hard(highp vec3 uvz_n) {
	if (shadow_params.z <= 0.001) {
		return 1.0;
	}
	highp float edge_n = max(abs(uvz_n.x - 0.5), abs(uvz_n.y - 0.5));
	if (edge_n >= 0.47) {
		return 1.0;
	}
	mediump float edge_fade = smoothstep(0.47, 0.39, edge_n);
	return mix(1.0, mix(1.0, _sc_compare_near(uvz_n.xy, uvz_n.z - 0.0014), edge_fade), shadow_params.z);
}

// Legacy fallback: Rotated 2-tap IGN PCF (shadow_params.x > 0) or 1-tap IGN (shadow_params.x < 0) without vertex varyings.
mediump float sample_cascaded_shadow_screen(vec3 world_pos, vec3 world_normal, vec3 light_dir, vec2 frag_xy) {
	if (shadow_params.z <= 0.001) {
		return 1.0;
	}
	highp vec3 wp = world_pos;
	mediump float abs_ndl = clamp(abs(dot(world_normal, light_dir)), 0.0, 1.0);
	mediump float slope = 1.0 - abs_ndl;

	mediump float ign = fract(52.9829189 * fract(dot(frag_xy, vec2(0.06711056, 0.00583715))));
	vec2 rot_xy = _sc_rot_from_ign(ign);

	highp vec3 wp_near = wp + world_normal * (0.045 + slope * 0.045);
	highp vec4 clip_n = shadow_near_vp * vec4(wp_near, 1.0);
	highp vec2 uv_n = vec2(clip_n.x * 0.5 + 0.5, 0.5 - clip_n.y * 0.5);
	highp float edge_dist = max(abs(uv_n.x - 0.5), abs(uv_n.y - 0.5));

	if (shadow_params.x < 0.0) {
		highp float n_texel = abs(shadow_params.x);
		if (edge_dist < mix(0.41, 0.47, ign)) {
			highp float ref_n = _sc_depth_from_clip_z(clip_n.z, clip_n.w) - (0.0011 + slope * 0.0015);
			return mix(1.0, _sc_compare_near(uv_n + rot_xy * (n_texel * 0.60), ref_n), shadow_params.z);
		}
		highp vec3 wp_far_1 = wp + world_normal * (0.14 + slope * 0.14);
		highp vec4 clip_f_1 = shadow_far_vp * vec4(wp_far_1, 1.0);
		highp vec2 uv_f_1 = vec2(clip_f_1.x * 0.5 + 0.5, 0.5 - clip_f_1.y * 0.5);
		highp float far_edge_1 = max(abs(uv_f_1.x - 0.5), abs(uv_f_1.y - 0.5));
		if (far_edge_1 < 0.49) {
			highp float ref_f_1 = _sc_depth_from_clip_z(clip_f_1.z, clip_f_1.w) - (0.0024 + slope * 0.0030);
			mediump float s_f = _sc_compare_far(uv_f_1 + rot_xy * (shadow_params.y * 0.60), ref_f_1);
			mediump float fade_f = smoothstep(0.49, 0.39, far_edge_1);
			return mix(1.0, mix(1.0, s_f, fade_f), shadow_params.z);
		}
		return 1.0;
	}

	mediump float near_shad = 1.0;
	if (edge_dist < 0.47) {
		highp float ref_n = _sc_depth_from_clip_z(clip_n.z, clip_n.w) - (0.0011 + slope * 0.0015);
		near_shad = _sc_sample_near_pcf2(uv_n, ref_n, shadow_params.x, rot_xy);
		if (edge_dist < 0.41) {
			return mix(1.0, near_shad, shadow_params.z);
		}
	}

	highp vec3 wp_far = wp + world_normal * (0.14 + slope * 0.14);
	highp vec4 clip_f = shadow_far_vp * vec4(wp_far, 1.0);
	highp vec2 uv_f = vec2(clip_f.x * 0.5 + 0.5, 0.5 - clip_f.y * 0.5);
	highp float far_edge = max(abs(uv_f.x - 0.5), abs(uv_f.y - 0.5));

	mediump float far_shad = 1.0;
	if (far_edge < 0.49) {
		highp float ref_f = _sc_depth_from_clip_z(clip_f.z, clip_f.w) - (0.0024 + slope * 0.0030);
		far_shad = _sc_sample_far_pcf2(uv_f, ref_f, shadow_params.y, rot_xy);
		mediump float edge_fade = smoothstep(0.49, 0.39, far_edge);
		far_shad = mix(1.0, far_shad, edge_fade);
	}

	mediump float casc_blend = smoothstep(0.41, 0.47, edge_dist);
	mediump float shad = mix(near_shad, far_shad, casc_blend);
	return mix(1.0, shad, shadow_params.z);
}

// 3-arg variant using deterministic world-space IGN hash (stage-agnostic).
mediump float sample_cascaded_shadow(vec3 world_pos, vec3 world_normal, vec3 light_dir) {
	vec2 pseudo_xy = world_pos.xz * 37.0 + vec2(world_pos.y * 19.0, -world_pos.y * 13.0);
	return sample_cascaded_shadow_screen(world_pos, world_normal, light_dir, pseudo_xy);
}

// Strictly 1-tap hard shadow (0 extra PCF taps, single cascade per pixel) for high-overdraw grass.
mediump float sample_cascaded_shadow_hard(vec3 world_pos, vec3 world_normal, vec3 light_dir) {
	if (shadow_params.z <= 0.001) {
		return 1.0;
	}
	highp vec4 clip_n = shadow_near_vp * vec4(world_pos + vec3(0.0, 0.05, 0.0), 1.0);
	highp vec2 uv_n = vec2(clip_n.x * 0.5 + 0.5, 0.5 - clip_n.y * 0.5);
	highp float edge_n = max(abs(uv_n.x - 0.5), abs(uv_n.y - 0.5));
	if (edge_n < 0.47) {
		highp float ref_n = _sc_depth_from_clip_z(clip_n.z, clip_n.w) - 0.0014;
		return mix(1.0, _sc_compare_near(uv_n, ref_n), shadow_params.z);
	}
	highp vec4 clip_f = shadow_far_vp * vec4(world_pos + vec3(0.0, 0.14, 0.0), 1.0);
	highp vec2 uv_f = vec2(clip_f.x * 0.5 + 0.5, 0.5 - clip_f.y * 0.5);
	highp float edge_f = max(abs(uv_f.x - 0.5), abs(uv_f.y - 0.5));
	if (edge_f < 0.48) {
		highp float ref_f = _sc_depth_from_clip_z(clip_f.z, clip_f.w) - 0.0028;
		return mix(1.0, _sc_compare_far(uv_f, ref_f), shadow_params.z);
	}
	return 1.0;
}
