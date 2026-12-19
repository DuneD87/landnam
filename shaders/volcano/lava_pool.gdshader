shader_type spatial;
render_mode cull_disabled, unshaded;
#include "res://shaders/volcano/lava.gdshaderinc"

uniform float pool_radius;
uniform float planet_radius;
varying vec2 lake;

void vertex() {
	lake = VERTEX.xz;
	float d = length(lake);
	// La superficie es equipotencial. El labio se hunde al llegar a los vertederos.
	VERTEX.y = -d*d / (2.0 * planet_radius) - 20.0 * smoothstep(0.85, 1.0, d / pool_radius);
	VERTEX.y += 1.6 * (lava_noise(lake * 0.06 + TIME * 0.24) - 0.5)
	          + 0.57 * sin(d * 0.29 - TIME * 1.65);
}

void fragment() {
	float d = length(lake);
	if (d > pool_radius) { discard; }
	vec2 p = lake + vec2(sin(TIME * 0.41 + lake.y * 0.04), cos(TIME * 0.33 + lake.x * 0.05)) * 1.4;
	float upwelling = 1.0 - smoothstep(0.0, 0.47, d / pool_radius);
	float heat = 0.88 + 0.17 * lava_noise(lake * 0.026 + TIME * 0.13) + 0.21 * upwelling;
	ALBEDO = lava_radiance(p, heat, TIME) + vec3(0.34,0.043,0.005) * upwelling;
}
