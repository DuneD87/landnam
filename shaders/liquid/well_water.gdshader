shader_type spatial;
render_mode cull_back;

#include "res://shaders/lib/sky_reflection.gdshaderinc"

global uniform vec3 sky_ambient_radiance;

// El agua de un pozo (Well): quieta, turbia y opaca.
// - Luces: el terreno no tiene brillo (planet_lighting), y el GGX de un material normal con la antorcha
//   a un palmo del agua y la cámara encima abría un círculo blanco por toda la boca. Aquí cada luz deja
//   solo un destello pequeño y nítido, el reflejo de la llama (o de la luna).
// - Cielo: el Sky del Environment es el espacio exterior, así que el reflejo del cielo se sintetiza
//   como en el mar (sky_reflection.gdshaderinc), que sigue la hora: de día el agua refleja el cielo
//   de la boca, de noche apenas nada. Solo lo que se ve del cielo por la boca desde el agua
//   (opening_cos, que pone Well según lo hondo que está); fuera de eso refleja las paredes y el
//   brocal, piedra a la luz del ambiente del cielo (wall_reflect).
// - Rizado de ruido (ripple_normal, la textura de normales de Well), dos capas finas que se mueven
//   hacia lados distintos; más con lluvia. El destello y el reflejo tiemblan con él. Con senos se
//   repetía en manchas redondas, como nubes.

// Turbia, verdosa.
uniform vec3 deep_color : source_color = vec3(0.16, 0.2, 0.18);
// Lo que refleja el cielo mirando de arriba abajo; rasante, todo (Fresnel).
uniform float sky_reflect = 0.3;
// El coseno del ángulo (desde la vertical) del cielo que se ve por la boca desde el agua: 0, todo
// el cielo; cerca de 1, solo un círculo pequeño arriba.
uniform float opening_cos = 0.0;
// Lo que da el reflejo de las paredes donde no ve el cielo (su claridad por lo que refleja el agua).
uniform float wall_reflect = 0.3;
// Lo ancho del destello (más, más pequeño) y lo que brilla.
uniform float glint_sharpness = 900.0;
uniform float glint_strength = 0.35;
// Lo que se riza el agua: quieta y con lluvia (Well.RIPPLE), y la inclinación que da el ruido a 1.
uniform float ripple = 0.35;
uniform float ripple_slope = 0.12;
uniform sampler2D ripple_normal : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec2 surface_pos;

void vertex() {
	// La lámina es de 1 × 1 y se escala con la altura (Well._scale_surface): el rizado, en metros.
	surface_pos = VERTEX.xz * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[2].xyz));
}

void fragment() {
	ALBEDO = deep_color;
	ROUGHNESS = 0.15;
	// Sin reflejo del entorno (es el espacio): el del cielo va en EMISSION.
	SPECULAR = 0.0;
	// A velocidad fija: si fuera con ripple, al empezar a llover el rizado daría un salto.
	float t = TIME;
	vec2 wide = texture(ripple_normal, surface_pos / 1.7 + t * vec2(0.021, 0.013)).xy * 2.0 - 1.0;
	vec2 fine = texture(ripple_normal, surface_pos / 0.6 + t * vec2(-0.016, 0.027)).xy * 2.0 - 1.0;
	vec2 slope = (wide * 0.55 + fine * 0.45) * ripple_slope * ripple;
	NORMAL_MAP = vec3(0.5 + slope, 1.0);

	// El reflejo del cielo, en el mundo: la normal rizada a mano (la del mapa aún no está aplicada).
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	vec3 across = normalize(MODEL_MATRIX[0].xyz);
	vec3 along = normalize(MODEL_MATRIX[2].xyz);
	vec3 normal_world = normalize(up + (across * slope.x + along * slope.y) * 2.0);
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 reflected = reflect(-view_world, normal_world);
	float n_dot_v = clamp(dot(normal_world, view_world), 0.0, 1.0);
	float fresnel = mix(sky_reflect, 1.0, pow(1.0 - n_dot_v, 5.0));
	float through_mouth = smoothstep(opening_cos - 0.08, opening_cos + 0.04, dot(reflected, up));
	EMISSION = mix(sky_ambient_radiance * wall_reflect, calculate_sky_color(reflected, up) * fresnel, through_mouth);
}

void light() {
	float n_dot_l = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * n_dot_l / PI;
	vec3 half_vector = normalize(VIEW + LIGHT);
	float glint = pow(clamp(dot(NORMAL, half_vector), 0.0, 1.0), glint_sharpness);
	SPECULAR_LIGHT += ATTENUATION * LIGHT_COLOR * glint * glint_strength;
}
