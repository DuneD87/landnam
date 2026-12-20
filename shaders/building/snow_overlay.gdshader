shader_type spatial;
// Nieve posada sobre lo construido (SnowSurfaces): una capa encima (material_overlay) de las mallas de
// los bloques de casas, murallas, pozos y barcos. Cuánta nieve admite el sitio sale del mismo campo de
// frío que nieva el terreno, los árboles y las rocas (climate.gdshaderinc, con la estación y la nieve
// reciente de la nevada), y se posa como en las rocas: en las caras que miran al cielo, resbalando de
// las empinadas, con el borde roto por un grano de centímetros. Bajo techo no (rain_exposure: el
// suelo de dentro de una casa o el de un porche se quedan limpios). La capa se separa unos milímetros
// de la cara para no pelearse en profundidad con ella.
render_mode blend_mix, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#include "res://shaders/lib/climate.gdshaderinc"
#include "res://shaders/lib/rain.gdshaderinc"

// Centro del planeta en mundo (lo pone SnowSurfaces, también tras un rebase del origen flotante).
uniform vec3 planet_center;
// Grosor (m) con que la capa se separa de la cara.
uniform float lift = 0.006;

varying vec3 v_world;
varying vec3 v_local;
varying float v_cover;
varying float v_glacier;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_local = v_world - planet_center;
	float cold = climate_snow_coldness(v_local);
	v_cover = climate_snow_cover(cold);
	v_glacier = climate_glacier(cold);
	VERTEX += NORMAL * lift;
}

void fragment() {
	if (v_cover < 0.002) {
		discard;
	}
	vec3 up = normalize(v_local);
	vec3 world_normal = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float snow = climate_object_snow(v_cover, v_glacier, dot(world_normal, up), v_local);
	snow *= rain_exposure(v_world, 0.4);
	if (snow < 0.02) {
		discard;
	}
	// Grano de la superficie: la nieve posada no es un plano liso.
	float grain = climate_value_noise(v_local * 14.0);
	ALBEDO = CLIMATE_SNOW_ALBEDO * (0.94 + 0.06 * grain);
	ROUGHNESS = 0.85;
	SPECULAR = 0.35;
	ALPHA = smoothstep(0.02, 0.4, snow);
}
