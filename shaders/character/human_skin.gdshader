shader_type spatial;

// Skin of the MakeHuman bodies (tools/character/bake_character_human.gd).
// Colours are relative to the albedo's own mean tone (texture_tone), so
// skin_color == texture_tone shows the texture as painted. The relief is a
// sculpted normal map whose depth is `definition` (muscle and fat drive it).
// Masks painted from the head's geometry (make_skin_masks.py): R scalp,
// G full beard, B moustache, A goatee; stubble darkens the beard evenly with
// a fine grain of hair_color and buzz cuts draw short strokes on the scalp
// (stubble_texture R, at two scales). The body masks hold the
// pubic hair fields, R women and G men, from 1 at the core to 0 at the
// fullest reach: pubic_hair sets how far the curls (stubble_texture G) go.
// B marks the skin under a closed glove.
// Lips and eyelids come from MPFB's UV masks.

// human_hair_common.gdshaderinc's, linear.
const vec3 GRAY_HAIR = vec3(0.36, 0.35, 0.33);

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D masks_texture : hint_default_black, filter_linear_mipmap;
uniform sampler2D stubble_texture : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D body_masks_texture : hint_default_black, filter_linear_mipmap;
uniform bool covers_hands = false;
// Tights (a leg piece's, CharacterAppearanceRig._update_tights()): the mask
// holds how high each point of the legs and torso is at rest (1 elsewhere,
// tools/character/bake_tights_mask.gd); between tights_range's hem and
// waist the skin is cloth of tights_color.
uniform sampler2D tights_mask : hint_default_black, filter_linear;
uniform bool use_tights = false;
uniform vec2 tights_range = vec2(0.0, 0.0);
uniform vec3 tights_color : source_color = vec3(0.035, 0.032, 0.03);
uniform float tights_edge = 0.004;
// An undershirt (ItemData.undershirt): under a cuirass the skin of the torso
// and the top of the arms is cloth where the mask, from the same tool, is
// over 0.5.
uniform sampler2D shirt_mask : hint_default_black, filter_linear;
uniform bool use_shirt = false;
uniform vec3 shirt_color : source_color = vec3(0.035, 0.032, 0.03);
uniform sampler2D lips_mask : hint_default_black, filter_linear_mipmap;
uniform sampler2D eyelids_mask : hint_default_black, filter_linear_mipmap;
uniform vec3 texture_tone : source_color = vec3(0.88, 0.66, 0.54);
uniform vec3 skin_color : source_color = vec3(0.88, 0.66, 0.54);
uniform float definition : hint_range(0.0, 3.0) = 1.0;
uniform vec3 lip_color : source_color = vec3(0.72, 0.38, 0.36);
uniform float lip_tint : hint_range(0.0, 1.0) = 0.0;
uniform vec3 eyeshadow_color : source_color = vec3(0.25, 0.2, 0.2);
uniform float eyeshadow : hint_range(0.0, 1.0) = 0.0;
uniform vec3 hair_color : source_color = vec3(0.16, 0.11, 0.08);
uniform float stubble : hint_range(0.0, 1.0) = 0.0;
uniform float scalp_hair : hint_range(0.0, 1.0) = 0.0;
// Under a haircut the roots reach a little past the scalp mask (0-1), so the
// skin at the hair's edge is not bare.
uniform float scalp_spread : hint_range(0.0, 1.0) = 0.0;
// The scalp the hair style covers (its proxy's "cover" texture, R): roots of
// hair_color, solid where the hair is thick and fading out at its hairline.
// Under such a style the rig turns scalp_hair off.
uniform sampler2D hair_cover_texture : hint_default_black, filter_linear_mipmap;
uniform bool use_hair_cover = false;
// Under the beard (its proxy's "cover") the skin only darkens, as the
// stubble's shadow at this strength: solid roots read as paint under dark
// beards and strokes as dirt.
uniform sampler2D beard_cover_texture : hint_default_black, filter_linear_mipmap;
uniform bool use_beard_cover = false;
uniform float beard_cover_shade : hint_range(0.0, 1.0) = 0.6;
// The hair's grey (human_hair.gdshader's `gray`), for the roots.
uniform float hair_gray : hint_range(0.0, 1.0) = 0.0;
// Stubble texture repeats per UV unit (the face spans about 0.25): the buzz
// cut's strokes, and the beard's finer grain.
uniform float stubble_scale = 2.0;
uniform float stubble_grain_scale = 6.0;
uniform float pubic_hair : hint_range(0.0, 1.0) = 0.0;
// 0 the women's pubic field, 1 the men's.
uniform float male_pattern : hint_range(0.0, 1.0) = 0.0;
uniform float curl_scale = 2.5;
uniform float roughness : hint_range(0.0, 1.0) = 0.6;
uniform float subsurface : hint_range(0.0, 1.0) = 0.3;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

