// Las calles y la plaza de las villas cercanas (SettlementStreets) y las calzadas del jugador (Road):
// tramos en coordenadas canónicas (mundo actual + u_world_offset), así que no hay que moverlos con el
// origen flotante. El terreno las pinta con el material de las sendas (planet_biomes.gdshader) y la
// hierba no brota encima (grass_wind.gdshader).
//   settlement_streets       fila 0: el principio de cada tramo (xyz) y su medio ancho (w);
//                            fila 1: su final (xyz) y lo hecho de él (w, 0-1: una calzada a medias se
//                            pinta a medias; las calles, 1). La plaza es un tramo de un punto con su radio.
//   settlement_street_count  cuántos tramos hay
//   settlement_street_bounds esfera que los abarca todos: fuera de ella no se mira nada, así que sin
//                            una villa ni una calzada cerca no cuesta nada
// Quien lo incluye declara antes global uniform vec3 u_world_offset.

global uniform sampler2D settlement_streets;
global uniform int settlement_street_count;
global uniform vec4 settlement_street_bounds;

// De [p] (canónica): x, los metros al borde del tramo más cercano (negativo dentro, 1000 lejos de
// todos); y, lo hecho de ese tramo.
vec2 settlement_street_edge_done(vec3 p) {
	if (settlement_street_count <= 0 || distance(p, settlement_street_bounds.xyz) > settlement_street_bounds.w) {
		return vec2(1000.0, 0.0);
	}
	float best = 1000.0;
	float done = 0.0;
	for (int i = 0; i < settlement_street_count; i++) {
		vec4 a = texelFetch(settlement_streets, ivec2(i, 0), 0);
		vec4 b = texelFetch(settlement_streets, ivec2(i, 1), 0);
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
