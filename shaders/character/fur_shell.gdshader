shader_type spatial;
render_mode cull_back;

// Fur shells of a pet (tools/fauna/pet_fur.py, "shells"): copies of the body's
// skin pushed outwards, under the hair cards. The first one (UV2.x = 0) is
// solid and hides the model's sculpted skin with the colour of the coat; the
// rest draw loose hairs that thin out and end at random heights, so what shows
// between the cards is undercoat, not skin. UV is scaled so one cell is one
// hair; the vertex colour is the coat's. Lit like the cards (fur_common).

#include "res://shaders/character/fur_common.gdshaderinc"

// Radius of a hair at its root, in cells.
uniform float hair_radius = 0.45;
// Shortest hair, against the shell height (the longest reaches the top shell).
uniform float min_length = 0.35;
// Below this size of a cell on screen (pixels) the loose hairs would only shimmer: they go and the
// solid shell is left.
uniform float min_cell_pixels = 1.2;
// Brightness of the solid shell (the bottom of the undercoat) against the coat.
uniform float base_shade = 0.95;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	float layer = UV2.x;
	vec2 g = UV;
	vec2 cell = floor(g);
	float r = hash12(cell);
	float alpha = 1.0;
	float strand = 0.6;
	if (layer > 0.001) {
		float px = max(length(dFdx(g)), length(dFdy(g)));
		if (px > 1.0 / min_cell_pixels) {
			discard;
		}
		float len = mix(min_length, 1.0, r);
		if (layer > len) {
			discard;
		}
		vec2 centre = vec2(hash12(cell + 11.7), hash12(cell + 37.1)) * 0.4 + 0.3;
		float radius = hair_radius * (1.0 - 0.75 * layer / len);
		float d = length(fract(g) - centre);
		alpha = 1.0 - smoothstep(radius - px, radius + px, d);
		strand = r;
	}
	// Like a texel of the cards' atlas: R along the hair, G per hair, B occlusion (deeper = darker).
	vec4 texel = vec4(layer, strand, mix(0.8, 1.0, layer), 1.0);
	vec3 color = fur_snowed(fur_color(texel, COLOR.rgb) * mix(base_shade, 1.0, layer), NORMAL,
		INV_VIEW_MATRIX, g * 0.1);
	ALBEDO = color;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.8;
	SPECULAR = specular_amount;
	BACKLIGHT = color * backlight;
}
