shader_type spatial;
render_mode cull_back;

// Una capa de las briznas del bálago (data/building/straw.tres, next_pass de straw_thatch): la cara
// del bloque empujada hacia fuera [layer] · shell_height y algo pendiente abajo, con solo las briznas
// que llegan a esa altura. Cada manojo es una celda de strand_cells (estrecha a lo ancho, larga
// pendiente abajo) con su largo al azar: unas capas sobre otras dan el bulto desgreñado de la paja
// vieja. De lejos (celda de menos de min_cell_pixels en pantalla) la capa no se dibuja: solo
// centellearía, y el fondo ya tiene el color.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile_meters = 2.0;
// De 0 (pegada a la cara) a 1 (la punta de las briznas más largas).
uniform float layer = 0.5;
uniform float shell_height = 0.11;
// Lo que se cuelgan las puntas pendiente abajo (m, en la capa de arriba).
uniform float droop = 0.05;
// Celdas por metro: a lo ancho (U) y pendiente abajo (V).
uniform vec2 strand_cells = vec2(26.0, 5.0);
// Lo más corto que se queda un manojo, contra el más largo.
uniform float min_length = 0.15;
uniform float min_cell_pixels = 1.5;

varying float v_fade;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec3 down = vec3(0.0, -1.0, 0.0);
	vec3 slope = down - NORMAL * dot(down, NORMAL);
	float s = length(slope);
	slope = s > 1e-3 ? slope / s : vec3(0.0);
	VERTEX += NORMAL * layer * shell_height + slope * droop * layer * layer;
	// En las caras de abajo (el alero por debajo) no hay briznas sueltas.
	v_fade = smoothstep(-0.35, 0.1, NORMAL.y);
}

void fragment() {
	if (v_fade < 0.01) {
		discard;
	}
	vec2 g = UV * strand_cells;
	// Las hileras de manojos, al tresbolillo.
	g.x += floor(g.y) * 0.5;
	vec2 cell = floor(g);
	vec2 f = fract(g);
	float px = max(length(dFdx(g.x)), length(dFdy(g.x)));
	if (px > 1.0 / min_cell_pixels) {
		discard;
	}
	float r = hash12(cell);
	float len = mix(min_length, 1.0, r * r) * v_fade;
	if (layer > len) {
		discard;
	}
	// La brizna se estrecha hacia la punta; cada manojo, ladeado a su manera.
	float centre = 0.5 + (hash12(cell + 7.3) - 0.5) * 0.5 + (f.y - 0.5) * (hash12(cell + 2.1) - 0.5) * 0.6;
	float width = 0.42 * (1.0 - 0.7 * layer / max(len, 1e-3));
	// Las puntas, desiguales, cortan la celda por abajo.
	float tip = 1.0 - 0.35 * hash12(cell + floor(f.x * 4.0) * 0.37);
	if (abs(f.x - centre) > width || f.y > tip) {
		discard;
	}
	vec3 base = texture(albedo_tex, UV / tile_meters).rgb * COLOR.rgb;
	// Las de arriba, al sol y la lluvia: más grises y claras; las de dentro, a la sombra.
	float lift = mix(0.62, 1.12, layer) * mix(0.85, 1.1, hash12(cell + 19.0));
	ALBEDO = mix(base, vec3(dot(base, vec3(0.333))), 0.25 * layer) * lift;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	BACKLIGHT = ALBEDO * 0.25;
}
