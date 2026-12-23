shader_type spatial;
// Corona de las salpicaduras de lluvia: segunda pasada de WeatherSplashParticles sobre las mismas
// partículas que el anillo. Al caer la gota se levanta una corona (un borde elíptico que se abre y
// sube) que suelta unas gotitas en parábola, todo en la primera parte de la vida de la partícula
// (crown_life). Quad vertical posado en el suelo (rain_field.gdshaderinc) que gira sobre la normal
// para mirar a la cámara; el dibujo es procedural. Pasada la corona el quad se colapsa (no rasteriza).
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;

#include "res://shaders/weather/rain_field.gdshaderinc"

global uniform vec3 sky_sun_direction;

uniform vec3 sun_light = vec3(1.0);
uniform float lightning_flash = 0.0;
uniform vec3 crown_color : source_color = vec3(0.86, 0.9, 0.97);
uniform float crown_opacity = 0.5;
// Fracción de la vida de la partícula que dura la corona.
uniform float crown_life = 0.5;
// Ancho y alto del quad (m) de una corona media; cada una varía ±30 %.
uniform vec2 crown_size = vec2(0.16, 0.12);
// Gotitas que suelta cada corona.
uniform int droplet_count : hint_range(0, 10) = 6;

varying float v_age;
varying float v_seed;
varying float v_glint;

void vertex() {
	vec3 ground_pos;
	vec3 normal;
	bool on_ground = rain_field_ground(MODEL_MATRIX[3].xyz, ground_pos, normal) > 0.5;
	v_age = INSTANCE_CUSTOM.y / max(INSTANCE_CUSTOM.w, 0.001) / max(crown_life, 0.01);
	v_seed = fract(sin(float(INSTANCE_ID) * 78.233 + floor(INSTANCE_CUSTOM.w * 977.0)) * 43758.5453);
	if (!on_ground || v_age >= 1.0) {
		POSITION = vec4(0.0);   // colapsado: no rasteriza
	} else {
		vec3 to_cam = CAMERA_POSITION_WORLD - ground_pos;
		vec3 side = cross(normal, to_cam);
		float side_len = length(side);
		side = side_len > 0.0001 ? side / side_len : INV_VIEW_MATRIX[0].xyz;
		vec2 size = crown_size * (0.7 + 0.6 * v_seed);
		vec3 world = ground_pos + side * VERTEX.x * size.x + normal * (VERTEX.y + 0.5) * size.y;
		POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
		float sun_len = length(sky_sun_direction);
		v_glint = sun_len > 0.001 ? pow(max(dot(-normalize(to_cam), sky_sun_direction / sun_len), 0.0), 6.0) : 0.0;
	}
}

void fragment() {
	float t = clamp(v_age, 0.0, 1.0);
	// p.x en [-1, 1] a lo ancho, p.y en [0, 1] desde el suelo.
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);
	float rise = sin(min(t * 1.8, 1.0) * 1.5708);
	float rr = 0.22 + 0.5 * sqrt(t);
	float hh = 0.5 * rise * (1.0 - 0.45 * t);
	float flat_k = 0.3;
	// Borde de la corona: elipse vista desde un poco arriba; la mitad de delante más viva.
	vec2 q = (p - vec2(0.0, hh)) / vec2(rr, rr * flat_k);
	float ring = abs(length(q) - 1.0) * rr * flat_k;
	float rim = (1.0 - smoothstep(0.008, 0.03, ring)) * mix(0.55, 1.0, step(q.y, 0.0));
	// Paredes: un velo tenue entre la base estrecha y el borde (con trazo se leía como un taburete).
	float half_w = mix(rr * 0.55, rr, clamp(p.y / max(hh, 0.001), 0.0, 1.0));
	float walls = (1.0 - smoothstep(half_w * 0.85, half_w, abs(p.x))) * step(0.0, p.y) * step(p.y, hh) * 0.12;
	// Gotitas: salen del borde y caen en parábola.
	float drops = 0.0;
	for (int i = 0; i < droplet_count; i++) {
		float fi = float(i);
		float h = fract(sin((fi + 1.0) * 12.9898 + v_seed * 78.233) * 43758.5453);
		float ang = (fi + h * 0.8) / float(max(droplet_count, 1)) * 6.28318;
		vec2 start = vec2(rr * 0.6 * cos(ang), hh * 0.6 + 0.3 * rr * flat_k * sin(ang));
		vec2 vel = vec2(cos(ang) * (0.5 + 0.4 * h), 1.1 + 0.7 * h);
		vec2 pos = start + vel * t - vec2(0.0, 2.2 * t * t);
		float r = 0.05 * (1.0 - 0.4 * t) * (0.7 + 0.6 * h);
		float d = length((p - pos) * vec2(1.0, 1.4));
		drops = max(drops, (1.0 - smoothstep(r * 0.5, r, d)) * step(0.0, pos.y) * smoothstep(0.08, 0.2, t));
	}
	float a = max(max(rim, walls) * (1.0 - smoothstep(0.55, 1.0, t)), drops) * pow(1.0 - t, 1.2) * crown_opacity;
	if (a <= 0.004) {
		discard;
	}
	ALBEDO = crown_color * (sun_light * (1.1 + v_glint * 1.5) + vec3(0.85, 0.9, 1.0) * lightning_flash * 1.5);
	ALPHA = a;
}
