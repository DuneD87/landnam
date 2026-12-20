shader_type spatial;
// Capa de nieve encima (material_overlay) del cuerpo, la ropa y la armadura de un personaje bajo la
// nevada (CharacterSnow). Cuánta lleva cada uno va por instancia (body_snow.gdshaderinc). Solo se pone
// en mallas opacas: en las tarjetas de pelo y de piel pintaría el recuadro entero, y esas la llevan en
// su propio shader. Se separa unos milímetros de la superficie para no pelearse en profundidad.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://shaders/lib/body_snow.gdshaderinc"

uniform float lift = 0.003;
// Escala de la UV para el grano del borde.
uniform float grain_scale = 60.0;

void vertex() {
	VERTEX += NORMAL * lift;
}

void fragment() {
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float snow = body_snow_amount(world_normal, UV * grain_scale);
	if (snow < 0.02) {
		discard;
	}
	ALBEDO = BODY_SNOW_ALBEDO;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
	ALPHA = snow;
}