vec3 to_linear(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

vec3 to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

void fragment() {
	vec3 body_masks = texture(body_masks_texture, UV).rgb;
	if (covers_hands && body_masks.b > 0.40) {
		discard;
	}
	vec3 base = texture(albedo_texture, UV).rgb;
	vec3 tone = max(texture_tone, vec3(0.01));
	vec3 col = base * skin_color / tone;
	// Brightness of the texel relative to the skin around it, in sRGB.
	float relative = to_srgb(vec3(dot(base, LUMA))).r / max(to_srgb(vec3(dot(tone, LUMA))).r, 0.01);

	float lips = texture(lips_mask, UV).r * lip_tint;
	col = mix(col, to_linear(to_srgb(lip_color) * clamp(relative, 0.0, 1.4)), lips);
	float lids = texture(eyelids_mask, UV).r * eyeshadow;
	col = mix(col, to_linear(to_srgb(eyeshadow_color) * clamp(relative, 0.0, 1.4)), lids);

	// Stubble and buzz cut: a shadow of the hair colour and its strokes.
	vec4 masks = texture(masks_texture, UV);
	float strokes = texture(stubble_texture, UV * stubble_scale).r;
	// The scalp's hair is denser: a second, finer layer of strokes.
	float dense = max(strokes, texture(stubble_texture, UV * stubble_scale * 1.7 + vec2(0.37, 0.61)).r);
	float beard = masks.g * stubble;
	float spread = clamp(max(textureLod(masks_texture, UV, 3.5).r * 1.8, textureLod(masks_texture, UV, 5.0).r * 2.2 - 0.25), 0.0, 1.0) * scalp_spread;
	float scalp = max(masks.r, spread) * scalp_hair;
	// Stubble: hairs under the skin darken it evenly, the cut tips are a
	// fine grain; under a beard, only the shadow.
	float under = use_beard_cover ? texture(beard_cover_texture, UV).r * beard_cover_shade : 0.0;
	float stubble_shade = max(beard, under);
	vec3 shadow = mix(col * 0.82, hair_color, 0.3);
	col = mix(col, shadow, stubble_shade * 0.75);
	float grain = texture(stubble_texture, UV * stubble_grain_scale).r;
	col = mix(col, mix(col, hair_color, 0.7), beard * smoothstep(0.25, 0.9, grain) * 0.6);
	float shade = max(stubble_shade * 0.55, scalp * 0.9);
	vec3 hair = hair_color * (0.55 + 0.45 * strokes);
	col = mix(col, mix(col * 0.8, hair, mix(0.35, 0.6, scalp)), scalp * 0.9);
	col = mix(col, hair, clamp(scalp * dense, 0.0, 1.0));
	float rooted = use_hair_cover ? texture(hair_cover_texture, UV).r : 0.0;
	vec3 roots = mix(hair_color, GRAY_HAIR, hair_gray) * mix(0.6, 1.0, dense);
	col = mix(col, roots, rooted);

	// Pubic hair: a shadow of the hair colour and dense curls, thinning out
	// towards the edge.
	float field = mix(body_masks.r, body_masks.g, male_pattern);
	float pubic = smoothstep(1.0 - pubic_hair, 1.0 - pubic_hair + 0.2, field) * step(0.005, pubic_hair);
	float curls = max(texture(stubble_texture, UV * curl_scale).g,
			texture(stubble_texture, UV * curl_scale * 1.9 + vec2(0.53, 0.19)).g * 0.85);
	// Clumps: denser and sparser patches at a coarser scale.
	float clumps = texture(stubble_texture, UV * curl_scale * 0.45 + vec2(0.21, 0.77)).g;
	vec3 pubic_color = hair_color * 0.85;
	float cover = pubic * (0.7 + 0.3 * smoothstep(0.0, 0.5, clumps));
	col = mix(col, mix(col * 0.55, pubic_color * 0.7, 0.6), cover * 0.9);
	col = mix(col, pubic_color * (0.8 + 0.6 * curls), cover * smoothstep(0.05, 0.6, curls) * 0.85);
	shade = max(shade, pubic);

	float tights = 0.0;
	if (use_tights) {
		float height = texture(tights_mask, UV).r;
		tights = smoothstep(tights_range.x - tights_edge, tights_range.x, height)
				* (1.0 - smoothstep(tights_range.y, tights_range.y + tights_edge, height));
	}
	float shirt = use_shirt ? smoothstep(0.49, 0.5, texture(shirt_mask, UV).r) : 0.0;
	vec3 cloth = mix(tights_color, shirt_color, shirt);
	tights = max(tights, shirt);
	// Cloth keeps the skin's shading (its relief, darker in the creases).
	ALBEDO = mix(col, cloth * clamp(relative, 0.6, 1.2), tights);
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = definition * (1.0 - tights * 0.6);
	ROUGHNESS = mix(mix(mix(roughness, 0.42, lips * 0.6 + texture(lips_mask, UV).r * 0.3), 0.85, shade), 0.9, tights);
	SPECULAR = 0.4 * (1.0 - tights * 0.5);
	SSS_STRENGTH = subsurface * (1.0 - tights);
}
