shader_type spatial;
// Снег и пол одним мешем. Высоты, пол и поток читает ВЕРШИННЫЙ шейдер (texelFetch, квадратичный
// B-сплайн: гладкий, без ступенек). Фрагмент не читает данные сетки, только мелкие текстуры шума.
// Зерно, комья и полосы едут вместе со снегом (flow map, две фазы), там где снег лежит, стоят на месте.

uniform sampler2D surface_tex : filter_nearest;  // R: пол + снег
uniform sampler2D ground_tex : filter_nearest;   // R: пол, G: лёд 0..1
uniform sampler2D flow_tex : filter_nearest;     // RG: поток q (м2/с) через грань +X и +Z от клетки
uniform sampler2D noise_grad : filter_linear_mipmap, repeat_enable; // RG: градиент комьев, BA: градиента зерна
uniform sampler2D noise_val : filter_linear_mipmap, repeat_enable;  // R: высота комьев, G: зерно, B и A: шум
uniform int grid_size = 64;
uniform float radius = 5.0;

// Сцена освещена холодным окружением, поэтому альбедо снега чуть тёплое: на экране выходит белым.
uniform vec3 snow_color : source_color = vec3(1.0, 0.96, 0.9);
uniform vec3 shadow_color : source_color = vec3(0.84, 0.86, 0.94);
uniform vec3 floor_color : source_color = vec3(0.34, 0.27, 0.24);
uniform vec3 ice_color : source_color = vec3(0.50, 0.76, 0.98);
uniform vec3 ice_snow_color : source_color = vec3(0.60, 0.82, 1.0);
uniform vec3 base_color : source_color = vec3(0.09, 0.08, 0.13);
uniform bool courtyard_guides = false;
uniform bool clean_snow = false;
uniform vec4 courtyard_pit;
uniform vec4 courtyard_mound;
uniform float courtyard_open = 1.0;

const float PERIOD = 0.9;        // секунд на один цикл фазы потока
const float MAX_SPEED = 3.5;     // м/с, выше не рисуем
const float GRAD_DECODE = 6.25;  // обратно к кодированию в snow_surface.gd (std градиента = 1)
const float LUMP_SCALE = 0.2;    // комья: тайл шума 5 м
const float GRAIN_SCALE = 1.1;   // зерно: тайл шума 0.9 м
const float STREAK_COARSE = 0.5; // длинные гребни по течению
const float STREAK_FINE = 0.9;   // мелкие полосы

varying vec3 v_lpos;
varying vec3 v_skirt;  // x: юбка, y: пол на краю, z: высота снега на краю
varying vec2 v_slope;  // градиент высоты
varying float v_lap;   // лапласиан высоты (впадины)
varying vec3 v_gid;    // пол, лёд, глубина снега (чуть внутри круга)
varying vec3 v_flow;   // скорость снега xz (м/с), z: граница движущегося снега 0..1

vec2 fetch2(sampler2D t, ivec2 p) {
	p = clamp(p, ivec2(0), ivec2(grid_size - 1));
	return texelFetch(t, p, 0).rg;
}

// Веса квадратичного B-сплайна по трём клеткам. d: сдвиг от центра ближайшей клетки, -0.5..0.5.
vec3 bs_w(float d) {
	return vec3(0.5 * (0.5 - d) * (0.5 - d), 0.75 - d * d, 0.5 * (0.5 + d) * (0.5 + d));
}

vec3 bs_d(float d) {
	return vec3(d - 0.5, -2.0 * d, d + 0.5);
}

// Высота (x), производные по индексу клетки (yz), вторая производная (w). 9 выборок.
// f: позиция в индексах клеток, центр клетки это целое число.
vec4 spline_h(vec2 f) {
	vec2 c = floor(f + 0.5);
	vec2 d = f - c;
	vec3 wx = bs_w(d.x);
	vec3 wz = bs_w(d.y);
	vec3 dx = bs_d(d.x);
	vec3 dz = bs_d(d.y);
	vec3 ddx = vec3(1.0, -2.0, 1.0);
	ivec2 p = ivec2(c) - ivec2(1);
	vec4 r = vec4(0.0);
	for (int j = 0; j < 3; j++) {
		for (int i = 0; i < 3; i++) {
			float v = fetch2(surface_tex, p + ivec2(i, j)).r;
			r.x += v * wx[i] * wz[j];
			r.y += v * dx[i] * wz[j];
			r.z += v * wx[i] * dz[j];
			r.w += v * (ddx[i] * wz[j] + wx[i] * ddx[j]);
		}
	}
	return r;
}

