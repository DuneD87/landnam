// Nieve posada sobre un cuerpo (CharacterSnow, scripts/weather/character_snow.gd): la que se le va
// juntando a alguien que anda bajo la nevada, en los hombros, la cabeza, la capucha y los antebrazos, y
// que se le va bajo techo o junto al fuego. Por instancia: cada personaje lleva la suya.
//   xyz = vertical del planeta donde está el personaje (mundo), w = cuánta (0..1).
// La leen la capa encima del cuerpo y la ropa (body_snow_overlay.gdshader) y el pelo y la piel con
// tarjetas (human_hair, fur), que no admiten capa encima: la dibujan en su propio color.
#ifndef BODY_SNOW_INC
#define BODY_SNOW_INC

instance uniform vec4 body_snow = vec4(0.0, 1.0, 0.0, 0.0);

const vec3 BODY_SNOW_ALBEDO = vec3(0.86, 0.89, 0.93);

float body_snow_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float body_snow_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(body_snow_hash(i), body_snow_hash(i + vec2(1.0, 0.0)), f.x),
		mix(body_snow_hash(i + vec2(0.0, 1.0)), body_snow_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// 0..1 de nieve en el píxel de normal [world_normal] (mundo). [grain_uv]: coordenada de la superficie
// para el grano del borde (la UV de la malla escalada: se queda pegado a la tela al moverse).
// Con poca nieve solo cuaja en lo que mira bien arriba; con más, en caras más tendidas.
float body_snow_amount(vec3 world_normal, vec2 grain_uv) {
	float amount = body_snow.w;
	if (amount <= 0.002) {
		return 0.0;
	}
	float facing = dot(world_normal, normalize(body_snow.xyz));
	float grain = body_snow_noise(grain_uv) * 0.65 + body_snow_noise(grain_uv * 3.7) * 0.35;
	float threshold = mix(0.92, 0.3, amount);
	return smoothstep(threshold - 0.12, threshold + 0.12, facing + (grain - 0.5) * 0.45)
		* smoothstep(0.0, 0.3, amount);
}

#endif
