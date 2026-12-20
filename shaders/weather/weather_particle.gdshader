shader_type spatial;
// Dibujo de las partículas de precipitación + descarte por partícula de las que quedan bajo el techo
// del terreno (rejilla de WeatherOcclusionField): "fuera sí, dentro no". El movimiento lo lleva el
// ParticleProcessMaterial; esto solo dibuja/oculta.
//
// Tres formas (streak_mode):
//  0 = billboard a cámara con la textura del preset (un punto suave).
//  2 = copo de nieve: un grumo blando, redondo e irregular (lóbulos por hash), dibujado aquí sin
//      textura, con su tamaño por un hash de la ranura de la partícula: mucho polvo, copos medianos y
//      algunos grumos gordos. Gira despacio (los lóbulos rotan), se estira a lo largo de su caída con el
//      viento (stretch, desenfoque de movimiento: el proceso alinea su eje Y con la velocidad) y, pegado
//      a la cámara, crece y se emborrona (está desenfocado) devolviendo en transparencia lo que crece.
//      Unos pocos destellan al sol.
//  1 = raya de lluvia: el quad se alarga a lo largo de la velocidad (el proceso alinea el eje Y con
//      ella, particle_flag_align_y) y solo gira sobre ese eje para mirar a la cámara. Así se ve bien
//      mirando arriba o abajo y se inclina con el viento. La raya se dibuja aquí (cabeza más viva,
//      cola que se afina) y nunca baja de min_pixel_width píxeles de ancho: lo que le sobra de ancho
//      lo devuelve en transparencia, y deja de parpadear a lo lejos.
//
// Luz (unshaded): el sol y la luna llegan por sun_light (los empuja WeatherFX, con el criterio de
// día/noche de la niebla y las nubes), más a contraluz (las gotas brillan mirando hacia el sol). El
// destello del rayo entra por lightning_flash y el fuego que lleva el jugador por el global
// torch_light: una gota cerca de la antorcha se enciende. Con sombreado de luces el copo de nieve
// salía con el centro inválido (punto negro y halo de resplandor), así que va todo como color.
// skip_vertex_transform: las dos formas dejan VERTEX ya en espacio de vista, así el suavizado contra el
// suelo mide la profundidad de la raya colocada y no la del quad original.
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never, skip_vertex_transform;

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;
// Con mipmaps: el copo pegado a la cámara se emborrona con el bias de mip.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;

global uniform vec3 sky_sun_direction;
// xyz: el fuego que lleva el jugador en la mano; w: su brillo (0 sin fuego).
global uniform vec4 torch_light;

// Luz solar (día/noche + tinte de atardecer) que multiplica el color. 1,1,1 = sin modular (día).
uniform vec3 sun_light = vec3(1.0);
// Destello del rayo (0..~1), que empuja WeatherController a través de WeatherFX.
uniform float lightning_flash = 0.0;
uniform float flash_gain = 1.6;
// Brillo de más mirando hacia el sol (0 = nada): el sol se refracta en la gota.
uniform float backlight = 0.0;
// Cuánto recoge la gota del fuego del jugador, de qué color y a qué distancia (m) se queda en la mitad.
uniform float torch_gain = 0.8;
uniform vec3 torch_tint : source_color = vec3(1.0, 0.62, 0.32);
uniform float torch_reach = 4.0;
// Las gotas que pasan rozando la cámara se desvanecen entre estas distancias (m): de cerca la raya
// sería una banda ancha que no se ve en la realidad (la gota está desenfocada).
uniform vec2 near_fade = vec2(0.6, 2.2);

// Suavizado contra el terreno (soft particles): desvanece la gota al acercarse a una superficie
// opaca leída del depth buffer, así no se "clava" en el suelo. 0 = desactivado.
uniform float soft_fade_distance = 0.5;

// Raya (streak_mode = 1): ancho y largo en metros, ancho mínimo en píxeles y gotas gordas.
uniform float streak_mode = 0.0;
uniform float streak_width = 0.006;
uniform float streak_length = 0.5;
uniform float min_pixel_width = 1.2;
// Fracción de gotas gordas y cuánto más anchas/largas/opacas son.
uniform float big_fraction = 0.18;
uniform vec3 big_scale = vec3(1.8, 1.35, 1.3);

// Copo (streak_mode = 2): vueltas por segundo, estirón por el viento (lo pone WeatherParticles),
// distancias (m) entre las que el copo pasa de desenfocado a nítido, cuánto crece desenfocado y
// fuerza del destello de los cristales.
uniform float spin_speed = 0.35;
uniform float stretch = 0.0;
uniform vec2 blur_range = vec2(0.5, 2.6);
uniform float blur_grow = 1.6;
uniform float sparkle = 1.2;
// La nieve es casi blanca y la ilumina todo el cielo, no solo el sol: con el cielo cubierto sun_light baja
// mucho y los copos salían grises contra la niebla gris, casi invisibles.
uniform float flake_gain = 1.4;

