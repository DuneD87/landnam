// Campo radial de WeatherOcclusionField que comparten las capas de las salpicaduras (anillo y corona):
// R = altura del techo, G = altura del suelo (normalizadas), B,A = normal real del suelo (tangencial en
// los ejes del campo, [0,1]). El agua (mar, ríos) va con G = 0: ahí las ondas las pinta su shader.
// Se lee celda a celda (texelFetch): la mezcla la hace rain_field_ground, que no cruza escalones.
uniform sampler2D field_tex : filter_nearest, repeat_disable;
uniform vec3 field_center;
uniform vec3 field_x;
uniform vec3 field_z;
uniform vec3 field_up;
uniform float field_half_size = 50.0;
uniform float field_span = 860.0;
uniform float field_below = 60.0;
uniform float field_enabled = 0.0;
// Cuánto (m) pueden discrepar las cuatro celdas vecinas sobre la altura del suelo en un punto. Más que
// esto es un escalón (el canto de un tejado, un muro): entre medias no hay superficie donde posarse.
uniform float edge_tolerance = 0.3;
// Levanta la salpicadura un pelín sobre el suelo (a lo largo de la normal) para evitar z-fighting.
uniform float ground_offset = 0.05;
// Cuánto se inclina hacia la normal del terreno: 0 = plano radial, 1 = pegado a la pendiente.
uniform float normal_strength : hint_range(0.0, 1.0) = 1.0;
// Pendiente máxima (grados) a la que aún se inclina con el terreno. Por encima, la pendiente del
// campo no es fiable (pared, borde, o escalón de cuantización) y orientaría el anillo casi vertical;
// en ese caso queda PLANO (arriba radial).
uniform float max_slope_deg : hint_range(0.0, 89.0) = 45.0;

// Posa la partícula [ppos] (nace en un disco fino sobre el jugador) en el suelo del campo: lo primero
// que encuentra la lluvia al caer, así que sobre una casa es su tejado. Devuelve cuánto se fía de ese
// suelo: 1 donde es continuo, 0 sin dato, sobre el agua o en un escalón. Interpolar la altura a través
// de un escalón inventaba una rampa entre el tejado y la calle, y las salpicaduras se veían en las
// paredes por dentro de las casas.
float rain_field_ground(vec3 ppos, out vec3 ground_pos, out vec3 normal) {
	ground_pos = ppos;
	normal = field_up;
	vec3 rel = ppos - field_center;
	float fu = dot(rel, field_x);
	float fw = dot(rel, field_z);
	vec2 uv = vec2(fu, fw) / field_half_size * 0.5 + 0.5;
	if (field_enabled < 0.5 || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return 0.0;
	}
	// La celda i se sondea en i / (n - 1) del lado de la rejilla.
	ivec2 last = textureSize(field_tex, 0) - 1;
	vec2 at = uv * vec2(last);
	ivec2 base = min(ivec2(at), last - 1);
	vec2 f = at - vec2(base);
	vec2 cell_size = 2.0 * field_half_size / vec2(last);
	vec4 heights;
	vec4 weights;
	vec2 tilt = vec2(0.0);
	for (int k = 0; k < 4; k++) {
		ivec2 corner = ivec2(k & 1, k >> 1);
		vec4 cell = texelFetch(field_tex, base + corner, 0);
		if (cell.g <= 0.001) {
			return 0.0;
		}
		// Altura en el punto según el plano de esta celda (su altura y su normal): en una cuesta las
		// cuatro coinciden; a los dos lados de un escalón, no.
		vec2 n = cell.ba * 2.0 - 1.0;
		float n_up = max(sqrt(max(0.0, 1.0 - dot(n, n))), 0.3);
		vec2 d = (f - vec2(corner)) * cell_size;
		heights[k] = cell.g * field_span - field_below - dot(n, d) / n_up;
		vec2 w = mix(1.0 - f, f, vec2(corner));
		weights[k] = w.x * w.y;
		tilt += n * weights[k];
	}
	float gh = dot(heights, weights);
	float spread = dot(abs(heights - vec4(gh)), weights);
	// Normal REAL de la superficie (canales B,A) con la vertical reconstruida.
	vec3 surf_n = field_x * tilt.x + field_z * tilt.y;
	surf_n += field_up * sqrt(max(0.0, 1.0 - dot(surf_n, surf_n)));
	surf_n = normalize(surf_n);
	if (dot(surf_n, field_up) >= cos(radians(max_slope_deg))) {
		normal = normalize(mix(field_up, surf_n, normal_strength));
	}
	ground_pos = field_center + field_x * fu + field_z * fw + field_up * gh + normal * ground_offset;
	return 1.0 - smoothstep(edge_tolerance * 0.6, edge_tolerance * 1.4, spread);
}
