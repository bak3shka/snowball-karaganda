shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float d = length(p);
	float shade = (1.0 - smoothstep(0.04, 1.0, d)) * 0.67;
	float contact = (1.0 - smoothstep(0.04, 0.66, length(p * vec2(0.86, 1.6)))) * 0.26;
	COLOR = vec4(0.026, 0.015, 0.012, shade + contact);
}
