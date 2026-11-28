shader_type spatial;
// Charco de sangre en el agua (WaterBloodPool): un disco con el borde deshilachado, más espeso en el
// centro, que la corriente retuerce despacio. Sin luz propia: se oscurece con la del sol.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform float opacity : hint_range(0.0, 1.0) = 1.0;
uniform float age = 0.0;
uniform float seed = 0.0;
uniform vec3 color_core : source_color = vec3(0.32, 0.015, 0.01);
uniform vec3 color_edge : source_color = vec3(0.55, 0.04, 0.03);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.13) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	// Volutas: el borde avanza y retrocede con el ruido, que se desplaza con el tiempo.
	vec2 swirl = p * 2.2 + vec2(age * 0.03, -age * 0.02);
	float edge = 0.62 + 0.3 * (fbm(swirl + fbm(swirl * 1.7) * 1.5) - 0.5) * 2.0;
	float body = 1.0 - smoothstep(edge - 0.25, edge, r);
	// Hebras sueltas fuera del borde.
	float wisps = smoothstep(0.55, 0.8, fbm(p * 5.0 + age * 0.05)) * (1.0 - smoothstep(edge, 1.0, r));
	float a = max(body * mix(0.92, 0.55, smoothstep(0.0, edge, r)), wisps * 0.45);
	ALBEDO = mix(color_core, color_edge, smoothstep(0.1, edge, r));
	ROUGHNESS = 0.25;
	ALPHA = clamp(a * opacity, 0.0, 1.0);
}