// Rejilla de oclusión radial (la empuja WeatherFX al completar cada barrido).
uniform sampler2D occ_height_tex : filter_nearest;
uniform vec3 occ_center;
uniform vec3 occ_x;
uniform vec3 occ_z;
uniform vec3 occ_up;
uniform float occ_half_size = 50.0;
uniform float occ_span = 140.0;
uniform float occ_below = 60.0;
uniform float occ_enabled = 0.0;
// Oculta también una franja por encima del techo (roca): absorbe techo irregular + cuantización.
uniform float occ_margin = 4.0;

varying float v_hidden;
// Transparencia que devuelve el ensanche al mínimo de píxeles, por la gota gorda incluida.
varying float v_alpha;
// Contraluz de esta gota (0..1).
varying float v_glint;
// Luz del fuego del jugador sobre esta gota.
varying vec3 v_torch;
// Copo: fases de sus lóbulos (xy), desenfoque (z) y giro (w); destello del cristal.
varying vec4 v_flake;
varying float v_sparkle;

float flake_hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	vec3 particle_pos = MODEL_MATRIX[3].xyz;
	v_hidden = 0.0;
	v_alpha = 1.0;
	if (occ_enabled > 0.5) {
		vec3 rel = particle_pos - occ_center;
		float u = dot(rel, occ_x) / occ_half_size;
		float w = dot(rel, occ_z) / occ_half_size;
		if (abs(u) <= 1.0 && abs(w) <= 1.0) {   // fuera de la rejilla = sin dato = visible
			vec2 uv = vec2(u, w) * 0.5 + 0.5;
			// Dilatación 5-tap: techo más alto del vecindario, para tapar fugas en bordes (paredes).
			vec2 texel = 1.0 / vec2(textureSize(occ_height_tex, 0));
			float hn = textureLod(occ_height_tex, uv, 0.0).r;
			hn = max(hn, textureLod(occ_height_tex, uv + vec2(texel.x, 0.0), 0.0).r);
			hn = max(hn, textureLod(occ_height_tex, uv - vec2(texel.x, 0.0), 0.0).r);
			hn = max(hn, textureLod(occ_height_tex, uv + vec2(0.0, texel.y), 0.0).r);
			hn = max(hn, textureLod(occ_height_tex, uv - vec2(0.0, texel.y), 0.0).r);
			float terrain_h = hn * occ_span - occ_below;
			if (dot(rel, occ_up) < terrain_h + occ_margin) {
				v_hidden = 1.0;
			}
		}
	}

	vec3 to_cam = CAMERA_POSITION_WORLD - particle_pos;
	float cam_dist = max(length(to_cam), 0.001);
	float sun_len = length(sky_sun_direction);
	v_glint = sun_len > 0.001 ? backlight * pow(max(dot(-to_cam / cam_dist, sky_sun_direction / sun_len), 0.0), 6.0) : 0.0;
	v_torch = vec3(0.0);
	if (torch_light.w > 0.0) {
		vec3 to_torch = torch_light.xyz - particle_pos;
		v_torch = torch_tint * (torch_gain * torch_light.w / (1.0 + dot(to_torch, to_torch) / (torch_reach * torch_reach)));
	}

	v_flake = vec4(0.0);
	v_sparkle = 0.0;
	if (streak_mode > 1.5) {
		float id = float(INSTANCE_ID);
		float pick = flake_hash(id);
		float h2 = flake_hash(id + 17.31);
		float h3 = flake_hash(id + 41.7);
		// Tamaño: mucho polvo, copos medianos y algunos grumos gordos; unos pocos cristales destellan.
		float size = pick < 0.45 ? 0.55 : (pick < 0.88 ? 1.0 : 1.5);
		float crystal = step(0.93, h3) * step(pick, 0.88);
		// El quad del preset mide 1: s es el lado del copo en metros.
		float s = length(MODEL_MATRIX[1].xyz) * size;
		vec3 view_dir = -to_cam / cam_dist;
		// La caída vista desde la cámara: el copo se estira a lo largo de ella.
		vec3 vel = MODEL_MATRIX[1].xyz / max(length(MODEL_MATRIX[1].xyz), 0.00001);
		vec3 across = vel - view_dir * dot(vel, view_dir);
		float across_len = length(across);
		vec3 axis_up = across_len > 0.05 ? across / across_len : INV_VIEW_MATRIX[1].xyz;
		vec3 axis_right = normalize(cross(axis_up, view_dir));
		float smear = 1.0 + stretch * clamp(across_len, 0.0, 1.0);
		// Desenfoque pegado a la cámara.
		float blur = 1.0 - smoothstep(blur_range.x, blur_range.y, cam_dist);
		float grow = 1.0 + blur * blur_grow;
		float pixel = 2.0 * cam_dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		// Lado (m) del quad; el grumo ocupa ~0,8 de él.
		float side = s * grow;
		float drawn = max(side, min_pixel_width * pixel * 1.25);
		v_alpha = (side * side) / (drawn * drawn) / (grow * grow) * smoothstep(near_fade.x, near_fade.y, cam_dist);
		float spin = (h2 * 2.0 - 1.0) * spin_speed * TAU * TIME + h3 * TAU;
		v_flake = vec4(h2 * TAU, pick * 37.0, blur, spin / smear);
		if (crystal > 0.5) {
			// Un cristal que gira refleja el sol a ratos: destello corto y espaciado.
			float phase = TIME * (1.5 + 3.0 * h3) + h2 * 40.0;
			v_sparkle = sparkle * pow(max(sin(phase), 0.0), 40.0);
		}
		vec3 world = particle_pos + axis_right * VERTEX.x * drawn + axis_up * VERTEX.y * drawn * smear;
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	} else if (streak_mode > 0.5) {
		float s = length(MODEL_MATRIX[1].xyz);
		vec3 axis = s > 0.00001 ? MODEL_MATRIX[1].xyz / s : -occ_up;
		// Gota gorda: un hash estable por ranura de partícula.
		float big = step(fract(sin(float(INSTANCE_ID) * 12.9898) * 43758.5453), big_fraction);
		vec3 grow = mix(vec3(1.0), big_scale, big);
		vec3 side = cross(axis, to_cam / cam_dist);
		float side_len = length(side);
		// Mirando a lo largo de la caída (lluvia que viene de frente) la raya se queda en su punta.
		side = side_len > 0.001 ? side / side_len : INV_VIEW_MATRIX[0].xyz;
		float width = streak_width * s * grow.x;
		// Metros que mide un píxel a esta distancia.
		float pixel = 2.0 * cam_dist / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		float drawn = max(width, min_pixel_width * pixel);
		v_alpha = width / drawn * grow.z * smoothstep(near_fade.x, near_fade.y, cam_dist);
		vec3 world = particle_pos + side * VERTEX.x * drawn + axis * VERTEX.y * streak_length * s * grow.y;
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	} else {
		// Billboard a cámara conservando la escala por partícula (snippet estándar Godot).
		mat4 mv = VIEW_MATRIX * mat4(
			INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		mv = mv * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
		VERTEX = (mv * vec4(VERTEX, 1.0)).xyz;
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	if (v_hidden > 0.5) {
		discard;
	}
	float a;
	float head = 0.0;
	if (streak_mode > 1.5) {
		// Grumo: radio con dos ondas de lóbulos que giran con el copo; borde blando, más blando cuanto
		// más desenfocado, y núcleo algo más denso.
		vec2 p = UV - 0.5;
		float r = length(p) * 2.0;
		float ang = atan(p.y, p.x) + v_flake.w;
		float lobes = 1.0 + 0.16 * sin(ang * 3.0 + v_flake.x) + 0.09 * sin(ang * 5.0 + v_flake.y);
		float edge = mix(0.22, 0.6, v_flake.z);
		float body = 1.0 - smoothstep(0.75 - edge, 0.8, r / lobes);
		float core = 1.0 - smoothstep(0.0, 0.5, r);
		a = clamp(body * (0.72 + 0.28 * core), 0.0, 1.0) * min(v_alpha, 1.0);
		head = v_sparkle * core;
	} else if (streak_mode > 0.5) {
		// UV.y = 0 en la cabeza (el extremo que va delante), 1 en la cola. Acotado: en el borde del
		// quad la UV interpolada se pasa un pelín de 1, y pow() de un negativo da NaN, que el glow
		// convertía en una bola blanca con un punto negro (parecía nieve).
		float x = clamp(UV.x * 2.0 - 1.0, -1.0, 1.0);
		float across = exp(-x * x * 3.0);
		float along = clamp(UV.y, 0.0, 1.0);
		head = 1.0 - smoothstep(0.0, 0.25, along);
		float cap = smoothstep(0.0, 0.06, along);
		float tail = pow(1.0 - along, 1.6);
		a = across * cap * mix(tail, 1.0, head * 0.6) * min(v_alpha, 1.0);
	} else {
		a = texture(albedo_tex, UV).a;
	}
	a *= COLOR.a;
	vec3 lit = (sun_light * (streak_mode > 1.5 ? flake_gain : 1.0) + v_torch)
		* (1.0 + v_glint + head * (streak_mode > 1.5 ? 2.5 : 0.35));
	ALBEDO = COLOR.rgb * lit + vec3(0.85, 0.9, 1.0) * lightning_flash * flash_gain;
	// Soft particles: distancia lineal (vista) entre la superficie opaca del depth buffer y la gota;
	// si la gota queda detrás/dentro del terreno, a→0 y desaparece sin corte duro.
	// Godot usa reverse-Z: el cielo (sin geometría) queda en depth=0 = lejano infinito; ahí la
	// reconstrucción se degenera (w→0), así que NO aplicamos el fade y dejamos la gota intacta.
	float scene_d = texture(DEPTH_TEXTURE, SCREEN_UV).x;
	if (soft_fade_distance > 0.0 && scene_d > 0.0) {
		// XY a NDC [-1,1]; Z se deja tal cual (la profundidad NDC de Godot/Vulkan ya es [0,1]).
		vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_d, 1.0);
		float scene_lin = -(view.z / view.w);   // profundidad de la escena (m, siempre positiva)
		float frag_lin = -VERTEX.z;              // profundidad de la gota
		a *= clamp((scene_lin - frag_lin) / soft_fade_distance, 0.0, 1.0);
	}
	ALPHA = a;
}
