shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, shadows_disabled, cull_disabled;

// Confirmación de la parada local. Se lee incluso si el brazo tapa el contacto.
uniform float age = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float angle = atan(p.y, p.x + 0.00001);
	float t = 1.0 - pow(1.0 - age, 3.0);
	float width = max(fwidth(r), 0.007);
	float radius = 0.12 + t * 0.64;
	float edge = abs(r - radius);
	float arc = smoothstep(-0.65, 0.45, cos(angle * 2.0 - t * 1.1));
	float ring = (1.0 - smoothstep(0.0, width + 0.016 * (1.0 - t), edge)) * arc;
	float haze = exp(-edge * 36.0) * (0.25 + 0.75 * arc);
	float star = max(0.0, 1.0 - abs(p.x) - abs(p.y) * 32.0)
			+ max(0.0, 1.0 - abs(p.y) * 2.2 - abs(p.x) * 44.0);
	float sector = (angle / 6.2831853 + 0.5) * 26.0;
	float seed = fract(sin(floor(sector) * 32.7 + 7.3) * 4523.8);
	float ray = abs(fract(sector) - 0.5) * r;
	float streak = max(0.0, 1.0 - ray * 26.0 - abs(r - (0.16 + 0.70 * t) * (0.5 + 0.5 * seed)) * (5.0 + 13.0 * t));
	float flash = (star * 2.0 + exp(-r * 11.0) * 3.0) * (1.0 - smoothstep(0.08, 0.55, age));
	ALBEDO = vec3(1.0, 0.91, 0.63) * (flash + ring * 1.45)
			+ vec3(1.0, 0.45, 0.055) * (streak * 3.0 + haze * 0.95 + exp(-r * 6.0));
	ALPHA = 1.0 - smoothstep(0.22, 1.0, age);
}
