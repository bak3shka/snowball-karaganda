shader_type spatial;

uniform vec3 dark_grain : source_color = vec3(0.16, 0.069, 0.036);
uniform vec3 light_grain : source_color = vec3(0.40, 0.22, 0.115);
varying vec3 wood_pos;

void vertex() {
	wood_pos = VERTEX;
}

void fragment() {
	float bend = sin(wood_pos.x * 2.8) * 0.16 + sin(wood_pos.z * 1.7) * 0.10;
	float grain_coord = wood_pos.y + bend;
	float band = sin(grain_coord * 74.0 + sin(wood_pos.z * 7.0) * 0.31);
	float grain = smoothstep(-0.78, 0.80, band);
	float pores = sin(grain_coord * 183.0 + wood_pos.x * 12.0) * 0.063;
	ALBEDO = mix(dark_grain, light_grain, clamp(0.20 + grain * 0.49 + pores, 0.0, 1.0));
	ROUGHNESS = 0.35 + grain * 0.15;
	SPECULAR = 0.31;
}
