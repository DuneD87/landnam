#include "res://shaders/volcano/lava.gdshaderinc"

uniform sampler2D lava_channels : filter_linear, repeat_disable;
uniform float cone_fraction = 0.0;

// El mismo sector y la misma curva que LavaField.carve. La roca de la
// ladera hace de soporte también en las transiciones entre LOD.
void lava_stream(vec4 local, float weight, float time,
		inout vec3 albedo, inout float roughness, inout vec3 emission) {
	vec2 p = local.xy;
	float r = length(p);
	float u = r / local.z;
	if (u < 0.09 || u > 0.8) { return; }
	float sector = floor(fract(atan(p.y, p.x) / TAU + 1.0) * 4.0);
	vec2 size = vec2(textureSize(lava_channels, 0));
	vec2 uv = vec2(u * (size.x - 1.0), round(local.w) * 4.0 + sector);
	vec4 c = textureLod(lava_channels, (uv + 0.5) / size, 0.0);
	float lateral = dot(p, vec2(-c.y, c.x));
	if (c.a <= 0.0 || abs(lateral) > c.b + 9.0) { return; }
	float edge = abs(lateral) - c.b + 1.5 * sin(p.x * 0.32 + p.y * 0.19) + 0.72 * sin(p.y * 0.83 - p.x);
	float bank = weight * (1.0 - smoothstep(-1.0, 6.0, edge)) * smoothstep(0.0, 0.3, c.a);
	albedo = mix(albedo, albedo * 0.19, bank);
	float melt = 1.0 - smoothstep(-2.0, 0.8, edge);
	if (melt > 0.0) {
		float heat = (0.53 + 0.49 * smoothstep(0.0, 6.0, -edge)) * c.a;
		vec2 flow = vec2(lateral, r * 0.74 - time * 2.9);
		flow.y += 0.065 * lateral * lateral;
		emission = mix(emission, lava_radiance(flow, heat, time), weight * melt);
		roughness = mix(roughness, 0.42, weight * melt);
	}
}
