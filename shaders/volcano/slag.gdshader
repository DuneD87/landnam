shader_type spatial;
render_mode cull_disabled;

// La luz nace entre fragmentos, donde queda expuesto el interior. La
// superficie superior es la costra negra del proyectil que acaba de romperse.
instance uniform float age = 0.0;
varying flat vec2 slag;
varying float elevation;

void vertex() {
	slag = INSTANCE_CUSTOM.rg;
	elevation = VERTEX.y;
	// Los trozos se hunden al enfriarse para retirar el lote sin un salto.
	VERTEX.y -= 2.0 * smoothstep(13.0 + 2.0 * slag.g, 19.8, age);
}

void fragment() {
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = faceforward(face, -VIEW, face);
	float cooling = 1.0 - smoothstep(0.3, 5.0 + 8.0 * slag.g, age);
	float hot = slag.r * cooling * (1.0 - smoothstep(0.08, 0.78, elevation));
	ALBEDO = vec3(0.037, 0.032, 0.035) * (0.54 + 0.7 * slag.g);
	ROUGHNESS = 0.93;
	EMISSION = vec3(3.0, 0.35, 0.015) * hot * hot;
}
