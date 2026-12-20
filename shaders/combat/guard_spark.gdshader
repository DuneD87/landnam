shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

// La partícula orienta el eje Y con su trayectoria. Se afila desde la cabeza
// blanca hasta la cola ámbar y se desvanece antes de llegar al ojo.
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float tail = smoothstep(-0.65, 1.0, p.y);
	float d = abs(p.x) * (1.3 + 3.0 * tail) + abs(p.y + 0.42) * 0.65;
	float streak = 1.0 - smoothstep(0.0, 1.0, d);
	ALBEDO = mix(vec3(4.0, 2.6, 1.0), vec3(2.0, 0.43, 0.025), tail);
	ALPHA = streak * smoothstep(0.12, 0.55, -VERTEX.z);
}
