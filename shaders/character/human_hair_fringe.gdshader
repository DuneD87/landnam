shader_type spatial;
render_mode cull_disabled, depth_draw_always, blend_mix;

// Hair, second pass: blends the thin fringe of the cards (alpha under the
// first pass's cut) over what is behind, hidden by the solid core in front of
// it. Only faint texels are sorted by draw order, which barely shows. It
// writes depth: the atmosphere (PlanetAtmosphere, after the transparents)
// hazes each pixel by its depth, and without it the fringe took the sky's.

#include "res://shaders/character/human_hair_common.gdshaderinc"

void vertex() {
	depth_from_body = UV2.x;
	VERTEX = lifted(VERTEX, NORMAL, UV2.x);
}

void fragment() {
	vec4 texel = texture(albedo_texture, UV);
	if (texel.a >= 0.5 || texel.a < 0.02) {
		discard;
	}
	vec3 col = hair_snowed(strand_color(texel, UV), NORMAL, INV_VIEW_MATRIX, UV);
	ALBEDO = col;
	ALPHA = texel.a * 1.4;
	if (use_normal) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
	}
	if (skin_normals && !FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = roughness;
	SPECULAR = 0.18;
	ANISOTROPY = skin_normals ? 0.0 : 0.45;
	ANISOTROPY_FLOW = strand_axis == 1 ? vec2(0.0, 1.0) : vec2(1.0, 0.0);
	BACKLIGHT = col * 0.25;
}