// Значение двух каналов (пол, лёд). 9 выборок.
vec2 spline_g(vec2 f) {
	vec2 c = floor(f + 0.5);
	vec2 d = f - c;
	vec3 wx = bs_w(d.x);
	vec3 wz = bs_w(d.y);
	ivec2 p = ivec2(c) - ivec2(1);
	vec2 r = vec2(0.0);
	for (int j = 0; j < 3; j++) {
		for (int i = 0; i < 3; i++) {
			r += fetch2(ground_tex, p + ivec2(i, j)) * (wx[i] * wz[j]);
		}
	}
	return r;
}

// Поток q (xy) и градиент его длины (zw, по индексу клетки). 9 выборок.
vec4 spline_q(vec2 f) {
	vec2 c = floor(f + 0.5);
	vec2 d = f - c;
	vec3 wx = bs_w(d.x);
	vec3 wz = bs_w(d.y);
	vec3 dx = bs_d(d.x);
	vec3 dz = bs_d(d.y);
	ivec2 p = ivec2(c) - ivec2(1);
	vec4 r = vec4(0.0);
	for (int j = 0; j < 3; j++) {
		for (int i = 0; i < 3; i++) {
			vec2 q = fetch2(flow_tex, p + ivec2(i, j));
			float m = length(q);
			r.xy += q * (wx[i] * wz[j]);
			r.z += m * dx[i] * wz[j];
			r.w += m * wx[i] * dz[j];
		}
	}
	return r;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec2 xz = VERTEX.xz;
	float cell = 2.0 * radius / float(grid_size);
	vec2 f = (xz + vec2(radius)) / cell - 0.5;
	vec4 hs = spline_h(f);
	v_slope = vec2(0.0);
	v_lap = 0.0;
	v_gid = vec3(0.0);
	v_flow = vec3(0.0);
	if (COLOR.r > 0.5) {
		// Юбка: верх на краю по высоте снега, низ на дне.
		VERTEX.y = COLOR.g > 0.5 ? hs.x : -1.2;
		v_skirt = vec3(1.0, spline_g(f).x, hs.x);
	} else {
		VERTEX.y = hs.x;
		v_skirt = vec3(0.0);
		v_slope = hs.yz / cell;
		v_lap = hs.w / (cell * cell);
		// У края глубину, лёд и поток берём чуть внутри круга: за ним клетки заблокированы.
		float rl = length(xz);
		float k = min(1.0, (radius - 1.2 * cell) / max(rl, 0.001));
		vec2 fs = f;
		float hin = hs.x;
		if (k < 1.0) {
			fs = (xz * k + vec2(radius)) / cell - 0.5;
			hin = spline_h(fs).x;
		}
		vec2 g = spline_g(fs);
		float depth = max(hin - g.x, 0.0);
		v_gid = vec3(g, depth);
		if (courtyard_guides) {
			// The visual mound recedes as snow leaves the donor area.
			vec2 p = (xz - courtyard_mound.xy) / courtyard_mound.zw;
			float mound = max(1.0 - dot(p, p), 0.0);
			float amplitude = 0.48 * smoothstep(0.06, 0.30, depth);
			VERTEX.y += amplitude * mound * mound;
			v_slope -= 4.0 * amplitude * mound * p / courtyard_mound.zw;
		}
		vec4 q = spline_q(fs);
		float thick = smoothstep(0.03, 0.1, depth);
		vec2 vel = q.xy / max(depth, 0.08) * thick;
		float sp = length(vel);
		vel *= smoothstep(0.04, 0.2, sp) * min(1.0, MAX_SPEED / max(sp, 0.001));
		float front = smoothstep(0.25, 1.1, length(q.zw) / cell * 0.4) * thick;
		v_flow = vec3(vel, front);
	}
	v_lpos = VERTEX;
}

// Узор в точке: градиент комьев, градиент зерна, высота комьев.
void pat(vec2 uv, out vec2 gl, out vec2 gg, out float lv) {
	gl = (texture(noise_grad, uv * LUMP_SCALE).rg - 0.5) * GRAD_DECODE;
	gg = (texture(noise_grad, uv * GRAIN_SCALE).ba - 0.5) * GRAD_DECODE;
	lv = texture(noise_val, uv * LUMP_SCALE).r - 0.5;
}

