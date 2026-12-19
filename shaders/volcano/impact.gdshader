shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
#include "res://shaders/volcano/lava.gdshaderinc"

// Un lote local al impacto. Las partículas giran con el planeta y sobreviven
// a los cambios de origen sin almacenar posiciones en el espacio global.
instance uniform float age = 0.0;
varying flat vec4 tint;
varying flat float plume;
varying flat vec2 seed;

void vertex() {
	float id = float(INSTANCE_ID);
	seed = lava_hash(vec2(id, 17.0));
	vec2 rand = lava_hash(vec2(id, 49.0));
	float angle = TAU * seed.x;
	vec3 dir = vec3(cos(angle), 0.0, sin(angle));
	vec3 drift = vec3(1.7, 0.0, -0.75);
	vec3 point;
	vec2 size;
	vec2 along = vec2(0.0, 1.0);
	plume = 0.0;
	if (id < 10.0) {
		// El golpe empuja una nube baja que se abre y pierde densidad.
		plume = 1.0;
		float t = clamp((age - 0.32 * rand.x) / (3.4 + seed.y * 3.2), 0.0, 1.0);
		point = dir * (1.0 + (3.0 + 8.0 * rand.y) * sqrt(t)) + drift * age;
		point.y = (5.0 + rand.x * 14.0) * t + 0.6;
		size = vec2(1.0, 0.85) * (1.0 + 9.0 * sqrt(t));
		float opacity = 0.84 * smoothstep(0.0, 0.055, t) * (1.0 - smoothstep(0.13, 1.0, t));
		tint = vec4(mix(vec3(0.046,0.038,0.033), vec3(0.24,0.21,0.18), rand.y), opacity);
	} else if (id < 46.0) {
		// Fragmentos eyectados al caer la bomba, con caída parabólica.
		float t = max(age - 0.13 * rand.y, 0.0);
		point = dir * (4.0 + seed.y * 11.0) * t;
		point.y = (6.0 + 12.0 * rand.x) * t - 4.9 * t * t;
		// El eje largo de cada chispa sigue su velocidad en pantalla.
		vec3 velocity = dir * (4.0 + seed.y * 11.0);
		velocity.y = 6.0 + 12.0 * rand.x - 9.8 * t;
		vec2 projected = (mat3(MODELVIEW_MATRIX) * velocity).xy;
		float speed = length(projected);
		if (speed > 0.001) { along = projected / speed; }
		size = vec2(0.082, 0.105 + 0.018 * speed) * (0.45 + rand.y);
		float life = 1.0 - smoothstep(0.25, 1.2 + 1.4 * rand.x, t);
		tint = vec4(6.0, 0.15 + 1.8 * life, 0.037, life);
	} else {
		// El lecho sigue soltando motas de ceniza y pequeñas brasas.
		float t = fract(age * (0.26 + 0.27 * seed.y) + rand.y);
		point = dir * (1.5 + 6.0 * rand.x) + drift * (2.5 * t);
		point.y = t * (4.0 + 10.0 * seed.y);
		point.x += sin(t * 7.0 + angle) * 0.9;
		along = normalize(vec2(0.81 * cos(t * 7.0 + angle) + 0.36, 1.0));
		size = vec2(0.072, 0.132) * (0.44 + seed.y);
		float life = sin(PI * t) * (1.0 - smoothstep(5.0, 15.0, age));
		tint = vec4(id < 75.0 ? vec3(5.0, 0.75 * life, 0.012) : vec3(0.034), life);
	}
	vec4 eye = MODELVIEW_MATRIX * vec4(point, 1.0);
	vec2 offset = mat2(vec2(along.y, -along.x), along) * (VERTEX.xy * size);
	eye.xy += offset * length(MODEL_MATRIX[0].xyz) * step(0.002, tint.a);
	POSITION = PROJECTION_MATRIX * eye;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float mask = 1.0 - dot(p,p);
	if (plume > 0.5) {
		vec2 uv = UV * 3.2 + seed * 31.0 + vec2(0.0, age * 0.29);
		float soot = lava_noise(uv) * 0.67 + lava_noise(uv * 3.8) * 0.33;
		mask = smoothstep(0.0, 0.95, mask + 0.9 * (soot - 0.65)) * soot;
	} else {
		mask = pow(max(mask, 0.0), 1.8);
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a * clamp(mask, 0.0, 1.0);
}
