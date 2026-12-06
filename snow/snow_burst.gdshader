shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
// Взрыв снега после встряски. Вся траектория считается тут по семени экземпляра и времени age.
// Первые puff_count экземпляров это мягкие клубы белой пелены, остальные снежинки.
// Время только из uniform age (ставит скрипт). Скрытые экземпляры уходят за камеру (вне экрана).

uniform sampler2D dot_tex : source_color, filter_linear;
uniform float age = 99.0;      // секунд с момента встряски
uniform float power = 1.0;     // сила встряски 0..1
uniform float shake_seed = 0.0; // 0..1, у каждой встряски своё
uniform float spin = 1.0;      // направление вихря: 1 или -1
uniform int puff_count = 48;
uniform float life = 2.6;      // за сколько секунд всё оседает
uniform float dome = 4.6;      // снежинки не выходят за этот радиус от центра шара

varying float v_alpha;
varying vec3 v_tint;
varying float v_sharp;


float hash(float x) {
	return fract(sin(x * 127.1 + 311.7) * 43758.5453);
}


void vertex() {
	vec4 cd = INSTANCE_CUSTOM;
	float r1 = fract(cd.x + shake_seed);
	float r2 = fract(cd.y + shake_seed * 1.7);
	float r3 = cd.z;
	float r4 = cd.w;
	float t = age;
	vec3 pos = vec3(0.0);
	float size = 0.0;
	float alpha = 0.0;
	vec3 tint = vec3(1.0);
	float sharp = 1.0;

	if (INSTANCE_ID < puff_count) {
		// пелена: низкие большие клубы над площадкой, держатся около секунды
		float rad = 3.7 * sqrt(r1);
		float th = TAU * r2;
		pos = vec3(cos(th) * rad, 0.3 + 1.1 * r3 + 0.9 * t, sin(th) * rad);
		size = 2.2 + 1.4 * r4;
		float fade_end = 0.6 + 0.25 * r4;
		alpha = 0.42 * (0.4 + 0.6 * power) * smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(0.12 + 0.15 * r3, fade_end, t));
		tint = vec3(0.96, 0.97, 1.0);
	} else {
		float keep = hash(cd.z * 91.7 + cd.w * 13.3);
		if (keep < mix(0.35, 1.0, power)) {
			bool big = hash(cd.x * 53.1 + cd.w * 7.7) > 0.965;
			float rad = 3.9 * sqrt(r1);
			float th = TAU * r2;
			float h = (1.5 + 3.0 * r4) * (0.45 + 0.55 * power);
			size = mix(0.07, 0.18, hash(cd.x * 3.3 + cd.z * 5.5));
			alpha = 0.95;
			if (big) {
				// несколько крупных размытых у камеры (камера смотрит с +Z)
				th = PI * r2;
				rad = 2.0 + 2.2 * r1;
				h = 0.7 + 1.5 * r4;
				size = 0.45 + 0.35 * r4;
				alpha = 0.28;
			}
			// у края купол низкий: потолок высоты по сфере, чтобы снежинки заполняли купол, а не липли к его стенке
			float ceiling = sqrt(max(dome * dome - rad * rad * 1.5, 0.1)) - 0.3;
			h = min(h, ceiling);
			float rise_t = 0.28 + 0.1 * r4;
			float rise = 1.0 - pow(1.0 - clamp(t / rise_t, 0.0, 1.0), 3.0); // быстрый взлёт, потом замедление
			float t_end = rise_t + (life - rise_t) * (0.5 + 0.5 * hash(cd.y * 17.3 + cd.z * 3.1));
			float u = clamp((t - rise_t) / (t_end - rise_t), 0.0, 1.0);
			float y0 = 0.15 + 0.35 * r3;
			float y_land = 0.12 + 0.1 * r3;
			float y = y_land + (y0 + h * rise - y_land) * (1.0 - pow(u, 1.5)); // у вершины скорость ноль, дальше падает
			float ang = th + spin * (1.0 + 0.8 * r3) * 1.8 * (1.0 - exp(-1.6 * t)) / 1.6;
			float r = rad * (1.0 + 0.1 * rise) + 0.2 * sin(t * 2.5 + r2 * 20.0) * rise;
			pos = vec3(cos(ang) * r, y, sin(ang) * r);
			alpha *= smoothstep(0.0, 0.03, t) * (1.0 - smoothstep(0.55, 1.0, u));
			sharp = 1.8;
		}
	}

	float len = length(pos);
	if (len > dome) {
		pos *= dome / len;
	}
	v_alpha = alpha;
	v_tint = tint;
	v_sharp = sharp;
	if (alpha < 0.003) {
		VERTEX = vec3(0.0, 0.0, 5.0); // за камерой: обрезается, чёрной точки не будет
	} else {
		vec3 view_center = (VIEW_MATRIX * (MODEL_MATRIX * vec4(pos, 1.0))).xyz;
		VERTEX = view_center + vec3(VERTEX.xy * size, 0.0);
		if (INSTANCE_ID < puff_count) {
			VERTEX *= 0.6; // ближе к камере вдоль луча: на экране то же место, но клуб не режется о пол и стены
		}
	}
}


void fragment() {
	float a = clamp(texture(dot_tex, UV).a * v_sharp, 0.0, 1.0) * v_alpha;
	ALBEDO = v_tint;
	ALPHA = a;
}
