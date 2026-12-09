// Las calles y la plaza de las villas cercanas (SettlementStreets) y las calzadas del jugador (Road):
// tramos en coordenadas canónicas (mundo actual + u_world_offset), así que no hay que moverlos con el
// origen flotante. El terreno las pinta con el material de las sendas (planet_biomes.gdshader) y la
// hierba no brota encima (grass_wind.gdshader).
//   settlement_streets       la lista de tramos por celda, en entradas de dos texeles, uno encima de
//                            otro (STREET_LIST_WIDTH por banda): arriba el principio del tramo (xyz) y
//                            su medio ancho (w); abajo su final (xyz) y lo hecho de él (w, 0-1: una
//                            calzada a medias se pinta a medias; las calles, 1). La plaza es un tramo de
//                            un punto con su radio.
//   settlement_street_cells  la rejilla (STREET_GRID × STREET_GRID): en cada celda, la primera entrada
//                            de sus tramos (r) y cuántos son (g). Solo se miran esos: los que pasan a
//                            menos de su medio ancho + 8 m de la celda (SettlementStreets.REACH).
//   settlement_street_grid   la esquina de la rejilla (xy, en sus dos ejes), 1 / lado de la celda (z) y
//                            el eje que no cuenta (w: 0 x, 1 y, 2 z; cada celda es una columna a lo
//                            largo de él)
//   settlement_street_count  cuántos tramos hay
//   settlement_street_bounds esfera que los abarca todos: fuera de ella no se mira nada, así que sin
//                            una villa ni una calzada cerca no cuesta nada
// Quien lo incluye declara antes global uniform vec3 u_world_offset.

global uniform sampler2D settlement_streets;
global uniform sampler2D settlement_street_cells;
global uniform vec4 settlement_street_grid;
global uniform int settlement_street_count;
global uniform vec4 settlement_street_bounds;

// Como SettlementStreets.GRID y LIST_WIDTH.
const int STREET_GRID = 64;
const int STREET_LIST_WIDTH = 256;

// De [p] (canónica): x, los metros al borde del tramo más cercano (negativo dentro, 1000 lejos de
// todos); y, lo hecho de ese tramo.
vec2 settlement_street_edge_done(vec3 p) {
	if (settlement_street_count <= 0 || distance(p, settlement_street_bounds.xyz) > settlement_street_bounds.w) {
		return vec2(1000.0, 0.0);
	}
	int drop = int(settlement_street_grid.w + 0.5);
	vec2 q = drop == 0 ? p.yz : (drop == 1 ? p.zx : p.xy);
	ivec2 cell = ivec2(floor((q - settlement_street_grid.xy) * settlement_street_grid.z));
	if (cell.x < 0 || cell.y < 0 || cell.x >= STREET_GRID || cell.y >= STREET_GRID) {
		return vec2(1000.0, 0.0);
	}
	vec2 span = texelFetch(settlement_street_cells, cell, 0).rg;
	int first = int(span.r + 0.5);
	int last = first + int(span.g + 0.5);
	float best = 1000.0;
	float done = 0.0;
	for (int i = first; i < last; i++) {
		ivec2 at = ivec2(i % STREET_LIST_WIDTH, (i / STREET_LIST_WIDTH) * 2);
		vec4 a = texelFetch(settlement_streets, at, 0);
		vec4 b = texelFetch(settlement_streets, at + ivec2(0, 1), 0);
		vec3 ab = b.xyz - a.xyz;
		float t = clamp(dot(p - a.xyz, ab) / max(dot(ab, ab), 1e-6), 0.0, 1.0);
		float edge = distance(p, a.xyz + ab * t) - a.w;
		if (edge < best) {
			best = edge;
			done = b.w;
		}
	}
	return vec2(best, done);
}

// Metros de [p] (canónica) al borde de la calle más cercana, si está hecha al menos a medias:
// negativo dentro, 1000 lejos de todas.
float settlement_street_edge(vec3 p) {
	vec2 e = settlement_street_edge_done(p);
	return e.y >= 0.5 ? e.x : 1000.0;
}
