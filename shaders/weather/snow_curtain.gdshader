shader_type spatial;
// Nevada lejana: un cilindro abierto alrededor de la cámara (WeatherRainCurtain en modo nieve). Más allá
// del volumen de partículas la nevada se lee como un velo lechoso que se espesa y aclara en rachas que
// corren con el viento; con viento fuerte (ventisca) el velo se cierra. Solo detalle grande y blando:
// un grano fino de motas que se desplaza lo emborrona el TAA (la cortina es transparente y no deja
// vectores de movimiento) y salían manchas de pincel a lo largo del viento y rayas verticales al caer.
// Las rachas son un ruido 3D en coordenadas del planeta que el viento arrastra de verdad: el arrastre
// (drift_offset) lo integra WeatherRainCurtain en la CPU. Antes la textura corría a lo largo del cilindro
// con TIME · viento lateral, que cambia alrededor del cilindro: con el TIME de unos minutos ese producto
// separaba columnas vecinas cientos de teselas y la cortina se rompía en rayas verticales.
// Se oculta tras lo opaco y se funde arriba y abajo; bajo techo la apaga WeatherRainCurtain entera
// (set_sheltered): leer la rejilla de oclusión aquí recortaba la cortina con los bordes de las celdas
// de las copas de los árboles.
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never, shadows_disabled;

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;

uniform vec3 sun_light = vec3(1.0);
uniform float lightning_flash = 0.0;
uniform vec3 tint : source_color = vec3(0.9, 0.92, 0.96);
// Intensidad de la nevada (0..1, suavizada) y opacidad del velo de esta capa.
uniform float intensity = 0.0;
uniform float haze = 0.06;
// Centro del planeta (origen flotante) y arrastre acumulado del aire (m, envuelto cada WRAP_M).
uniform vec3 planet_center = vec3(0.0);
uniform vec3 drift_offset = vec3(0.0);
// Viento (m/s) entre los que el velo pasa de nevada a ventisca, y cuánto se cierra entonces.
uniform vec2 storm_wind = vec2(6.0, 16.0);
uniform float storm_gain = 1.6;
// Viento lateral (m/s, mundo).
uniform vec3 wind = vec3(0.0);
// Franja vertical (m, respecto a la cámara) donde la capa se ve entera; fuera se funde.
uniform vec2 visible_band = vec2(-20.0, 30.0);
uniform float band_fade = 10.0;
// Fundido contra lo opaco (m).
uniform float soft_fade_distance = 4.0;

// Tamaño (m) de las rachas grandes; las pequeñas miden la mitad. WRAP_M (arrastre envuelto) es múltiplo
// de los dos: 4096 m = 256 celdas de 16 m = 512 de 8 m.
const float GUST_CELL = 16.0;
const float WRAP_CELLS = 256.0;

varying float v_h;
varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 up = normalize(MODEL_MATRIX[1].xyz);
	v_h = dot(v_world - MODEL_MATRIX[3].xyz, up);
}

float curtain_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Ruido de valor 3D que se repite cada [period] celdas en cada eje (el arrastre se envuelve sin salto).
float curtain_noise(vec3 p, float period) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec3 i0 = mod(i, period);
	vec3 i1 = mod(i + 1.0, period);
	float z0 = i0.z * 57.0;
	float z1 = i1.z * 57.0;
	float a = mix(curtain_hash(vec2(i0.x, i0.y + z0)), curtain_hash(vec2(i1.x, i0.y + z0)), f.x);
	float b = mix(curtain_hash(vec2(i0.x, i1.y + z0)), curtain_hash(vec2(i1.x, i1.y + z0)), f.x);
	float c = mix(curtain_hash(vec2(i0.x, i0.y + z1)), curtain_hash(vec2(i1.x, i0.y + z1)), f.x);
	float d = mix(curtain_hash(vec2(i0.x, i1.y + z1)), curtain_hash(vec2(i1.x, i1.y + z1)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}

void fragment() {
	float h = v_h;
	// Rachas: ruido en coordenadas del planeta menos lo que ha corrido el aire.
	vec3 p = (v_world - planet_center - drift_offset) / GUST_CELL;
	float gust = curtain_noise(p, WRAP_CELLS) * 0.65 + curtain_noise(p * 2.0 + vec3(17.3, 5.1, 9.7), WRAP_CELLS * 2.0) * 0.35;
	float storm = smoothstep(storm_wind.x, storm_wind.y, length(wind));
	float band = smoothstep(visible_band.x - band_fade, visible_band.x, h)
		* (1.0 - smoothstep(visible_band.y, visible_band.y + band_fade, h));
	float a = haze * intensity * intensity * (1.0 + storm_gain * storm) * (0.35 + 1.3 * gust) * band;
	float scene_d = texture(DEPTH_TEXTURE, SCREEN_UV).x;
	if (soft_fade_distance > 0.0 && scene_d > 0.0) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_d, 1.0);
		float scene_lin = -(view.z / view.w);
		a *= clamp((scene_lin + VERTEX.z) / soft_fade_distance, 0.0, 1.0);
	}
	if (a <= 0.002) {
		discard;
	}
	ALBEDO = tint * (sun_light + vec3(0.85, 0.9, 1.0) * lightning_flash * 1.4);
	ALPHA = clamp(a, 0.0, 1.0);
}
