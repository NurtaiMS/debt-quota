shader_type canvas_item;
render_mode blend_add, unshaded;
// Солнечные лучи поверх мира (экранный оверлей): тёплое свечение из левого верхнего угла
// с медленно «дышащими» лучами. Яркость ступенчатая — без градиентного «мыла».

uniform float intensity = 0.1;
uniform vec2 sun_pos = vec2(-0.15, -0.3);

void fragment() {
	vec2 d = UV - sun_pos;
	float ang = atan(d.y, d.x);
	float rays = 0.5 + 0.5 * sin(ang * 22.0 + TIME * 0.15) * sin(ang * 13.0 - TIME * 0.11);
	float glow = pow(clamp(1.0 - length(d) * 0.75, 0.0, 1.0), 2.0);
	float v = (rays * 0.6 + 0.4) * glow * intensity;
	v = floor(v * 32.0) / 32.0;
	COLOR = vec4(1.0, 0.86, 0.55, v);
}
