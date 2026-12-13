shader_type spatial;
render_mode cull_disabled;

uniform float deployment : hint_range(0.0, 1.0) = 1.0;
uniform float fill : hint_range(0.0, 1.0) = 0.7;
uniform float belly_sign = 1.0;
uniform float wind_speed = 4.0;
// Fase del aleteo, acumulada en hide_sail_visual.gd: con TIME * wind_speed cada racha saltaba.
uniform float flutter_phase = 0.0;
uniform float yard_height = 4.5;
uniform float cloth_height = 3.0;
uniform float cloth_width = 4.0;
uniform sampler2D leather : source_color, repeat_enable, filter_linear_mipmap_anisotropic;

void vertex() {
	VERTEX.y = yard_height - (yard_height - VERTEX.y) * mix(0.045, 1.0, deployment);
	float edge = sin(UV.x * 3.14159265);
	float belly = edge * sin(UV.y * 3.14159265);
	float flutter = sin(UV.y * 24.0 + UV.x * 12.0 - flutter_phase);
	VERTEX.z += belly_sign * belly * fill * min(cloth_width, cloth_height) * 0.215 * deployment;
	VERTEX.z += flutter * belly * UV.y * (0.015 + (1.0 - fill) * 0.09) * min(wind_speed * 0.2, 1.0) * deployment;
}

// Límites suavizados según el tamaño de un píxel en el paño.
float inside(float distance_to_edge) {
	float aa = max(fwidth(distance_to_edge), 0.0004);
	return 1.0 - smoothstep(-aa, aa, distance_to_edge);
}

void fragment() {
	vec2 size = vec2(cloth_width, cloth_height);
	vec2 panel = UV * max(vec2(1.0), ceil(size));
	vec2 cell = floor(panel);
	float variation = fract(sin(dot(cell, vec2(17.13, 91.7))) * 43758.5453);
	vec3 grain = texture(leather, UV * size * 0.7).rgb;
	vec3 hide = mix(vec3(0.47, 0.29, 0.13), vec3(0.81, 0.61, 0.35), variation);
	vec3 dye = vec3(0.356, 0.039, 0.02);
	vec3 straw = vec3(0.93, 0.655, 0.276);
	// Bandas de almagre y cenefa. El emblema conserva sus proporciones en velas a medida.
	vec2 d = abs(UV - 0.5);
	float stripes = inside(abs(d.x - 0.354) - 0.071) + inside(abs(d.x - 0.456) - 0.013);
	vec3 color = mix(hide, dye, stripes);
	color = mix(color, dye, inside(abs(d.y - 0.448) - 0.017));
	vec2 p = d * size / min(size.x, size.y);
	float diamond = p.x + p.y;
	color = mix(color, dye, inside(diamond - 0.301));
	color = mix(color, straw, inside(abs(diamond - 0.265) - 0.008));
	float ray = min(p.x, p.y) * 3.2 + max(p.x, p.y);
	color = mix(color, straw, inside(ray - 0.227));
	color = mix(color, dye, inside(diamond - 0.047));
	vec2 seam_distance = min(fract(panel), 1.0 - fract(panel));
	float seam = inside(min(seam_distance.x, seam_distance.y) - 0.012);
	float stitches = step(0.55, fract((seam_distance.x < seam_distance.y ? panel.y : panel.x) * 22.0));
	color = mix(color, mix(color * 0.37, straw, stitches * 0.52), seam * 0.83);
	ALBEDO = color * (vec3(0.49) + grain * vec3(1.18, 1.57, 2.03));
	ROUGHNESS = 0.91;
	vec3 geometric = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(geometric, NORMAL) < 0.0 ? -geometric : geometric;
}
