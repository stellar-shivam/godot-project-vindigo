shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, blend_mix;

global uniform vec4 global_ambient_color; // a = night factor (0..1)
global uniform vec4 global_fog_color;     // a = fog_end (m)

uniform float cull_dist = 85.0;
uniform float bird_altitude = 22.0;
uniform float flock_radius = 24.0;
uniform float flight_speed = 0.65;

varying float v_alpha;
varying vec2 v_uv;

void vertex() {
	vec3 inst_origin = MODEL_MATRIX[3].xyz;
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 view_rel = inst_origin - cam_pos;
	float dist = length(view_rel);
	float night = clamp(global_ambient_color.a, 0.0, 1.0);
	float max_cull = min(global_fog_color.a * 1.15, cull_dist);

	// Zero cost cull: drop vertices directly to origin if outside view or at night
	float fade = (1.0 - smoothstep(max_cull * 0.70, max_cull, dist)) * (1.0 - smoothstep(0.4, 0.8, night));
	if (fade <= 0.002) {
		VERTEX = vec3(0.0);
		v_alpha = 0.0;
	} else {
		float phase = inst_origin.x * 0.53 + inst_origin.z * 0.89;
		float t = TIME * flight_speed + phase;

		// Flight path loops around each bird's distinct instance origin across terrain AABB
		float bx = sin(t) * flock_radius;
		float bz = sin(t * 2.0) * (flock_radius * 0.5);
		float by = bird_altitude + sin(t * 1.6 + phase) * 2.5;

		// Flight direction vector (velocity tangent)
		float vx = cos(t) * flock_radius * flight_speed;
		float vz = cos(t * 2.0) * 2.0 * (flock_radius * 0.5) * flight_speed;
		vec3 forward = normalize(vec3(vx, 0.0, vz));
		vec3 up = vec3(0.0, 1.0, 0.0);
		vec3 right = normalize(cross(forward, up));

		// Wing flap: outer wing tips flap higher
		float flap_phase = sin(TIME * 7.5 + phase * 2.5);
		float tip_factor = abs(VERTEX.x) * 2.0;
		float wing_lift = flap_phase * tip_factor * 0.35;

		vec3 local_pos = forward * (VERTEX.y * 1.2) + right * (VERTEX.x * 2.0) + up * wing_lift;

		// Transform relative to instance position, NOT world origin
		VERTEX = VERTEX + vec3(bx, by, bz) + local_pos;
		v_alpha = fade;
	}
	v_uv = UV;
}

void fragment() {
	if (v_alpha <= 0.002) {
		discard;
	}

	// Crisp seagull / hawk profile silhouette
	vec2 p = v_uv * 2.0 - 1.0; // -1..1
	float wing_span = abs(p.x);

	// V-shape wings with curved tapering
	float wing_curve = sin(wing_span * 3.14159 * 0.5) * 0.35;
	float wing_thickness = (1.0 - wing_span * 0.8) * 0.38;
	float wing_dist = abs(p.y - wing_curve);

	// Torso & tail
	float body_mask = (abs(p.x) < 0.22 && abs(p.y) < 0.65) ? 1.0 : 0.0;
	float wing_mask = (wing_dist < wing_thickness && wing_span <= 0.98) ? 1.0 : 0.0;

	if (wing_mask < 0.5 && body_mask < 0.5) {
		discard;
	}

	ALBEDO = vec3(0.09, 0.08, 0.09); // Organic feathered dark silhouette
	ALPHA = v_alpha * 0.95;
}
