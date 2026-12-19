shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://shaders/volcano/lava.gdshaderinc"

void vertex() {
	// UV2.x vale 0 en el centro y 1 en la orilla. El borde queda fijo.
	VERTEX += NORMAL * (0.036 * sin(TIME * 1.7 + UV2.y) * max(0.0, 1.0 - UV2.x));
}

void fragment() {
	float r = UV2.x;
	float t = TIME + UV2.y;
	float grain = lava_noise(UV * 27.0);
	float rock = lava_noise(UV * 5.2) + 0.5 * grain;
	ALBEDO = vec3(0.038,0.030,0.031) * (0.19 + rock * rock);
	ROUGHNESS = 0.94;
	if (r <= 1.0) {
		vec2 p = UV * 10.4 + vec2(17.3, 5.7) * UV2.y;
		p += vec2(sin(t * 0.63 + p.y * 0.16), cos(t * 0.56 + p.x * 0.16)) * 0.82;
		float hot = 1.0 - smoothstep(0.77, 1.02, r + 0.11 * (rock - 0.68));
		float heat = 0.92 + 0.13 * lava_noise(p * 0.11 + 0.12 * t);
		EMISSION = hot * (lava_radiance(p, heat, t) + vec3(0.21,0.018,0.001) * (1.0 - r));
		EMISSION *= 0.74 + 0.38 * grain;
	}
}
