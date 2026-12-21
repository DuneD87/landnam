shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;

// El brillo sigue al punto de ataque. La cruz distingue el peligro también sin color.
uniform float progress = 0.0;
uniform bool dodge = false;

void vertex() {
	vec3 at = (VIEW_MATRIX * MODEL_MATRIX)[3].xyz;
	float size = clamp(-at.z * 0.215, 0.48, 1.8);
	POSITION = PROJECTION_MATRIX * vec4(at + vec3(VERTEX.xy * size, min(0.18, -at.z * 0.15)), 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float pulse = smoothstep(0.0, 0.22, progress);
	vec2 q = dodge ? vec2(p.x + p.y, p.x - p.y) * 0.7071 : p;
	float w = dodge ? 0.095 : 0.045;
	float beam = max(0.0, 1.0 - abs(q.x) - abs(q.y) / w);
	beam += max(0.0, 1.0 - abs(q.y) * (dodge ? 1.0 : 1.6) - abs(q.x) / w);
	float ring = abs(r - mix(0.78, 0.19, progress));
	vec3 hue = dodge ? vec3(1.0, 0.018, 0.005) : vec3(1.0, 0.56, 0.065);
	ALBEDO = hue * (beam * 3.0 + exp(-r * 5.5) * 3.0 + exp(-ring * 48.0) * 0.9)
			+ vec3(1.0, 0.93, 0.66) * exp(-r * 15.0) * (dodge ? 0.5 : 4.0);
	ALPHA = pulse * (0.62 + 0.38 * smoothstep(0.35, 0.7, progress));
}
