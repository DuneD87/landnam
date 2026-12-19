// Campo radial de WeatherOcclusionField que comparten las capas de las salpicaduras (anillo y corona):
// R = altura del techo, G = altura del suelo (normalizadas), B,A = normal real del suelo (tangencial en
// los ejes del campo, [0,1]). El agua (mar, ríos) va con G = 0: ahí las ondas las pinta su shader.
// repeat_disable: sin wrap para no mezclar el borde opuesto de la rejilla al muestrear cerca del filo.
uniform sampler2D field_tex : filter_linear, repeat_disable;
uniform vec3 field_center;
uniform vec3 field_x;
uniform vec3 field_z;
uniform vec3 field_up;
uniform float field_half_size = 50.0;
uniform float field_span = 860.0;
uniform float field_below = 60.0;
uniform float field_enabled = 0.0;
// Si el techo queda esta franja (m) por encima del suelo, estamos bajo techo → sin splashes (cuevas).
uniform float occ_margin = 4.0;
// Levanta la salpicadura un pelín sobre el suelo (a lo largo de la normal) para evitar z-fighting.
uniform float ground_offset = 0.05;
// Cuánto se inclina hacia la normal del terreno: 0 = plano radial, 1 = pegado a la pendiente.
uniform float normal_strength : hint_range(0.0, 1.0) = 1.0;
// Pendiente máxima (grados) a la que aún se inclina con el terreno. Por encima, la pendiente del
// campo no es fiable (pared, borde, o escalón de cuantización) y orientaría el anillo casi vertical;
// en ese caso queda PLANO (arriba radial).
uniform float max_slope_deg : hint_range(0.0, 89.0) = 45.0;

// Posa la partícula [ppos] (nace en un disco fino sobre el jugador) en el suelo del campo. Devuelve
// false si ahí no hay suelo al aire libre (sin dato, bajo techo o agua).
bool rain_field_ground(vec3 ppos, out vec3 ground_pos, out vec3 normal) {
	ground_pos = ppos;
	normal = field_up;
	vec3 rel = ppos - field_center;
	float fu = dot(rel, field_x);
	float fw = dot(rel, field_z);
	vec2 uv = vec2(fu, fw) / field_half_size * 0.5 + 0.5;
	if (field_enabled < 0.5 || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return false;
	}
	vec4 cell = textureLod(field_tex, uv, 0.0);
	float ground_n = cell.g;
	if (ground_n <= 0.001) {
		return false;
	}
	float gh = ground_n * field_span - field_below;
	float ch = cell.r * field_span - field_below;   // sin techo → -field_below (muy abajo)
	if (cell.r > 0.001 && ch > gh + occ_margin) {
		return false;
	}
	// Normal REAL de la superficie (canales B,A) con la vertical reconstruida.
	vec3 surf_n = field_x * (cell.b * 2.0 - 1.0) + field_z * (cell.a * 2.0 - 1.0);
	surf_n += field_up * sqrt(max(0.0, 1.0 - dot(surf_n, surf_n)));
	surf_n = normalize(surf_n);
	if (dot(surf_n, field_up) >= cos(radians(max_slope_deg))) {
		normal = normalize(mix(field_up, surf_n, normal_strength));
	}
	ground_pos = field_center + field_x * fu + field_z * fw + field_up * gh + normal * ground_offset;
	return true;
}
