shader_type spatial;
render_mode cull_back;

// Bálago (data/building/straw.tres): el tejado de paja de la casa de la edad del hierro (HouseDesign).
// Esta pasada es la paja de fondo, opaca, con la textura de tools/building/gen_block_textures.py
// (make_straw). Las UV del mallador van en metros, con V pendiente abajo (ThatchRoofMesh). Encima
// van las capas (straw_shell.gdshader, en next_pass): briznas y manojos sueltos que sobresalen y dan
// al tejado el bulto desgreñado de la paja de verdad.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
// Metros que cubre una repetición de la textura.
uniform float tile_meters = 2.0;
uniform float normal_strength = 1.0;
// Lo que se oscurece el fondo: queda bajo las capas, a la sombra de la paja de encima.
uniform float depth_shade = 0.72;

void fragment() {
	vec2 uv = UV / tile_meters;
	vec3 orm = texture(orm_tex, uv).rgb;
	ALBEDO = texture(albedo_tex, uv).rgb * COLOR.rgb * depth_shade;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	AO = orm.r;
	AO_LIGHT_AFFECT = 0.4;
	ROUGHNESS = orm.g;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.12, 0.1, 0.07);
}
