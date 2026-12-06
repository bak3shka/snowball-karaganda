shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;

uniform bool simple_glass = false;

float pane(vec2 p, vec2 size, float feather) {
	vec2 edge = abs(p) - size;
	return 1.0 - smoothstep(-feather, feather, max(edge.x, edge.y));
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 view = normalize(VIEW);
	float facing = clamp(dot(n, view), 0.0, 1.0);
	if (simple_glass) {
		float edge = 1.0 - facing;
		float rim = edge * edge;
		ALBEDO = vec3(0.57, 0.75, 0.89);
		ALPHA = rim * rim * 0.57;
	} else {
		float rim = pow(1.0 - facing, 4.8);
		float edge = pow(1.0 - facing, 16.0);
		vec3 r = reflect(-view, n);
		vec2 uv = vec2(dot(r, vec3(0.95, -0.12, -0.29)), dot(r, vec3(0.16, 0.94, 0.30)));
		// The cold window and the warm light leave separate reflections on the glass.
		vec2 window_uv = uv - vec2(-0.42, 0.51);
		float window = pane(window_uv, vec2(0.29, 0.195), 0.026);
		window *= smoothstep(0.018, 0.044, abs(window_uv.x)) * smoothstep(0.010, 0.034, abs(window_uv.y));
		window *= smoothstep(-0.20, 0.38, r.z) * smoothstep(0.1, 0.53, n.y);
		float lamp = pow(max(dot(r, normalize(vec3(0.75, 0.26, 0.60))), 0.0), 46.0);
		float shoulder = exp(-pow(abs(n.x + 0.57 + n.y * 0.30) * 19.0, 2.0));
		shoulder *= smoothstep(0.25, 0.49, n.y) * (1.0 - smoothstep(0.63, 0.88, n.y));
		vec3 cold = mix(vec3(0.36, 0.55, 0.73), vec3(0.78, 0.90, 1.0), max(max(edge, window), shoulder));
		ALBEDO = mix(cold, vec3(1.0, 0.70, 0.40), lamp * 0.84);
		ALPHA = 0.006 + rim * 0.32 + edge * 0.31 + window * 0.24 + lamp * 0.23 + shoulder * 0.17;
	}
}