// Полосы вдоль течения: узор растянут по скорости. Градиент уже в осях xz.
vec2 streak(vec2 uv, vec2 dir, float stretch, float scale, bool coarse) {
	vec2 perp = vec2(-dir.y, dir.x);
	vec2 q = vec2(dot(uv, dir) / (1.0 + stretch), dot(uv, perp)) * scale;
	vec4 t = texture(noise_grad, q);
	vec2 g = ((coarse ? t.rg : t.ba) - 0.5) * GRAD_DECODE;
	return dir * (g.x / (1.0 + stretch)) + perp * g.y;
}

void fragment() {
	vec3 lp = v_lpos;
	vec3 albedo;
	vec3 n_local;
	float rough = 0.85;
	float spec = 0.15;
	float sparkle = 0.0;
	float glow = 0.0;
	vec3 guide_light = vec3(0.0);
	if (v_skirt.x > 0.5) {
		// Срез сбоку: снег над полом, тёмное основание ниже.
		n_local = vec3(normalize(lp.xz), 0.0).xzy;
		float above = smoothstep(v_skirt.y - 0.02, v_skirt.y + 0.03, lp.y);
		float rim_line = 1.0 - smoothstep(0.0, 0.12, abs(lp.y - v_skirt.y + 0.05));
		vec3 layer = mix(snow_color, shadow_color, 0.25 + 0.15 * sin(lp.y * 25.0));
		vec3 below = mix(base_color, floor_color * 0.6, rim_line);
		albedo = mix(below, layer, above);
	} else {
		vec2 xz = lp.xz;
		float depth = v_gid.z;
		float gnd = v_gid.x;
		// Широкая рваная граница снег/пол: клетки сетки не видны.
		float edge_n = texture(noise_val, xz * 0.31).b * 0.6 + texture(noise_val, xz * 0.83 + 0.37).a * 0.4 - 0.5;
		float snow_a = smoothstep(0.0, 0.16, depth + edge_n * 0.09 * (1.0 - clamp(-gnd * 30.0, 0.0, 1.0)));
		vec2 slope = v_slope;
		// Крутой снежный склон (стенка ямы) всегда снег: без тёмной бахромы.
		snow_a = max(snow_a, smoothstep(0.15, 0.5, length(slope)) * smoothstep(-0.02, 0.04, depth));

		// Течение: два узора со сдвигом фаз на полпериода. Скорость 0 даёт неподвижный узор.
		vec2 vel = v_flow.xy;
		float spd = length(vel);
		float fast = smoothstep(0.3, 2.2, spd);
		float ph0 = fract(TIME / PERIOD);
		float ph1 = fract(TIME / PERIOD + 0.5);
		float w0 = 1.0 - abs(2.0 * ph0 - 1.0);
		float w1 = 1.0 - w0;
		vec2 uv0 = xz - vel * (ph0 * PERIOD);
		vec2 uv1 = xz - vel * (ph1 * PERIOD);
		vec2 gl0; vec2 gg0; float lv0;
		vec2 gl1; vec2 gg1; float lv1;
		pat(uv0, gl0, gg0, lv0);
		pat(uv1, gl1, gg1, lv1);
		// Смесь двух узоров теряет контраст: поднимаем его, но только при движении.
		float boost = mix(1.0, 1.0 / sqrt(w0 * w0 + w1 * w1), smoothstep(0.1, 0.8, spd));
		vec2 gl = (gl0 * w0 + gl1 * w1) * boost;
		vec2 gg = (gg0 * w0 + gg1 * w1) * boost;
		float lv = (lv0 * w0 + lv1 * w1) * boost;

		// Лежащий снег: мягкие толстые комья. Бегущий: рваное зерно и полосы вдоль течения.
		vec2 dir = spd > 0.001 ? vel / spd : vec2(1.0, 0.0);
		float stretch = 1.0 + 1.8 * fast;
		vec2 gc = (streak(uv0, dir, stretch * 2.0, STREAK_COARSE, true) * w0 + streak(uv1, dir, stretch * 2.0, STREAK_COARSE, true) * w1) * boost;
		vec2 gs = (streak(uv0, dir, stretch, STREAK_FINE, false) * w0 + streak(uv1, dir, stretch, STREAK_FINE, false) * w1) * boost;
		slope += gl * mix(0.17, 0.12, fast) * snow_a;
		slope += gg * mix(0.05, 0.1, fast) * snow_a;
		slope += gc * 0.22 * fast * snow_a;
		slope += gs * 0.1 * fast * snow_a;
		if (clean_snow) {
			// Soften lighting from steep render normals at the edge of the snow field.
			float edge_blend = smoothstep(radius - 0.8, radius - 0.08, length(xz));
			slope *= mix(0.62, 0.24, edge_blend);
		}
		n_local = normalize(vec3(-slope.x, 1.0, -slope.y));

		// Впадины: лапласиан по высоте, лёгкая прохладная тень.
		float hollow = clamp(v_lap * 0.04, 0.0, 1.0);
		vec3 snow = mix(snow_color, shadow_color, hollow * 0.7);
		snow = mix(snow, shadow_color, 0.12 * (1.0 - smoothstep(0.05, 0.5, depth)));
		snow = mix(snow, shadow_color, clamp(length(v_slope) * 0.9, 0.0, 0.35));
		// Комья: понижения чуть холоднее. На бегущем снегу меньше: он светлее и пышнее.
		snow = mix(snow, shadow_color, clamp(-lv * 1.1, 0.0, 0.35) * (1.0 - 0.3 * fast));
		snow = mix(snow, vec3(1.0, 0.985, 0.96), fast * 0.4);
		// Граница бегущего снега: светлая кромка, видно куда и где он идёт.
		float front = v_flow.z;
		snow = mix(snow, vec3(1.0), front * 0.55);
		glow = fast * 0.1 + front * 0.12;
		// Пол: тёмный в ямах, лёд синий и глянцевый.
		float pit = clamp(-gnd / 1.0, 0.0, 1.0);
		float floor_noise = texture(noise_val, xz * 0.19).a;
		vec3 floorc = floor_color * (0.9 + 0.2 * floor_noise);
		floorc *= mix(1.0, 0.18, pit);
		if (courtyard_guides) {
			// Exposed ground stays pale. The actual open pit is the only dark patch.
			vec3 pale_ground = vec3(0.68, 0.76, 0.82) * (0.95 + 0.08 * floor_noise);
			floorc = mix(pale_ground, floorc, pit);
		}
		if (clean_snow) {
			floorc = mix(vec3(0.78, 0.84, 0.90), vec3(0.45, 0.63, 0.74), smoothstep(0.0, 0.48, -gnd));
			guide_light = vec3(0.052, 0.062, 0.076) * snow_a;
		}
		float ice = smoothstep(0.15, 0.5, v_gid.y + edge_n * 0.35);
		floorc = mix(floorc, ice_color * (0.92 + 0.12 * texture(noise_val, xz * 0.16 + 0.5).b), ice);
		// Снег над льдом явно голубой: игрок видит замёрзший участок.
		float thin = 1.0 - smoothstep(0.0, 0.35, depth);
		snow = mix(snow, ice_snow_color, ice * (0.6 + 0.3 * thin));
		albedo = mix(floorc, snow, snow_a);
		if (courtyard_guides) {
			vec2 gap = abs(xz - courtyard_pit.xy) - courtyard_pit.zw + vec2(0.11);
			float border_distance = length(max(gap, 0.0)) + min(max(gap.x, gap.y), 0.0) - 0.11;
			float pit_mask = 1.0 - smoothstep(-0.12, 0.03, border_distance);
			float drop = pit_mask * (1.0 - smoothstep(-0.41, -0.04, lp.y)) * courtyard_open;
			albedo = mix(albedo, vec3(0.075, 0.098, 0.133), drop * 0.96);
			float rim = (1.0 - smoothstep(0.025, 0.16, abs(border_distance))) * courtyard_open;
			albedo = mix(albedo, vec3(0.95, 0.58, 0.26), rim * 0.55);
			guide_light = vec3(0.28, 0.11, 0.025) * rim;
		}
		rough = mix(mix(0.9, 0.08, ice), mix(0.9, 0.5, ice), snow_a);
		spec = mix(mix(0.2, 0.9, ice), mix(0.15, 0.4, ice), snow_a);
		// Блёстки по снегу. Едут вместе с течением: клетки блёсток берём из тех же двух фаз.
		float r0 = hash12(floor(uv0 * 28.0));
		float r1 = hash12(floor(uv1 * 28.0));
		float tw0 = 0.5 + 0.5 * sin(TIME * 1.5 + r0 * 40.0);
		float tw1 = 0.5 + 0.5 * sin(TIME * 1.5 + r1 * 40.0);
		sparkle = (step(0.965, r0) * tw0 * w0 + step(0.965, r1) * tw1 * w1) * snow_a;
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	SPECULAR = spec;
	EMISSION = albedo * glow + vec3(0.9, 0.95, 1.0) * sparkle * 0.5 + guide_light;
	NORMAL = normalize(mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * n_local);
}
