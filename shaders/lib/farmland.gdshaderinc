// La tierra arada de los campos cercanos (Farmland, CropField): el terreno la pinta con surcos, más
// oscura donde está regada, y la hierba no brota encima (grass_wind.gdshader). Como las calles de las
// villas, va en texturas globales en coordenadas canónicas (mundo actual + u_world_offset).
//   farmland        4 filas por campo (columna = campo): 0 la esquina de la rejilla (xyz) y sus
//                   celdas a lo largo de X (w); 1 su eje X (xyz) y sus celdas a lo largo de Z (w);
//                   2 su eje Z; 3 su vertical. Los ejes son unitarios y la celda mide 1 m.
//   farmland_mask   un bloque de FARMLAND_SPAN × FARMLAND_SPAN texeles por campo, uno junto a otro:
//                   R arada (0/1), G regada (0..1)
//   farmland_count  cuántos campos hay
//   farmland_bounds esfera que los abarca todos: fuera de ella no se mira nada
// Quien lo incluye declara antes global uniform vec3 u_world_offset.

global uniform sampler2D farmland;
global uniform sampler2D farmland_mask;
global uniform int farmland_count;
global uniform vec4 farmland_bounds;

const int FARMLAND_SPAN = 32;
// Lo que se aparta de la altura de la rejilla lo que aún cuenta como su suelo (m).
const float FARMLAND_HEIGHT = 3.0;

float farmland_texel(int field, int x, int z, int nx, int nz, out float wet) {
	if (x < 0 || z < 0 || x >= nx || z >= nz) {
		wet = 0.0;
		return 0.0;
	}
	vec2 t = texelFetch(farmland_mask, ivec2(field * FARMLAND_SPAN + x, z), 0).rg;
	wet = t.g;
	return t.r;
}

// La tierra arada en [p] (canónica): x arada (0..1, con el borde fundido entre celdas), y regada
// (0..1), z la posición a lo ancho de los surcos (en celdas, para el dibujo de los caballones); en
// [across] el eje a lo ancho de los surcos (el Z del campo). Fuera de todo campo, x = 0.
vec3 farmland_at(vec3 p, out vec3 across) {
	across = vec3(0.0);
	if (farmland_count <= 0 || distance(p, farmland_bounds.xyz) > farmland_bounds.w) {
		return vec3(0.0);
	}
	for (int i = 0; i < farmland_count; i++) {
		vec4 corner = texelFetch(farmland, ivec2(i, 0), 0);
		vec4 ax = texelFetch(farmland, ivec2(i, 1), 0);
		vec3 az = texelFetch(farmland, ivec2(i, 2), 0).xyz;
		vec3 up = texelFetch(farmland, ivec2(i, 3), 0).xyz;
		vec3 d = p - corner.xyz;
		float u = dot(d, ax.xyz);
		float v = dot(d, az);
		if (u < -0.5 || v < -0.5 || u > corner.w + 0.5 || v > ax.w + 0.5 || abs(dot(d, up)) > FARMLAND_HEIGHT) {
			continue;
		}
		// Bilineal entre los centros de las celdas: el borde se funde en media celda.
		int nx = int(corner.w + 0.5);
		int nz = int(ax.w + 0.5);
		vec2 c = vec2(u, v) - 0.5;
		ivec2 c0 = ivec2(floor(c));
		vec2 f = smoothstep(0.15, 0.85, c - vec2(c0));
		float w00; float w10; float w01; float w11;
		float t00 = farmland_texel(i, c0.x, c0.y, nx, nz, w00);
		float t10 = farmland_texel(i, c0.x + 1, c0.y, nx, nz, w10);
		float t01 = farmland_texel(i, c0.x, c0.y + 1, nx, nz, w01);
		float t11 = farmland_texel(i, c0.x + 1, c0.y + 1, nx, nz, w11);
		float tilled = mix(mix(t00, t10, f.x), mix(t01, t11, f.x), f.y);
		if (tilled <= 0.002) {
			continue;
		}
		float wet = mix(mix(w00, w10, f.x), mix(w01, w11, f.x), f.y);
		across = az;
		return vec3(tilled, wet / max(tilled, 0.001), v);
	}
	return vec3(0.0);
}

// Solo si hay tierra arada en [p] (para la hierba, por mata).
bool farmland_tilled(vec3 p) {
	vec3 across;
	return farmland_at(p, across).x > 0.5;
}
