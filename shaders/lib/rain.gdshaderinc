// Lluvia vista desde las superficies: lo que llueve ahora, lo mojado que está el suelo, dónde hay
// techo y las ondas que abre cada gota en el agua y en los charcos. Los globales los empuja WeatherFX
// (scripts/weather/weather_fx.gd) y los registra RainGlobals.register() por si project.godot no los trae.

// Lluvia que cae ahora sobre el jugador (0..1): la que pinta las ondas.
global uniform float rain_intensity;
// Lo mojado que está el suelo (0..1): sube mientras llueve y baja despacio al escampar.
global uniform float rain_wetness;
// Rejilla de techos de WeatherOcclusionField (canal R = altura del primer techo desde arriba,
// normalizada) y su marco: centro + semilado, ejes tangentes + span y below, vertical.
// rain_occ_center.w = 0: sin rejilla (todo al aire libre).
global uniform sampler2D rain_occlusion;
global uniform vec4 rain_occ_center;
global uniform vec4 rain_occ_x;
global uniform vec4 rain_occ_z;
global uniform vec4 rain_occ_up;

// Cuánto le llueve al punto [wp] (mundo): 0 bajo un techo, una cueva o un voladizo de la rejilla,
// 1 al aire libre o fuera de ella. [margin]: metros de techo por encima del punto que aún no
// cuentan (la celda mide ~1,5 m y en una ladera el techo interpolado sube con el suelo).
float rain_exposure(vec3 wp, float margin) {
	if (rain_occ_center.w <= 0.0) {
		return 1.0;
	}
	vec3 rel = wp - rain_occ_center.xyz;
	vec2 q = vec2(dot(rel, rain_occ_x.xyz), dot(rel, rain_occ_z.xyz)) / rain_occ_center.w;
	float border = max(abs(q.x), abs(q.y));
	if (border >= 1.0) {
		return 1.0;
	}
	float ceil_n = textureLod(rain_occlusion, q * 0.5 + 0.5, 0.0).r;
	if (ceil_n <= 0.001) {
		return 1.0;
	}
	float ceiling = ceil_n * rain_occ_x.w - rain_occ_z.w;
	float covered = smoothstep(margin, margin + 1.0, ceiling - dot(rel, rain_occ_up.xyz));
	// Hacia el filo de la rejilla se funde con "al aire libre": sin escalón donde se acaba el dato.
	return 1.0 - covered * (1.0 - smoothstep(0.85, 1.0, border));
}

float rain_hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec3 rain_hash32(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xxy + p3.yzz) * p3.zyx);
}

// Una capa de ondas en el plano [p] (m): cada celda de [cell] m recibe una gota por ciclo de
// [period] s con probabilidad [density], en un sitio nuevo cada vez; el aro sale del punto de
// impacto y se apaga antes de llegar a la celda vecina de la vecina (por eso basta mirar 3x3).
// Devuelve la pendiente de la superficie en el plano (derivada de la altura).
vec2 rain_ripple_layer(vec2 p, float time, float cell, float period, float density, float seed) {
	vec2 slope = vec2(0.0);
	vec2 base = floor(p / cell);
	// Anchura del frente (m) y su número de onda: un frente con una cresta y un valle.
	float width = cell * 0.07;
	float k = 3.14159 / width;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 c = base + vec2(float(i), float(j));
			vec3 h = rain_hash32(c + seed);
			float t = time / (period * (0.8 + 0.4 * h.y)) + h.z;
			float cycle = floor(t);
			float age = t - cycle;
			if (rain_hash12(c * 1.37 + cycle * 0.618 + seed) > density) {
				continue;
			}
			vec3 r = rain_hash32(c + cycle * 1.731 + seed * 2.3);
			vec2 d = p - (c + 0.15 + 0.7 * r.xy) * cell;
			float dist = length(d);
			float x = dist - age * cell * (0.55 + 0.3 * r.z);
			float env = (1.0 - age) * (1.0 - age) * exp(-x * x / (width * width));
			// Altura sin(k·x)·env: su derivada radial, sin el término del envolvente (casi nulo
			// en la cresta, que es donde se ve).
			float dh = k * cos(k * x) * env * width * 0.35;
			slope += d / max(dist, 0.0001) * dh;
		}
	}
	return slope;
}

// Ondas de lluvia en el plano [p] (m): dos capas a escalas y ritmos distintos para que no se lea
// la rejilla. [footprint]: metros que cubre el píxel; las ondas que ya no caben se apagan.
vec2 rain_ripples(vec2 p, float time, float intensity, float footprint) {
	float fade = 1.0 - smoothstep(0.012, 0.05, footprint);
	if (intensity <= 0.001 || fade <= 0.0) {
		return vec2(0.0);
	}
	vec2 slope = rain_ripple_layer(p, time, 0.42, 0.85, intensity, 0.0);
	slope += rain_ripple_layer(p + vec2(0.17, 0.31), time, 0.29, 0.65, intensity * 0.9, 7.0) * 0.8;
	return slope * fade;
}
