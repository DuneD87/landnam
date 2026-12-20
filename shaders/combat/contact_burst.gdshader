shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

// Destello en el plano de la cámara. X sigue la hoja y los fragmentos se separan del centro.
uniform float age = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.54, 0.16);
uniform float slash = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float t = 1.0 - (1.0 - age) * (1.0 - age);
	float core = exp(-12.0 * r);
	float beam = max(0.0, 1.0 - abs(p.x) - abs(p.y) * 23.0);
	float angle = atan(p.y, p.x) * 1.75;
	float sector = floor(angle);
	float spread = fract(sin(sector * 27.1 + 3.8) * 597.23);
	float side = abs(fract(angle) - (0.23 + spread * 0.52));
	float radius = (0.18 + 0.63 * t) * (0.54 + 0.46 * spread);
	float shard = max(0.0, 1.0 - abs(r - radius) / (0.2 - 0.14 * t) - side * (6.0 + 26.0 * r));
	float flare = (core * 2.0 + beam * slash * 1.8) * (1.0 - smoothstep(0.12, 0.7, age));
	ALBEDO = vec3(1.0, 0.92, 0.7) * flare + tint * (core * 2.5 + shard * 3.0);
	ALPHA = 1.0 - smoothstep(0.22, 1.0, age);
}
