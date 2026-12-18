shader_type spatial;
// UV en la rejilla del cauce, UV2 apunta aguas abajo. En los lagos UV2 es cero.
// Lo que depende del búfer de profundidad (espesor, espuma de orilla, refracción) se apaga con la
// distancia: de lejos ese espesor es impreciso y salía agua oscura o salpicada de gris.
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.26, 0.52, 0.47);
uniform vec3 deep_color : source_color = vec3(0.08, 0.27, 0.32);
uniform vec3 far_color : source_color = vec3(0.17, 0.40, 0.42);
uniform vec3 sky_color : source_color = vec3(0.62, 0.76, 0.86);
uniform vec3 foam_color : source_color = vec3(0.90, 0.94, 0.95);
uniform float depth_fade = 2.5;
uniform float flow_speed = 0.35;
uniform float normal_strength = 0.4;
// Inicio y fin del recorte, medidos como fracción de la anchura de la ribera.
uniform vec2 bank_fade = vec2(0.68, 0.80);
// Distancia (m) a la que se pasa del agua cercana (profundidad, refracción) al color lejano.
uniform float far_start = 60.0;
uniform float far_end = 300.0;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

void fragment() {
	float view_dist = length(VERTEX);
	float far = smoothstep(far_start, far_end, view_dist);

	// La pendiente geométrica incluye la cornisa de cada salto. Dos fases de
	// advección permiten que el agua gire sin estirar la textura con el tiempo.
	vec3 up = normalize(NORMAL);
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face *= dot(face, up) < 0.0 ? -1.0 : 1.0;
	// COLOR guarda pendiente, turbulencia al pie del salto y transición al mar.
	float slope = COLOR.r;
	float fall = smoothstep(0.28, 0.70, slope);
	vec2 flow = UV2;
	vec2 base_uv = UV * 0.5;
	float phase = fract(TIME * flow_speed);
	float phase2 = fract(phase + 0.5);
	vec2 drift = flow * (0.25 + 1.4 * slope + 1.4 * fall);
	vec2 uv_a = base_uv - drift * phase;
	vec2 uv_b = base_uv - drift * phase2 + vec2(0.37, 0.71);
	float blend = abs(phase * 2.0 - 1.0);
	vec3 waves = mix(texture(normal_map, uv_a).rgb, texture(normal_map, uv_b).rgb, blend);
	vec2 perturb = (waves.xy * 2.0 - 1.0) * normal_strength * (1.0 - 0.7 * far);
	NORMAL = normalize(mix(up, face, smoothstep(0.05, 0.6, slope)) + vec3(perturb, 0.0));

	// Espesor de agua hasta el fondo (solo de cerca).
	float scene_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_depth, 1.0);
	world.xyz /= world.w;
	float thickness = max(-world.z + VERTEX.z, 0.0);
	float t = clamp(thickness / depth_fade, 0.0, 1.0);

	vec3 near_col = mix(shallow_color, deep_color, t);
	vec2 refr = SCREEN_UV + perturb * 0.02 * t;
	vec3 under = texture(screen_tex, refr).rgb;
	near_col = mix(under * shallow_color * 1.8, near_col, smoothstep(0.0, 0.7, t));
	vec3 color = mix(near_col, far_color, far);

	// Cielo reflejado en ángulos rasantes.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	color = mix(color, sky_color, fres * 0.55);

	// Espuma: línea fina en la orilla (de cerca) y manchas en los rápidos de verdad.
	float noise = mix(texture(normal_map, uv_a * 3.0).r, texture(normal_map, uv_b * 3.0).r, blend);
	float splash = COLOR.g * smoothstep(0.25, 0.65, noise);
	float edge_foam = (1.0 - smoothstep(0.0, 0.25, thickness)) * (1.0 - far) * 0.6;
	float rapid_foam = smoothstep(0.04, 0.14, slope) * smoothstep(0.5, 0.8, noise) * 0.8 * (1.0 - 0.6 * far);
	float foam = clamp(edge_foam + rapid_foam + splash + fall * (0.45 + 0.55 * noise), 0.0, 1.0);
	color = mix(color, foam_color, foam);

	ALBEDO = color;
	ROUGHNESS = mix(0.06, 0.5, foam);
	SPECULAR = 0.5;
	// Recortar también la espuma y el agua lejana cuando la celda cruza la cresta.
	float bank_mask = 1.0 - smoothstep(bank_fade.x, bank_fade.y, (1.0 - COLOR.a) * 4.0);
	ALPHA = mix(mix(clamp(0.6 + t * 0.4, 0.0, 1.0), 0.95, far), 1.0, foam) * COLOR.b * bank_mask;
}
