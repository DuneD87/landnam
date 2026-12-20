shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

// Mantiene la textura y enciende más el contorno. El calor se retira hacia el impacto.
uniform float strength = 1.0;
uniform vec3 tint : source_color = vec3(1.0, 0.39, 0.12);
uniform vec3 contact;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float near_hit = 1.0 - smoothstep(0.0, 0.85, distance(world_pos, contact));
	vec3 heat = mix(tint, vec3(1.0, 0.88, 0.62), near_hit * strength * 0.86);
	ALBEDO = heat * (0.32 + 0.86 * rim + 0.85 * near_hit);
	ALPHA = 0.78 * strength;
}
