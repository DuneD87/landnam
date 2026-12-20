shader_type spatial;
// Lluvia lejana: un cilindro abierto alrededor de la cámara (WeatherRainCurtain) con una textura de
// rayas que baja a la velocidad de las gotas y se inclina con el viento. Da las cortinas de lluvia
// más allá del volumen de partículas por el coste de un par de capas transparentes. Se oculta tras lo
// opaco (prueba de profundidad y fundido suave contra la escena) y bajo techo (rain_exposure: cuevas,
// voladizos y tejados de la rejilla de WeatherOcclusionField).
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never, shadows_disabled;

#include "res://shaders/lib/rain.gdshaderinc"

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D streak_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 sun_light = vec3(1.0);
uniform float lightning_flash = 0.0;
uniform vec3 tint : source_color = vec3(0.66, 0.7, 0.78);
// Intensidad de la lluvia (0..1, suavizada) y opacidad de esta capa.
uniform float intensity = 0.0;
uniform float opacity = 0.35;
// Tamaño (m) de una tesela de la textura: ancho alrededor del cilindro y alto.
uniform vec2 tile = vec2(3.0, 7.0);
// Teselas alrededor del cilindro (entero: la costura de UV.x no se ve).
uniform float tiles_around = 60.0;
uniform float fall_speed = 24.0;
// Viento lateral (m/s, mundo) que inclina las rayas.
uniform vec3 wind = vec3(0.0);
// Franja vertical (m, respecto a la cámara) donde la capa se ve entera; fuera se funde.
uniform vec2 visible_band = vec2(-22.0, 32.0);
uniform float band_fade = 10.0;
// Fundido contra lo opaco (m): la capa no se corta en seco donde la atraviesa el terreno.
uniform float soft_fade_distance = 4.0;

varying vec3 v_world;
varying float v_h;
varying vec3 v_tangent;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 rel = v_world - MODEL_MATRIX[3].xyz;
	v_h = dot(rel, up);
	vec3 radial = rel - up * v_h;
	v_tangent = cross(up, normalize(radial));
}

void fragment() {
	// Una gota que deriva a w m/s de lado y cae a fall_speed sigue x + (w/fall)·h = cte: con esa
	// coordenada la raya vertical de la textura sale inclinada y avanzando con el viento.
	float slant = dot(wind, normalize(v_tangent)) / fall_speed;
	float h = v_h;
	vec2 uv1 = vec2(UV.x * tiles_around + slant * h / tile.x, (h + TIME * fall_speed) / tile.y);
	// Número entero de teselas por vuelta: sin costura donde UV.x salta de 1 a 0.
	vec2 uv2 = vec2(UV.x * round(tiles_around * 1.37) + slant * h / (tile.x * 0.73) + 0.31,
		(h + TIME * fall_speed * 1.12) / (tile.y * 0.81) + 0.47);
	float s = max(texture(streak_tex, uv1).a, texture(streak_tex, uv2).a * 0.75);
	float band = smoothstep(visible_band.x - band_fade, visible_band.x, h)
		* (1.0 - smoothstep(visible_band.y, visible_band.y + band_fade, h));
	float a = s * intensity * opacity * band * rain_exposure(v_world, 1.0);
	float scene_d = texture(DEPTH_TEXTURE, SCREEN_UV).x;
	if (soft_fade_distance > 0.0 && scene_d > 0.0) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_d, 1.0);
		float scene_lin = -(view.z / view.w);
		a *= clamp((scene_lin + VERTEX.z) / soft_fade_distance, 0.0, 1.0);
	}
	if (a <= 0.002) {
		discard;
	}
	ALBEDO = tint * (sun_light + vec3(0.85, 0.9, 1.0) * lightning_flash * 1.4);
	ALPHA = a;
}
