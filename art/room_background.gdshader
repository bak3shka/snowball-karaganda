shader_type canvas_item;
render_mode unshaded;

float hash(float n) {
	return fract(sin(n * 127.1 + 17.7) * 43758.5453);
}

float box_mask(vec2 p, vec2 center, vec2 half_size, float feather) {
	vec2 edge = abs(p - center) - half_size;
	return 1.0 - smoothstep(-feather, feather, max(edge.x, edge.y));
}

float buildings(vec2 p, float columns, float baseline, float seed) {
	float column = floor(p.x * columns);
	float x = fract(p.x * columns);
	float roof = baseline - mix(0.08, 0.31, hash(column + seed));
	float facade = smoothstep(0.02, 0.045, x) * (1.0 - smoothstep(0.90, 0.93, x));
	float main = facade * smoothstep(roof, roof + 0.012, p.y);
	float raised = box_mask(vec2(x, p.y), vec2(0.53, roof - 0.007), vec2(0.18, 0.026), 0.012);
	return max(main, raised);
}

float snowfall(vec2 p, vec2 cells, float speed, float seed) {
	p.x += sin(p.y * 8.0 + TIME * 0.35 + seed) * 0.010;
	vec2 grid = (p - vec2(0.0, TIME * speed)) * cells;
	vec2 cell = floor(grid);
	float id = cell.x + cell.y * 57.0 + seed;
	vec2 center = vec2(0.2 + 0.6 * hash(id), 0.2 + 0.6 * hash(id + 8.0));
	float distance_to_flake = length(fract(grid) - center);
	float size = mix(0.016, 0.042, hash(id + 14.0));
	return (1.0 - smoothstep(size, size * 2.1, distance_to_flake)) * hash(id + 18.0);
}

void fragment() {
	vec2 uv = UV;
	float right_light = exp(-dot((uv - vec2(0.78, 0.69)) * vec2(2.1, 1.7), (uv - vec2(0.78, 0.69)) * vec2(2.1, 1.7)));
	vec3 room = vec3(0.079, 0.046, 0.041) + vec3(0.095, 0.049, 0.027) * right_light;

	// A matte wood tabletop with broad grain keeps the foreground quiet.
	float table = smoothstep(0.698, 0.720, uv.y);
	float grain = sin(uv.y * 340.0 + sin(uv.x * 9.0 + uv.y * 11.0) * 1.5);
	grain += 0.45 * sin(uv.y * 711.0 + uv.x * 16.0 + sin(uv.x * 17.0) * 1.6);
	vec3 wood = vec3(0.115, 0.061, 0.037) + right_light * vec3(0.143, 0.082, 0.036);
	wood += grain * vec3(0.006, 0.003, 0.002);
	room = mix(room, wood, table);

	// Two soft rows of roofs seen through the blue window.
	vec2 p = (uv - vec2(0.49, 0.075)) / vec2(0.42, 0.60);
	float surround = box_mask(p, vec2(0.5), vec2(0.558, 0.557), 0.019);
	float frame = box_mask(p, vec2(0.5), vec2(0.536, 0.531), 0.007);
	float aperture = box_mask(p, vec2(0.5), vec2(0.5), 0.004);
	vec3 sky = mix(vec3(0.042, 0.09, 0.173), vec3(0.168, 0.283, 0.424), smoothstep(0.06, 1.0, p.y));
	sky += vec3(0.025, 0.042, 0.065) * (1.0 - smoothstep(0.0, 0.49, length((p - vec2(0.30, 0.28)) * vec2(1.0, 0.82))));
	float distant = buildings(p, 19.0, 0.89, 29.0);
	float near = buildings(p + vec2(0.024, 0.0), 11.0, 1.03, 74.0);
	sky = mix(sky, vec3(0.062, 0.117, 0.211), distant * 0.86);
	sky = mix(sky, vec3(0.037, 0.069, 0.128), near * 0.91);
	vec2 windows = p * vec2(45.0, 31.0);
	vec2 window_id = floor(windows);
	float lamp = box_mask(fract(windows), vec2(0.5), vec2(0.087, 0.15), 0.14);
	lamp *= step(0.86, hash(window_id.x + window_id.y * 61.0)) * near;
	sky += vec3(0.51, 0.28, 0.096) * lamp * 0.42;
	sky += vec3(0.62, 0.76, 0.97) * (0.38 * snowfall(p, vec2(24.0, 22.0), 0.074, 5.0)
		+ 0.55 * snowfall(p, vec2(14.0, 13.0), 0.125, 91.0));
	float crossbar = max(box_mask(p, vec2(0.47, 0.5), vec2(0.018, 0.52), 0.005),
		box_mask(p, vec2(0.5, 0.60), vec2(0.52, 0.022), 0.006));
	vec3 frame_color = vec3(0.138, 0.086, 0.055) + vec3(0.083, 0.046, 0.020) * right_light;
	room *= 1.0 - 0.47 * surround;
	room = mix(room, frame_color, frame);
	room = mix(room, sky, aperture * (1.0 - crossbar));
	float sill = box_mask(p, vec2(0.5, 1.032), vec2(0.56, 0.025), 0.01);
	room = mix(room, frame_color * 1.20, sill);

	// Defocused fairy lights stay left of the board and away from its labels.
	for (int i = 0; i < 8; i++) {
		float n = float(i);
		vec2 lamp_pos = vec2(0.014 + n * 0.035, 0.075 + sin(n * 0.46) * 0.084 + hash(n + 43.0) * 0.019);
		vec2 offset = (uv - lamp_pos) * vec2(1.75, 1.0);
		float distance_to_lamp = length(offset);
		float radius = 0.014 + 0.012 * hash(n + 81.0);
		float bokeh = 1.0 - smoothstep(radius * 0.34, radius, distance_to_lamp);
		float glow = 1.0 - smoothstep(0.0, radius * 2.9, distance_to_lamp);
		vec3 amber = mix(vec3(0.66, 0.29, 0.085), vec3(0.92, 0.63, 0.26), hash(n + 1.0));
		room += amber * (0.35 * bokeh + 0.12 * glow);
	}

	float vignette = smoothstep(0.27, 0.73, length((uv - vec2(0.54, 0.45)) * vec2(1.05, 1.0)));
	COLOR = vec4(room * (1.0 - 0.49 * vignette), 1.0);
}
