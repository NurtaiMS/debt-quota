shader_type canvas_item;
// Облака над хабом (мировые координаты, плывут по ветру).
// Форма: fBm-шум с искажением домена -> отдельные кучевые «массивы» с рваными краями,
// слегка вытянутые по ветру. Мелкий шум «подъедает» края (клочья), крупный задаёт массивы.
// Рисуется тень на земле + (по желанию) сами облака сверху, сдвинутые к солнцу —
// получается объём. Всё квантуется в сетку pixel_px и в ступени с дизерингом — под пиксель-арт.

uniform vec2 wind = vec2(16.0, 6.0);        // px/сек
uniform float coverage = 0.5;               // порог: больше = меньше облаков (~0.5 редкие, ~0.22 сплошь)
uniform float softness = 0.14;
uniform float strength = 0.22;              // плотность тени
uniform float scale_px = 520.0;             // размер типичного облака в мире
uniform float pixel_px = 3.0;
uniform float steps = 4.0;
// Сами облака (видимые верхушки). 0 — только тени.
uniform float tops_alpha = 0.0;
uniform vec2 tops_offset = vec2(-90.0, -150.0); // от тени к облаку (солнце слева сверху)
uniform vec3 tops_color = vec3(0.96, 0.97, 1.0);
uniform vec3 tops_shade = vec3(0.62, 0.67, 0.8);
uniform vec3 shadow_color = vec3(0.04, 0.06, 0.14);

varying vec2 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = rot * p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

// Плотность облака 0..1 в точке мира.
float density(vec2 wp) {
	vec2 p = (wp - wind * TIME) / scale_px;
	// Вытягиваем по ветру.
	vec2 wd = normalize(wind);
	vec2 q = vec2(dot(p, wd) * 0.7, dot(p, vec2(-wd.y, wd.x)));
	// Искажение домена: облака «клубятся» и медленно меняют форму.
	vec2 warp = vec2(fbm(q + vec2(0.0, TIME * 0.012)), fbm(q + vec2(5.2, 1.3) - TIME * 0.01));
	float base = fbm(q + warp * 0.9);
	// Мелкие клочья по краям.
	float detail = fbm(q * 3.1 + warp * 2.0 + TIME * 0.02);
	float d = base - (1.0 - base) * detail * 0.35;
	return smoothstep(coverage, coverage + softness, d);
}

// Ступени + упорядоченный дизеринг 2x2 на краях.
float quantize(float v, vec2 cell) {
	vec2 c = mod(cell, 2.0);
	float bayer = (c.x * 2.0 + c.y * 3.0 - (c.x * c.y) * 4.0) / 4.0 + 0.125; // 0.125..0.875
	return clamp(floor(v * steps + bayer) / steps, 0.0, 1.0);
}

void fragment() {
	vec2 cell = floor(world_pos / pixel_px);
	vec2 p = cell * pixel_px;

	float sh = quantize(density(p), cell);
	vec4 col = vec4(shadow_color, sh * strength);

	if (tops_alpha > 0.001) {
		vec2 tp = p - tops_offset;
		float t = density(tp);
		if (t > 0.01) {
			// Освещённость: сторона к солнцу светлее, толща — темнее снизу.
			float lit = density(tp + vec2(-24.0, -30.0));
			float light = clamp(0.55 + (t - lit) * 2.5, 0.0, 1.0);
			light = floor(light * 3.0 + 0.5) / 3.0;
			vec3 c = mix(tops_shade, tops_color, light);
			float ta = quantize(t, cell) * tops_alpha;
			// Облако поверх тени.
			col.rgb = mix(col.rgb, c, ta / max(ta + col.a * (1.0 - ta), 0.001));
			col.a = ta + col.a * (1.0 - ta);
		}
	}
	COLOR = col;
}
