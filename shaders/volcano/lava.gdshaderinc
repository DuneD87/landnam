// Costra de enfriamiento. Coordenadas en metros, en el sistema del volcán.
vec2 lava_hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

float lava_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(mix(lava_hash(i).x, lava_hash(i + vec2(1,0)).x, t.x),
	           mix(lava_hash(i + vec2(0,1)).x, lava_hash(i + vec2(1,1)).x, t.x), t.y);
}

// Distancia entre las dos placas más próximas. Las junturas siguen incandescentes.
float lava_crust(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 d = vec2(8.0);
	for (int y = -1; y <= 1; ++y) {
		for (int x = -1; x <= 1; ++x) {
			vec2 offset = vec2(float(x), float(y));
			vec2 r = offset + 0.14 + 0.72 * lava_hash(i + offset) - f;
			float a = dot(r,r);
			d = vec2(min(a,d.x), min(max(a,d.x),d.y));
		}
	}
	return sqrt(d.y) - sqrt(d.x);
}

vec3 lava_radiance(vec2 pos, float heat, float time) {
	float fold = lava_noise(pos * 0.093 + vec2(time * 0.12, 0.0));
	float grit = lava_noise(pos * 0.71 - vec2(0.0, time * 0.24));
	vec2 warped = pos + vec2(6.7, -4.4) * fold + vec2(0.9, 0.3) * grit;
	float gap = lava_crust(warped * 0.115);
	float crust = smoothstep(0.012, 0.24, gap) * smoothstep(0.14, 0.71, fold + 0.16 * grit);
	float temp = clamp((1.05 - 0.96 * crust + 0.29 * (grit - 0.5) - 0.33 * fold) * heat, 0.0, 1.0);
	return vec3(2.45, 0.049, 0.002) * temp * temp
	     + vec3(1.3, 0.32, 0.012) * pow(temp, 7.0);
}
