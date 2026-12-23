shader_type spatial;
// Nieve levantada por el viento (WeatherDriftParticles): cada partícula es un jirón alargado en la
// dirección del viento (wind_dir, no la velocidad de la partícula: girarían cada uno a un lado) con un
// leve culebreo propio, y con hebras que corren a lo largo de él. Se posa sobre el suelo del
// campo de WeatherOcclusionField (rain_field_ground, como las salpicaduras) a una altura propia: la
// mayoría barren el suelo y unos pocos suben hasta ~1,5 m. Gira solo sobre su eje para mirar a la
// cámara. Sin suelo (sobre el agua, fuera del campo) no se dibuja, y se apaga al
// llegar a un escalón (el canto de un tejado, un muro).
// Luz como la precipitación: sol y luna por sun_light, rayo y fuego del jugador.
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never, skip_vertex_transform, shadows_disabled;

#include "res://shaders/weather/rain_field.gdshaderinc"

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D wisp_tex : filter_linear_mipmap;

global uniform vec4 torch_light;

uniform vec3 sun_light = vec3(1.0);
uniform float lightning_flash = 0.0;
uniform float torch_gain = 0.6;
uniform vec3 torch_tint : source_color = vec3(1.0, 0.62, 0.32);
uniform float torch_reach = 4.0;
// Largo y ancho (m) del jirón a escala 1, y alto máximo sobre el suelo.
uniform vec2 wisp_length = vec2(1.6, 4.2);
uniform vec2 wisp_width = vec2(0.28, 0.75);
uniform float max_height = 1.0;
// Dirección del viento en mundo (unitaria, la pone WeatherDriftParticles) y culebreo (rad).
uniform vec3 wind_dir = vec3(1.0, 0.0, 0.0);
uniform float wobble = 0.22;
// Velocidad (en largos de jirón por segundo, a 10 m/s) a la que corren las hebras por dentro.
uniform float strand_flow = 0.9;
// Viento al que corren (m/s, lo pone WeatherDriftParticles): con más viento, jirones más largos y bajos.
uniform float wind_speed = 10.0;
// Fundido contra el suelo (m) y desvanecido de los que rozan la cámara.
uniform float soft_fade_distance = 0.35;
uniform vec2 near_fade = vec2(0.4, 1.6);

varying float v_hidden;
varying float v_alpha;
varying vec3 v_torch;
varying float v_seed;

float drift_hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	v_hidden = 0.0;
	v_alpha = 1.0;
	vec3 particle_pos = MODEL_MATRIX[3].xyz;
	vec3 ground;
	vec3 normal;
	float grounded = rain_field_ground(particle_pos, ground, normal);
	if (grounded <= 0.0) {
		v_hidden = 1.0;
		VERTEX = vec3(0.0, 0.0, 1.0);   // detrás de la cámara: no rasteriza
	} else {
		float id = float(INSTANCE_ID);
		float h1 = drift_hash(id);
		float h2 = drift_hash(id + 7.13);
		float h3 = drift_hash(id + 19.7);
		float gust = clamp((wind_speed - 6.0) / 14.0, 0.0, 1.0);
		// Altura: casi todos pegados al suelo; con más viento suben algo más (una racha levanta nieve).
		float lift = pow(h1, mix(4.5, 3.0, gust)) * max_height;
		lift += sin(TIME * (1.3 + h2) + h3 * 20.0) * 0.06 * (0.3 + h1);
		float s = length(MODEL_MATRIX[1].xyz);
		// A ras de suelo el jirón corre paralelo a él, en la dirección del viento con un leve culebreo.
		vec3 wind_flat = wind_dir - field_up * dot(wind_dir, field_up);
		vec3 axis = dot(wind_flat, wind_flat) > 1e-6 ? normalize(wind_flat) : field_x;
		vec3 across = cross(field_up, axis);
		float sway = sin(TIME * (0.8 + 0.6 * h2) + h3 * 31.0);
		axis = normalize(axis + across * (wobble * ((h3 - 0.5) * 0.8 + 0.6 * sway)));
		vec3 pos = ground + field_up * (0.04 + max(lift, 0.0)) + across * (sway * 0.25 * (0.5 + h1));
		vec3 to_cam = CAMERA_POSITION_WORLD - pos;
		float cam_dist = max(length(to_cam), 0.001);
		vec3 side = cross(axis, to_cam / cam_dist);
		float side_len = length(side);
		side = side_len > 0.001 ? side / side_len : field_up;
		float len = mix(wisp_length.x, wisp_length.y, h2) * s * (0.75 + 0.5 * gust);
		float wid = mix(wisp_width.x, wisp_width.y, h3) * s * (1.0 - 0.3 * h1);
		v_seed = h2 * 7.0 + h3;
		// Los altos son más ralos: nieve que se dispersa.
		v_alpha = grounded * (1.0 - 0.7 * h1) * smoothstep(near_fade.x, near_fade.y, cam_dist);
		vec3 world = pos + axis * VERTEX.x * len + side * VERTEX.y * wid;
		v_torch = vec3(0.0);
		if (torch_light.w > 0.0) {
			vec3 to_torch = torch_light.xyz - pos;
			v_torch = torch_tint * (torch_gain * torch_light.w / (1.0 + dot(to_torch, to_torch) / (torch_reach * torch_reach)));
		}
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	if (v_hidden > 0.5) {
		discard;
	}
	// El jirón corre en +x: la punta delantera es u = 1.
	// Silueta del jirón (puntas afinadas) por hebras que corren a lo largo con el viento.
	float shape = texture(wisp_tex, UV).a;
	float flow = fract(UV.x * 0.5 - TIME * strand_flow * clamp(wind_speed / 10.0, 0.5, 2.0) + v_seed);
	float strands = texture(wisp_tex, vec2(0.3 + 0.4 * flow, UV.y)).a;
	float a = shape * (0.35 + 0.65 * strands) * v_alpha * COLOR.a;
	float scene_d = texture(DEPTH_TEXTURE, SCREEN_UV).x;
	if (soft_fade_distance > 0.0 && scene_d > 0.0) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_d, 1.0);
		float scene_lin = -(view.z / view.w);
		a *= clamp((scene_lin + VERTEX.z) / soft_fade_distance, 0.0, 1.0);
	}
	if (a <= 0.003) {
		discard;
	}
	ALBEDO = COLOR.rgb * (sun_light + v_torch) + vec3(0.85, 0.9, 1.0) * lightning_flash * 1.4;
	ALPHA = a;
}
