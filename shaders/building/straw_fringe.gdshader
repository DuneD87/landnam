shader_type spatial;
render_mode cull_disabled;

// Los flecos del alero del bálago (House): una tira que cuelga del canto del tejado con las puntas de
// la paja, cada brizna de su largo y en manojos, como el alero desgreñado de un tejado de paja vieja.
// UV.x: metros a lo largo del canto; UV.y: de 0 (arriba, contra el tejado) a 1 (lo más que cuelga).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_meters = 2.0;
// Briznas por metro y manojos por metro.
uniform float strands = 70.0;
uniform float clumps = 6.0;
uniform float min_length = 0.25;

float hash11(float x) {
	float p = fract(x * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float clump_noise(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(hash11(i + 3.7), hash11(i + 4.7), f * f * (3.0 - 2.0 * f));
}

void fragment() {
	float s = UV.x * strands;
	float id = floor(s);
	float f = fract(s);
	float len = mix(min_length, 1.0, hash11(id)) * mix(0.45, 1.0, clump_noise(UV.x * clumps));
	float width = 0.5 * (1.0 - 0.6 * UV.y / max(len, 1e-3));
	if (UV.y > len || abs(f - 0.5) > width) {
		discard;
	}
	vec3 base = texture(albedo_tex, vec2(UV.x, UV.y * 0.4) / tile_meters).rgb;
	ALBEDO = base * mix(0.7, 1.05, UV.y / max(len, 1e-3)) * mix(0.85, 1.1, hash11(id + 17.0));
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	BACKLIGHT = ALBEDO * 0.3;
}
