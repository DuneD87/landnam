// El mismo gradiente en el ramillete y en el impostor. El color de especie
// sigue viniendo de la textura, con un matiz frío en el interior de la copa.
vec3 tree_leaf_palette(float up, float ao, float variation) {
	float exposure = smoothstep(0.08, 0.96, up * 0.36 + ao * 0.70 - 0.13 + variation * 0.52);
	return mix(vec3(0.71, 0.87, 1.12), vec3(1.22, 1.18, 0.92), exposure);
}

// La hoja difunde una pequeña parte del sol en la cara opuesta. Depende de
// la oclusión de la copa y del horizonte de la luz, también a contraluz.
vec3 tree_leaf_light(float direct, float ao, float cover) {
	float scatter = 0.075 * cover * ao * (1.0 - direct);
	return vec3(direct) + vec3(0.73, 0.94, 1.12) * scatter;
}
