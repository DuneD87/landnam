shader_type spatial;
#include "res://shaders/volcano/lava.gdshaderinc"
varying vec3 stone;

void vertex() {
	stone = VERTEX;
	VERTEX *= 0.84 + 0.34 * lava_noise(VERTEX.xz * 2.7 + VERTEX.y);
	VERTEX.y *= 1.21;
}

void fragment() {
	vec2 p = stone.xz * 1.9 + vec2(stone.y, -stone.y) * 1.35;
	float gap = lava_crust(p + 0.19 * lava_noise(p * 4.0));
	float hot = 1.0 - smoothstep(0.02, 0.24, gap);
	float rim = pow(1.0 - max(0.0, dot(NORMAL, VIEW)), 2.0);
	NORMAL = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	ALBEDO = vec3(0.051, 0.027, 0.021);
	EMISSION = vec3(2.7, 0.14, 0.008) * (hot + 0.44 * rim) + vec3(0.9, 0.36, 0.015) * hot * hot;
}
